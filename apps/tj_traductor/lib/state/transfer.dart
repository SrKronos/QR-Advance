import 'dart:typed_data';

import 'package:mobile_scanner/mobile_scanner.dart';

import '../ui/theme.dart';

/// Extrae bytes crudos de un código detectado.
///
/// Android entrega `DecodedBarcodeBytes`; Apple Vision puede entregar
/// `DecodedVisionBarcodeBytes` con o sin los bytes de cabecera ya removidos.
/// TJ-CORE necesita los bytes **exactos**, no el texto: el payload es binario y
/// no sobrevive a una conversión UTF-8.
Uint8List? rawBytesOf(Barcode barcode) {
  final r = barcode.rawDecodedBytes;
  if (r is DecodedBarcodeBytes) return r.bytes;
  if (r is DecodedVisionBarcodeBytes) return r.bytes ?? r.rawBytes;
  return null;
}

/// Estado visible de una recepción en curso.
class TransferView {
  final bool synced;
  final String fileName;
  final int fileLen;
  final double progress;
  final int known;
  final int total;
  final String sessionCode;
  final String? error;

  /// Cuántos QR vio MLKit en la última captura.
  ///
  /// Con la rejilla 2×2 el emisor dibuja cuatro cuadros a la vez. Si aquí pone
  /// 4, el encuadre es perfecto; si pone 1 o 2, hay que acercarse o ampliar.
  /// Sirve para corregir el montaje con un dato, no a ciegas.
  final int codigos;

  const TransferView({
    this.synced = false,
    this.fileName = '',
    this.fileLen = 0,
    this.progress = 0,
    this.known = 0,
    this.total = 0,
    this.sessionCode = '',
    this.error,
    this.codigos = 0,
  });

  String get sizeLabel => fmtBytes(fileLen);
}
