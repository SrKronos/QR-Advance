import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../version.dart';

/// Registro de diagnóstico en memoria.
///
/// Existe porque el fallo interesante no ocurre en el escritorio: ocurre con
/// una cámara real, con autofoco cazando y una pantalla que parpadea a 12 Hz.
/// Sin este registro, "no funcionó" es todo lo que se puede reportar.
///
/// Reglas de diseño:
///   · Nunca se registra la contraseña ni el contenido del archivo.
///   · Los cuadros descartados no se registran uno por uno (a 12 fps serían
///     cientos de líneas por minuto); se cuentan y se resume el progreso.
///   · El buffer es circular y acotado: una transferencia de una hora no puede
///     agotar la memoria.
class Diagnostico {
  Diagnostico._();

  /// Instancia aislada para las pruebas: el `i` global es un singleton y
  /// compartiría estado entre casos.
  @visibleForTesting
  Diagnostico.nueva();

  static final Diagnostico i = Diagnostico._();

  static const int _maxLineas = 2000;

  final List<String> _lineas = <String>[];
  final Stopwatch _reloj = Stopwatch()..start();
  DateTime? _inicio;
  String _entorno = 'dispositivo sin identificar';
  String _pantalla = 'pantalla sin identificar';
  bool _iniciado = false;

  /// Contadores del canal óptico. Se muestran en el resumen del reporte.
  int barcodesVistos = 0;
  int cuadrosAceptados = 0;
  int cuadrosDescartados = 0;
  int manifiestosVistos = 0;
  int sinBytesCrudos = 0;
  int fallos = 0;

  String get entorno => _entorno;

  /// Resolución física de la pantalla. En un canal óptico no es un adorno: el
  /// tamaño en centímetros del QR depende de la densidad, y un teléfono que
  /// informa 1080x2400 con DPR 2,75 tiene un QR de la mitad de centímetros que
  /// el mismo QR en uno de DPR 3,5.
  String get pantalla => _pantalla;

  /// Engancha los manejadores globales de error y describe el dispositivo.
  ///
  /// Se llama una sola vez desde `main`, antes de dibujar nada. Si una
  /// excepción se escapa de cualquier rincón de la app, queda aquí.
  Future<void> iniciar() async {
    if (_iniciado) return;
    _iniciado = true;
    _inicio = DateTime.now();

    FlutterError.onError = (details) {
      fallo('FLUTTER', details.exception, details.stack);
      FlutterError.presentError(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      fallo('GLOBAL', error, stack);
      return false;
    };

    _entorno = await _describirDispositivo();
    _pantalla = _describirPantalla();
    log('APP', 'arranque TJ-Traductor $kAppVersion');
    log('APP', _entorno);
    log('APP', _pantalla);
  }

  static String _describirPantalla() {
    try {
      final vista = WidgetsBinding.instance.platformDispatcher.views.first;
      final s = vista.physicalSize;
      final ladoCorto = s.shortestSide / vista.devicePixelRatio;
      return 'pantalla ${s.width.round()}x${s.height.round()} px · '
          'DPR ${vista.devicePixelRatio.toStringAsFixed(2)} · '
          '${ladoCorto.round()} dp de lado corto';
    } catch (e) {
      return 'pantalla no disponible: $e';
    }
  }

  Future<String> _describirDispositivo() async {
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        final abi = a.supportedAbis.isEmpty ? 'ABI desconocida' : a.supportedAbis.first;
        return 'Android ${a.version.release} (SDK ${a.version.sdkInt}) · '
            '${a.manufacturer} ${a.model} · $abi';
      }
      if (Platform.isIOS) {
        final d = await info.iosInfo;
        return 'iOS ${d.systemVersion} · ${d.utsname.machine}';
      }
      return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    } catch (e) {
      return 'no se pudo leer el dispositivo: $e';
    }
  }

  void log(String area, String mensaje) {
    final t = _reloj.elapsedMilliseconds / 1000;
    _lineas.add('+${t.toStringAsFixed(3).padLeft(8)}  ${area.padRight(6)}  $mensaje');
    if (_lineas.length > _maxLineas) _lineas.removeAt(0);
  }

  void fallo(String area, Object error, [StackTrace? pila]) {
    fallos++;
    log(area, 'EXCEPCIÓN: $error');
    if (pila == null) return;
    final partes = pila.toString().trim().split('\n');
    for (var i = 0; i < partes.length && i < 5; i++) {
      final l = partes[i].trim();
      if (l.isEmpty) continue;
      log(area, '  $l');
    }
  }

  String get reporte {
    final b = StringBuffer()
      ..writeln('TJ-Traductor $kAppVersion')
      ..writeln(_entorno)
      ..writeln(_pantalla)
      ..writeln('inicio: ${_inicio == null ? '-' : _fecha(_inicio!)}')
      ..writeln('duración: ${(_reloj.elapsedMilliseconds / 1000).toStringAsFixed(1)} s')
      ..writeln()
      ..writeln('RESUMEN')
      ..writeln('  códigos vistos     : $barcodesVistos')
      ..writeln('  cuadros aceptados  : $cuadrosAceptados')
      ..writeln('  cuadros descartados: $cuadrosDescartados')
      ..writeln('  manifiestos        : $manifiestosVistos')
      ..writeln('  sin bytes crudos   : $sinBytesCrudos')
      ..writeln('  excepciones        : $fallos')
      ..writeln()
      ..writeln('REGISTRO');

    if (_lineas.isEmpty) {
      b.writeln('  (vacío)');
    } else {
      for (final l in _lineas) {
        b.writeln(l);
      }
    }
    return b.toString();
  }

  /// Carpeta donde se dejan los archivos. En Android se prefiere el
  /// almacenamiento externo propio de la app: es visible desde un gestor de
  /// archivos, mientras que la carpeta interna no lo es.
  Future<Directory> carpetaSalida(String sub) async {
    Directory base;
    try {
      base = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } catch (_) {
      base = await getApplicationDocumentsDirectory();
    }
    final dir = Directory('${base.path}/$sub');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<File> guardarArchivo() async {
    final dir = await carpetaSalida('TJ-Traductor');
    final f = File('${dir.path}/diagnostico-${_sello(DateTime.now())}.txt');
    await f.writeAsString(reporte, flush: true);
    log('APP', 'registro guardado en ${f.path}');
    return f;
  }

  Future<void> copiar() {
    return Clipboard.setData(ClipboardData(text: reporte));
  }

  /// Abre la hoja de compartir del sistema. WhatsApp, Telegram, correo o
  /// cualquier gestor de archivos. No usa red: es un `Intent` local.
  Future<void> compartir() async {
    final f = await guardarArchivo();
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path, mimeType: 'text/plain')],
        subject: 'TJ-Traductor: registro de diagnóstico',
        text: 'Registro de TJ-Traductor para revisar el fallo.',
      ),
    );
  }

  static String _fecha(DateTime d) {
    String dos(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${dos(d.month)}-${dos(d.day)} '
        '${dos(d.hour)}:${dos(d.minute)}:${dos(d.second)}';
  }

  static String _sello(DateTime d) {
    String dos(int v) => v.toString().padLeft(2, '0');
    return '${d.year}${dos(d.month)}${dos(d.day)}-'
        '${dos(d.hour)}${dos(d.minute)}${dos(d.second)}';
  }
}
