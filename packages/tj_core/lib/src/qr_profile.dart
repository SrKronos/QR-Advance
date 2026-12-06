import 'dart:typed_data';

import 'package:qr/qr.dart';

import 'frame.dart';

/// Perfil `qr`: modulación monocroma estándar, 1 bit por módulo.
///
/// Es el perfil base: cualquier teléfono lo lee con la cámara nativa, sin
/// instalar nada. Sirve para validar el protocolo y como red de seguridad
/// cuando no se puede instalar TJ-Traductor.
///
/// Capacidad en modo byte (8 bits) para corrección L, verificada contra la
/// tabla de la norma ISO/IEC 18004:
///
///   v10  271 B   v20  858 B   v30 1732 B
///   v15  520 B   v25 1273 B   v35 2303 B   v40 2953 B
class QrProfile {
  /// Capacidad máxima de payload del cuadro, por versión y EC L.
  static const Map<int, int> byteCapacityL = {
    10: 271,
    15: 520,
    20: 858,
    25: 1273,
    30: 1732,
    35: 2303,
    40: 2953,
  };

  /// Margen sobre el que se fija el `blockSize` por defecto: v25-L.
  static const int defaultVersion = 25;

  /// Bytes de cabecera de un cuadro de símbolo (sin el payload).
  static int frameOverhead() => SymbolFrame.frameSize(0);

  /// `blockSize` máximo que cabe en la versión dada.
  static int maxBlockSize(int version) =>
      (byteCapacityL[version] ?? byteCapacityL[defaultVersion]!) - frameOverhead();

  /// `blockSize` recomendado: deja ~5% de margen para no rozar el límite.
  static int recommendedBlockSize([int version = defaultVersion]) =>
      (maxBlockSize(version) * 0.95).floor();

  /// Matriz de módulos (true = oscuro) para un cuadro completo.
  ///
  /// El tamaño lo elige la librería según el payload; no forzamos versión,
  /// porque una versión más baja que la necesaria lanza excepción y una más
  /// alta solo desperdicia densidad.
  static List<List<bool>> matrixFor(Uint8List frameBytes) {
    final code = QrCode.fromUint8List(
      data: frameBytes,
      errorCorrectLevel: QrErrorCorrectLevel.L,
    );
    final img = QrImage(code);
    final n = img.moduleCount;
    return [
      for (var r = 0; r < n; r++)
        [for (var c = 0; c < n; c++) img.isDark(r, c)],
    ];
  }

  /// Versión (1..40) que ocupa un payload de [bytes] bytes.
  static int versionFor(int bytes) {
    for (final e in byteCapacityL.entries.toList()..sort((a, b) => a.value - b.value)) {
      if (bytes <= e.value) return e.key;
    }
    throw ArgumentError('payload de $bytes B excede v40-L (2953 B)');
  }
}
