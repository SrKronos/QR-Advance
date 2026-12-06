/// Prueba de la rejilla 2×2 dentro de Android.
///
/// La rejilla solo sirve si MLKit devuelve los cuatro QR de una sola captura y
/// byte-exactos. Eso no se puede suponer: depende de la resolución del analizador,
/// del detector de MLKit y de si el plugin entrega todos los códigos o solo el
/// primero.
///
/// Se prueban dos tamaños de pantalla:
///   · 1920×1080 → la ventana maximizada del emisor.
///   · 1280×720  → la ventana por defecto. Aquí v25 cae a ~2,6 px/módulo y es
///     probable que no lea: el dato sirve para saber cuándo avisar al usuario
///     de que maximice.
///
///   flutter test integration_test/rejilla_test.dart -d `dispositivo`
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tj_core/tj_core.dart';
import 'package:tj_traductor/state/transfer.dart';

import 'soporte_png.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late TjEncoder encoder;
  late List<Uint8List> cuadros;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('tj_rejilla_');

    final rng = SplitMix64(0x51EAD);
    final original = Uint8List(12 * 1024);
    for (var i = 0; i < original.length; i++) {
      original[i] = rng.nextU64() & 0xFF;
    }

    encoder = TjEncoder.create(
      fileBytes: original,
      fileName: 'rejilla.bin',
      blockSize: QrProfile.recommendedBlockSize(25),
      seed: 0x0BADF00D,
      allowCompression: false,
    );

    // 0 es el manifiesto y 1..4 son símbolos: el primer ciclo de la rejilla.
    cuadros = [for (var s = 0; s < 5; s++) encoder.frameAtSlot(s)];
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  /// Devuelve los payloads que MLKit logró leer, en hex corto para comparar.
  Future<List<Uint8List>> leerRejilla(
    MobileScannerController camara,
    Rejilla r, {
    int intentos = 3,
  }) async {
    for (var i = 0; i < intentos; i++) {
      final capture = await camara.analyzeImage(
        r.archivo.path,
        formats: const [BarcodeFormat.qrCode],
      );
      final codigos = capture?.barcodes ?? const <Barcode>[];
      if (codigos.isNotEmpty) {
        return [
          for (final b in codigos) ?rawBytesOf(b),
        ];
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return const [];
  }

  testWidgets(
    'MLKit devuelve los cuatro QR de una rejilla 2x2, byte a byte',
    (tester) async {
      final camara = MobileScannerController();
      try {
        final matrices = [
          for (var i = 0; i < 4; i++) QrProfile.matrixFor(cuadros[i]),
        ];
        final esperados = cuadros.sublist(0, 4);

        final r = escribirRejilla(dir, 'r1080', matrices);
        final leidos = await leerRejilla(camara, r);

        debugPrint('1080p · ${r.pxPorModulo} px/módulo · '
            'MLKit devolvió ${leidos.length} de 4');

        // Se comparan como conjunto: el orden en que MLKit los entrega no
        // significa nada, y el protocolo tampoco lo necesita.
        final faltan = <int>[];
        for (var i = 0; i < 4; i++) {
          if (!leidos.any((b) => _iguales(b, esperados[i]))) faltan.add(i);
        }
        expect(faltan, isEmpty,
            reason: 'no se leyeron o no coinciden los cuadros $faltan');

        // Y una rejilla solo de símbolos, que es el caso frecuente.
        final soloSimbolos = [
          for (var i = 1; i < 5; i++) QrProfile.matrixFor(cuadros[i]),
        ];
        final r2 = escribirRejilla(dir, 'r1080_simbolos', soloSimbolos);
        final leidos2 = await leerRejilla(camara, r2);
        final faltan2 = <int>[];
        for (var i = 1; i < 5; i++) {
          if (!leidos2.any((b) => _iguales(b, cuadros[i]))) faltan2.add(i);
        }
        debugPrint('1080p solo símbolos · MLKit devolvió '
            '${leidos2.length} de 4');
        expect(faltan2, isEmpty,
            reason: 'faltan símbolos en la rejilla: $faltan2');
      } finally {
        await camara.dispose();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    'la rejilla sigue siendo legible a 1280x720 (informativo)',
    (tester) async {
      // No se afirma nada: se mide para saber qué decirle al usuario cuando la
      // ventana del emisor no está maximizada.
      final camara = MobileScannerController();
      try {
        final matrices = [
          for (var i = 0; i < 4; i++) QrProfile.matrixFor(cuadros[i]),
        ];
        final r = escribirRejilla(
          dir,
          'r720',
          matrices,
          ancho: 1280,
          alto: 720,
        );
        final leidos = await leerRejilla(camara, r);

        var exactos = 0;
        for (var i = 0; i < 4; i++) {
          if (leidos.any((b) => _iguales(b, cuadros[i]))) exactos++;
        }
        debugPrint('720p · ${r.pxPorModulo} px/módulo · '
            'MLKit devolvió ${leidos.length}, exactos $exactos de 4');
        expect(exactos, greaterThan(0),
            reason: 'a 720p no se leyó ni un cuadro de la rejilla');
      } finally {
        await camara.dispose();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

bool _iguales(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
