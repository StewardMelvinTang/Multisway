#!/usr/bin/env python3
"""Averages each frame's motion-blur samples in linear light (render-v5.sh --subframes).

    python3 scripts/v5-average.py <centre frames dir> <sub-frames dir> <jobs.json> <counts.txt> <out dir> <first frame>

<centre frames dir>: 000000.png ... (each frame's middle sample). <sub-frames dir>: 000000.png ...,
one per job of jobs.json ([frame, k, n], in order). A frame with one sample is copied unchanged; the
others are the mean of their samples, converted from sRGB to linear light and back (float64, so a
pixel that is the same in every sample comes back exactly: still areas never change level, whatever
the count).
"""
import json
import os
import shutil
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

# sRGB <-> linear, through a 256-entry table and an exact inverse search.
_c = np.arange(256) / 255.0
LIN = np.where(_c <= 0.04045, _c / 12.92, ((_c + 0.055) / 1.055) ** 2.4)


def to_srgb(lin):
    v = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.power(np.clip(lin, 0, None), 1 / 2.4) - 0.055)
    return np.clip(np.rint(v * 255.0), 0, 255).astype(np.uint8)


def average(args):
    out, paths = args
    acc = None
    for p in paths:
        a = LIN[np.asarray(Image.open(p).convert("RGB"))]
        acc = a if acc is None else acc + a
    Image.fromarray(to_srgb(acc / len(paths))).save(out, compress_level=int(os.environ.get("V5_PNG", "0")))


def main():
    centre, subs, jobs_file, counts_file, out_dir, first = sys.argv[1:7]
    first = int(first)
    jobs = json.load(open(jobs_file))
    counts = [int(x) for x in open(counts_file).read().split()]
    os.makedirs(out_dir, exist_ok=True)
    extra = {}
    for j, (frame, k, n) in enumerate(jobs):
        extra.setdefault(frame - first, []).append(os.path.join(subs, f"{j:06d}.png"))
    tasks = []
    for i, n in enumerate(counts):
        c = os.path.join(centre, f"{i:06d}.png")
        o = os.path.join(out_dir, f"{i:06d}.png")
        if n == 1:
            shutil.copyfile(c, o)
        else:
            tasks.append((o, [c] + extra[i]))
    with ProcessPoolExecutor(max_workers=4) as ex:
        list(ex.map(average, tasks, chunksize=4))
    print(f"  averaged {len(tasks)} frames, copied {len(counts) - len(tasks)}")


if __name__ == "__main__":
    main()
