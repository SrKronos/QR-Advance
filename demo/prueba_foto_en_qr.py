"""Prueba: meter una imagen real dentro de un QR (sin URL).

1. Toma una foto -> la reduce a 160x160 y la comprime a JPEG q30
2. Mete esos bytes CRUDOS en un QR version 40, correccion L (byte mode)
3. Lo vuelve a leer con OpenCV y verifica que los bytes son identicos
"""
import hashlib
import io
import os
import glob

import cv2
import numpy as np
import qrcode
import zxingcpp
from PIL import Image
from qrcode.constants import ERROR_CORRECT_L

OUT = os.path.dirname(os.path.abspath(__file__))

# --- 1. fabricar el thumbnail ---
src = glob.glob(r"C:\Windows\Web\Wallpaper\**\*.jpg", recursive=True)[0]
img = Image.open(src).convert("RGB").resize((160, 160), Image.LANCZOS)
buf = io.BytesIO()
img.save(buf, "JPEG", quality=30, optimize=True)
payload = buf.getvalue()
print(f"thumbnail 160x160 q30 = {len(payload)} bytes")
assert len(payload) <= 2953, "no cabe en QR v40-L"

# --- 2. meterlo en el QR como binario ---
qr = qrcode.QRCode(
    version=40,
    error_correction=ERROR_CORRECT_L,
    box_size=4,
    border=4,
)
qr.add_data(payload, optimize=0)
qr.make()
png = qr.make_image(fill_color="black", back_color="white")
path = os.path.join(OUT, "foto_dentro_del_qr.png")
png.save(path)
print(f"QR generado: {path}  (version {qr.version}, {len(png.get_image().getdata())} px)")

# --- 3. leerlo de vuelta (zxing-cpp devuelve los BYTES crudos) ---
mat = cv2.imread(path, cv2.IMREAD_GRAYSCALE)
res = zxingcpp.read_barcode(mat)
leido = bytes(res.bytes) if res is not None else b""

ok = hashlib.sha256(leido).hexdigest() == hashlib.sha256(payload).hexdigest()
print(f"bytes recuperados = {len(leido)}")
print(f"round-trip identico = {ok}")
print(f"sha256 original    = {hashlib.sha256(payload).hexdigest()[:16]}")
print(f"sha256 recuperado  = {hashlib.sha256(leido).hexdigest()[:16]}")

if ok:
    Image.open(io.BytesIO(leido)).save(os.path.join(OUT, "foto_recuperada.jpg"))
    print("imagen recuperada -> foto_recuperada.jpg")

