/// Diagnóstico del cuadro de manifiesto.
///
///   dart run tool/manifest_check.dart `<carpeta>`
///
/// Deja en disco las tres variantes que se comparan en el dispositivo (ceros,
/// relleno pseudoaleatorio, sin relleno) más un QR de control trivial, y el
/// payload esperado de cada una. Se usa junto a `tools/verificar_pngs.py` para
/// responder una sola pregunta: ¿el QR es válido y el fallo es de MLKit, o el
/// QR está mal y el fallo es nuestro?
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';

import 'png.dart';

void main(List<String> args) {
  final out = Directory(args.isNotEmpty ? args[0] : 'manifest_check');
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

  final objetivo = enc.frameByteLength;
  final crudo = enc.manifest.encode();

  final sinRelleno = crudo;
  final conCeros = Uint8List(objetivo)..setRange(0, crudo.length, crudo);

  final gen = SplitMix64(enc.manifest.sessionId);
  final conRuido = Uint8List(objetivo)..setRange(0, crudo.length, crudo);
  for (var i = crudo.length; i < objetivo; i++) {
    conRuido[i] = gen.nextU64() & 0xFF;
  }

  final casos = <String, Uint8List>{
    'control_v1': Uint8List.fromList('TJC1'.codeUnits),
    'man_sin_relleno': sinRelleno,
    'man_ceros': conCeros,
    'man_ruido': conRuido,
  };

  for (final e in casos.entries) {
    final matriz = QrProfile.matrixFor(e.value);
    escribirMatriz(out, e.key, matriz);
    File('${out.path}/${e.key}.bin').writeAsBytesSync(e.value);
    stdout.writeln('${e.key}: ${e.value.length} B · '
        '${matriz.length}x${matriz.length} módulos');
  }
}
