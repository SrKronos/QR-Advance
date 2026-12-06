import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;

import 'compress.dart';
import 'crypto.dart';
import 'fountain.dart';
import 'fountain_rng.dart';
import 'frame.dart';

/// Cada cuántos cuadros se repite el manifiesto.
///
/// Coste: 1/24 ≈ 4,2% del ancho de banda. Beneficio: un receptor que arranca
/// tarde se sincroniza en menos de 2 s a 12 fps.
const int kManifestEvery = 24;

class TjEncoder {
  final ManifestFrame manifest;
  final FountainEncoder _fountain;
  late final Uint8List _manifestBytes = _buildManifest();

  TjEncoder._(this.manifest, this._fountain);

  Uint8List _buildManifest() {
    final raw = manifest.encode();
    final target = SymbolFrame.frameSize(manifest.blockSize);
    if (raw.length >= target) return raw;

    final out = Uint8List(target)..setRange(0, raw.length, raw);

    // El relleno es pseudoaleatorio a propósito, no ceros.
    //
    // Un manifiesto típico ocupa ~70 B de 1210: rellenar con ceros deja más de
    // mil bytes idénticos seguidos, y eso se convierte en un bloque blanco
    // enorme dentro del QR. zxing-cpp lo lee igual, pero MLKit no lo detecta
    // nunca (se midió en Android: ceros → no lee a 5, 8, 10 ni 14 px/módulo;
    // el mismo cuadro con relleno pseudoaleatorio → lee byte-exacto). El
    // decodificador ignora estos bytes, así que su valor es libre.
    //
    // La semilla es el `sessionId`, así el cuadro es idéntico en cada ciclo
    // —el receptor puede volver a engancharse al manifiesto— y las pruebas son
    // reproducibles.
    final rng = SplitMix64(manifest.sessionId ^ 0x544A434D); // "TJCM"
    for (var i = raw.length; i < target; i++) {
      out[i] = rng.nextU64() & 0xFF;
    }
    return out;
  }

  int get k => manifest.k;
  int get symbolCount => k;
  int get cycleLength => symbolCount + (symbolCount / (kManifestEvery - 1)).ceil();

  /// Prepara un archivo para emisión.
  ///
  /// Orden del pipeline: comprimir → cifrar → trocear → fountain.
  /// Comprimir después de cifrar sería tirar CPU: el ciphertext es entropía pura.
  factory TjEncoder.create({
    required Uint8List fileBytes,
    required String fileName,
    String? password,
    int blockSize = 1200,
    int? seed,
    bool allowCompression = true,
  }) {
    if (blockSize < 200 || blockSize > 65000) {
      throw ArgumentError('blockSize fuera de rango: $blockSize');
    }
    final safeName = fileName.length > 64 ? fileName.substring(0, 64) : fileName;
    final sessionId = seed ?? Random.secure().nextInt(1 << 32);
    final digest = Uint8List.fromList(c.sha256.convert(fileBytes).bytes.sublist(0, 8));

    var blob = fileBytes;
    var flags = 0;

    if (allowCompression) {
      final z = TjCompress.maybeCompress(blob);
      if (z != null) {
        blob = z;
        flags |= flagCompressed;
      }
    }

    var nonce = Uint8List(TjCrypto.nonceLen);
    var salt = Uint8List(TjCrypto.saltLen);

    if (password != null && password.isNotEmpty) {
      salt = TjCrypto.randomBytes(TjCrypto.saltLen);
      nonce = TjCrypto.randomBytes(TjCrypto.nonceLen);
      final key = TjCrypto.deriveKey(password, salt);
      blob = TjCrypto.encrypt(key, nonce, blob);
      flags |= flagEncrypted;
    }

    final k = (blob.length + blockSize - 1) ~/ blockSize;
    if (k > 0xFFFF) {
      throw ArgumentError(
        'archivo demasiado grande: $k bloques (máx 65535). Usa blockSize mayor.',
      );
    }
    if (k == 0) throw ArgumentError('archivo vacío');

    final padded = Uint8List(k * blockSize)..setRange(0, blob.length, blob);
    final blocks = <Uint8List>[
      for (var i = 0; i < k; i++)
        Uint8List.sublistView(padded, i * blockSize, (i + 1) * blockSize),
    ];

    final m = ManifestFrame(
      sessionId: sessionId,
      flags: flags,
      fileLen: fileBytes.length,
      blobLen: blob.length,
      blockSize: blockSize,
      k: k,
      digest8: digest,
      nonce: nonce,
      salt: salt,
      fileName: safeName,
    );
    return TjEncoder._(m, FountainEncoder(blocks));
  }

  /// Cuadro en la posición [slot] del ciclo. El emisor repite el ciclo sin fin;
  /// no hay estado, así que perder cuadros no requiere renegociar nada.
  Uint8List frameAtSlot(int slot) {
    final s = slot % cycleLength;
    if (s % kManifestEvery == 0) return _manifestBytes;
    final idx = s - (s ~/ kManifestEvery) - 1;
    final wrapped = idx % symbolCount;
    final sym = _fountain.symbolAt(wrapped);
    return SymbolFrame(
      sessionId: manifest.sessionId,
      k: k,
      blockSize: manifest.blockSize,
      seed: sym.seed,
      payload: sym.data,
    ).encode();
  }

  /// Longitud exacta de cualquier cuadro del ciclo.
  ///
  /// Es constante a propósito: si el manifiesto fuera más corto, su QR sería de
  /// una versión menor y **los patrones de localización cambiarían de posición**
  /// entre cuadro y cuadro. La cámara perdería el anclaje justo cada 24 cuadros.
  int get frameByteLength => SymbolFrame.frameSize(manifest.blockSize);

  /// Cuántos cuadros hay que mostrar para completar con alta probabilidad.
  int get recommendedFrames => (cycleLength * 1.10).ceil();
}

enum DecodeEvent { ignored, manifest, progress, complete }

class TjDecoder {
  ManifestFrame? manifest;
  FountainDecoder? _fountain;
  int? _sessionId;
  bool _done = false;

  bool get hasManifest => manifest != null;
  bool get isComplete => manifest != null && (_fountain?.isComplete ?? false);
  double get progress => _fountain?.progress ?? 0;
  int get knownBlocks => _fountain?.knownCount ?? 0;
  int get totalBlocks => _fountain?.k ?? manifest?.k ?? 0;

  /// Acepta un cuadro decodificado. No lanza: el bucle de cámara necesita
  /// seguir vivo con cuadros basura.
  DecodeEvent feed(Uint8List data) {
    if (_done) return DecodeEvent.ignored;
    final probe = probeFrame(data);
    switch (probe) {
      case ProbeNone():
        return DecodeEvent.ignored;

      case ProbeManifest(frame: final m):
        if (_sessionId != null && m.sessionId != _sessionId) {
          return DecodeEvent.ignored;
        }
        _sessionId = m.sessionId;
        final wasNull = manifest == null;
        manifest = m;
        _fountain ??= FountainDecoder(k: m.k, blockSize: m.blockSize);
        return wasNull ? DecodeEvent.manifest : DecodeEvent.progress;

      case ProbeSymbol(frame: final s):
        if (_sessionId != null && s.sessionId != _sessionId) {
          return DecodeEvent.ignored;
        }
        _sessionId = s.sessionId;
        _fountain ??= FountainDecoder(k: s.k, blockSize: s.blockSize);
        final f = _fountain!;
        if (f.k != s.k || f.blockSize != s.blockSize) {
          return DecodeEvent.ignored; // mismo id, parámetros distintos: basura
        }
        final added = f.feed(s.seed, s.payload);
        if (!added) return DecodeEvent.ignored;
        if (f.isComplete && manifest != null) {
          _done = true;
          return DecodeEvent.complete;
        }
        return DecodeEvent.progress;
    }
  }

  /// Reconstruye el archivo. Verifica el digest: si no cuadra, algo se
  /// corrompió y es mejor fallar que entregar bytes silenciosamente malos.
  Uint8List finish({String? password}) {
    final m = manifest;
    if (m == null) throw StateError('sin manifiesto: no se ha visto el cuadro 0');
    final f = _fountain;
    if (f == null || !f.isComplete) throw StateError('transferencia incompleta');

    var blob = f.assemble(m.blobLen);

    if (m.isEncrypted) {
      if (password == null || password.isEmpty) {
        throw TjAuthException('el archivo está cifrado y no hay contraseña');
      }
      final key = TjCrypto.deriveKey(password, m.salt);
      blob = TjCrypto.decrypt(key, m.nonce, blob);
    }

    if (m.isCompressed) {
      blob = TjCompress.decompress(blob);
    }

    final digest = Uint8List.fromList(c.sha256.convert(blob).bytes.sublist(0, 8));
    for (var i = 0; i < 8; i++) {
      if (digest[i] != m.digest8[i]) {
        throw StateError('SHA-256 no coincide: transferencia corrupta');
      }
    }
    if (blob.length != m.fileLen) {
      throw StateError('longitud inesperada: ${blob.length} != ${m.fileLen}');
    }
    _done = true;
    return blob;
  }
}
