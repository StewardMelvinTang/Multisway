#!/usr/bin/env python3
"""A placeholder world for the studio cut, pasted together from the first look-dev renders.

    python3 scripts/make-studio-placeholder-world.py <lookdev final dir> [out dir]

<lookdev final dir> holds macbook_front/2160/ and studio_front/2160/, each with beauty.png,
matte_<screen>.png, glare_<screen>_linear.png and quad.json. The out dir defaults to
public/studio/plates/ (next to this script's project).

It writes world.json in the schema of src/studio/world.ts and these plates:
  world.png          the whole world at 1 px/mm: the fill colour with both renders pasted in
  studio.png         the Studio Display region at the render's own density (about 3 px/mm)
  macbook.png        the MacBook region at the render's own density (about 4.9 px/mm)
  glare-<screen>.png each screen's glare, cropped to the screen
Every plate has the lit screen cut out (alpha = 1 - matte); the regional plates have a feathered
outer edge. The two renders come from different cameras, so the paste edges show: that is expected,
the real world render replaces all of this.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

FILL = "#E7E5E6"
WORLD = (3400.0, 1500.0)  # mm
FLOOR = 960.0  # mm from the top: where both devices stand
MACBOOK_LEFT = 300.0  # mm: the MacBook's left edge
GAP = 250.0  # mm between the devices
SCREEN_MM = {"macbook": 300.0, "studio": 597.0}  # screen widths
MARGIN_PX = 150  # source pixels kept round each device in its regional plate
FEATHER_PX = 90  # feathered outer edge of a regional plate, source pixels
WORLD_PPM = 1.0  # px per mm of the whole-world plate


def device_box(beauty: np.ndarray) -> tuple[int, int, int, int]:
    """The device's bounding box in source pixels: where the image has edges (Sobel > 40)."""
    from scipy import ndimage

    a = beauty.astype(np.float64).mean(axis=2)
    g = np.hypot(ndimage.sobel(a, 0), ndimage.sobel(a, 1))
    m = g > 40
    cols = np.nonzero(m.sum(0) > 2)[0]
    rows = np.nonzero(m.sum(1) > 2)[0]
    return int(cols[0]), int(rows[0]), int(cols[-1]) + 1, int(rows[-1]) + 1


def load(lookdev: str, pose: str, screen: str):
    d = os.path.join(lookdev, pose, "2160")
    beauty = np.array(Image.open(os.path.join(d, "beauty.png")).convert("RGB"))
    matte = np.array(Image.open(os.path.join(d, f"matte_{screen}.png"))).astype(np.float64) / 65535.0
    glare = np.array(Image.open(os.path.join(d, f"glare_{screen}_linear.png")).convert("RGB"))
    quad = json.load(open(os.path.join(d, "quad.json")))["screens"][screen]
    return beauty, matte, glare, quad


def feather_mask(h: int, w: int, f: int) -> np.ndarray:
    """1 inside, falling smoothly to 0 at the outer edge over f pixels."""
    y = np.minimum(np.arange(h), np.arange(h)[::-1])[:, None]
    x = np.minimum(np.arange(w), np.arange(w)[::-1])[None, :]
    d = np.minimum(x, y).astype(np.float64) / f
    d = np.clip(d, 0, 1)
    return d * d * (3 - 2 * d)


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    lookdev = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "public", "studio", "plates")
    os.makedirs(out, exist_ok=True)

    devices = {}
    for screen, pose in (("macbook", "macbook_front"), ("studio", "studio_front")):
        beauty, matte, glare, quad = load(lookdev, pose, screen)
        (x0, y0), (x1, _), (_, y1) = quad["corners"][0], quad["corners"][1], quad["corners"][2]
        ppm = (x1 - x0) / SCREEN_MM[screen]
        box = device_box(beauty)
        devices[screen] = dict(beauty=beauty, matte=matte, glare=glare, quad=quad, ppm=ppm, box=box, scr=(x0, y0, x1, y1))

    # Place the devices: both stand on the floor line, the MacBook on the left, the gap between them.
    m, s = devices["macbook"], devices["studio"]
    m_w = (m["box"][2] - m["box"][0]) / m["ppm"]
    left = {"macbook": MACBOOK_LEFT, "studio": MACBOOK_LEFT + m_w + GAP}
    for name, dv in devices.items():
        bx0, _, _, by1 = dv["box"]
        # world mm of source pixel (0, 0)
        dv["origin"] = (left[name] - bx0 / dv["ppm"], FLOOR - by1 / dv["ppm"])

    def to_world(dv, px, py):
        return dv["origin"][0] + px / dv["ppm"], dv["origin"][1] + py / dv["ppm"]

    fill = tuple(int(FILL[i : i + 2], 16) for i in (1, 3, 5))
    world_px = (round(WORLD[0] * WORLD_PPM), round(WORLD[1] * WORLD_PPM))
    world_rgb = np.zeros((world_px[1], world_px[0], 3), np.float64)
    world_rgb[:] = fill
    world_alpha = np.ones((world_px[1], world_px[0]), np.float64)

    plates = []
    glares = []
    screens = []
    device_list = []
    # Draw order: the Studio Display first, the MacBook (the most detailed plate) last.
    for name in ("studio", "macbook"):
        dv = devices[name]
        H, W = dv["beauty"].shape[:2]
        bx0, by0, bx1, by1 = dv["box"]
        cx0, cy0 = max(0, bx0 - MARGIN_PX), max(0, by0 - MARGIN_PX)
        cx1, cy1 = min(W, bx1 + MARGIN_PX), min(H, by1 + MARGIN_PX)
        rgb = dv["beauty"][cy0:cy1, cx0:cx1].astype(np.float64)
        screen_alpha = 1.0 - dv["matte"][cy0:cy1, cx0:cx1]
        edge = feather_mask(cy1 - cy0, cx1 - cx0, FEATHER_PX)
        # The regional plate: opaque studio round the device, feathered at the edge, the screen cut out.
        # Where the feather is partly transparent the world plate below shows through.
        alpha = np.minimum(edge, screen_alpha)
        rgba = np.dstack([rgb, alpha * 255]).round().clip(0, 255).astype(np.uint8)
        fname = f"{name}.png"
        Image.fromarray(rgba, "RGBA").save(os.path.join(out, fname), optimize=True)
        wx0, wy0 = to_world(dv, cx0, cy0)
        wx1, wy1 = to_world(dv, cx1, cy1)
        plates.append(dict(file=fname, rect=dict(x=wx0, y=wy0, w=wx1 - wx0, h=wy1 - wy0), px=dict(w=cx1 - cx0, h=cy1 - cy0)))

        # Paste into the world plate at 1 px/mm: resample the crop, its edge feather and screen alpha.
        tw = round((wx1 - wx0) * WORLD_PPM)
        th = round((wy1 - wy0) * WORLD_PPM)
        ox = round(wx0 * WORLD_PPM)
        oy = round(wy0 * WORLD_PPM)
        small = np.array(Image.fromarray(rgb.round().astype(np.uint8)).resize((tw, th), Image.LANCZOS)).astype(np.float64)
        e_small = np.array(Image.fromarray((edge * 255).astype(np.uint8)).resize((tw, th), Image.BILINEAR)).astype(np.float64) / 255
        a_small = np.array(Image.fromarray((screen_alpha * 255).round().astype(np.uint8)).resize((tw, th), Image.BILINEAR)).astype(np.float64) / 255
        sl = (slice(oy, oy + th), slice(ox, ox + tw))
        world_rgb[sl] = world_rgb[sl] * (1 - e_small[..., None]) + small * e_small[..., None]
        world_alpha[sl] = np.minimum(world_alpha[sl], 1 - e_small * (1 - a_small))

        # The screen, in world millimetres.
        sx0, sy0, sx1, sy1 = dv["scr"]
        wsx0, wsy0 = to_world(dv, sx0, sy0)
        wsx1, wsy1 = to_world(dv, sx1, sy1)
        q = dv["quad"]
        desk_w, desk_h = q["interface"]
        mm_per_unit = (wsx1 - wsx0) / desk_w
        radius_units = min(q["active_corner_radius_units"].values())
        scr = dict(id=name, rect=dict(x=wsx0, y=wsy0, w=wsx1 - wsx0, h=wsy1 - wsy0), desk=dict(w=desk_w, h=desk_h), radius=radius_units * mm_per_unit)
        if "notch_units" in q:
            n = q["notch_units"]
            scr["notch"] = dict(w=n["width"] * mm_per_unit, h=n["height"] * mm_per_unit, radius=n["bottom_corner_radius"] * mm_per_unit)
        screens.append(scr)

        # The glare, cropped to the screen.
        gx0, gy0, gx1, gy1 = int(np.floor(sx0)), int(np.floor(sy0)), int(np.ceil(sx1)), int(np.ceil(sy1))
        g = dv["glare"][gy0:gy1, gx0:gx1]
        gname = f"glare-{name}.png"
        Image.fromarray(g, "RGB").save(os.path.join(out, gname), optimize=True)
        ggx0, ggy0 = to_world(dv, gx0, gy0)
        ggx1, ggy1 = to_world(dv, gx1, gy1)
        glares.append(dict(screen=name, file=gname, rect=dict(x=ggx0, y=ggy0, w=ggx1 - ggx0, h=ggy1 - ggy0), px=dict(w=gx1 - gx0, h=gy1 - gy0)))

        dbx0, dby0 = to_world(dv, bx0, by0)
        dbx1, dby1 = to_world(dv, bx1, by1)
        device_list.append(dict(id=name, bounds=dict(x=dbx0, y=dby0, w=dbx1 - dbx0, h=dby1 - dby0)))

    world_rgba = np.dstack([world_rgb, world_alpha * 255]).round().clip(0, 255).astype(np.uint8)
    Image.fromarray(world_rgba, "RGBA").save(os.path.join(out, "world.png"), optimize=True)

    r = lambda v: round(v, 3)
    rect = lambda d: {k: r(v) for k, v in d.items()}
    doc = dict(
        version=1,
        unit="mm",
        size=dict(w=WORLD[0], h=WORLD[1]),
        fill=FILL,
        screens=[dict(s, rect=rect(s["rect"]), radius=r(s["radius"]), **({"notch": rect(s["notch"])} if "notch" in s else {})) for s in sorted(screens, key=lambda s: s["id"] != "macbook")],
        plates=[dict(file="world.png", rect=dict(x=0, y=0, w=WORLD[0], h=WORLD[1]), px=dict(w=world_px[0], h=world_px[1]))] + [dict(p, rect=rect(p["rect"])) for p in plates],
        glare=[dict(g, rect=rect(g["rect"])) for g in glares],
        devices=[dict(d, bounds=rect(d["bounds"])) for d in sorted(device_list, key=lambda d: d["id"] != "macbook")],
        note="Placeholder pasted from the round-1 look-dev renders (scripts/make-studio-placeholder-world.py).",
    )
    with open(os.path.join(out, "world.json"), "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")
    print(json.dumps({k: doc[k] for k in ("screens", "devices")}, indent=1))


if __name__ == "__main__":
    main()
