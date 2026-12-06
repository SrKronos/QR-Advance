/// Volcado de cuadros a PGM para verificación cruzada con un decodificador
/// externo (zxing-cpp). No forma parte de la app: es utillaje de validación.
///
///   dart run tool/dump_frames.dart <carpeta-salida> [numCuadros]
///
/// Escribe `frame_NNN.pgm` (lo que se dibuja en pantalla) y `frame_NNN.bin`
/// (los bytes que debería devolver el decodificador). Si ambos coinciden
/// tras pasar por zxing, la capa visual es transparente.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';

const int ppm = 6; // píxeles por módulo
const int quiet = 4; // módulos de zona de silencio

void main(List<String> args) {
  final outDir = Directory(args.isNotEmpty ? args[0] : 'out');
  final count = args.length > 1 ? int.parse(args[1]) : 24;
  outDir.createSync(recursive: true);

  final file = Uint8List(100 * 1024);
  final rng = SplitMix64(0xC0FFEE);
  for (var i = 0; i < file.length; i++) {
    file[i] = rng.nextU64() & 0xFF;
  }

  final enc = TjEncoder.create(
    fileBytes: file,
    fileName: 'prueba.bin',
    blockSize: 1200,
    seed: 0xABCDEF01,
  );

  File('${outDir.path}/original.bin').writeAsBytesSync(file);
  stdout.writeln('k=${enc.k} ciclo=${enc.cycleLength} bytes/cuadro=${enc.frameByteLength}');

  for (var slot = 0; slot < count; slot++) {
    final bytes = enc.frameAtSlot(slot);
    File('${outDir.path}/frame_${slot.toString().padLeft(3, '0')}.bin')
        .writeAsBytesSync(bytes);

    final matrix = QrProfile.matrixFor(bytes);
    final n = matrix.length;
    final side = (n + quiet * 2) * ppm;
    final pgm = BytesBuilder(copy: false)
      ..add('P5\n$side $side\n255\n'.codeUnits);

    for (var y = 0; y < side; y++) {
      final my = y ~/ ppm - quiet;
      // Buffer nuevo por fila: con `copy: false` el builder se queda con la
      // referencia, y reutilizar la misma lista hace que todas las filas
      // terminen valiendo lo mismo.
      final row = Uint8List(side);
      for (var x = 0; x < side; x++) {
        final mx = x ~/ ppm - quiet;
        final inside = my >= 0 && my < n && mx >= 0 && mx < n;
        row[x] = (inside && matrix[my][mx]) ? 0 : 255;
      }
      pgm.add(row);
    }
    File('${outDir.path}/frame_${slot.toString().padLeft(3, '0')}.pgm')
        .writeAsBytesSync(pgm.takeBytes());
  }
  stdout.writeln('escritos $count cuadros en ${outDir.path}');
}
