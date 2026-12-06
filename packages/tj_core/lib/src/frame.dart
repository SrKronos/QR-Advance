import 'dart:convert';
import 'dart:typed_data';

import 'bytes.dart';

/// Formato de cuadro TJ-CORE v1.
///
/// Todo cuadro es autodescriptivo: `magic | version | type`. Un receptor que
/// sintoniza a mitad de una transferencia puede sincronizarse sin conocer la
/// sesión de antemano.
class TjFrame {
  static const List<int> magic = [0x54, 0x4A, 0x43, 0x31]; // "TJC1"
  static const int version = 1;

  static const int typeManifest = 0;
  static const int typeSymbol = 1;

  /// Cabecera común a todos los cuadros.
  static const int commonHeaderLen = 6;
}

const int flagEncrypted = 1 << 0;
const int flagCompressed = 1 << 1;

/// Cuadro 0: describe la transferencia. Se repite periódicamente para que un
/// receptor que entre tarde no tenga que esperar al siguiente pase completo.
class ManifestFrame {
  final int sessionId;
  final int flags;
  final int fileLen; // longitud del archivo original
  final int blobLen; // longitud del flujo que se trocea (comprimido y/o cifrado)
  final int blockSize;
  final int k;
  final Uint8List digest8; // primeros 8 bytes de SHA-256 del archivo original
  final Uint8List nonce; // 12 bytes, ceros si no hay cifrado
  final Uint8List salt; // 16 bytes, ceros si no hay cifrado
  final String fileName;

  ManifestFrame({
    required this.sessionId,
    required this.flags,
    required this.fileLen,
    required this.blobLen,
    required this.blockSize,
    required this.k,
    required this.digest8,
    required this.nonce,
    required this.salt,
    required this.fileName,
  });

  bool get isEncrypted => flags & flagEncrypted != 0;
  bool get isCompressed => flags & flagCompressed != 0;

  Uint8List encode() {
    final name = utf8.encode(fileName);
    final w = ByteWriter()
      ..raw(TjFrame.magic)
      ..u8(TjFrame.version)
      ..u8(TjFrame.typeManifest)
      ..u32(sessionId)
      ..u8(flags)
      ..u32(fileLen)
      ..u32(blobLen)
      ..u16(blockSize)
      ..u16(k)
      ..raw(digest8.length == 8 ? digest8 : _padTo(digest8, 8))
      ..raw(nonce.length == 12 ? nonce : _padTo(nonce, 12))
      ..raw(salt.length == 16 ? salt : _padTo(salt, 16))
      ..u8(name.length > 255 ? 255 : name.length)
      ..raw(name.length > 255 ? name.sublist(0, 255) : name);
    return w.takeBytes();
  }

  static ManifestFrame decode(Uint8List d) {
    final r = ByteReader(d);
    _expectHeader(r, TjFrame.typeManifest);
    final sessionId = r.u32();
    final flags = r.u8();
    final fileLen = r.u32();
    final blobLen = r.u32();
    final blockSize = r.u16();
    final k = r.u16();
    final digest = r.raw(8);
    final nonce = r.raw(12);
    final salt = r.raw(16);
    final nameLen = r.u8();
    final name = utf8.decode(r.raw(nameLen), allowMalformed: true);
    if (blockSize <= 0) throw const FormatException('blockSize inválido');
    return ManifestFrame(
      sessionId: sessionId,
      flags: flags,
      fileLen: fileLen,
      blobLen: blobLen,
      blockSize: blockSize,
      k: k,
      digest8: Uint8List.fromList(digest),
      nonce: Uint8List.fromList(nonce),
      salt: Uint8List.fromList(salt),
      fileName: name,
    );
  }
}

/// Cuadro 1: un símbolo del fountain code.
class SymbolFrame {
  final int sessionId;
  final int k;
  final int blockSize;
  final int seed;
  final Uint8List payload;

  SymbolFrame({
    required this.sessionId,
    required this.k,
    required this.blockSize,
    required this.seed,
    required this.payload,
  });

  Uint8List encode() {
    final w = ByteWriter()
      ..raw(TjFrame.magic)
      ..u8(TjFrame.version)
      ..u8(TjFrame.typeSymbol)
      ..u32(sessionId)
      ..u16(k)
      ..u16(blockSize)
      ..u32(seed)
      ..raw(payload);
    return w.takeBytes();
  }

  static SymbolFrame decode(Uint8List d) {
    final r = ByteReader(d);
    _expectHeader(r, TjFrame.typeSymbol);
    final sessionId = r.u32();
    final k = r.u16();
    final blockSize = r.u16();
    final seed = r.u32();
    final payload = Uint8List.fromList(r.raw(blockSize));
    if (k <= 0) throw const FormatException('k inválido');
    return SymbolFrame(
      sessionId: sessionId,
      k: k,
      blockSize: blockSize,
      seed: seed,
      payload: payload,
    );
  }

  static int frameSize(int blockSize) => TjFrame.commonHeaderLen + 4 + 2 + 2 + 4 + blockSize;
}

/// Resultado del sondeo de un paquete: sirve para que el receptor distinga
/// "no es mío" de "está corrupto" sin lanzar excepciones en el bucle de cámara.
sealed class FrameProbe {
  const FrameProbe();
}

class ProbeManifest extends FrameProbe {
  final ManifestFrame frame;
  const ProbeManifest(this.frame);
}

class ProbeSymbol extends FrameProbe {
  final SymbolFrame frame;
  const ProbeSymbol(this.frame);
}

class ProbeNone extends FrameProbe {
  final String reason;
  const ProbeNone(this.reason);
}

FrameProbe probeFrame(Uint8List data) {
  if (data.length < TjFrame.commonHeaderLen) {
    return const ProbeNone('cuadro demasiado corto');
  }
  for (var i = 0; i < 4; i++) {
    if (data[i] != TjFrame.magic[i]) return const ProbeNone('magic distinto');
  }
  if (data[4] != TjFrame.version) return ProbeNone('versión ${data[4]} no soportada');
  final type = data[5];
  try {
    if (type == TjFrame.typeManifest) return ProbeManifest(ManifestFrame.decode(data));
    if (type == TjFrame.typeSymbol) return ProbeSymbol(SymbolFrame.decode(data));
    return ProbeNone('tipo $type desconocido');
  } catch (e) {
    return ProbeNone('cuadro corrupto: $e');
  }
}

void _expectHeader(ByteReader r, int expectedType) {
  final m = r.raw(4);
  for (var i = 0; i < 4; i++) {
    if (m[i] != TjFrame.magic[i]) throw const FormatException('magic inválido');
  }
  final v = r.u8();
  if (v != TjFrame.version) throw FormatException('versión $v no soportada');
  final t = r.u8();
  if (t != expectedType) throw FormatException('tipo $t, se esperaba $expectedType');
}

Uint8List _padTo(Uint8List src, int n) {
  final out = Uint8List(n);
  out.setRange(0, src.length > n ? n : src.length, src);
  return out;
}
