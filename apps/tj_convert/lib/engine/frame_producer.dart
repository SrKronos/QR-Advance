import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';

/// Matriz QR lista para dibujar: bits planos, `size * size`.
class QrFrame {
  final int slot;
  final int size;
  final Uint8List bits;

  const QrFrame(this.slot, this.size, this.bits);

  bool at(int row, int col) => bits[row * size + col] != 0;
}

class BroadcastMeta {
  final int sessionId;
  final int k;
  final int blockSize;
  final int cycleLength;
  final int frameByteLength;
  final int recommendedFrames;
  final int qrVersion;
  final bool encrypted;
  final bool compressed;
  final String fileName;
  final int fileLen;

  const BroadcastMeta({
    required this.sessionId,
    required this.k,
    required this.blockSize,
    required this.cycleLength,
    required this.frameByteLength,
    required this.recommendedFrames,
    required this.qrVersion,
    required this.encrypted,
    required this.compressed,
    required this.fileName,
    required this.fileLen,
  });

  String get sessionCode =>
      sessionId.toRadixString(16).toUpperCase().padLeft(8, '0');
}

/// Genera matrices QR en un isolate aparte.
///
/// Medido en este equipo: 15 ms por cuadro. En el hilo de UI eso son tirones
/// garantizados a 12 fps; en un isolate es el 18% de un núcleo y la interfaz
/// sigue a 60 Hz.
class FrameProducer {
  static const int batchSize = 12;
  static const int lowWatermark = 24;

  final SendPort _tx;
  final StreamController<Map<dynamic, dynamic>> _incoming;
  final ReceivePort _receivePort;
  final BroadcastMeta meta;

  final List<QrFrame> _queue = [];
  int _nextSlot = 0;
  int _inflight = 0;
  bool _closed = false;

  FrameProducer._(this._tx, this._incoming, this._receivePort, this.meta) {
    _incoming.stream.listen(_onBatch);
    _maybeRequest();
  }

  static Future<FrameProducer> start({
    required Uint8List fileBytes,
    required String fileName,
    String? password,
    int blockSize = 1200,
    int? seed,
  }) async {
    final receive = ReceivePort();
    final incoming = StreamController<Map<dynamic, dynamic>>.broadcast();
    final ready = Completer<(BroadcastMeta, SendPort)>();

    receive.listen((msg) {
      if (msg is! Map) return;
      if (msg.containsKey('meta')) {
        ready.complete((
          _metaFrom(msg['meta'] as Map<dynamic, dynamic>),
          msg['port'] as SendPort,
        ));
      } else {
        incoming.add(msg);
      }
    });

    await Isolate.spawn(_workerMain, [
      receive.sendPort,
      fileBytes,
      fileName,
      password,
      blockSize,
      seed ?? -1,
    ]);

    final (meta, tx) = await ready.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () => throw StateError('el isolate no arrancó'),
    );
    return FrameProducer._(tx, incoming, receive, meta);
  }

  static BroadcastMeta _metaFrom(Map<dynamic, dynamic> m) => BroadcastMeta(
        sessionId: m['sessionId'] as int,
        k: m['k'] as int,
        blockSize: m['blockSize'] as int,
        cycleLength: m['cycleLength'] as int,
        frameByteLength: m['frameByteLength'] as int,
        recommendedFrames: m['recommendedFrames'] as int,
        qrVersion: m['qrVersion'] as int,
        encrypted: m['encrypted'] as bool,
        compressed: m['compressed'] as bool,
        fileName: m['fileName'] as String,
        fileLen: m['fileLen'] as int,
      );

  int get buffered => _queue.length;

  QrFrame? next() {
    if (_queue.isEmpty) {
      _maybeRequest();
      return null;
    }
    final f = _queue.removeAt(0);
    _maybeRequest();
    return f;
  }

  void _maybeRequest() {
    if (_closed) return;
    if (_inflight > 0) return;
    if (_queue.length >= lowWatermark) return;
    _inflight++;
    _tx.send(_nextSlot);
    _nextSlot += batchSize;
  }

  void _onBatch(Map<dynamic, dynamic> msg) {
    _inflight--;
    final frames = (msg['frames'] as List).cast<Uint8List>();
    final size = msg['size'] as int;
    final firstSlot = msg['slot'] as int;
    for (var i = 0; i < frames.length; i++) {
      _queue.add(QrFrame(firstSlot + i, size, frames[i]));
    }
    _maybeRequest();
  }

  void dispose() {
    _closed = true;
    _incoming.close();
    _receivePort.close();
  }
}

void _workerMain(List<dynamic> args) {
  final SendPort out = args[0];
  final Uint8List file = args[1];
  final String name = args[2];
  final String? password = args[3];
  final int blockSize = args[4];
  final int seedArg = args[5];

  final enc = TjEncoder.create(
    fileBytes: file,
    fileName: name,
    password: password,
    blockSize: blockSize,
    seed: seedArg >= 0 ? seedArg : null,
  );

  final firstMatrix = QrProfile.matrixFor(enc.frameAtSlot(0));
  final size = firstMatrix.length;

  Uint8List pack(List<List<bool>> m) {
    final o = Uint8List(m.length * m.length);
    for (var r = 0; r < m.length; r++) {
      for (var c = 0; c < m.length; c++) {
        if (m[r][c]) o[r * m.length + c] = 1;
      }
    }
    return o;
  }

  final rx = ReceivePort();
  out.send(<String, dynamic>{
    'meta': <String, dynamic>{
      'sessionId': enc.manifest.sessionId,
      'k': enc.k,
      'blockSize': enc.manifest.blockSize,
      'cycleLength': enc.cycleLength,
      'frameByteLength': enc.frameByteLength,
      'recommendedFrames': enc.recommendedFrames,
      'qrVersion': QrProfile.versionFor(enc.frameByteLength),
      'encrypted': enc.manifest.isEncrypted,
      'compressed': enc.manifest.isCompressed,
      'fileName': enc.manifest.fileName,
      'fileLen': enc.manifest.fileLen,
    },
    'port': rx.sendPort,
  });

  rx.listen((msg) {
    final start = msg as int;
    final frames = <Uint8List>[];
    for (var i = 0; i < FrameProducer.batchSize; i++) {
      frames.add(pack(QrProfile.matrixFor(enc.frameAtSlot(start + i))));
    }
    out.send(<String, dynamic>{
      'slot': start,
      'size': size,
      'frames': frames,
    });
  });
}
