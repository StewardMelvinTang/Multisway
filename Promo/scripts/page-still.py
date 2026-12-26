"""page-still.py IN.png NAME OUTDIR     a clip's still in both sizes (NAME-2240.webp, NAME-1120.webp), in the tones the clip has in a browser

macOS draws a video tagged BT.709 with that standard's camera curve (about a gamma of 1.961), not with a picture's (sRGB), so mid-tones come out lighter: 117 of 255 is
drawn as 126. A still in the plain tones would therefore turn lighter in one step as its clip begins. This gives it the clip's tones beforehand."""
import os, subprocess, sys, tempfile
import numpy as np
from PIL import Image
src, name, out = sys.argv[1:4]
v = np.arange(256) / 255; light = v ** 1.961
lut = np.where(light <= .0031308, 12.92 * light, 1.055 * light ** (1 / 2.4) - .055)
im = Image.open(src).convert('RGB').point(list(np.round(np.clip(lut, 0, 1) * 255).astype(int)) * 3)
with tempfile.TemporaryDirectory() as d:
    p = os.path.join(d, 'a.png'); im.save(p, compress_level=1)
    for w in (2240, 1120): subprocess.run(['cwebp', '-quiet', '-q', '80', '-m', '6', '-sharp_yuv', '-resize', str(w), '0', p, '-o', f'{out}/{name}-{w}.webp'], check=True)
print(name, *(os.path.getsize(f'{out}/{name}-{w}.webp') for w in (2240, 1120)))
