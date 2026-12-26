"""The lens focus over finished frames: sharp in an ellipse round one place, softer with the distance from it, over the whole picture alike.

  python3 scripts/v5-focus.py focus.json FRAMES OUT [first last]      FRAMES/000000.png ... -> OUT/000000.png (only the frames focus.json names)

It mixes in linear light, as a lens does. The caption's band at the top and the hint chip lie in front of the lens: they are left out of the
blur, and the picture beside them is softened without them, so nothing of them bleeds into it.
"""
import json, os, sys
from multiprocessing import Pool
import numpy as np
from PIL import Image
from scipy import ndimage as nd

# The caption's letters end at y 120; from there to 150 the lens takes hold. (There is only plain backdrop.)
BAND = (120, 150)
LEVELS = [0, .45, .9, 1.4, 2.0, 2.8, 3.8]


def linear(x):
    return np.where(x <= .04045, x / 12.92, ((x + .055) / 1.055) ** 2.4).astype(np.float32)


def coded(x):
    x = np.clip(x, 0, 1); return np.where(x <= .0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - .055)


def smooth(u):
    u = np.clip(u, 0, 1); return u * u * (3 - 2 * u)


LUT = linear(np.arange(256) / 255)


def lens(im, q):
    h, w = im.shape[:2]; k = w / 1920; L = LUT[im]
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); x = (x + .5) / k; y = (y + .5) / k
    d = np.hypot((x - q['c'][0]) / q['r'][0], (y - q['c'][1]) / q['r'][1]); want = smooth((d - 1) / q['reach']) * q['soft']
    front = np.clip((BAND[1] - y) / (BAND[1] - BAND[0]), 0, 1); front = front * front * (3 - 2 * front) * q.get('band', True); plate = np.zeros_like(front)
    for c in q['chips']:
        dx = np.maximum(np.abs(x - 960) - (c['half'] - c['r']), 0); plate = np.maximum(plate, np.clip(c['r'] + 1.2 - np.hypot(dx, y - c['y']), 0, 1) * c['show'])
    want = want * (1 - front); keep = plate.astype(np.float32); W = 1 - keep
    lev = np.array(LEVELS); n = int(np.searchsorted(lev, want.max())) + 1; lev = lev[:max(2, min(n, len(lev)))]; layers = [L]
    for s in lev[1:]:
        s = s * k; n = np.maximum(nd.gaussian_filter(W, s), 1e-3) if keep.any() else None
        layers.append(np.stack([nd.gaussian_filter(L[..., i] * W, s) / n if n is not None else nd.gaussian_filter(L[..., i], s) for i in range(3)], -1))
    at = np.clip(np.searchsorted(lev, want, 'right') - 1, 0, len(lev) - 2); f = np.clip((want - lev[at]) / (lev[at + 1] - lev[at]), 0, 1)[..., None].astype(np.float32); out = np.zeros_like(L)
    for i in range(len(lev) - 1):
        m = at == i; out[m] = (layers[i] * (1 - f) + layers[i + 1] * f)[m]
    out = out * (1 - keep[..., None]) + L * keep[..., None]; done = np.round(coded(out) * 255).astype(np.uint8)
    still = (want < 1e-3) | (keep > .999); done[still] = im[still]; return done


def one(job):
    f, q, src, dst = job; im = np.asarray(Image.open(f'{src}/{f:06d}.png').convert('RGB')); Image.fromarray(lens(im, q)).save(f'{dst}/{f:06d}.png', compress_level=3); return f


if __name__ == '__main__':
    data, src, dst = sys.argv[1:4]; a, b = (int(sys.argv[4]), int(sys.argv[5])) if len(sys.argv) > 5 else (0, 10 ** 9); os.makedirs(dst, exist_ok=True)
    jobs = [(int(f), q, src, dst) for f, q in json.load(open(data)).items() if a <= int(f) <= b and os.path.exists(f'{src}/{int(f):06d}.png')]
    with Pool(4) as pool: n = sum(1 for _ in pool.imap_unordered(one, jobs, 4))
    print(f'{n} frames through the lens')
