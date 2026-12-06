"""VerificaciÃ³n cruzada: lo que dibuja la app, Â¿lo lee un decodificador ajeno?

zxing-cpp es el mismo motor que usan millones de lectores de QR. Si devuelve
exactamente los bytes que el emisor escribiÃ³, la capa visual es transparente:
ni la zona de silencio, ni el escalado, ni la polaridad alteran el mensaje.
"""
import glob
import os
import struct
import sys

import numpy as np
import zxingcpp
from PIL import Image

CARPETA = sys.argv[1] if len(sys.argv) > 1 else r"demo\frames"

ok = 0
fail = 0
volcado = open(os.path.join(CARPETA, 'decoded_all.bin'), 'wb')
tipos = {0: 0, 1: 0}

for pgm in sorted(glob.glob(os.path.join(CARPETA, "*.pgm"))):
    base = pgm[:-4]
    esperado = open(base + ".bin", "rb").read()

    img = np.array(Image.open(pgm).convert("L"))
    res = zxingcpp.read_barcode(img)
    if res is None:
        print(f"  FALLO  {os.path.basename(pgm)}: no se detectÃ³ QR")
        fail += 1
        continue

    obtenido = bytes(res.bytes)
    if obtenido != esperado:
        print(f"  FALLO  {os.path.basename(pgm)}: "
              f"{len(obtenido)} B vs {len(esperado)} B")
        fail += 1
        continue

    # Cabecera TJ-CORE
    assert obtenido[:4] == b"TJC1", "magic incorrecto"
    assert obtenido[4] == 1, "versiÃ³n incorrecta"
    tipos[obtenido[5]] += 1
    ok += 1
    volcado.write(obtenido)

print(f"\ndecodificados exactos: {ok}   fallos: {fail}")
print(f"manifiestos: {tipos[0]}   sÃ­mbolos: {tipos[1]}")

# ComprobaciÃ³n de que el manifiesto describe bien la sesiÃ³n
man = glob.glob(os.path.join(CARPETA, "frame_000.bin"))
if man:
    d = open(man[0], "rb").read()
    sid, flags, filelen, bloblen, bs, k = struct.unpack(">IBIIHH", d[6:6 + 17])
    print(f"sesiÃ³n={sid:08X} flags={flags} archivo={filelen} B "
          f"blob={bloblen} B blockSize={bs} k={k}")
    original = open(os.path.join(CARPETA, "original.bin"), "rb").read()
    print(f"archivo original = {len(original)} B  ->  coincide: {filelen == len(original)}")

sys.exit(1 if fail else 0)

