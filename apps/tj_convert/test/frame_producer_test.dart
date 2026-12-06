import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tj_convert/engine/frame_producer.dart';

void main() {
  test('el isolate arranca, entrega manifiesto y produce cuadros estables', () async {
    final file = Uint8List(50000);
    for (var i = 0; i < file.length; i++) {
      file[i] = (i * 37) & 0xFF;
    }

    final p = await FrameProducer.start(
      fileBytes: file,
      fileName: 'aislado.bin',
      blockSize: 1200,
      seed: 1234,
    );

    expect(p.meta.sessionCode, '000004D2');
    expect(p.meta.k, greaterThan(0));
    expect(p.meta.frameByteLength, 1218);
    expect(p.meta.qrVersion, 25);
    expect(p.meta.encrypted, isFalse);

    // Espera a que el primer lote cruce el puerto.
    for (var i = 0; i < 100 && p.buffered == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(p.buffered, greaterThan(0), reason: 'el isolate no envió cuadros');

    final seen = <int>{};
    var frames = 0;
    for (var i = 0; i < 60 && frames < 20; i++) {
      final f = p.next();
      if (f == null) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        continue;
      }
      expect(f.size, greaterThan(21));
      expect(f.bits.length, f.size * f.size);
      expect(f.bits.where((b) => b == 1).length, greaterThan(0));
      seen.add(f.slot);
      frames++;
    }
    expect(frames, greaterThan(10));
    expect(seen.length, frames, reason: 'slots repetidos o desordenados');

    p.dispose();
  });
}
