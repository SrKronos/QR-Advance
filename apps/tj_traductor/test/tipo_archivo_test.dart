import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tj_traductor/state/tipo_archivo.dart';

Uint8List u8(List<int> bytes) => Uint8List.fromList(bytes);

List<int> be32(int v) => [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];

List<int> le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

List<int> le24(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF];

List<int> le32(int v) => [
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ];

/// PNG real hasta el IHDR: firma, longitud, tipo y las dos dimensiones.
Uint8List png(int ancho, int alto) => u8([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0, 0, 0, 13,
      0x49, 0x48, 0x44, 0x52,
      ...be32(ancho),
      ...be32(alto),
      8, 6, 0, 0, 0,
      0, 0, 0, 0,
    ]);

/// JPEG con un único SOF0 tras el SOI. Basta: el parser no decodifica nada.
Uint8List jpeg(int ancho, int alto) => u8([
      0xFF, 0xD8,
      0xFF, 0xC0, 0x00, 0x11, 8,
      (alto >> 8) & 0xFF, alto & 0xFF,
      (ancho >> 8) & 0xFF, ancho & 0xFF,
      3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1,
      0xFF, 0xD9,
    ]);

void main() {
  group('imágenes: dimensiones desde la cabecera', () {
    test('PNG lee el IHDR', () {
      final info = inspeccionar('foto.png', png(1920, 1080));
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.etiqueta, 'PNG');
      expect(info.ancho, 1920);
      expect(info.alto, 1080);
      expect(info.dimensiones, '1920 × 1080');
    });

    test('JPEG salta segmentos hasta el SOF', () {
      final info = inspeccionar('foto.jpg', jpeg(4000, 3000));
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.etiqueta, 'JPEG');
      expect(info.dimensiones, '4000 × 3000');
    });

    test('GIF lee el descriptor lógico', () {
      final info = inspeccionar(
        'anim.gif',
        u8([
          0x47, 0x49, 0x46, 0x38, 0x39, 0x61,
          ...le16(320), ...le16(240),
          0, 0, 0,
        ]),
      );
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.dimensiones, '320 × 240');
    });

    test('BMP con altura negativa se muestra en positivo', () {
      final b = <int>[
        0x42, 0x4D,
        ...le32(70), 0, 0, 0, 0,
        ...le32(54),
        ...le32(40),
        ...le32(64),
        ...le32(-32),
        1, 0, 24, 0,
      ];
      final info = inspeccionar('icono.bmp', u8(b));
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.dimensiones, '64 × 32');
    });

    test('WEBP VP8X usa dimensiones de 24 bits + 1', () {
      final b = <int>[
        0x52, 0x49, 0x46, 0x46, // RIFF
        ...le32(30),
        0x57, 0x45, 0x42, 0x50, // WEBP
        0x56, 0x50, 0x38, 0x58, // VP8X
        ...le32(10),
        0, 0, 0, 0,
        ...le24(599),
        ...le24(399),
        0, 0,
      ];
      final info = inspeccionar('foto.webp', u8(b));
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.dimensiones, '600 × 400');
    });

    test('el contenido manda sobre la extensión', () {
      // Un PNG renombrado a .pdf sigue siendo una imagen.
      final info = inspeccionar('documento.pdf', png(800, 600));
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.etiqueta, 'PNG');
    });

    test('imagen sin cabecera reconocible sigue siendo imagen', () {
      final heic = u8([
        0, 0, 0, 24,
        0x66, 0x74, 0x79, 0x70, // ftyp
        0x68, 0x65, 0x69, 0x63, // heic
        0, 0, 0, 0,
      ]);
      final info = inspeccionar('IMG_0042.HEIC', heic);
      expect(info.tipo, TipoArchivo.imagen);
      expect(info.etiqueta, 'HEIC');
      expect(info.dimensiones, isNull);
    });
  });

  group('documentos y binarios', () {
    test('PDF por firma', () {
      final info = inspeccionar('contrato.pdf',
          u8(utf8.encode('%PDF-1.7\n1 0 obj\n<< /Type /Catalog >>\n')));
      expect(info.tipo, TipoArchivo.pdf);
      expect(info.etiqueta, 'PDF');
    });

    test('un ZIP no se confunde con texto', () {
      final zip = u8([
        0x50, 0x4B, 0x03, 0x04, // PK\x03\x04
        0x14, 0x00, 0x00, 0x00, 0x08, 0x00,
        ...List.filled(64, 0x00),
        ...List.filled(64, 0xFF),
      ]);
      final info = inspeccionar('respaldo.zip', zip);
      expect(info.tipo, TipoArchivo.otro);
      expect(info.etiqueta, 'ZIP');
    });

    test('un ejecutable cualquiera cae a su extensión', () {
      final info = inspeccionar('instalar.exe',
          u8([0x4D, 0x5A, 0x90, 0x00, 0x03, ...List.filled(80, 0x00)]));
      expect(info.tipo, TipoArchivo.otro);
      expect(info.etiqueta, 'EXE');
    });

    test('sin extensión y sin firma queda como ARCHIVO', () {
      final info = inspeccionar('raro', u8([0x00, 0x01, 0x02, 0x03]));
      expect(info.tipo, TipoArchivo.otro);
      expect(info.etiqueta, 'ARCHIVO');
    });

    test('archivo vacío no revienta', () {
      final info = inspeccionar('vacio.bin', Uint8List(0));
      expect(info.tipo, TipoArchivo.otro);
    });
  });

  group('texto', () {
    test('UTF-8 con acentos se detecta y se recorta', () {
      const s = 'Hola, mundo.\nAcentos: ñ á é í ó ú.\nFin.';
      final info = inspeccionar('nota.txt', u8(utf8.encode(s)));
      expect(info.tipo, TipoArchivo.texto);
      expect(info.texto, s);
    });

    test('un binario con muchos bytes de control no es texto', () {
      final info = inspeccionar('datos.bin', u8(List.filled(256, 0x01)));
      expect(info.tipo, TipoArchivo.otro);
    });

    test('la vista previa no crece sin límite', () {
      final largo = List.filled(kTextoVistaPrevia + 500, 'a').join();
      final info = inspeccionar('largo.txt', u8(utf8.encode(largo)));
      expect(info.tipo, TipoArchivo.texto);
      expect(info.texto!.length, kTextoVistaPrevia);
    });
  });

  group('video y audio', () {
    test('MP4 por marca ftyp', () {
      final info = inspeccionar('clip.mp4', u8([
        0, 0, 0, 24,
        0x66, 0x74, 0x79, 0x70,
        0x69, 0x73, 0x6F, 0x6D, // isom
        ...List.filled(12, 0),
      ]));
      expect(info.tipo, TipoArchivo.video);
      expect(info.etiqueta, 'MP4');
    });

    test('MKV por firma EBML', () {
      final info = inspeccionar('clip.mkv',
          u8([0x1A, 0x45, 0xDF, 0xA3, ...List.filled(16, 0)]));
      expect(info.tipo, TipoArchivo.video);
      expect(info.etiqueta, 'MKV');
    });

    test('WAV y MP3', () {
      final wav = u8([
        0x52, 0x49, 0x46, 0x46, ...le32(36),
        0x57, 0x41, 0x56, 0x45, ...List.filled(16, 0),
      ]);
      expect(inspeccionar('a.wav', wav).tipo, TipoArchivo.audio);
      expect(inspeccionar('a.wav', wav).etiqueta, 'WAV');

      final mp3 = u8([0x49, 0x44, 0x33, 4, 0, 0, ...List.filled(32, 0)]);
      expect(inspeccionar('a.mp3', mp3).tipo, TipoArchivo.audio);
      expect(inspeccionar('a.mp3', mp3).etiqueta, 'MP3');
    });
  });
}
