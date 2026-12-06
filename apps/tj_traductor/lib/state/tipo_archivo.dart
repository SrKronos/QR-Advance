import 'dart:convert';
import 'dart:typed_data';

/// Qué se puede mostrar de un archivo recibido, sin abrirlo entero.
enum TipoArchivo { imagen, pdf, texto, video, audio, otro }

/// Descripción del archivo para la pantalla de resultado.
///
/// Se decide por el **contenido** primero y por la extensión después. Un JPEG
/// renombrado a `.pdf` se sigue viendo como imagen, que es lo que el usuario
/// espera; una extensión sola no basta para elegir cómo dibujarlo.
class InfoArchivo {
  final TipoArchivo tipo;

  /// Etiqueta corta para el icono: JPEG, PNG, PDF, TXT…
  final String etiqueta;

  final int? ancho;
  final int? alto;

  /// Primeras líneas, solo si el archivo es texto.
  final String? texto;

  const InfoArchivo(
    this.tipo,
    this.etiqueta, {
    this.ancho,
    this.alto,
  }) : texto = null;

  const InfoArchivo.texto(this.texto)
      : tipo = TipoArchivo.texto,
        etiqueta = 'TXT',
        ancho = null,
        alto = null;

  bool get esImagen => tipo == TipoArchivo.imagen;
  bool get tieneDimensiones => ancho != null && alto != null;

  String? get dimensiones => tieneDimensiones ? '$ancho × $alto' : null;
}

/// Máximo de caracteres que se muestran de un archivo de texto.
const int kTextoVistaPrevia = 700;

InfoArchivo inspeccionar(String nombre, Uint8List bytes) {
  final ext = _extension(nombre);

  final dimensiones = _dimensiones(bytes);
  if (dimensiones != null) {
    return InfoArchivo(
      TipoArchivo.imagen,
      dimensiones.formato,
      ancho: dimensiones.ancho,
      alto: dimensiones.alto,
    );
  }

  // Imagen que no se pudo medir (HEIC, TIFF, un JPEG truncado): sigue siendo
  // imagen y `Image.memory` decidirá si puede dibujarla.
  if (_firmaImagen(bytes)) {
    return InfoArchivo(TipoArchivo.imagen, ext.isEmpty ? 'IMG' : ext.toUpperCase());
  }

  if (_empiezaCon(bytes, const [0x25, 0x50, 0x44, 0x46])) {
    return const InfoArchivo(TipoArchivo.pdf, 'PDF');
  }

  final tipoVideo = _video(bytes);
  if (tipoVideo != null) return InfoArchivo(TipoArchivo.video, tipoVideo);

  final tipoAudio = _audio(bytes);
  if (tipoAudio != null) return InfoArchivo(TipoArchivo.audio, tipoAudio);

  if (_pareceTexto(bytes)) {
    return InfoArchivo.texto(_recorte(bytes));
  }

  return InfoArchivo(
    TipoArchivo.otro,
    _etiquetaPorExtension(ext, bytes),
  );
}

String _extension(String nombre) {
  final punto = nombre.lastIndexOf('.');
  if (punto < 0 || punto == nombre.length - 1) return '';
  return nombre.substring(punto + 1).toLowerCase();
}

bool _empiezaCon(Uint8List b, List<int> firma) {
  if (b.length < firma.length) return false;
  for (var i = 0; i < firma.length; i++) {
    if (b[i] != firma[i]) return false;
  }
  return true;
}

bool _firmaImagen(Uint8List b) {
  if (_empiezaCon(b, const [0xFF, 0xD8, 0xFF])) return true; // JPEG
  if (_empiezaCon(b, const [0x89, 0x50, 0x4E, 0x47])) return true; // PNG
  if (_empiezaCon(b, const [0x47, 0x49, 0x46, 0x38])) return true; // GIF
  if (_empiezaCon(b, const [0x42, 0x4D])) return true; // BMP
  if (b.length > 12 &&
      _empiezaCon(b, const [0x52, 0x49, 0x46, 0x46]) &&
      b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
    return true; // WEBP
  }
  // HEIC/HEIF: caja ISO con marca `ftyp` y un *brand* de imagen.
  if (b.length > 12 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (brand == 'heic' || brand == 'heix' || brand == 'mif1' || brand == 'hevc') {
      return true;
    }
  }
  return false;
}

class _Dimensiones {
  final String formato;
  final int ancho;
  final int alto;
  const _Dimensiones(this.formato, this.ancho, this.alto);
}

/// Lee el tamaño de la cabecera, sin decodificar la imagen.
///
/// Decodificar para medir sería cargar decenas de megas de RGBA solo para
/// escribir "4000 × 3000" en una etiqueta.
_Dimensiones? _dimensiones(Uint8List b) {
  int le16(int i) => b[i] | (b[i + 1] << 8);
  int be16(int i) => (b[i] << 8) | b[i + 1];
  int be32(int i) => (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
  int le24(int i) => b[i] | (b[i + 1] << 8) | (b[i + 2] << 16);

  /// Entero con signo: la altura de un BMP puede ser negativa (filas de arriba
  /// abajo) y en Dart el desplazamiento no desborda a negativo solo.
  int le32s(int i) {
    final v = b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24);
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  // PNG: IHDR es siempre el primer bloque.
  if (_empiezaCon(b, const [0x89, 0x50, 0x4E, 0x47]) && b.length > 24) {
    return _Dimensiones('PNG', be32(16), be32(20));
  }

  // GIF: descriptor lógico.
  if (_empiezaCon(b, const [0x47, 0x49, 0x46, 0x38]) && b.length > 10) {
    return _Dimensiones('GIF', le16(6), le16(8));
  }

  // BMP: cabecera BITMAPINFOHEADER. La altura puede ser negativa (filas de
  // arriba abajo); el valor absoluto es lo que se muestra.
  if (_empiezaCon(b, const [0x42, 0x4D]) && b.length > 26) {
    final ancho = le32s(18);
    final alto = le32s(22);
    return _Dimensiones('BMP', ancho, alto.abs());
  }

  if (_empiezaCon(b, const [0xFF, 0xD8, 0xFF])) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marcador = b[i + 1];
      // Marcadores sin longitud: relleno y reinicios.
      if (marcador == 0xD8 || marcador == 0x01 || (marcador >= 0xD0 && marcador <= 0xD7)) {
        i += 2;
        continue;
      }
      if (marcador == 0xD9 || marcador == 0xDA) break; // fin / inicio de scan
      final longitud = be16(i + 2);
      if (longitud < 2) break;
      // SOF0..SOF15, salvo DHT (0xC4), JPGA (0xC8) y DAC (0xCC).
      final esSof = marcador >= 0xC0 &&
          marcador <= 0xCF &&
          marcador != 0xC4 &&
          marcador != 0xC8 &&
          marcador != 0xCC;
      if (esSof) {
        return _Dimensiones('JPEG', be16(i + 7), be16(i + 5));
      }
      i += 2 + longitud;
    }
    return null;
  }

  // WEBP: contenedor RIFF con bloque VP8, VP8L o VP8X.
  if (b.length > 30 &&
      _empiezaCon(b, const [0x52, 0x49, 0x46, 0x46]) &&
      b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
    final bloque = String.fromCharCodes(b.sublist(12, 16));
    if (bloque == 'VP8X') {
      return _Dimensiones('WEBP', le24(24) + 1, le24(27) + 1);
    }
    if (bloque == 'VP8L' && b.length > 25) {
      final bits = b[21] | (b[22] << 8) | (b[23] << 16) | (b[24] << 24);
      return _Dimensiones('WEBP', (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
    }
    if (bloque == 'VP8 ' && b.length > 30) {
      return _Dimensiones('WEBP', le16(26) & 0x3FFF, le16(28) & 0x3FFF);
    }
  }

  return null;
}

String? _video(Uint8List b) {
  if (b.length > 12 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (brand == 'isom' || brand == 'iso2' || brand == 'mp41' || brand == 'mp42' ||
        brand == 'qt  ' || brand == 'M4V ' || brand == 'avc1' || brand == 'dash') {
      return 'MP4';
    }
  }
  if (_empiezaCon(b, const [0x1A, 0x45, 0xDF, 0xA3])) return 'MKV';
  if (b.length > 12 &&
      _empiezaCon(b, const [0x52, 0x49, 0x46, 0x46]) &&
      b[8] == 0x41 && b[9] == 0x56 && b[10] == 0x49 && b[11] == 0x20) {
    return 'AVI';
  }
  return null;
}

String? _audio(Uint8List b) {
  if (_empiezaCon(b, const [0x49, 0x44, 0x33])) return 'MP3';
  if (_empiezaCon(b, const [0x66, 0x4C, 0x61, 0x43])) return 'FLAC';
  if (_empiezaCon(b, const [0x4F, 0x67, 0x67, 0x53])) return 'OGG';
  if (b.length > 12 &&
      _empiezaCon(b, const [0x52, 0x49, 0x46, 0x46]) &&
      b[8] == 0x57 && b[9] == 0x41 && b[10] == 0x56 && b[11] == 0x45) {
    return 'WAV';
  }
  if (b.length > 12 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (brand == 'M4A ' || brand == 'm4a ') return 'M4A';
  }
  return null;
}

/// ¿Es texto legible? Se descarta si hay muchos bytes de control o si el UTF-8
/// no cierra: un ZIP y un `.docx` empiezan con bytes que no sobreviven a esto.
bool _pareceTexto(Uint8List b) {
  if (b.isEmpty) return false;
  final n = b.length < 4096 ? b.length : 4096;
  final trozo = utf8.decode(b.sublist(0, n), allowMalformed: true);
  if (trozo.isEmpty) return false;

  var raros = 0;
  for (final c in trozo.runes) {
    if (c == 0xFFFD) {
      raros++;
    } else if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) {
      raros++;
    }
  }
  return raros / trozo.runes.length < 0.01;
}

String _recorte(Uint8List b) {
  final n = b.length < 4096 ? b.length : 4096;
  final s = utf8.decode(b.sublist(0, n), allowMalformed: true).trim();
  return s.length <= kTextoVistaPrevia ? s : s.substring(0, kTextoVistaPrevia);
}

/// Último recurso: la extensión, o el tipo que declare el sistema.
String _etiquetaPorExtension(String ext, Uint8List b) {
  const conocidas = {
    'zip': 'ZIP',
    'apk': 'APK',
    'docx': 'DOCX',
    'xlsx': 'XLSX',
    'pptx': 'PPTX',
    'doc': 'DOC',
    'xls': 'XLS',
    'rar': 'RAR',
    '7z': '7Z',
    'gz': 'GZ',
    'csv': 'CSV',
    'json': 'JSON',
    'xml': 'XML',
    'html': 'HTML',
    'pdf': 'PDF',
    'txt': 'TXT',
    'md': 'MD',
  };
  final etiqueta = conocidas[ext];
  if (etiqueta != null) return etiqueta;
  if (ext.isNotEmpty && ext.length <= 5) return ext.toUpperCase();
  return 'ARCHIVO';
}
