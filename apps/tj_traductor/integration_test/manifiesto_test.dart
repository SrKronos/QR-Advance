/// Regresión del cuadro de manifiesto dentro de Android.
///
/// Existe por un fallo real: el manifiesto se rellenaba con ceros hasta igualar
/// la longitud del símbolo, y ese relleno se convertía en un bloque blanco de
/// mil bytes dentro del QR. zxing-cpp lo leía; MLKit **no lo detectaba nunca**
/// (se probó a 5, 8, 10 y 14 px/módulo, y también en RGBA). Los cuadros de
/// símbolo, con datos variados, se leían byte-exactos. La causa era el relleno:
/// el mismo manifiesto con relleno pseudoaleatorio se leyó a la primera.
///
/// Esta prueba es la versión corta del canal óptico: cuatro cuadros, cinco
/// segundos. Si alguien vuelve a dejar el relleno uniforme, falla aquí y no
/// después de reconstruir 110 cuadros.
///
///   flutter test integration_test/manifiesto_test.dart -d `dispositivo`
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tj_core/tj_core.dart';
import 'package:tj_traductor/state/transfer.dart';

import 'soporte_png.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'MLKit lee el manifiesto y los símbolos byte a byte',
    (tester) async {
      final rng = SplitMix64(0x51EAD);
      final original = Uint8List(12 * 1024);
      for (var i = 0; i < original.length; i++) {
        original[i] = rng.nextU64() & 0xFF;
      }

      final encoder = TjEncoder.create(
        fileBytes: original,
        fileName: 'canal.bin',
        blockSize: QrProfile.recommendedBlockSize(25),
        seed: 0x0BADF00D,
        allowCompression: false,
      );

      final dir = await Directory.systemTemp.createTemp('tj_manifiesto_');
      final camara = MobileScannerController();

      try {
        // 0 es el manifiesto; 1..3 son símbolos. El manifiesto es el que
        // fallaba, pero se comprueban los cuatro para detectar cualquier
        // regresión de formato.
        for (final slot in [0, 1, 2, 3]) {
          final esperado = encoder.frameAtSlot(slot);
          final f = escribirCuadro(dir, 'f$slot', esperado);

          BarcodeCapture? capture;
          for (var intento = 0; intento < 3; intento++) {
            capture = await camara.analyzeImage(
              f.path,
              formats: const [BarcodeFormat.qrCode],
            );
            if (capture != null && capture.barcodes.isNotEmpty) break;
          }

          final codigos = capture?.barcodes ?? const <Barcode>[];
          expect(codigos, isNotEmpty, reason: 'MLKit no detectó QR en el slot $slot');

          final bytes = rawBytesOf(codigos.first);
          expect(bytes, isNotNull, reason: 'sin bytes crudos en el slot $slot');
          expect(bytes, esperado, reason: 'payload distinto en el slot $slot');
        }
      } finally {
        await camara.dispose();
        dir.deleteSync(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
