import 'package:flutter_test/flutter_test.dart';
import 'package:tj_traductor/state/diagnostico.dart';

void main() {
  group('registro de diagnóstico', () {
    test('el reporte incluye contadores y líneas con área', () {
      final d = Diagnostico.nueva();
      d.barcodesVistos = 42;
      d.cuadrosAceptados = 40;
      d.cuadrosDescartados = 2;
      d.manifiestosVistos = 1;
      d.sinBytesCrudos = 0;
      d.log('SCAN', 'manifiesto 62598C7A · foto.jpg · 10240 B');
      d.log('CRYPTO', 'descifrado y verificado · 10240 B');

      final r = d.reporte;
      expect(r, contains('códigos vistos     : 42'));
      expect(r, contains('cuadros aceptados  : 40'));
      expect(r, contains('cuadros descartados: 2'));
      expect(r, contains('manifiestos        : 1'));
      expect(r, contains('excepciones        : 0'));
      expect(r, contains('manifiesto 62598C7A'));
      expect(r, contains('descifrado y verificado'));
      // El área va alineada para que el registro se pueda leer en columnas.
      expect(r, contains('SCAN  '));
      expect(r, contains('CRYPTO'));
    });

    test('un fallo cuenta y arrastra las primeras líneas de la traza', () {
      final d = Diagnostico.nueva();
      expect(d.fallos, 0);

      try {
        throw StateError('boom');
      } catch (e, pila) {
        d.fallo('SAVE', e, pila);
      }

      expect(d.fallos, 1);
      final r = d.reporte;
      expect(r, contains('EXCEPCIÓN: Bad state: boom'));
      expect(r, contains('excepciones        : 1'));
      // Sin la traza, un fallo no dice dónde ocurrió.
      expect(r, contains('diagnostico_test.dart'), reason: 'falta la traza');
    });

    test('sin líneas el reporte lo dice en vez de quedar vacío', () {
      final d = Diagnostico.nueva();
      expect(d.reporte, contains('(vacío)'));
    });

    test('el buffer es circular: una transferencia larga no crece sin límite', () {
      final d = Diagnostico.nueva();
      for (var i = 0; i < 2500; i++) {
        d.log('SCAN', 'progreso $i');
      }
      final r = d.reporte;
      expect(r, contains('progreso 2499'), reason: 'se perdió lo reciente');
      expect(r, isNot(contains('progreso 0\n')), reason: 'no se recicló');
      expect('progreso'.allMatches(r).length, lessThanOrEqualTo(2000));
    });
  });
}
