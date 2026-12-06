def tput(payload, fps, succ, tile=1, overhead=1.10):
    return payload * tile * fps * succ / overhead


cfg = [
    ("QR plano animado, v25-L", 1273, 10, 0.80, 1),
    ("QR plano animado, v40-L", 2953, 8, 0.65, 1),
    ("Pantalla, 4 QRs v20-L en mosaico", 858, 5, 0.70, 4),
    ("Cubo, 3 caras visibles, giro manual", 1273, 1.5, 0.90, 3),
    ("Cubo, 1 cara por vez, giro manual", 1273, 0.83, 0.90, 1),
    ("Cinta/papiro motorizado 2.5 QR/s", 1273, 2.5, 0.85, 1),
]
files = [("foto 3 MB", 3_000_000), ("voz 30s 300KB", 300_000), ("video 1min 50MB", 50_000_000)]

hdr = f"{'esquema':36} {'KB/s':>7}  " + "  ".join(f"{n:>19}" for n, _ in files)
print(hdr)
print("-" * len(hdr))
for name, p, f, s, tile in cfg:
    r = tput(p, f, s, tile)
    cells = []
    for _, sz in files:
        sec = sz / r
        cells.append(f"{sec/60:6.1f} min" if sec >= 60 else f"{sec:6.1f} s")
    print(f"{name:36} {r/1024:7.2f}  " + "  ".join(f"{c:>19}" for c in cells))

print()
print("--- densidad en papel A4 ---")
for v, mod, cap in ((25, 117, 1273), (40, 177, 2953)):
    for mm in (0.35, 0.30, 0.25):
        side = (mod + 8) * mm
        n = int(210 // side) * int(297 // side)
        print(f"v{v}  modulo {mm} mm  QR={side:5.1f} mm  {n:2} por hoja  {n*cap/1024:6.1f} KB/hoja")

print()
print("--- capacidad de un cubo vs pantalla ---")
face = 1273
print(f"6 caras x v25-L = {6*face} B por revolucion completa")
for rpm_time in (6, 9, 12):
    print(f"  revolucion en {rpm_time}s -> {6*face/rpm_time/1024:.2f} KB/s")
print(f"pantalla plana 10 fps = {1273*10/1024:.2f} KB/s")
