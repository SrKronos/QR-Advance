import 'package:flutter/material.dart';

import 'state/audio.dart';
import 'state/diagnostico.dart';
import 'ui/scanner_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Antes de dibujar nada: si algo explota al arrancar, queremos el rastro.
  await Diagnostico.i.iniciar();

  // El audio es opcional: si falla, la app sigue funcionando igual. Se prepara
  // aquí para que el primer latido ya suene si el usuario tiene sonido.
  try {
    final carpeta = await Diagnostico.i.carpetaSalida('TJ-Traductor');
    await AudioFeedback.i.iniciar(carpeta: carpeta);
  } catch (e) {
    Diagnostico.i.log('AUDIO', 'arranque sin sonido: $e');
  }

  runApp(const TjTraductorApp());
}

class TjTraductorApp extends StatelessWidget {
  const TjTraductorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TJ-Traductor',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: const ScannerScreen(),
    );
  }
}
