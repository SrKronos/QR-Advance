import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tj_core/tj_core.dart';

import '../state/audio.dart';
import '../state/diagnostico.dart';
import '../state/transfer.dart';
import 'registro_sheet.dart';
import 'result_screen.dart';
import 'theme.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final MobileScannerController _camera = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  TjDecoder _decoder = TjDecoder();
  TransferView _view = const TransferView();
  bool _finishing = false;
  bool _torch = false;
  bool _camaraIniciada = false;

  /// Última decena de progreso registrada. Sin esto, a 12 fps el registro se
  /// llenaría de líneas idénticas y taparía lo que sí importa.
  int _decenaRegistrada = -1;

  @override
  void initState() {
    super.initState();
    Diagnostico.i.log('CAM', 'abriendo cámara (qr, sin duplicados)');
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_finishing) return;

    // Cuántos códigos vio MLKit en esta imagen. Es el termómetro del encuadre:
    // con rejilla 2×2 debería ser 4. También cambia solo cuando el encuadre
    // mejora o empeora, así que sirve para refrescar la interfaz aunque no se
    // acepte ni un bloque.
    final codigos = capture.barcodes.length;
    var changed = codigos != _view.codigos;

    for (final barcode in capture.barcodes) {
      Diagnostico.i.barcodesVistos++;

      final bytes = rawBytesOf(barcode);
      if (bytes == null || bytes.isEmpty) {
        Diagnostico.i.sinBytesCrudos++;
        continue;
      }

      final event = _decoder.feed(bytes);
      if (event == DecodeEvent.ignored) {
        Diagnostico.i.cuadrosDescartados++;
        continue;
      }

      Diagnostico.i.cuadrosAceptados++;
      changed = true;

      if (event == DecodeEvent.manifest) {
        Diagnostico.i.manifiestosVistos++;
        AudioFeedback.i.sincronizado();
        final m = _decoder.manifest!;
        Diagnostico.i.log(
          'SCAN',
          'manifiesto ${_codigo(m.sessionId)} · ${m.fileName} · '
              '${m.fileLen} B · k=${m.k} · '
              '${m.isEncrypted ? "cifrado" : "sin cifrar"}'
              '${m.isCompressed ? " · comprimido" : ""}',
        );
      }

      if (event == DecodeEvent.complete) {
        Diagnostico.i.log(
          'SCAN',
          'COMPLETO · ${_decoder.knownBlocks}/${_decoder.totalBlocks} bloques',
        );
      }

      // Un latido por bloque aceptado, frenado a 4 por segundo dentro de
      // `AudioFeedback`. Si el latido se corta, se perdió el encuadre: eso es
      // lo que se busca oír sin mirar la pantalla.
      if (event != DecodeEvent.manifest) AudioFeedback.i.progreso();
    }

    if (!changed) return;
    _registrarProgreso();
    _publish(codigos);

    if (_decoder.isComplete) _finish();
  }

  void _registrarProgreso() {
    final total = _decoder.totalBlocks;
    if (total == 0) return;
    final decena = (_decoder.progress * 10).floor();
    if (decena == _decenaRegistrada) return;
    _decenaRegistrada = decena;
    Diagnostico.i.log(
      'SCAN',
      '${(_decoder.progress * 100).toStringAsFixed(0)}% · '
          '${_decoder.knownBlocks}/$total bloques',
    );
  }

  static String _codigo(int sessionId) =>
      sessionId.toRadixString(16).toUpperCase().padLeft(8, '0');

  void _publish(int codigos) {
    final m = _decoder.manifest;
    setState(() {
      _view = TransferView(
        synced: m != null,
        fileName: m?.fileName ?? '',
        fileLen: m?.fileLen ?? 0,
        progress: _decoder.progress,
        known: _decoder.knownBlocks,
        total: _decoder.totalBlocks,
        sessionCode: m == null ? '' : _codigo(m.sessionId),
        codigos: codigos,
      );
    });
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    final manifest = _decoder.manifest!;
    Diagnostico.i.log(
      'CRYPTO',
      'iniciando cierre · cifrado=${manifest.isEncrypted} · '
          '${manifest.fileLen} B esperados',
    );

    while (true) {
      String? password;
      if (manifest.isEncrypted) {
        password = await _askPassword();
        if (password == null) {
          Diagnostico.i.log('CRYPTO', 'contraseña cancelada por el usuario');
          _finishing = false;
          _reset();
          return;
        }
      }

      try {
        final bytes = _decoder.finish(password: password);
        Diagnostico.i.log('CRYPTO', 'descifrado y verificado · ${bytes.length} B');
        AudioFeedback.i.completo();
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ResultScreen(
              fileName: manifest.fileName,
              bytes: bytes,
            ),
          ),
        );
        _reset();
        break;
      } on TjAuthException {
        // Los bloques siguen en memoria: solo falló la llave. Se vuelve a pedir
        // la contraseña en lugar de obligar a reescanear el archivo entero.
        Diagnostico.i.log('CRYPTO', 'tag GCM inválido: contraseña incorrecta');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contraseña incorrecta. Inténtalo otra vez.')),
        );
        continue;
      } catch (e, pila) {
        Diagnostico.i.fallo('CRYPTO', e, pila);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo cerrar: $e')));
        _reset();
        break;
      }
    }
    _finishing = false;
  }

  Future<String?> _askPassword() {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Archivo cifrado'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Escribe la contraseña que se usó al emitir.',
              style: TextStyle(color: kMuted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: true,
              style: const TextStyle(color: kText),
              onSubmitted: (v) => Navigator.pop(ctx, v),
              decoration: const InputDecoration(
                hintText: 'contraseña',
                hintStyle: TextStyle(color: kMuted),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar', style: TextStyle(color: kMuted)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Descifrar'),
          ),
        ],
      ),
    );
  }

  void _reset() {
    Diagnostico.i.log('SCAN', 'reinicio del decodificador');
    setState(() {
      _decoder = TjDecoder();
      _view = const TransferView();
      _decenaRegistrada = -1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final synced = _view.synced;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            errorBuilder: (context, error) => _cameraError(error),
          ),
          _vignette(),
          _scanWindow(synced),
          _topBar(),
          _bottomPanel(),
        ],
      ),
    );
  }

  Widget _vignette() => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.75),
                Colors.transparent,
                Colors.transparent,
                Colors.black.withValues(alpha: 0.85),
              ],
              stops: const [0, 0.18, 0.62, 1],
            ),
          ),
        ),
      );

  Widget _scanWindow(bool synced) => Center(
        child: FractionallySizedBox(
          widthFactor: 0.78,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: synced ? kAccent : Colors.white24,
                      width: synced ? 2.5 : 1.5,
                    ),
                    boxShadow: synced
                        ? [
                            BoxShadow(
                              color: kAccent.withValues(alpha: 0.25),
                              blurRadius: 24,
                              spreadRadius: 2,
                            )
                          ]
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _contadorCodigos(),
            ],
          ),
        ),
      );

  /// Cuántos QR se están viendo ahora mismo.
  ///
  /// Con la rejilla 2×2 el emisor dibuja cuatro. Ver "1 código" mientras la
  /// pantalla tiene cuatro significa que hay que acercarse o agrandar la
  /// ventana: es la pista que evita probar a ciegas.
  Widget _contadorCodigos() {
    final n = _view.codigos;
    if (n == 0) return const SizedBox(height: 16);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.qr_code_2_rounded,
          size: 14,
          color: n >= 2 ? kAccent : kMuted,
        ),
        const SizedBox(width: 6),
        Text(
          n == 1 ? '1 código en el encuadre' : '$n códigos en el encuadre',
          style: TextStyle(
            color: n >= 2 ? kAccent : kMuted,
            fontSize: 11.5,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _topBar() => SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(
              children: [
                const Text(
                  'TJ-TRADUCTOR',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 2.4,
                    fontWeight: FontWeight.w700,
                    color: kText,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () async {
                    await _camera.toggleTorch();
                    setState(() => _torch = !_torch);
                    Diagnostico.i.log('CAM', 'linterna ${_torch ? "on" : "off"}');
                  },
                  icon: Icon(
                    _torch ? Icons.flashlight_on : Icons.flashlight_off,
                    color: _torch ? kAccent : kMuted,
                  ),
                ),
                IconButton(
                  onPressed: () async {
                    await AudioFeedback.i.alternar();
                    if (mounted) setState(() {});
                  },
                  tooltip: AudioFeedback.i.habilitado
                      ? 'Silenciar avisos'
                      : 'Activar avisos sonoros',
                  icon: Icon(
                    AudioFeedback.i.habilitado
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    color: AudioFeedback.i.habilitado ? kAccent : kMuted,
                  ),
                ),
                IconButton(
                  onPressed: () => mostrarRegistro(context),
                  tooltip: 'Diagnóstico',
                  icon: const Icon(Icons.bug_report_outlined, color: kMuted),
                ),
                IconButton(
                  onPressed: _reset,
                  icon: const Icon(Icons.refresh, color: kMuted),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _bottomPanel() => SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_view.synced)
                  const Text(
                    'Apunta al código en la pantalla del equipo',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kMuted, fontSize: 13),
                  )
                else ...[
                  Text(
                    _view.fileName,
                    style: const TextStyle(
                        color: kText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_view.sizeLabel}  ·  sesión ${_view.sessionCode}',
                    style: const TextStyle(color: kMuted, fontSize: 11.5),
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _view.progress,
                      minHeight: 6,
                      backgroundColor: kLine,
                      valueColor: const AlwaysStoppedAnimation(kAccent),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${(_view.progress * 100).toStringAsFixed(1)}%',
                        style: const TextStyle(
                            color: kAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${_view.known}/${_view.total} bloques',
                        style: const TextStyle(color: kMuted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _cameraError(MobileScannerException error) {
    if (!_camaraIniciada) {
      _camaraIniciada = true;
      Diagnostico.i.log(
        'CAM',
        'no se pudo abrir la cámara: ${error.errorCode.name} · ${error.errorDetails?.message ?? "sin detalle"}',
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined, color: kMuted, size: 42),
            const SizedBox(height: 14),
            Text(
              'No se pudo abrir la cámara\n${error.errorCode.name}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kMuted, fontSize: 13),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: () => mostrarRegistro(context),
              icon: const Icon(Icons.bug_report_outlined, size: 16),
              style: OutlinedButton.styleFrom(
                foregroundColor: kText,
                side: const BorderSide(color: kLine),
              ),
              label: const Text('Ver diagnóstico'),
            ),
          ],
        ),
      ),
    );
  }
}
