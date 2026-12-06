import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tj_traductor/state/transfer.dart';
import 'package:tj_traductor/ui/theme.dart';

void main() {
  group('extracción de bytes crudos', () {
    test('bytes decodificados (Android) se entregan intactos', () {
      final payload = Uint8List.fromList([0x54, 0x4A, 0x43, 0x31, 0x00, 0xFF]);
      final barcode = Barcode(
        rawDecodedBytes: DecodedBarcodeBytes(bytes: payload),
      );
      expect(rawBytesOf(barcode), payload);
    });

    test('Vision sin bytes limpios cae al payload crudo', () {
      final raw = Uint8List.fromList([1, 2, 3, 4]);
      final barcode = Barcode(
        rawDecodedBytes: DecodedVisionBarcodeBytes(rawBytes: raw, bytes: null),
      );
      expect(rawBytesOf(barcode), raw);
    });

    test('sin bytes disponibles devuelve null, no basura', () {
      expect(rawBytesOf(const Barcode()), isNull);
    });

    test('el binario no se degrada a UTF-8', () {
      // Un payload con bytes inválidos en UTF-8 debe sobrevivir tal cual.
      final payload = Uint8List.fromList([0x80, 0xC0, 0xFE, 0x00, 0x7F]);
      final barcode = Barcode(
        rawDecodedBytes: DecodedBarcodeBytes(bytes: payload),
      );
      expect(rawBytesOf(barcode)!.toList(), payload.toList());
    });
  });

  group('vista de transferencia', () {
    test('formatea tamaños legibles', () {
      expect(fmtBytes(900), '900 B');
      expect(fmtBytes(2048), '2.0 KB');
      expect(fmtBytes(3 * 1024 * 1024), '3.00 MB');
    });

    test('sin sincronizar no muestra archivo', () {
      const v = TransferView();
      expect(v.synced, isFalse);
      expect(v.fileName, isEmpty);
    });
  });
}
