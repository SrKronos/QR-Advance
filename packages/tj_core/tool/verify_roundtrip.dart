/// Cierre del círculo: bytes que devolvió zxing-cpp → decodificador TJ-CORE.
///
///   dart run tool/verify_roundtrip.dart <carpeta>
///
/// Lee `decoded_all.bin` (concatenación de los cuadros tal como los recuperó
/// zxing) y `original.bin`, y comprueba que el archivo reconstruido es idéntico.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';

void main(List<String> args) {
  final dir = args.isNotEmpty ? args[0] : 'out';
  final all = File('$dir/decoded_all.bin').readAsBytesSync();
  final original = File('$dir/original.bin').readAsBytesSync();

  final manifest = ManifestFrame.decode(all.sublist(0, 1218));
  final stride = SymbolFrame.frameSize(manifest.blockSize);
  stdout.writeln('stride=$stride  cuadros=${all.length ~/ stride}');

  final dec = TjDecoder();
  for (var o = 0; o + stride <= all.length; o += stride) {
    dec.feed(Uint8List.sublistView(all, o, o + stride));
    if (dec.isComplete) break;
  }

  stdout.writeln('completo=${dec.isComplete}  '
      '${dec.knownBlocks}/${dec.totalBlocks} bloques  '
      '(${(dec.progress * 100).toStringAsFixed(1)}%)');
  if (!dec.isComplete) {
    stdout.writeln('FALLO: no se cerró la transferencia');
    exit(1);
  }

  final out = dec.finish();
  final igual = out.length == original.length;
  var mismos = igual;
  if (igual) {
    for (var i = 0; i < out.length; i++) {
      if (out[i] != original[i]) {
        mismos = false;
        break;
      }
    }
  }
  stdout.writeln('reconstruido=${out.length} B  original=${original.length} B');
  stdout.writeln(mismos ? 'OK: archivo idéntico byte a byte' : 'FALLO: difiere');
  exit(mismos ? 0 : 1);
}
