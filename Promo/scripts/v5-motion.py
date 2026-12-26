#!/usr/bin/env python3
"""How far things move in each frame of a rendered v5 sequence, and the motion-blur samples each
frame needs (render-v5.sh --subframes).

    python3 scripts/v5-motion.py <frames dir> <camera counts file> <max samples> <out jobs.json> <out counts.txt> <first frame>

<frames dir> holds the sequence's centre samples (000000.png ...: a normal render with one sample).
For each pair of neighbouring frames it estimates the largest displacement in the picture by block
matching (grey, a quarter of the size, 24 x 24 blocks of the reduced image, shifts up to 16 px =
64 px of the frame; a block counts if it has detail, has changed, and its best shift explains at
least half of the change; two or more changed blocks that no shift explains count as motion beyond
the search, 128 px, so the frame gets the most samples). A frame's streak is a third of the larger displacement to either
neighbour (the shutter is a third of a frame); its count is one sample per 2.5 px of streak
(blur.tsx `streakCount`), at least the camera's own count (from V5.tsx: exact for the camera, even
where the picture has no detail to match), at most <max samples>.

Writes the sub-frame jobs [frame, k, n] for every sample but the centre one (which is the frame
already rendered), and every frame's count.
"""
import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

RED = 4
BLOCK = 24
SEARCH = 16


def load(path):
    im = Image.open(path).convert("L")
    w, h = im.size
    im = im.resize((w // RED, h // RED), Image.BOX)
    return np.asarray(im, dtype=np.float32)


def displacement(a, b):
    """Largest block displacement from a to b, in reduced pixels."""
    h, w = a.shape
    by, bx = (h - 2 * SEARCH) // BLOCK, (w - 2 * SEARCH) // BLOCK
    y0, x0 = SEARCH, SEARCH
    ref = a[y0 : y0 + by * BLOCK, x0 : x0 + bx * BLOCK]
    blocks = lambda img: img.reshape(by, BLOCK, bx, BLOCK)
    # Detail: blocks with almost no gradient cannot be matched.
    gy = np.abs(np.diff(ref, axis=0, append=ref[-1:])).reshape(by, BLOCK, bx, BLOCK).mean(axis=(1, 3))
    gx = np.abs(np.diff(ref, axis=1, append=ref[:, -1:])).reshape(by, BLOCK, bx, BLOCK).mean(axis=(1, 3))
    detail = (gx + gy) > 1.0
    best = None
    best_d = np.zeros((by, bx), np.float32)
    sad0 = None
    for dy in range(-SEARCH, SEARCH + 1):
        for dx in range(-SEARCH, SEARCH + 1):
            cand = b[y0 + dy : y0 + dy + by * BLOCK, x0 + dx : x0 + dx + bx * BLOCK]
            sad = np.abs(blocks(cand) - blocks(ref)).mean(axis=(1, 3))
            if dx == 0 and dy == 0:
                sad0 = sad
            if best is None:
                best = sad
                best_d[:] = np.hypot(dx, dy)
            else:
                better = sad < best - 1e-6
                best = np.where(better, sad, best)
                best_d = np.where(better, np.hypot(dx, dy), best_d)
    changed = sad0 > 0.6
    explained = best < 0.5 * sad0
    moving = detail & changed & explained
    # A block with detail that changed and that no shift in range explains has moved farther than the
    # search reaches (or changed in place, a fade): count it as the fastest motion.
    if (detail & changed & ~explained).sum() >= 2:
        return float(2 * SEARCH)
    if not moving.any():
        return 0.0
    d = np.sort(best_d[moving])
    # The second largest, so one stray block does not decide.
    return float(d[-2] if len(d) > 1 else d[-1])


def pair(args):
    p, q = args
    return displacement(load(p), load(q)) * RED


def main():
    frames_dir, cam_file, max_n, jobs_out, counts_out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]
    first = int(sys.argv[6]) if len(sys.argv) > 6 else 0
    files = sorted(f for f in os.listdir(frames_dir) if f.endswith(".png") and not f.startswith("._"))
    paths = [os.path.join(frames_dir, f) for f in files]
    cam = [int(x) for x in open(cam_file).read().split()]
    assert len(cam) == len(paths), (len(cam), len(paths))
    with ProcessPoolExecutor(max_workers=4) as ex:
        d = list(ex.map(pair, zip(paths[:-1], paths[1:]), chunksize=8))
    maxn = max_n if max_n % 2 else max_n - 1
    counts = []
    jobs = []
    for i in range(len(paths)):
        disp = max(d[i - 1] if i > 0 else 0.0, d[i] if i < len(d) else 0.0)
        streak = disp / 3.0
        n = 1 if streak < 1.0 else 1 + 2 * int(np.ceil(streak / 5.0))
        n = min(maxn, max(n, cam[i]))
        counts.append(n)
        for k in range(n):
            if k != (n - 1) // 2:
                jobs.append([first + i, k, n])
    with open(jobs_out, "w") as f:
        json.dump(jobs, f)
    with open(counts_out, "w") as f:
        f.write("\n".join(map(str, counts)) + "\n")
    hist = {}
    for n in counts:
        hist[n] = hist.get(n, 0) + 1
    print(f"  motion: {len(counts)} frames, {sum(counts)} samples ({len(jobs)} extra sub-frames); counts {dict(sorted(hist.items()))}")


if __name__ == "__main__":
    main()
