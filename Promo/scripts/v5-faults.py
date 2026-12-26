#!/usr/bin/env python3
"""Finds pictures the browser took before everything was drawn (render-v5.sh). Now and then, about once in a thousand, a capture comes out
without its windows; averaged with six good samples it would be a pale ghost nobody can explain.

    python3 scripts/v5-faults.py frames <dir>                                   the sequence's centre samples, 000000.png ...
    python3 scripts/v5-faults.py subs <centre dir> <subs dir> <jobs.json> <first frame>    the extra motion-blur samples

Prints the numbers of the suspects, one per line. `frames`: a picture whose fields are brighter or darker than in the pictures round it, for
at most four pictures (two in a row have been seen). `subs`: a sample in which a good part looks like none of the three frames round it, much more than in the frame's other samples.
A suspect may be right (a very fast move): the caller draws it again and takes the new one.
"""
import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

SIZE = (240, 135)
FAR = 26  # levels: this much apart is another picture, not another moment
FIELD = 18  # levels, for the mean of a whole field


def load(path):
    return np.asarray(Image.open(path).convert("RGB").resize(SIZE, Image.BOX)).astype(np.int16)


def read(paths):
    with ProcessPoolExecutor(max_workers=4) as ex:
        return list(ex.map(load, paths, chunksize=16))


apart = lambda a, b: np.abs(a - b).max(-1)


def frames(d):
    n = len([f for f in os.listdir(d) if f.endswith(".png")])
    f = read([os.path.join(d, f"{i:06d}.png") for i in range(n)])
    # Fields of 160 x 135 px, 108 of them: the mean of each, against its middle value over nine pictures. A cut or a fade stays, and a fast
    # window is wider than it travels in four pictures; what is there and gone again in up to four stands out. The film's own fastest moves
    # bring up to 17 fields out, several pictures running; a screen without its windows 40 and more.
    m = np.stack([x.reshape(9, 15, 12, 20, 3).mean((1, 3, 4)) for x in f])
    off = [int((np.abs(m[i] - np.median(m[max(0, i - 4) : i + 5], 0)) > FIELD).sum()) for i in range(n)]
    for i, k in enumerate(off):
        alone = any(max(off[max(0, a - 1) : a] + off[b + 1 : b + 2] + [0]) * 3 < k for a, b in ((i, i), (i - 1, i), (i, i + 1)) if a >= 0 and b < n)
        if k >= 20 or (k >= 4 and alone):
            print(i)


def subs(centre, d, jobs_file, first):
    jobs = json.load(open(jobs_file))
    if not jobs:
        return
    need = sorted({j[0] - first + k for j in jobs for k in (-1, 0, 1)})
    n = len([f for f in os.listdir(centre) if f.endswith(".png")])
    need = [i for i in need if 0 <= i < n]
    c = dict(zip(need, read([os.path.join(centre, f"{i:06d}.png") for i in need])))
    s = read([os.path.join(d, f"{j:06d}.png") for j in range(len(jobs))])
    share, by = [], {}
    for j, (frame, _, _) in enumerate(jobs):
        i = frame - first
        near = np.min([apart(s[j], c[k]) for k in (i - 1, i, i + 1) if k in c], axis=0)
        share.append(float((near > FAR).mean()))
        by.setdefault(i, []).append(j)
    for i, group in by.items():
        for j in group:
            rest = [share[k] for k in group if k != j]
            if share[j] > 0.03 and share[j] > 3 * (np.median(rest) if rest else 0) + 0.01:
                print(j)


if __name__ == "__main__":
    if sys.argv[1] == "frames":
        frames(sys.argv[2])
    else:
        subs(sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5]))
