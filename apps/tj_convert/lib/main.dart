import 'package:flutter/material.dart';

import 'ui/home_screen.dart';
import 'ui/theme.dart';

void main(List<String> args) {
  // `tj_convert.exe <archivo>` arranca directo en emisión: útil para kiosco,
  // demos y para verificar la capa visual sin tocar el mouse.
  //
  // `--rejilla` emite con la rejilla 2×2 desde el arranque, para que una demo o
  // una captura de pantalla no dependan de un clic.
  final ruta = args.firstWhere(
    (a) => !a.startsWith('--'),
    orElse: () => '',
  );
  final rejilla = args.any((a) => a == '--rejilla');

  runApp(TjConvertApp(
    autoPlay: ruta.isEmpty ? null : ruta,
    cellsIniciales: rejilla ? 4 : 1,
  ));
}

class TjConvertApp extends StatelessWidget {
  final String? autoPlay;
  final int cellsIniciales;

  const TjConvertApp({
    super.key,
    this.autoPlay,
    this.cellsIniciales = 1,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TJ-CORE',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: HomeScreen(
        autoPlay: autoPlay,
        cellsIniciales: cellsIniciales,
      ),
    );
  }
}
