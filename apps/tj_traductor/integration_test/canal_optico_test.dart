/// Prueba del canal óptico **real** dentro de Android.
///
/// No simula MLKit: le entrega PNGs de cuadros TJ-CORE y exige que devuelva los
/// bytes exactos, tal como haría con una foto de la pantalla. Después mete esos
/// bytes en `TjDecoder` y compara el archivo reconstruido con el original.
///
/// Lo que se valida aquí y no se puede validar en el escritorio:
///   · MLKit decodifica un QR v25 denso sin degradar el payload binario.
///   · `rawBytesOf` recibe un `Barcode` real, no uno fabricado.
///   · pointycastle (AES-GCM + PBKDF2) funciona en el runtime ART.
///   · El entero de 64 bits del fountain code se comporta igual en x86/ARM.
///
/// Ejecutar:
///   flutter test integration_test/canal_optico_test.dart -d `dispositivo`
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

  late Directory work;

  setUpAll(() async {
    work = await Directory.systemTemp.createTemp('tj_canal_');
  });

  tearDownAll(() {
    if (work.existsSync()) work.deleteSync(recursive: true);
  });

  /// Pipeline de una sesión completa: cuadro → PNG → MLKit → bytes → decodificador.
  Future<TjDecoder> recibirTodo({
    required TjEncoder encoder,
    required List<int> slots,
  }) async {
    final camara = MobileScannerController();
    final decoder = TjDecoder();

    try {
      for (final slot in slots) {
        final esperado = encoder.frameAtSlot(slot);
        final f = escribirCuadro(work, 'f${slot.toString().padLeft(3, '0')}', esperado);

        List<Barcode> lidos = const [];
        for (var intento = 0; intento < 3; intento++) {
          final capture = await camara.analyzeImage(
            f.path,
            formats: const [BarcodeFormat.qrCode],
          );
          if (capture != null && capture.barcodes.isNotEmpty) {
            lidos = capture.barcodes;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }

        expect(lidos, isNotEmpty,
            reason: 'MLKit no detectó QR en el cuadro $slot tras 3 intentos');

        final bytes = rawBytesOf(lidos.first);
        expect(bytes, isNotNull, reason: 'sin bytes crudos en el cuadro $slot');
        expect(bytes, esperado, reason: 'el payload cambió en el cuadro $slot');

        decoder.feed(bytes!);
      }
    } finally {
      await camara.dispose();
    }
    return decoder;
  }

  testWidgets(
    'MLKit -> TJ-Core: archivo sin cifrar se reconstruye byte a byte',
    (tester) async {
      // Ruido puro: si fuera texto, el deflate lo encogería y probaría menos
      // cuadros de los que queremos ejercitar.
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

      expect(encoder.k, greaterThan(4));
      final decoder = await recibirTodo(
        encoder: encoder,
        slots: List.generate(encoder.cycleLength, (i) => i),
      );

      expect(decoder.hasManifest, isTrue,
          reason: 'nunca se leyó el manifiesto');
      expect(decoder.isComplete, isTrue,
          reason: 'faltan ${decoder.totalBlocks - decoder.knownBlocks} bloques');

      final out = decoder.finish();
      expect(out.length, original.length);
      for (var i = 0; i < out.length; i++) {
        if (out[i] != original[i]) {
          fail('byte $i distinto: ${out[i]} vs ${original[i]}');
        }
      }
      expect(decoder.manifest!.fileName, 'canal.bin');
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );

  testWidgets(
    'MLKit -> TJ-Core: AES-GCM descifra en Android y rechaza la llave mala',
    (tester) async {
      const password = 'grapa correcta';
      final rng = SplitMix64(0xC1F2A3);
      final original = Uint8List(8 * 1024);
      for (var i = 0; i < original.length; i++) {
        original[i] = rng.nextU64() & 0xFF;
      }

      final encoder = TjEncoder.create(
        fileBytes: original,
        fileName: 'secreto.bin',
        password: password,
        blockSize: QrProfile.recommendedBlockSize(25),
        seed: 0x0BADC0DE,
        allowCompression: false,
      );
      expect(encoder.manifest.isEncrypted, isTrue);

      final decoder = await recibirTodo(
        encoder: encoder,
        slots: List.generate(encoder.cycleLength, (i) => i),
      );
      expect(decoder.isComplete, isTrue);

      // Primero la llave equivocada: el tag GCM debe fallar, no entregar basura.
      expect(
        () => decoder.finish(password: 'grapa incorrecta'),
        throwsA(isA<TjAuthException>()),
      );

      // Y después la buena, sobre los mismos bloques ya recibidos.
      final out = decoder.finish(password: password);
      expect(out.length, original.length);
      for (var i = 0; i < out.length; i++) {
        if (out[i] != original[i]) {
          fail('byte $i distinto tras descifrar');
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
