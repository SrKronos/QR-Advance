import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:tj_core/tj_core.dart';

import 'broadcast_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  /// Ruta de archivo para saltar el selector. Sirve para kiosco y demos:
  /// `tj_convert.exe C:\ruta\archivo.bin`.
  final String? autoPlay;

  /// Celdas con las que arranca la interfaz. `--rejilla` en la línea de
  /// comandos lo pone en 4 para una demo sin clics.
  final int cellsIniciales;

  const HomeScreen({
    super.key,
    this.autoPlay,
    this.cellsIniciales = 1,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Uint8List? _bytes;
  String? _name;
  String? _sha;
  String? _error;
  bool _loading = false;

  String _password = '';
  bool _showPassword = false;
  int _fps = 12;
  int _version = 25;

  /// 1 = un QR por pantalla, 4 = rejilla 2×2.
  int _cells = 1;

  int get _blockSize => QrProfile.recommendedBlockSize(_version);

  /// Módulos por lado del QR, incluida la zona de silencio de 4 por cada lado.
  ///
  /// No se puede adivinar por versión y ya: el tamaño depende del `blockSize`,
  /// que es el que fija el payload real de cada cuadro.
  int get _modulosQr =>
      17 + 4 * QrProfile.versionFor(SymbolFrame.frameSize(_blockSize)) + 8;

  /// Píxeles por módulo que tendrá el QR en la pantalla de emisión.
  ///
  /// Es el número que decide si esto funciona: 4 es el mínimo que MLKit leyó
  /// byte-exacto con una rejilla 2×2 en la prueba de integración. A 2 solo
  /// leyó 2 de 4.
  int _pxPorModulo(Size pantalla) {
    final columnas = _cells == 1 ? 1 : 2;
    final filas = _cells == 1 ? 1 : 2;
    // Se descuentan los márgenes del Padding y las separaciones entre celdas.
    final ancho = (pantalla.width - 8 - (columnas - 1) * 6) / columnas;
    final alto = (pantalla.height - 8 - (filas - 1) * 6) / filas;
    return (math.min(ancho, alto) / _modulosQr).floor();
  }

  /// Actualizaciones por segundo razonables según haya una o cuatro celdas.
  ///
  /// Con rejilla cada actualización cuesta cuatro QR generados (~60 ms en el
  /// isolate, medido): por encima de 12 act/s el productor no llega y empieza a
  /// repetir cuadros, que no aportan nada.
  List<int> get _fpsOpciones =>
      _cells == 1 ? const [6, 8, 12, 15] : const [4, 6, 8, 12];

  void _setCells(int c) {
    setState(() {
      _cells = c;
      if (c == 4 && _fps > 12) _fps = 12;
    });
  }

  int get _pxAviso => _pxPorModulo(MediaQuery.sizeOf(context));

  String get _avisoPx {
    final px = _pxAviso;
    if (px >= 5) return 'Esta ventana da $px px por módulo, de sobra.';
    if (px >= 4) return 'Esta ventana da $px px por módulo, el mínimo fiable.';
    return 'Esta ventana da solo $px px por módulo: maximízala antes de emitir.';
  }

  Color get _colorAviso => _pxAviso >= 4 ? kAccent : const Color(0xFFE0A030);

  @override
  void initState() {
    super.initState();
    _cells = widget.cellsIniciales.clamp(1, 4);
    final auto = widget.autoPlay;
    if (auto != null && auto.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _loadPath(auto);
        if (mounted && _bytes != null) _emit();
      });
    }
  }

  Future<void> _pick() async {
    setState(() => _error = null);
    final picked = await FilePicker.pickFile(dialogTitle: 'Seleccionar archivo');
    if (picked == null) return;
    final path = picked.path;
    if (path == null) {
      setState(() => _error = 'El archivo no está en el disco local.');
      return;
    }
    await _loadPath(path);
  }

  Future<void> _loadPath(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await File(path).readAsBytes();
      final digest = sha256.convert(bytes).toString();
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _name = path.split(RegExp(r'[\\/]')).last;
        _sha = digest.substring(0, 16);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo leer el archivo: $e';
        _loading = false;
      });
    }
  }

  void _emit() {
    final bytes = _bytes;
    final name = _name;
    if (bytes == null || name == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BroadcastScreen(
          fileBytes: bytes,
          fileName: name,
          password: _password.isEmpty ? null : _password,
          blockSize: _blockSize,
          fps: _fps,
          cells: _cells,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final k = bytes == null ? 0 : (bytes.length + _blockSize - 1) ~/ _blockSize;
    final frames = k == 0 ? 0 : (k * 1.10).ceil() + (k ~/ 23);

    // `fps` es la frecuencia de actualización de la pantalla; con rejilla cada
    // actualización lleva `_cells` cuadros, así que el caudal se multiplica.
    final porSegundo = _fps * _cells;
    final seconds = frames / porSegundo;
    final caudal = porSegundo * _blockSize;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(40),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                const SizedBox(height: 36),
                _fileCard(bytes),
                const SizedBox(height: 20),
                _options(),
                if (bytes != null) ...[
                  const SizedBox(height: 20),
                  _summary(k, frames, seconds, caudal, bytes.length),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B))),
                ],
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: bytes == null ? null : _emit,
                  style: FilledButton.styleFrom(
                    backgroundColor: kAccent,
                    foregroundColor: kBg,
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.play_arrow_rounded, size: 26),
                      SizedBox(width: 10),
                      Text('Iniciar emisión',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'La pantalla emitirá en bucle. Nada sale de este equipo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: kAccent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.wifi_tethering_rounded,
                    color: kBg, size: 22),
              ),
              const SizedBox(width: 14),
              const Text('TJ-CORE',
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5)),
              const Spacer(),
              const Text('v0.1', style: TextStyle(color: kMuted, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Transferencia óptica sin red. La pantalla emite, la cámara recibe.',
            style: TextStyle(color: kMuted, fontSize: 14),
          ),
        ],
      );

  Widget _fileCard(Uint8List? bytes) {
    final has = bytes != null;
    return InkWell(
      onTap: _loading ? null : _pick,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: has ? kAccentDim : kLine),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: kSurfaceAlt,
                borderRadius: BorderRadius.circular(10),
              ),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(has ? Icons.insert_drive_file : Icons.add,
                      color: has ? kAccent : kMuted),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    has ? _name! : 'Seleccionar archivo',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: has ? kText : kMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    has
                        ? '${fmtBytes(bytes.length)}  ·  SHA-256 $_sha'
                        : 'Imagen, audio, documento, lo que sea',
                    style: const TextStyle(color: kMuted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            if (has)
              TextButton(
                onPressed: _pick,
                child: const Text('Cambiar'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _options() => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _label('Cuántos códigos a la vez'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                _chip('1 · un QR grande', _cells == 1, () => _setCells(1)),
                _chip('4 · rejilla 2×2', _cells == 4, () => _setCells(4)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _cells == 1
                  ? 'Un cuadro por pantalla. Es lo más tolerante al enfoque.'
                  : 'Cuatro cuadros por pantalla: multiplica por cuatro lo que '
                      'la cámara lee en cada imagen. $_avisoPx',
              style: TextStyle(
                color: _cells == 1 ? kMuted : _colorAviso,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            _label('Velocidad de emisión'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final f in _fpsOpciones)
                  _chip(
                    '$f fps',
                    f == _fps,
                    () => setState(() => _fps = f),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _cells == 1
                  ? 'Más fps = más rápido, pero más frágil. 12 es el equilibrio.'
                  : 'Actualizaciones de pantalla por segundo. Con rejilla cada '
                      'una lleva 4 cuadros nuevos: ${_fps * _cells} cuadros/s.',
              style: const TextStyle(color: kMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 20),
            _label('Densidad del código'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final v in [20, 25, 30, 35])
                  _chip(
                    'v$v · ${QrProfile.recommendedBlockSize(v)} B',
                    v == _version,
                    () => setState(() => _version = v),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _label('Contraseña (opcional)'),
            const SizedBox(height: 10),
            TextField(
              obscureText: !_showPassword,
              onChanged: (v) => setState(() => _password = v),
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Si la pones, tendrás que escribirla en el teléfono',
                hintStyle: const TextStyle(color: kMuted, fontSize: 13),
                filled: true,
                fillColor: kBg,
                suffixIcon: IconButton(
                  icon: Icon(
                    _showPassword ? Icons.visibility_off : Icons.visibility,
                    size: 18,
                    color: kMuted,
                  ),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: kLine),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: kLine),
                ),
              ),
            ),
            if (_password.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Row(
                children: [
                  Icon(Icons.lock_outline, size: 14, color: kAccent),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'AES-256-GCM. Sin la contraseña el archivo es opaco, incluso con la grabación completa.',
                      style: TextStyle(color: kMuted, fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );

  Widget _summary(int k, int frames, double seconds, int caudal, int len) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: kSurfaceAlt,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kLine),
        ),
        child: Row(
          children: [
            _stat('BLOQUES', '$k'),
            _divider(),
            _stat('CUADROS', '$frames'),
            _divider(),
            _stat('TIEMPO', fmtDur(seconds)),
            _divider(),
            _stat('CAUDAL', '${fmtBytes(caudal)}/s'),
            _divider(),
            _stat('ARCHIVO', fmtBytes(len)),
          ],
        ),
      );

  Widget _divider() => Container(
        width: 1,
        height: 34,
        margin: const EdgeInsets.symmetric(horizontal: 14),
        color: kLine,
      );

  Widget _stat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: kMuted, fontSize: 10, letterSpacing: 1.2)),
          const SizedBox(height: 5),
          Text(value,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w600)),
        ],
      );

  Widget _label(String s) => Text(
        s,
        style: const TextStyle(
            color: kText, fontSize: 12.5, fontWeight: FontWeight.w600),
      );

  Widget _chip(String label, bool active, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: active ? kAccent.withValues(alpha: 0.14) : kBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active ? kAccent : kLine),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: active ? kAccent : kMuted,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      );
}
