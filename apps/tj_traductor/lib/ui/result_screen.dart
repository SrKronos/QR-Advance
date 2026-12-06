import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../state/diagnostico.dart';
import '../state/tipo_archivo.dart';
import 'registro_sheet.dart';
import 'theme.dart';

class ResultScreen extends StatefulWidget {
  final String fileName;
  final Uint8List bytes;

  const ResultScreen({
    super.key,
    required this.fileName,
    required this.bytes,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  String? _savedPath;
  String? _error;
  bool _saving = true;

  /// Qué es el archivo, deducido sin abrirlo entero.
  late final InfoArchivo _info =
      inspeccionar(widget.fileName, widget.bytes);

  @override
  void initState() {
    super.initState();
    _save();
  }

  Future<void> _save() async {
    try {
      // Almacenamiento externo propio de la app: a diferencia de la carpeta
      // interna, esta se puede abrir desde un gestor de archivos. Y si el
      // usuario no la encuentra, el botón Compartir la saca por WhatsApp,
      // correo o Drive en un toque.
      final out = await Diagnostico.i.carpetaSalida('TJ-Traductor');

      var name = widget.fileName.isEmpty ? 'archivo.bin' : widget.fileName;
      name = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      var target = File('${out.path}/$name');
      var i = 1;
      while (target.existsSync()) {
        final dot = name.lastIndexOf('.');
        final base = dot > 0 ? name.substring(0, dot) : name;
        final ext = dot > 0 ? name.substring(dot) : '';
        target = File('${out.path}/$base ($i)$ext');
        i++;
      }
      await target.writeAsBytes(widget.bytes);
      Diagnostico.i.log(
        'SAVE',
        'guardado $name · ${widget.bytes.length} B en ${target.path}',
      );
      if (!mounted) return;
      setState(() {
        _savedPath = target.path;
        _saving = false;
      });
    } catch (e, pila) {
      Diagnostico.i.fallo('SAVE', e, pila);
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _saving = false;
      });
    }
  }

  Future<void> _compartir() async {
    final path = _savedPath;
    if (path == null) return;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path)],
          subject: widget.fileName,
        ),
      );
    } catch (e, pila) {
      Diagnostico.i.fallo('SAVE', e, pila);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('No se pudo compartir: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final digest = sha256.convert(widget.bytes).toString();
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    color: kAccent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: Border.all(color: kAccent, width: 2),
                  ),
                  child: const Icon(Icons.check_rounded,
                      color: kAccent, size: 42),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Transferencia completa',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text(
                  'El SHA-256 coincidió con el del emisor.',
                  style: TextStyle(color: kMuted, fontSize: 13),
                ),
                const SizedBox(height: 28),
                _vistaPrevia(),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kLine),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.fileName,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        fmtBytes(widget.bytes.length),
                        style: const TextStyle(color: kMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 14),
                      _kv('SHA-256', '${digest.substring(0, 24)}…'),
                      const SizedBox(height: 10),
                      if (_saving)
                        const Row(
                          children: [
                            SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 8),
                            Text('Guardando…',
                                style:
                                    TextStyle(color: kMuted, fontSize: 12)),
                          ],
                        )
                      else if (_error != null)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('No se pudo guardar: $_error',
                                style: const TextStyle(
                                    color: Color(0xFFFF6B6B), fontSize: 11.5)),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () => mostrarRegistro(context),
                              icon: const Icon(Icons.bug_report_outlined,
                                  size: 15),
                              style: TextButton.styleFrom(
                                  foregroundColor: kAccent,
                                  padding: EdgeInsets.zero),
                              label: const Text('Ver diagnóstico',
                                  style: TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        )
                      else
                        _kv('Guardado en', _savedPath!),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                if (!_saving && _savedPath != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _compartir,
                      icon: const Icon(Icons.share_rounded, size: 18),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kText,
                        side: const BorderSide(color: kLine),
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      label: const Text('Compartir archivo',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAccent,
                      foregroundColor: kBg,
                      padding: const EdgeInsets.symmetric(vertical: 17),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Recibir otro archivo',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Miniatura del archivo recibido.
  ///
  /// Confirma de un vistazo que llegó lo que se esperaba, sin abrir otra app.
  /// La imagen se decodifica a 1080 px de ancho como mucho (`cacheWidth`): una
  /// foto de 48 MP ocuparía ~190 MB en RGBA y aquí solo se ven 190 px de alto.
  /// El visor a pantalla completa sí usa el original.
  Widget _vistaPrevia() {
    final info = _info;

    if (info.esImagen) {
      return _tarjeta(
        relleno: EdgeInsets.zero,
        child: GestureDetector(
          onTap: _abrirVisor,
          child: Stack(
            children: [
              SizedBox(
                width: double.infinity,
                height: 190,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: Image.memory(
                    widget.bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 1080,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => _sinVista(
                      'No se pudo dibujar esta imagen',
                      'El archivo llegó completo, pero el decodificador del '
                          'teléfono no reconoce el formato. Compártelo para '
                          'abrirlo en otra app.',
                    ),
                  ),
                ),
              ),
              Positioned(top: 10, left: 10, child: _chip(info.etiqueta)),
              Positioned(
                bottom: 10,
                left: 10,
                child: _chip(
                  [info.dimensiones, fmtBytes(widget.bytes.length)]
                      .whereType<String>()
                      .join(' · '),
                ),
              ),
              Positioned(
                bottom: 10,
                right: 10,
                child: _chip('AMPLIAR', acento: true),
              ),
            ],
          ),
        ),
      );
    }

    if (info.tipo == TipoArchivo.texto) {
      final texto = (info.texto ?? '').trim();
      return _tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _chip(info.etiqueta),
                const SizedBox(width: 8),
                const Text(
                  'primeras líneas',
                  style: TextStyle(color: kMuted, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: kLine),
              ),
              child: Text(
                texto.isEmpty ? '(archivo vacío)' : texto,
                maxLines: 12,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kText,
                  fontSize: 11.5,
                  height: 1.5,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _tarjeta(
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: kAccent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kAccent.withValues(alpha: 0.35)),
            ),
            child: Icon(_icono(info.tipo), color: kAccent, size: 25),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _chip(info.etiqueta),
                const SizedBox(height: 7),
                Text(
                  _descripcion(info.tipo),
                  style: const TextStyle(
                      color: kMuted, fontSize: 11.5, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tarjeta({
    required Widget child,
    EdgeInsets relleno = const EdgeInsets.all(14),
  }) =>
      Container(
        width: double.infinity,
        padding: relleno,
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kLine),
        ),
        child: child,
      );

  Widget _chip(String texto, {bool acento = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: kBg.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: acento ? kAccent.withValues(alpha: 0.5) : kLine,
          ),
        ),
        child: Text(
          texto,
          style: TextStyle(
            color: acento ? kAccent : kText,
            fontSize: 9.5,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _sinVista(String titulo, String detalle) => Container(
        color: kBg,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, color: kMuted, size: 30),
            const SizedBox(height: 10),
            Text(titulo,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kText, fontSize: 12.5)),
            const SizedBox(height: 6),
            Text(detalle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: kMuted, fontSize: 11, height: 1.4)),
          ],
        ),
      );

  IconData _icono(TipoArchivo tipo) => switch (tipo) {
        TipoArchivo.pdf => Icons.picture_as_pdf_outlined,
        TipoArchivo.video => Icons.movie_outlined,
        TipoArchivo.audio => Icons.graphic_eq_rounded,
        _ => Icons.insert_drive_file_outlined,
      };

  String _descripcion(TipoArchivo tipo) => switch (tipo) {
        TipoArchivo.pdf =>
          'Documento PDF. Se guardó tal cual: ábrelo con el visor del sistema '
              'desde tu gestor de archivos o con Compartir.',
        TipoArchivo.video =>
          'Video. No se reproduce aquí para no duplicar el decodificador del '
              'sistema: usa Compartir y ábrelo donde quieras verlo.',
        TipoArchivo.audio =>
          'Audio. Se guardó completo; ábrelo con tu reproductor habitual.',
        _ =>
          'Este formato no tiene vista previa. El archivo está completo y '
              'verificado: Compartir lo entrega a la app que sepa abrirlo.',
      };

  void _abrirVisor() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _VisorImagen(nombre: widget.fileName, bytes: widget.bytes),
      ),
    );
  }

  Widget _kv(String k, String v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k,
              style: const TextStyle(
                  color: kMuted, fontSize: 9.5, letterSpacing: 1.2)),
          const SizedBox(height: 3),
          SelectableText(
            v,
            style: const TextStyle(
                color: kText, fontSize: 11.5, fontFamily: 'monospace'),
          ),
        ],
      );
}

/// Visor de la imagen recibida, a resolución completa.
///
/// `InteractiveViewer` da pellizco y arrastre sin dependencias extra. La imagen
/// del fondo es negra a propósito: un marco claro alrededor de una foto oscura
/// falsea la percepción del color.
class _VisorImagen extends StatelessWidget {
  final String nombre;
  final Uint8List bytes;

  const _VisorImagen({required this.nombre, required this.bytes});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 8,
              boundaryMargin: const EdgeInsets.all(120),
              child: Center(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const Center(
                    child: Text(
                      'No se pudo dibujar la imagen',
                      style: TextStyle(color: kMuted, fontSize: 13),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      tooltip: 'Cerrar',
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black45,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          shadows: [
                            Shadow(color: Colors.black87, blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
