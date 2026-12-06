import 'dart:math';
import 'dart:typed_data';

import 'package:tj_core/tj_core.dart';
import 'package:test/test.dart';

Uint8List randomBytes(int n, [int seed = 1]) {
  final r = Random(seed);
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

Uint8List textBytes(int n) {
  const words = 'esto es una casa rodante y el arbol de huffman pesa cada letra ';
  final b = StringBuffer();
  while (b.length < n) {
    b.write(words);
  }
  return Uint8List.fromList(b.toString().substring(0, n).codeUnits);
}

void main() {
  group('frame', () {
    test('manifiesto sobrevive ida y vuelta', () {
      final m = ManifestFrame(
        sessionId: 0xDEADBEEF,
        flags: flagEncrypted | flagCompressed,
        fileLen: 123456,
        blobLen: 111222,
        blockSize: 1200,
        k: 93,
        digest8: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
        nonce: Uint8List(12)..fillRange(0, 12, 9),
        salt: Uint8List(16)..fillRange(0, 16, 7),
        fileName: 'casa rodante.jpg',
      );
      final back = ManifestFrame.decode(m.encode());
      expect(back.sessionId, 0xDEADBEEF);
      expect(back.fileLen, 123456);
      expect(back.blobLen, 111222);
      expect(back.blockSize, 1200);
      expect(back.k, 93);
      expect(back.fileName, 'casa rodante.jpg');
      expect(back.isEncrypted, isTrue);
      expect(back.isCompressed, isTrue);
    });

    test('símbolo sobrevive ida y vuelta', () {
      final s = SymbolFrame(
        sessionId: 42,
        k: 10,
        blockSize: 64,
        seed: 0x80000005,
        payload: randomBytes(64),
      );
      final back = SymbolFrame.decode(s.encode());
      expect(back.seed, 0x80000005);
      expect(back.payload, s.payload);
    });

    test('cuadro basura no lanza, se ignora', () {
      expect(probeFrame(Uint8List.fromList([1, 2, 3, 4, 5])), isA<ProbeNone>());
      expect(probeFrame(Uint8List(40)), isA<ProbeNone>());
    });
  });

  group('fountain', () {
    test('sistemático sin pérdida reconstruye exacto', () {
      final blocks = [
        for (var i = 0; i < 40; i++)
          Uint8List.fromList(List.filled(32, i))
      ];
      final dec = FountainDecoder(k: 40, blockSize: 32);
      for (var i = 0; i < 40; i++) {
        expect(dec.feed(i, blocks[i]), isTrue);
      }
      expect(dec.isComplete, isTrue);
      expect(dec.assemble(40 * 32), Uint8List.fromList(blocks.expand((b) => b).toList()));
    });

    test('índices son deterministas para la misma semilla', () {
      final a = symbolIndices(0x80000001, 500);
      final b = symbolIndices(0x80000001, 500);
      expect(a, b);
      expect(symbolIndices(0x80000002, 500), isNot(a));
    });

    test('redundante = XOR exacto de los bloques que declara', () {
      const k = 30;
      const bs = 16;
      final blocks = [for (var i = 0; i < k; i++) randomBytes(bs, i + 1)];
      final enc = FountainEncoder(blocks);

      for (final index in [k, k + 1, k + 7, k + 25]) {
        final sym = enc.symbolAt(index);
        expect(sym.seed, greaterThanOrEqualTo(kRedundantBase));
        final idx = symbolIndices(sym.seed, k);
        expect(idx.length, greaterThanOrEqualTo(1));
        final recomputed = Uint8List(bs);
        for (final i in idx) {
          xorIntoFast(recomputed, blocks[i]);
        }
        expect(_eq(recomputed, sym.data), isTrue,
            reason: 'el receptor no podría derivar el mismo símbolo');
      }
    });

    test('recupera bloques perdidos con redundancia', () {
      const k = 120;
      const bs = 48;
      final src = [for (var i = 0; i < k; i++) randomBytes(bs, i + 1)];
      final enc = FountainEncoder(src);
      final dec = FountainDecoder(k: k, blockSize: bs);

      final rng = Random(9);
      var slot = 0;
      while (!dec.isComplete && slot < k * 6) {
        final sym = enc.symbolAt(slot);
        slot++;
        if (rng.nextDouble() < 0.30) continue; // 30% de cuadros perdidos
        dec.feed(sym.seed, sym.data);
      }
      expect(dec.isComplete, isTrue,
          reason: 'no cerró tras $slot símbolos (conocidos ${dec.knownCount}/$k)');
      final out = dec.assemble(k * bs);
      for (var i = 0; i < k; i++) {
        expect(_eq(Uint8List.sublistView(out, i * bs, (i + 1) * bs), src[i]), isTrue,
            reason: 'bloque $i distinto');
      }
    });
  });

  group('sesión', () {
    test('ida y vuelta sin pérdida, sin cifrado', () {
      final file = randomBytes(200 * 1024, 7);
      final enc = TjEncoder.create(fileBytes: file, fileName: 'foto.jpg');
      final dec = TjDecoder();

      var slot = 0;
      while (!dec.isComplete && slot < enc.cycleLength + 10) {
        dec.feed(enc.frameAtSlot(slot));
        slot++;
      }
      expect(dec.isComplete, isTrue);
      expect(dec.finish(), file);
      expect(dec.manifest!.fileName, 'foto.jpg');
    });

    test('ida y vuelta con cifrado', () {
      final file = randomBytes(80 * 1024, 11);
      final enc = TjEncoder.create(
        fileBytes: file,
        fileName: 'secreto.bin',
        password: 'caballo correcto grapa',
      );
      expect(enc.manifest.isEncrypted, isTrue);
      expect(enc.manifest.nonce.any((b) => b != 0), isTrue);

      final dec = TjDecoder();
      var slot = 0;
      while (!dec.isComplete && slot < enc.cycleLength + 10) {
        dec.feed(enc.frameAtSlot(slot));
        slot++;
      }
      expect(dec.isComplete, isTrue);
      expect(dec.finish(password: 'caballo correcto grapa'), file);
    });

    test('contraseña incorrecta falla con autenticación', () {
      final enc = TjEncoder.create(
        fileBytes: randomBytes(4096),
        fileName: 'x.bin',
        password: 'buena',
      );
      final dec = TjDecoder();
      var slot = 0;
      while (!dec.isComplete && slot < enc.cycleLength + 10) {
        dec.feed(enc.frameAtSlot(slot));
        slot++;
      }
      expect(() => dec.finish(password: 'mala'), throwsA(isA<TjAuthException>()));
    });

    test('texto se comprime y se marca la bandera', () {
      final file = textBytes(60 * 1024);
      final enc = TjEncoder.create(fileBytes: file, fileName: 'nota.txt');
      expect(enc.manifest.isCompressed, isTrue);
      expect(enc.manifest.blobLen, lessThan(file.length));

      final dec = TjDecoder();
      var slot = 0;
      while (!dec.isComplete && slot < enc.cycleLength + 10) {
        dec.feed(enc.frameAtSlot(slot));
        slot++;
      }
      expect(dec.finish(), file);
    });

    test('ruido aleatorio no completa ni corrompe el estado', () {
      final dec = TjDecoder();
      final rng = Random(4);
      for (var i = 0; i < 500; i++) {
        dec.feed(randomBytes(rng.nextInt(1400), rng.nextInt(1 << 30)));
      }
      expect(dec.isComplete, isFalse);
      expect(dec.hasManifest, isFalse);
    });

    test('todos los cuadros miden exactamente lo mismo', () {
      final enc = TjEncoder.create(fileBytes: randomBytes(50000), fileName: 'b.bin');
      final expectLen = enc.frameByteLength;
      for (final slot in [0, 1, 23, 24, 100, 500]) {
        expect(enc.frameAtSlot(slot).length, expectLen, reason: 'slot $slot');
      }
    });

    test('el relleno del manifiesto no es uniforme', () {
      // Un manifiesto ocupa ~70 B de 1210; rellenar el resto con ceros deja un
      // bloque blanco enorme dentro del QR. zxing-cpp lo lee igual, pero MLKit
      // no lo detecta nunca (medido en Android a 5, 8, 10 y 14 px/módulo). El
      // relleno debe ser variado y, a la vez, determinista: el mismo
      // `sessionId` tiene que producir el mismo cuadro en cada ciclo.
      final a = TjEncoder.create(
        fileBytes: randomBytes(50000),
        fileName: 'b.bin',
        seed: 0x1234,
      );
      final b = TjEncoder.create(
        fileBytes: randomBytes(50000),
        fileName: 'b.bin',
        seed: 0x1234,
      );

      final frame = a.frameAtSlot(0);
      expect(frame.length, a.frameByteLength);

      final crudo = a.manifest.encode();
      final relleno = frame.sublist(crudo.length);
      expect(relleno.length, greaterThan(500));
      expect(relleno.toSet().length, greaterThan(100),
          reason: 'el relleno parece uniforme; MLKit no leería el cuadro');

      expect(frame, b.frameAtSlot(0), reason: 'el cuadro debe ser reproducible');
      expect(frame.sublist(0, crudo.length), crudo,
          reason: 'el relleno no debe pisar los datos');

      final dec = TjDecoder();
      expect(dec.feed(frame), DecodeEvent.manifest);
      expect(dec.manifest!.fileName, 'b.bin');
      expect(dec.manifest!.sessionId, 0x1234);
    });

    test('manifiesto se repite para engancharse tarde', () {
      final enc = TjEncoder.create(fileBytes: randomBytes(50000), fileName: 'b.bin');
      // Empezamos a leer en la mitad del ciclo.
      final dec = TjDecoder();
      var slot = enc.cycleLength ~/ 2;
      var eventosManifiesto = 0;
      for (var i = 0; i < kManifestEvery * 2; i++) {
        final e = dec.feed(enc.frameAtSlot(slot++));
        if (e == DecodeEvent.manifest) eventosManifiesto++;
      }
      expect(dec.hasManifest, isTrue);
      expect(eventosManifiesto, 1);
    });
  });

  group('perfil QR', () {
    test('blockSize por defecto cabe en v25', () {
      final bs = QrProfile.recommendedBlockSize(25);
      expect(bs + QrProfile.frameOverhead(), lessThanOrEqualTo(1273));
    });

    test('cada cuadro se convierte en matriz QR válida', () {
      final enc = TjEncoder.create(fileBytes: randomBytes(40000), fileName: 'c.png');
      for (final slot in [0, 1, 2, 30, 60]) {
        final frame = enc.frameAtSlot(slot);
        final m = QrProfile.matrixFor(frame);
        expect(m.length, m.first.length);
        expect(m.length, greaterThan(21));
        expect(m.any((row) => row.any((v) => v)), isTrue);
      }
    });

    test('versionFor elige la versión mínima', () {
      expect(QrProfile.versionFor(200), 10);
      expect(QrProfile.versionFor(271), 10);
      expect(QrProfile.versionFor(272), 15);
      expect(QrProfile.versionFor(2953), 40);
      expect(() => QrProfile.versionFor(2954), throwsArgumentError);
    });
  });
}

bool _eq(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
