/// Codificador PNG mínimo para las pruebas de integración.
///
/// Gris de 8 bits, sin filtros, un solo `IDAT`. No usa el motor gráfico a
/// propósito: `Picture.toImage` depende del rasterizador y en una prueba de
/// integración puede devolver un lienzo vacío, lo que convertiría un fallo de
/// MLKit en un fallo de Flutter. Codificando los píxeles a mano, lo único que
/// se mide es el lector.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';

const int modulePx = 5;
const int quietModules = 4;

Uint8List _u32(int v) => Uint8List.fromList([
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ]);

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = (c ^ b) & 0xFFFFFFFF;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) & 0xFFFFFFFF : (c >> 1);
    }
  }
  return c ^ 0xFFFFFFFF;
}

Uint8List _chunk(String type, List<int> data) {
  final t = ascii.encode(type);
  final crcInput = Uint8List(t.length + data.length)
    ..setAll(0, t)
    ..setAll(t.length, data);
  return (BytesBuilder(copy: false)
        ..add(_u32(data.length))
        ..add(t)
        ..add(data)
        ..add(_u32(_crc32(crcInput))))
      .takeBytes();
}

/// PNG cuadrado en escala de grises: 0 = negro, 255 = blanco.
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
    ..._u32(n), ..._u32(n),
    8, // profundidad de bit
    0, // color type: gris
    0, 0, 0, // compresión, filtro, entrelazado
  ]);
  return (BytesBuilder(copy: false)
        ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(_chunk('IHDR', ihdr))
        ..add(_chunk('IDAT', idat))
        ..add(_chunk('IEND', const [])))
      .takeBytes();
}

/// PNG rectangular en escala de grises: `oscuro(x, y)` decide el color.
Uint8List pngGrisWH(int w, int h, bool Function(int x, int y) oscuro) {
  final raw = BytesBuilder(copy: false);
  for (var y = 0; y < h; y++) {
    final fila = Uint8List(1 + w); // byte de filtro 0 + píxeles
    for (var x = 0; x < w; x++) {
      fila[1 + x] = oscuro(x, y) ? 0 : 255;
    }
    raw.add(fila);
  }
  final idat = Uint8List.fromList(ZLibCodec(level: 6).encode(raw.takeBytes()));
  final ihdr = Uint8List.fromList([
    ..._u32(w), ..._u32(h),
    8, // profundidad de bit
    0, // color type: gris
    0, 0, 0, // compresión, filtro, entrelazado
  ]);
  return (BytesBuilder(copy: false)
        ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(_chunk('IHDR', ihdr))
        ..add(_chunk('IDAT', idat))
        ..add(_chunk('IEND', const [])))
      .takeBytes();
}

/// Compone varias matrices QR en una rejilla, como las verá la cámara.
///
/// Reproduce el montaje real: `ancho x alto` píxeles de pantalla repartidos en
/// `columnas` celdas, cada QR cuadrado y centrado con su zona de silencio. El
/// número de píxeles por módulo se calcula con división **entera**, igual que
/// hace `FilterQuality.none` en el emisor, para no maquillar el resultado.
///
/// Devuelve el PNG y la escala efectiva en píxeles por módulo.
class Rejilla {
  final File archivo;
  final int pxPorModulo;
  const Rejilla(this.archivo, this.pxPorModulo);
}

Rejilla escribirRejilla(
  Directory dir,
  String nombre,
  List<List<List<bool>>> matrices, {
  int ancho = 1920,
  int alto = 1080,
  int columnas = 2,
  int margen = 12,
  bool Function(int x, int y)? fondo,
}) {
  final filas = (matrices.length / columnas).ceil();
  final cw = ancho ~/ columnas;
  final ch = alto ~/ filas;

  final lados = matrices.map((m) {
    final modulos = m.length + quietModules * 2;
    final lado = ((cw < ch ? cw : ch) - margen * 2) ~/ modulos * modulos;
    return (lado, lado ~/ modulos);
  }).toList();

  final cajas = <(int, int, int, List<List<bool>>)>[];
  for (var i = 0; i < matrices.length; i++) {
    final (lado, _) = lados[i];
    final cx = (i % columnas) * cw;
    final cy = (i ~/ columnas) * ch;
    cajas.add((
      cx + (cw - lado) ~/ 2,
      cy + (ch - lado) ~/ 2,
      lados[i].$2,
      matrices[i],
    ));
  }

  final bytes = pngGrisWH(ancho, alto, (x, y) {
    if (fondo != null) return fondo(x, y);
    for (final (ox, oy, ppm, m) in cajas) {
      final n = m.length + quietModules * 2;
      final lado = n * ppm;
      if (x < ox || y < oy || x >= ox + lado || y >= oy + lado) continue;
      final mx = (x - ox) ~/ ppm - quietModules;
      final my = (y - oy) ~/ ppm - quietModules;
      if (mx < 0 || my < 0 || mx >= m.length || my >= m.length) return false;
      return m[my][mx];
    }
    return false;
  });
  return Rejilla(
    File('${dir.path}/$nombre.png')..writeAsBytesSync(bytes, flush: true),
    lados.isEmpty ? 0 : lados.first.$2,
  );
}

/// Guarda un cuadro TJ-CORE como PNG, tal como lo ve la cámara.
File escribirCuadro(Directory dir, String nombre, Uint8List frame) {
  final matriz = QrProfile.matrixFor(frame);
  final n = (matriz.length + quietModules * 2) * modulePx;
  final bytes = pngGris(n, (x, y) {
    final mx = x ~/ modulePx - quietModules;
    final my = y ~/ modulePx - quietModules;
    if (mx < 0 || my < 0 || mx >= matriz.length || my >= matriz.length) {
      return false;
    }
    return matriz[my][mx];
  });
  return File('${dir.path}/$nombre.png')..writeAsBytesSync(bytes, flush: true);
}
