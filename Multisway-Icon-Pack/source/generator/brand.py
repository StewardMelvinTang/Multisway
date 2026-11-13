"""Multisway brand geometry + palette. All mark geometry is generated here so every export shares one source."""
from geo import *

# ---------------------------------------------------------------- palette
P = {
    "ink-950": "#0A111E",
    "ink-900": "#101B2D",   # primary dark (wordmark on light, one-colour dark)
    "ink-800": "#1A2942",
    "ink-700": "#263856",
    "mist-50": "#F4F7FB",   # primary light (fixed pane, one-colour light)
    "mist-200": "#D3DCE8",
    "blue-300": "#8DB6FA",
    "blue-400": "#6A9BF2",  # brand accent (front window)
    "blue-500": "#4A7DE0",
    "blue-600": "#3D70D6",  # accent on light backgrounds (>=3:1 on white)
    "slate-400": "#8497B8",
    "slate-500": "#6C82A8",  # waiting window on dark
    "slate-700": "#44587C",  # waiting window on light
}


def mark_parts(fixed=(28, 48, 76, 160), front=(120, 72, 80, 136), r=16, gap=12, ang=15,
               back_lift=8, pivot_inset=(0, 4), center=(128, 128)):
    """Return (fixed, front, waiting) paths. The waiting window is the stack's back pane, swung `ang` degrees
    about the front pane's lower-right corner and cut back by `gap` around the front pane."""
    fx, fy, fw, fh = fixed
    sx, sy, sw, sh = front
    L = rrect(fx, fy, fw, fh, r)
    F = rrect(sx, sy, sw, sh, r)
    pv = (sx + sw - pivot_inset[0], sy + sh - pivot_inset[1])
    B = rotate(rrect(sx, sy - back_lift, sw, sh, r), ang, *pv)
    W = diff(B, offset_rrect(sx, sy, sw, sh, r, gap))
    allp = union(L, F, W)
    x0, y0, x1, y1 = allp.bounds
    if center:
        dx, dy = center[0] - (x0 + x1) / 2, center[1] - (y0 + y1) / 2
        L, F, W = translate(L, dx, dy), translate(F, dx, dy), translate(W, dx, dy)
    return L, F, W


MASTER = dict()                      # 256-unit master geometry
MASTER_PARTS = mark_parts()


def bbox(*paths):
    return union(*paths).bounds
