import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/frame_producer.dart';
import 'qr_view.dart';
import 'theme.dart';

class BroadcastScreen extends StatefulWidget {
  final Uint8List fileBytes;
  final String fileName;
  final String? password;
  final int blockSize;
  final int fps;

  /// Cuántos QR se dibujan a la vez: 1 o 4.
  ///
  /// Se emiten cuatro cuadros distintos en cada actualización de pantalla. La
  /// cámara analiza un número fijo de imágenes por segundo, así que meter cuatro
  /// cuadros en cada imagen es la única forma de multiplicar el caudal sin
  /// pedirle al teléfono un fps que no puede alcanzar.
  final int cells;

  const BroadcastScreen({
    super.key,
    required this.fileBytes,
    required this.fileName,
    required this.password,
    required this.blockSize,
    required this.fps,
    this.cells = 1,
  });

  @override
  State<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends State<BroadcastScreen> {
  FrameProducer? _producer;
  BroadcastMeta? _meta;
  String? _error;

  Timer? _timer;
  Timer? _overlayTimer;
  final Stopwatch _clock = Stopwatch();

  List<ui.Image> _images = const [];
  bool _building = false;
  int _slot = 0;
  bool _overlay = true;

  int get _cells => widget.cells.clamp(1, 4);

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      final p = await FrameProducer.start(
        fileBytes: widget.fileBytes,
        fileName: widget.fileName,
        password: widget.password,
        blockSize: widget.blockSize,
      );
      if (!mounted) {
        p.dispose();
        return;
      }
      setState(() {
        _producer = p;
        _meta = p.meta;
      });
      _clock.start();

      // `fps` son actualizaciones de pantalla por segundo, no cuadros: con
      // rejilla, cada actualización lleva cuatro cuadros nuevos. Así el caudal
      // es fps × celdas, que es lo que de verdad se mide.
      _timer = Timer.periodic(
        Duration(microseconds: (1000000 / widget.fps).round()),
        (_) => _tick(),
      );
      _flashOverlay();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _tick() {
    final p = _producer;
    if (p == null || _building) return;

    // Se piden las celdas de golpe. Si el isolate no llega, se muestra lo que
    // haya: el fountain tolera que una celda quede en blanco.
    final batch = <QrFrame>[];
    for (var i = 0; i < _cells; i++) {
      final f = p.next();
      if (f == null) break;
      batch.add(f);
    }
    if (batch.isEmpty) return;

    _building = true;
    _slot = batch.first.slot;

    Future.wait(batch.map(QrImageBuilder.build)).then((imgs) {
      if (!mounted) {
        for (final i in imgs) {
          i.dispose();
        }
        return;
      }
      final old = _images;
      setState(() {
        _images = imgs;
        _building = false;
      });
      for (final i in old) {
        i.dispose();
      }
    });
  }

  void _flashOverlay() {
    _overlayTimer?.cancel();
    setState(() => _overlay = true);
    _overlayTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _overlay = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _overlayTimer?.cancel();
    _producer?.dispose();
    for (final i in _images) {
      i.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = _meta;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
        // La información se puede recuperar sin ratón: en rejilla, mover el
        // cursor por la pantalla taparía los códigos y bajaría el caudal.
        const SingleActivator(LogicalKeyboardKey.keyH): _flashOverlay,
      },
      child: Focus(
        autofocus: true,
        child: MouseRegion(
          onHover: (_) {
            // Con un solo QR los paneles caen sobre el margen blanco. Con
            // rejilla caen sobre las celdas: solo se muestran al arrancar o
            // con la tecla H.
            if (!_overlay && _cells == 1) _flashOverlay();
          },
          child: Scaffold(
            backgroundColor: Colors.white,
            body: Stack(
              children: [
                if (_error != null) _errorView(),
                if (_error == null && _images.isEmpty) _loadingView(),
                if (_images.isNotEmpty) _cuadricula(),
                if (_overlay && meta != null) _overlayView(meta),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cuadricula() {
    if (_cells == 1 || _images.length == 1) {
      return QrView(image: _images.first);
    }
    // Las celdas que falten se dejan en blanco: blanco es "nada que leer", y el
    // receptor simplemente recibe tres o cuatro cuadros en esa pasada.
    Widget celda(int i) => i < _images.length
        ? QrView(image: _images[i])
        : const SizedBox.expand();

    return Padding(
      padding: const EdgeInsets.all(4),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: celda(0)),
                const SizedBox(width: 6),
                Expanded(child: celda(1)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              children: [
                Expanded(child: celda(2)),
                const SizedBox(width: 6),
                Expanded(child: celda(3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadingView() => const Center(
        child: SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(strokeWidth: 3, color: kBg),
        ),
      );

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Color(0xFFC0392B), size: 44),
              const SizedBox(height: 16),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kBg, fontSize: 14)),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Volver', style: TextStyle(color: kBg)),
              ),
            ],
          ),
        ),
      );

  Widget _overlayView(BroadcastMeta meta) {
    final porSegundo = widget.fps * _cells;
    final total = meta.recommendedFrames / porSegundo;
    final elapsed = _clock.elapsedMilliseconds / 1000;
    final progress = (elapsed / total).clamp(0.0, 1.0);
    final cyclePct = (_slot % meta.cycleLength) / meta.cycleLength;

    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            // barra de progreso contra el tiempo recomendado
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: Colors.black12,
                valueColor: AlwaysStoppedAnimation(kAccentDim),
              ),
            ),
            Positioned(
              top: 20,
              left: 20,
              child: _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: kAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _cells == 1
                              ? 'EMITIENDO · ${widget.fps} fps'
                              : 'EMITIENDO · ${widget.fps} act/s · '
                                  '$_cells QR · $porSegundo cuadros/s',
                          style: const TextStyle(
                            color: kAccent,
                            fontSize: 10,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      meta.fileName,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: kText),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${fmtBytes(meta.fileLen)} · ${meta.k} bloques · '
                      '${meta.encrypted ? "cifrado" : "sin cifrar"}',
                      style: const TextStyle(color: kMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 20,
              right: 20,
              child: _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('SESIÓN',
                        style: TextStyle(
                            color: kMuted, fontSize: 9, letterSpacing: 1.4)),
                    const SizedBox(height: 4),
                    Text(
                      meta.sessionCode,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: kAccent,
                        letterSpacing: 2,
                        fontFeatures: [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      fmtDur(elapsed),
                      style: const TextStyle(
                          color: kMuted,
                          fontSize: 12,
                          fontFeatures: [ui.FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              bottom: 18,
              left: 0,
              right: 0,
              child: Center(
                child: _panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ciclo ${(cyclePct * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(color: kMuted, fontSize: 11.5),
                      ),
                      Container(
                        width: 1,
                        height: 12,
                        margin: const EdgeInsets.symmetric(horizontal: 12),
                        color: kLine,
                      ),
                      const Text(
                        'apunta TJ-Traductor aquí · H info · ESC salir',
                        style: TextStyle(color: kMuted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panel({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(14),
  }) =>
      Container(
        padding: padding,
        decoration: BoxDecoration(
          color: kBg.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kLine),
        ),
        child: child,
      );
}
