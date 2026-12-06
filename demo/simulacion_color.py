"""¿Cuántos bits sobreviven realmente por módulo en una captura pantalla->cámara?

Simula un grid de módulos, lo renderiza, aplica blur óptico + ruido del sensor,
muestrea el centro de cada módulo y clasifica. Compara 2, 4, 8 y 16 niveles.
"""
import numpy as np

rng = np.random.default_rng(7)
PPM = 8          # píxeles por módulo
N = 64           # módulos por lado


def palettes():
    mono = np.array([[0.05], [0.95]])
    gray4 = np.linspace(0.08, 0.92, 4)[:, None]
    gray8 = np.linspace(0.06, 0.94, 8)[:, None]
    # 8 colores en RGB (esquinas + medios), separados en el cubo de color
    rgb8 = np.array([
        [0, 0, 0], [255, 255, 255], [255, 0, 0], [0, 255, 0],
        [0, 0, 255], [255, 255, 0], [255, 0, 255], [0, 255, 255],
    ], dtype=float) / 255.0
    return [("2 niveles (mono, 1 bit)", 2, mono), ("4 niveles (2 bits)", 4, gray4),
            ("8 niveles (3 bits)", 8, gray8), ("8 colores RGB (3 bits)", 8, rgb8)]


def gaussian_blur(img, sigma):
    r = int(3 * sigma) + 1
    x = np.arange(-r, r + 1)
    k = np.exp(-(x ** 2) / (2 * sigma ** 2))
    k /= k.sum()
    out = img
    for ax in (0, 1):
        out = np.apply_along_axis(lambda m: np.convolve(m, k, mode="same"), ax, out)
    return out


def run(n_levels, pal, sigma_mod, noise):
    idx = rng.integers(0, n_levels, (N, N))
    img = pal[idx]                              # (N,N,C)
    img = np.repeat(np.repeat(img, PPM, 0), PPM, 1)
    if img.ndim == 3:
        chans = [gaussian_blur(img[:, :, c], sigma_mod * PPM) for c in range(img.shape[2])]
        img = np.stack(chans, -1)
    else:
        img = gaussian_blur(img, sigma_mod * PPM)
    img = img + rng.normal(0, noise, img.shape)

    c = PPM // 2
    samp = img[c::PPM, c::PPM]
    if samp.ndim == 2:
        samp = samp[:, :, None]
    d = ((samp[:, :, None, :] - pal[None, None, :, :]) ** 2).sum(-1)
    pred = d.argmin(-1)
    ser = (pred != idx).mean()
    return ser


print(f"{'esquema':24} " + "".join(f"  s={s:<4}" for s in (0.10, 0.20, 0.35, 0.50)))
print("-" * 74)
for name, lv, pal in palettes():
    row = []
    for s in (0.10, 0.20, 0.35, 0.50):
        ser = np.mean([run(lv, pal, s, 0.02) for _ in range(4)])
        eff = np.log2(lv) * (1 - ser)
        row.append(f"{ser*100:4.1f}%/{eff:4.2f}b")
    print(f"{name:24} " + "  ".join(f"{r:>9}" for r in row))

print("\nSER% / bits efectivos por módulo  (sigma en unidades de módulo)")
print("\n--- goodput sobre un frame v25 (117x117 módulos, 10 fps) ---")
for name, lv, pal in palettes():
    ser = np.mean([run(lv, pal, 0.20, 0.02) for _ in range(4)])
    eff = np.log2(lv) * (1 - ser)
    # overhead de ECC + framing ~1.30
    kb = eff * 117 * 117 * 10 / 8 / 1024 / 1.30
    print(f"{name:24} {eff:4.2f} b/mod -> {kb:6.2f} KB/s")
