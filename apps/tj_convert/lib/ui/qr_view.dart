import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/frame_producer.dart';

/// Convierte los bits del cuadro en una `ui.Image` con zona de silencio.
///
/// Se dibuja como imagen y no como miles de rectángulos: un QR v25 tiene 117×117
/// módulos, y 13.689 `drawRect` por cuadro a 12 fps hunden el rasterizador.
/// Con `FilterQuality.none` el escalado es vecino-más-cercano, así que los
/// bordes quedan duros aunque la pantalla sea 4K.
class QrImageBuilder {
  static const int quietModules = 4;

  static Future<ui.Image> build(QrFrame frame) {
    final n = frame.size + quietModules * 2;
    final rgba = Uint8List(n * n * 4);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final i = (y * n + x) * 4;
        final inside = y >= quietModules &&
            y < quietModules + frame.size &&
            x >= quietModules &&
            x < quietModules + frame.size;
        final dark = inside &&
            frame.at(y - quietModules, x - quietModules);
        final v = dark ? 0 : 255;
        rgba[i] = v;
        rgba[i + 1] = v;
        rgba[i + 2] = v;
        rgba[i + 3] = 255;
      }
    }
    return _decode(rgba, n);
  }

  static Future<ui.Image> _decode(Uint8List rgba, int n) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      n,
      n,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

class QrView extends StatelessWidget {
  final ui.Image image;
  const QrView({super.key, required this.image});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final side = box.biggest.shortestSide;
      return Center(
        child: SizedBox(
          width: side,
          height: side,
          child: RawImage(
            image: image,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.none,
          ),
        ),
      );
    });
  }
}
