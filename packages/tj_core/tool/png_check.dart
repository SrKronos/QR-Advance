/// Verificación del codificador PNG mínimo que usa la prueba de integración.
///
///   dart run tool/png_check.dart `<carpeta>`
///
/// Escribe `frame_N.png` y `frame_N.bin` con la misma ruta de código que
/// `integration_test/canal_optico_test.dart`. Si zxing-cpp lee el PNG y devuelve
/// los bytes exactos, el codificador no es el problema cuando MLKit falla.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';

import 'png.dart';

void main(List<String> args) {
  final out = Directory(args.isNotEmpty ? args[0] : 'png_check');
  out.createSync(recursive: true);

  final rng = SplitMix64(0x51EAD);
  final file = Uint8List(12 * 1024);
  for (var i = 0; i < file.length; i++) {
    file[i] = rng.nextU64() & 0xFF;
  }

  final enc = TjEncoder.create(
    fileBytes: file,
    fileName: 'canal.bin',
    blockSize: QrProfile.recommendedBlockSize(25),
    seed: 0x0BADF00D,
    allowCompression: false,
  );

  for (final slot in [0, 1, 2]) {
    final bytes = enc.frameAtSlot(slot);
    final matriz = QrProfile.matrixFor(bytes);
    final f = escribirMatriz(out, 'frame_$slot', matriz);
    File('${out.path}/frame_$slot.bin').writeAsBytesSync(bytes);
    stdout.writeln('slot $slot: ${matriz.length}x${matriz.length} módulos, '
        '${File(f.path).lengthSync()} B');
  }
}
