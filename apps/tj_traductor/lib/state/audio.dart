import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'diagnostico.dart';

/// Realimentación sonora para apuntar la cámara sin mirar la pantalla.
///
/// Apuntar a un QR es una tarea a ciegas: el progreso está en la pantalla del
/// teléfono, que queda de espaldas al usuario. Tres sonidos resuelven eso sin
/// abrir el micrófono ni gastar un byte del enlace óptico:
///
///   · un latido mientras entran bloques. Si deja de sonar, perdiste el
///     encuadre — es el aviso más útil de los tres;
///   · dos notas al leer el manifiesto (ya hay sesión y nombre);
///   · un arpegio al terminar.
///
/// Nunca lanza hacia arriba: si el audio falla, la transferencia sigue. Un
/// teléfono sin salida de audio no puede impedir que se reciba un archivo.
class AudioFeedback {
  AudioFeedback._();

  static final AudioFeedback i = AudioFeedback._();

  /// Instancia aislada para las pruebas.
  @visibleForTesting
  AudioFeedback.nueva();

  /// Como mucho un latido cada 240 ms. A 48 cuadros/s el latido crudo sería un
  /// zumbido continuo; el objetivo es oír *que sigue entrando algo*, no contar.
  static const Duration intervaloLatido = Duration(milliseconds: 240);

  AudioPlayer? _tik;
  AudioPlayer? _sinc;
  AudioPlayer? _fin;
  bool _listo = false;
  bool _habilitado = true;
  bool _errorRegistrado = false;
  DateTime _ultimoLatido = DateTime.fromMillisecondsSinceEpoch(0);
  File? _marcador;

  bool get habilitado => _habilitado;

  /// Arranca los reproductores y recupera la preferencia de silencio.
  ///
  /// El contexto de audio es `sonification` con foco `none`: el latido se mezcla
  /// con la música del usuario en vez de pausarla. Un pitido que corta la
  /// música cada 240 ms sería peor que no tener audio.
  Future<void> iniciar({Directory? carpeta}) async {
    if (carpeta != null) {
      _marcador = File('${carpeta.path}/audio-silenciado');
      try {
        _habilitado = !_marcador!.existsSync();
      } catch (_) {
        // Sin acceso al marcador se queda habilitado: el sonido es el valor
        // por defecto y el usuario puede silenciarlo en caliente.
      }
    }

    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            audioMode: AndroidAudioMode.normal,
            stayAwake: false,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.assistanceSonification,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.ambient,
            options: const {AVAudioSessionOptions.mixWithOthers},
          ),
        ),
      );

      _tik = await _preparar('audio/tick.wav');
      _sinc = await _preparar('audio/sincronizado.wav');
      _fin = await _preparar('audio/completo.wav');
      _listo = true;
      Diagnostico.i.log(
        'AUDIO',
        'listo · ${_habilitado ? "con sonido" : "silenciado"}',
      );
    } catch (e) {
      Diagnostico.i.log('AUDIO', 'no disponible: $e');
    }
  }

  Future<AudioPlayer> _preparar(String asset) async {
    final p = AudioPlayer();
    await p.setPlayerMode(PlayerMode.lowLatency);
    await p.setReleaseMode(ReleaseMode.stop);
    await p.setSource(AssetSource(asset));
    return p;
  }

  /// Silencia o reactiva. El cambio se recuerda en disco.
  Future<void> alternar() async {
    _habilitado = !_habilitado;
    Diagnostico.i.log('AUDIO', _habilitado ? 'sonido on' : 'sonido off');
    try {
      final m = _marcador;
      if (m == null) return;
      if (_habilitado) {
        if (m.existsSync()) m.deleteSync();
      } else {
        m.writeAsStringSync('1');
      }
    } catch (_) {
      // Si no se puede escribir la preferencia, el cambio vale para esta sesión.
    }
  }

  /// Latido de progreso. Se llama en cada bloque aceptado; el freno vive aquí.
  void progreso() {
    if (!_habilitado || !_listo) return;
    final ahora = DateTime.now();
    if (ahora.difference(_ultimoLatido) < intervaloLatido) return;
    _ultimoLatido = ahora;
    unawaited(_tocar(_tik, 'audio/tick.wav'));
  }

  /// Se leyó el manifiesto: ya hay sesión, nombre y tamaño.
  void sincronizado() {
    if (!_habilitado || !_listo) return;
    _ultimoLatido = DateTime.now();
    unawaited(_tocar(_sinc, 'audio/sincronizado.wav'));
  }

  /// Transferencia completa y SHA-256 verificado.
  void completo() {
    if (!_habilitado || !_listo) return;
    unawaited(_tocar(_fin, 'audio/completo.wav'));
  }

  Future<void> _tocar(AudioPlayer? p, String asset) async {
    if (p == null) return;
    try {
      await p.stop();
      await p.resume();
    } catch (_) {
      // Algunos Android sueltan la fuente al parar. Se recarga y se reintenta
      // una sola vez; después se calla para no repetir el error en cada cuadro.
      try {
        await p.setSource(AssetSource(asset));
        await p.resume();
      } catch (e) {
        if (!_errorRegistrado) {
          _errorRegistrado = true;
          Diagnostico.i.log('AUDIO', 'no se pudo reproducir $asset: $e');
        }
      }
    }
  }

  Future<void> liberar() async {
    _listo = false;
    for (final p in [_tik, _sinc, _fin]) {
      try {
        await p?.dispose();
      } catch (_) {}
    }
    _tik = _sinc = _fin = null;
  }
}
