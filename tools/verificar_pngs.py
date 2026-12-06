"""Verifica con zxing-cpp los PNG que generan las herramientas de Dart.

    python tools/verificar_pngs.py <carpeta>

Cada `X.png` se empareja con `X.bin`: se lee el QR y se compara byte a byte.
Si zxing lee y MLKit no, el problema es del lector; si zxing tampoco lee, el
problema es de nuestro codificador y no tiene sentido culpar al teléfono.
"""

import glob
import os
import sys

import numpy as np
import zxingcpp
from PIL import Image


def main() -> int:
    carpeta = sys.argv[1] if len(sys.argv) > 1 else "png_check"
    ok = 0
    total = 0
    for png in sorted(glob.glob(os.path.join(carpeta, "*.png"))):
        binario = png[:-4] + ".bin"
        nombre = os.path.basename(png)
        if not os.path.exists(binario):
            print(f"SIN .bin  {nombre} (no se puede comparar)")
            continue
        total += 1
        esperado = open(binario, "rb").read()
        imagen = Image.open(png)
        pixeles = np.array(imagen.convert("L"))
        resultado = zxingcpp.read_barcode(pixeles)
        if resultado is None:
            print(f"NO LEE   {nombre:28s} {imagen.size}")
            continue
        leido = bytes(resultado.bytes)
        igual = leido == esperado
        ok += igual
        print(
            f"{'EXACTO  ' if igual else 'DISTINTO'} {nombre:28s} {imagen.size} "
            f"{len(leido)} B"
        )
    print(f"\n{ok}/{total} byte-exactos")
    return 0 if ok == total else 1


if __name__ == "__main__":
    raise SystemExit(main())
