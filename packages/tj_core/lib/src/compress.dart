import 'dart:io';
import 'dart:typed_data';

/// Deflate condicional.
///
/// Solo se acepta si reduce de verdad: en archivos ya comprimidos (JPEG, MP4,
/// ZIP) el "ahorro" es negativo y encima cuesta CPU. Lo mismo que mostró la
/// medición: 2,19x en texto, 1,01x en una foto.
class TjCompress {
  static const int _minGain = 64;

  static Uint8List? maybeCompress(Uint8List data) {
    if (data.length < 256) return null;
    final z = ZLibCodec(level: 9);
    final out = Uint8List.fromList(z.encode(data));
    if (out.length + _minGain >= data.length) return null;
    return out;
  }

  static Uint8List decompress(Uint8List data) {
    final z = ZLibCodec();
    return Uint8List.fromList(z.decode(data));
  }
}
