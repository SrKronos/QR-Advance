"""¿Importa DÓNDE escribes los bits: en el dominio del píxel o en el de la frecuencia?

El desenfoque óptico es un filtro pasabajos. Si codificas en alta frecuencia, el
canal te borra; si codificas en baja frecuencia, sobrevives.

Misma área (16x16 px), misma carga (64 bits). Solo cambia la base.
Las bases de la DCT son cos(pi*(2x+1)k/2N) -> ahí es donde entra pi.
"""
import numpy as np

N = 16                       # área de 16x16 px
BITS = 64                    # 64 bits en ambos esquemas
rng = np.random.default_rng(3)


def dct_matrix(n):
    k = np.arange(n)[:, None]
    x = np.arange(n)[None, :]
    C = np.sqrt(2.0 / n) * np.cos(np.pi * (2 * x + 1) * k / (2 * n))
    C[0, :] /= np.sqrt(2)        # ortonormal
    return C


C = dct_matrix(N)


def dct2(a):
    return C @ a @ C.T


def idct2(a):
    return C.T @ a @ C


def blur(img, sigma):
    if sigma <= 0:
        return img
    r = int(np.ceil(3 * sigma))
    t = np.arange(-r, r + 1)
    k = np.exp(-t ** 2 / (2 * sigma ** 2))
    k /= k.sum()

    def c1(m):
        pad = np.pad(m, (r, r), mode="edge")
        return np.convolve(pad, k, mode="valid")

    out = img
    for ax in (0, 1):
        out = np.apply_along_axis(c1, ax, out)
    return out


def low_freq_idx(n, count):
    """Índices por frecuencia radial ascendente, saltando DC (u=v=0)."""
    idx = [(u, v) for u in range(n) for v in range(n) if not (u == 0 and v == 0)]
    idx.sort(key=lambda p: (p[0] ** 2 + p[1] ** 2, p[0] + p[1]))
    return idx[:count]


IDX = low_freq_idx(N, BITS)


def norm01(img):
    lo, hi = img.min(), img.max()
    return np.zeros_like(img) if hi - lo < 1e-9 else (img - lo) / (hi - lo)


def enc_pixel(bits):
    g = bits.reshape(8, 8).astype(float) * 2 - 1
    return norm01(np.kron(g, np.ones((2, 2))))          # módulos de 2x2 px


def dec_pixel(img):
    s = img.reshape(8, 2, 8, 2).mean(axis=(1, 3))
    return (s.reshape(-1) > 0.5).astype(int)


def enc_freq(bits):
    coeff = np.zeros((N, N))
    for b, (u, v) in zip(bits, IDX):
        coeff[u, v] = 1.0 if b else -1.0
    return norm01(idct2(coeff))


def dec_freq(img):
    coeff = dct2(img - img.mean() if False else img)
    return np.array([1 if coeff[u, v] > 0 else 0 for u, v in IDX])


def trial(mode, sigma, noise=0.01):
    bits = rng.integers(0, 2, BITS)
    img = enc_pixel(bits) if mode == "pixel" else enc_freq(bits)
    img = blur(img, sigma)
    img = np.clip(img + rng.normal(0, noise, img.shape), 0, 1)
    dec = dec_pixel(img) if mode == "pixel" else dec_freq(img)
    return (dec != bits).mean()


print(f"{'sigma px':>9} | {'dominio píxel':>15} | {'dominio frecuencia':>19}")
print("-" * 51)
for sigma in (0, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0):
    p = np.mean([trial("pixel", sigma) for _ in range(20)])
    f = np.mean([trial("freq", sigma) for _ in range(20)])
    flag = "  <- colapso" if max(p, f) > 0.02 else ""
    print(f"{sigma:9.2f} | {p*100:14.2f}% | {f*100:18.2f}%{flag}")

print()
print("Misma área. Misma carga. Misma degradación. Distinta base.")
