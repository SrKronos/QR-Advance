"""Genera las señales sonoras de TJ-Traductor.

    python tools/generar_audio.py

Escribe WAV mono, 16 bits, 44,1 kHz en `apps/tj_traductor/assets/audio/`.

Por qué existen
---------------
Apuntar la cámara a una pantalla es una tarea a ciegas: la pantalla del teléfono
—que es donde está el progreso— queda de espaldas al usuario. Tres sonidos
resuelven eso sin abrir el micrófono ni gastar un byte del enlace:

  tick.wav          latido mientras entran bloques. Si deja de sonar, perdiste
                    el encuadre. Es el aviso más útil de los tres.
  sincronizado.wav  se leyó el manifiesto: ya hay sesión y nombre de archivo.
  completo.wav      la transferencia terminó y el SHA-256 cuadró.

Por qué suenan así
------------------
Son cortos (12–90 ms) y suaves (pico ≈ 0,2) porque se reproducen decenas de
veces por transferencia con el teléfono a un palmo de la cara. El "tic" toma la
idea del cabezal de una matricial: un golpe seco y rítmico informa sin resultar
molesto, a diferencia de un pitido continuo.
"""

from __future__ import annotations

import array
import math
import os
import wave

RATE = 44100
DESTINO = os.path.join("apps", "tj_traductor", "assets", "audio")


def nota(
    hz: float,
    ms: float,
    *,
    pico: float = 0.2,
    ataque_ms: float = 2.0,
    caida_ms: float = 6.0,
    armonico: float = 0.18,
) -> list[float]:
    """Un tono con envolvente suave: sin ataque/decaimiento se oye un chasquido."""
    n = int(RATE * ms / 1000)
    na = max(1, int(RATE * ataque_ms / 1000))
    nc = max(1, int(RATE * caida_ms / 1000))
    muestras: list[float] = []
    for i in range(n):
        t = i / RATE
        # Fundamental + un poco de segundo armónico: suena a madera, no a pitido.
        v = math.sin(2 * math.pi * hz * t) + armonico * math.sin(4 * math.pi * hz * t)
        if i < na:
            v *= i / na
        if i > n - nc:
            v *= max(0.0, (n - i) / nc)
        muestras.append(v * pico)
    return muestras


def silencio(ms: float) -> list[float]:
    return [0.0] * int(RATE * ms / 1000)


def escribir(nombre: str, muestras: list[float]) -> None:
    os.makedirs(DESTINO, exist_ok=True)
    datos = array.array(
        "h",
        (max(-32767, min(32767, int(m * 32767))) for m in muestras),
    )
    ruta = os.path.join(DESTINO, nombre)
    with wave.open(ruta, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(datos.tobytes())
    print(f"{nombre:18s} {len(muestras) / RATE * 1000:6.1f} ms  {os.path.getsize(ruta):6d} B")


def main() -> None:
    # Latido: seco, agudo y muy corto.
    escribir("tick.wav", nota(1750, 12, pico=0.16, ataque_ms=1.2, caida_ms=9, armonico=0.1))

    # Sincronizado: dos notas ascendentes, como un "clic" de confirmación.
    escribir(
        "sincronizado.wav",
        nota(700, 55, pico=0.18, caida_ms=12)
        + nota(1050, 75, pico=0.18, caida_ms=18),
    )

    # Completo: arpegio de tres notas, claramente "final".
    escribir(
        "completo.wav",
        nota(620, 90, pico=0.2, caida_ms=20)
        + nota(830, 90, pico=0.2, caida_ms=20)
        + nota(1240, 150, pico=0.2, caida_ms=45),
    )


if __name__ == "__main__":
    main()
