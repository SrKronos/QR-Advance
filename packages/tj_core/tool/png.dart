/// Codificador PNG mínimo para las herramientas de verificación.
///
/// Gris de 8 bits, sin filtros, un solo `IDAT`. Existe para que las pruebas
/// puedan dibujar un QR sin depender del motor gráfico: en las pruebas de
/// integración `Picture.toImage` depende del rasterizador y puede devolver un
/// lienzo vacío, lo que convierte un fallo de MLKit en un fallo de Flutter.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Uint8List u32(int v) => Uint8List.fromList([
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ]);

int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = (c ^ b) & 0xFFFFFFFF;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) & 0xFFFFFFFF : (c >> 1);
    }
  }
  return c ^ 0xFFFFFFFF;
}

Uint8List pngChunk(String type, List<int> data) {
  final t = ascii.encode(type);
  final crcInput = Uint8List(t.length + data.length)
    ..setAll(0, t)
    ..setAll(t.length, data);
  return (BytesBuilder(copy: false)
        ..add(u32(data.length))
        ..add(t)
        ..add(data)
        ..add(u32(crc32(crcInput))))
      .takeBytes();
}

/// PNG cuadrado en escala de grises: `oscuro(x, y)` decide el color.
Uint8List pngGris(int n, bool Function(int x, int y) oscuro) {
  final raw = BytesBuilder(copy: false);
  for (var y = 0; y < n; y++) {
    final fila = Uint8List(1 + n); // byte de filtro 0 + píxeles
    for (var x = 0; x < n; x++) {
      fila[1 + x] = oscuro(x, y) ? 0 : 255;
    }
    raw.add(fila);
  }
  final idat = Uint8List.fromList(ZLibCodec(level: 6).encode(raw.takeBytes()));
  final ihdr = Uint8List.fromList([
    ...u32(n), ...u32(n),
    8, // profundidad de bit
    0, // color type: gris
    0, 0, 0, // compresión, filtro, entrelazado
  ]);
  return (BytesBuilder(copy: false)
        ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(pngChunk('IHDR', ihdr))
        ..add(pngChunk('IDAT', idat))
        ..add(pngChunk('IEND', const [])))
      .takeBytes();
}

/// Escribe la matriz de un QR como PNG: zona de silencio y escala entera.
File escribirMatriz(
  Directory dir,
  String nombre,
  List<List<bool>> matriz, {
  int modulePx = 5,
  int quiet = 4,
}) {
  final n = (matriz.length + quiet * 2) * modulePx;
  final png = pngGris(n, (x, y) {
    final mx = x ~/ modulePx - quiet;
    final my = y ~/ modulePx - quiet;
    if (mx < 0 || my < 0 || mx >= matriz.length || my >= matriz.length) {
      return false;
    }
    return matriz[my][mx];
  });
  final f = File('${dir.path}/$nombre.png')..writeAsBytesSync(png);
  return f;
}
