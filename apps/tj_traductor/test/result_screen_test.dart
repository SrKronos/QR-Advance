import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tj_traductor/ui/result_screen.dart';
import 'package:tj_traductor/ui/theme.dart';

import '../integration_test/soporte_png.dart';

Uint8List u8(List<int> b) => Uint8List.fromList(b);

Widget _app(Widget home) => MaterialApp(
      theme: theme,
      home: home,
    );

/// Avanza lo suficiente para que la pantalla se estabilice sin `pumpAndSettle`:
/// mientras se guarda hay un `CircularProgressIndicator` girando para siempre y
/// `pumpAndSettle` nunca lo vería quieto.
Future<void> _asentar(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  // `ResultScreen` intenta guardar en el almacenamiento externo al arrancar y
  // en una prueba de widgets ese canal no existe: cae en el bloque de error, que
  // es justo el camino que interesa que no rompa la vista previa.
  testWidgets('texto: muestra las primeras líneas', (tester) async {
    final bytes = u8(utf8.encode('Hola, mundo.\nSegunda línea con ñ.\n'));
    await tester.pumpWidget(_app(
      ResultScreen(fileName: 'nota.txt', bytes: bytes),
    ));
    await _asentar(tester);

    expect(find.text('TXT'), findsOneWidget);
    expect(find.textContaining('Hola, mundo.'), findsOneWidget);
    expect(find.text('primeras líneas'), findsOneWidget);
  });

  testWidgets('imagen: miniatura con formato y dimensiones', (tester) async {
    final bytes = pngGrisWH(64, 48, (x, y) => ((x ~/ 8) + (y ~/ 8)).isEven);
    await tester.pumpWidget(_app(
      ResultScreen(fileName: 'foto.png', bytes: bytes),
    ));
    await _asentar(tester);

    expect(find.text('PNG'), findsOneWidget);
    expect(find.textContaining('64 × 48'), findsOneWidget);
    expect(find.text('AMPLIAR'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('imagen: tocar la miniatura abre el visor', (tester) async {
    final bytes = pngGrisWH(64, 48, (x, y) => x.isEven);
    await tester.pumpWidget(_app(
      ResultScreen(fileName: 'foto.png', bytes: bytes),
    ));
    await _asentar(tester);

    await tester.tap(find.text('AMPLIAR'));
    await _asentar(tester);

    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byTooltip('Cerrar'), findsOneWidget);
  });

  testWidgets('video: icono y explicación, sin intentar dibujarlo',
      (tester) async {
    final bytes = u8([
      0, 0, 0, 24,
      0x66, 0x74, 0x79, 0x70,
      0x69, 0x73, 0x6F, 0x6D,
      ...List.filled(12, 0),
    ]);
    await tester.pumpWidget(_app(
      ResultScreen(fileName: 'clip.mp4', bytes: bytes),
    ));
    await _asentar(tester);

    expect(find.text('MP4'), findsOneWidget);
    expect(find.textContaining('Video.'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });
}
