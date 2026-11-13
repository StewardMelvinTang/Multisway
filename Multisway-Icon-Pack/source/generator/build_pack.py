"""Build the Multisway icon pack. Usage: python build_pack.py <pack-dir>"""
import json, os, subprocess, sys, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from appicon import *
from menubar import VARIANTS as MB, glyph_path, glyph_svg
import cairosvg
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
PACK = os.path.abspath(sys.argv[1])
RENDER = "/Users/melvin/.claude/skills/logo-design/scripts/render_png.py"
SRGB = open("/System/Library/ColorSync/Profiles/sRGB Profile.icc", "rb").read()

DEFAULT_COLORS.update(fixed_top="#F1F5FA", fixed_bottom="#C2CDDC")
SMALL_WAIT = "#8497B8"


def p(*a):
    path = os.path.join(PACK, *a)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    return path


def write(path, text):
    with open(path, "w") as f:
        f.write(text)
    return path


def srgb_png(src_img, out):
    im = src_img.convert("RGBA")
    im.save(out, icc_profile=SRGB, optimize=True)
    return out


def cairo_png(svg_text, out, w, h):
    tmp = out + ".tmp.png"
    cairosvg.svg2png(bytestring=svg_text.encode(), write_to=tmp, output_width=w, output_height=h)
    srgb_png(Image.open(tmp), out)
    os.remove(tmp)


def chrome_png(svg_path, out, w, h=None):
    h = h or w
    tmp = out + ".tmp.png"
    subprocess.run(["python3", RENDER, svg_path, "-o", tmp, "--width", str(w), "--height", str(h), "--backend", "chrome"],
                   check=True, capture_output=True)
    srgb_png(Image.open(tmp), out)
    os.remove(tmp)


# ============================================================== mark (no tile)
L, F, W = MASTER_PARTS
MARK_COLORWAYS = {
    "color":        dict(fixed=P["ink-900"], front=P["blue-600"], wait=P["slate-700"], label="Full colour, for light backgrounds"),
    "color-on-dark": dict(fixed=P["mist-50"], front=P["blue-400"], wait=P["slate-500"], label="Full colour, for dark backgrounds"),
    "mono-dark":    dict(fixed=P["ink-900"], front=P["ink-900"], wait=P["ink-900"], label="One colour, dark (ink)"),
    "mono-light":   dict(fixed="#FFFFFF", front="#FFFFFF", wait="#FFFFFF", label="One colour, light (white)"),
}
MX0, MY0, MX1, MY1 = bbox(L, F, W)
PAD = 12
VB = (MX0 - PAD, MY0 - PAD, MX1 - MX0 + 2 * PAD, MY1 - MY0 + 2 * PAD)


def mark_svg(cw, named=False, title="Multisway"):
    c = MARK_COLORWAYS[cw]
    vb = " ".join(f"{v:.2f}" for v in VB)
    if c["fixed"] == c["front"] == c["wait"]:
        body = f'<path fill="{c["fixed"]}" d="{d(union(L, F, W))}"/>'
    else:
        g = (lambda id_, lab, inner: f'<g id="{id_}" inkscape:label="{lab}">{inner}</g>') if named else (lambda id_, lab, inner: f'<g id="{id_}">{inner}</g>')
        body = "\n".join([
            g("waiting-window", "Waiting window", f'<path fill="{c["wait"]}" d="{d(W)}"/>'),
            g("front-window", "Front window", f'<path fill="{c["front"]}" d="{d(F)}"/>'),
            g("fixed-pane", "Fixed pane", f'<path fill="{c["fixed"]}" d="{d(L)}"/>'),
        ])
    ns = NS if named else 'xmlns="http://www.w3.org/2000/svg"'
    return (f'<svg {ns} viewBox="{vb}" width="{VB[2]:.0f}" height="{VB[3]:.0f}">\n<title>{title}</title>\n{body}\n</svg>\n')


# ============================================================== wordmark (Inter Display SemiBold, outlined)
def wordmark_paths():
    import uharfbuzz as hb
    from fontTools.ttLib import TTFont
    from fontTools.pens.svgPathPen import SVGPathPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.pens.recordingPen import RecordingPen
    fpath = os.path.join(HERE, "fonts", "Inter-Display-600.ttf")
    font_tt = TTFont(fpath)
    blob = hb.Blob.from_file_path(fpath)
    font = hb.Font(hb.Face(blob))
    buf = hb.Buffer(); buf.add_str("Multisway"); buf.guess_segment_properties()
    hb.shape(font, buf, {"kern": True, "liga": True})
    gs = font_tt.getGlyphSet(); order = font_tt.getGlyphOrder(); upm = font_tt["head"].unitsPerEm
    cap = font_tt["OS/2"].sCapHeight
    track = -0.01 * upm
    # union all glyphs into one pathops path (removes overlaps -> clean outlines)
    acc = None; x = 0
    for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
        gp = pathops.Path()
        gs[order[info.codepoint]].draw(TransformPen(gp.getPen(glyphSet=gs), (1, 0, 0, -1, x + pos.x_offset, 0)))
        acc = gp if acc is None else pathops.op(acc, gp, pathops.PathOp.UNION)
        x += pos.x_advance + track
    return acc, cap, upm


WM, CAP, UPM = wordmark_paths()


def lockup_svg(cw, title="Multisway"):
    c = MARK_COLORWAYS[cw]
    word = {"color": P["ink-900"], "color-on-dark": P["mist-50"], "mono-dark": P["ink-900"], "mono-light": "#FFFFFF"}[cw]
    mark_h = MY1 - MY0                       # 160 units
    cap_h = 0.56 * mark_h                    # cap height relative to mark
    s = cap_h / CAP
    gap = 0.66 * (L.bounds[2] - L.bounds[0])  # mark-to-word gap = 2/3 of the fixed-pane width
    wx0, wy0, wx1, wy1 = WM.bounds
    tx = MX1 + gap - wx0 * s
    cy = (MY0 + MY1) / 2
    ty = cy + cap_h / 2                      # baseline so caps are centred on the mark
    wp = transform(WM, s, 0, 0, s, tx, ty)
    bx1 = wp.bounds[2]
    vb = (MX0 - PAD, MY0 - PAD, bx1 - MX0 + 2 * PAD, MY1 - MY0 + 2 * PAD)
    if c["fixed"] == c["front"] == c["wait"]:
        mark = f'<path fill="{c["fixed"]}" d="{d(union(L, F, W))}"/>'
    else:
        mark = (f'<path id="waiting-window" fill="{c["wait"]}" d="{d(W)}"/>\n'
                f'<path id="front-window" fill="{c["front"]}" d="{d(F)}"/>\n<path id="fixed-pane" fill="{c["fixed"]}" d="{d(L)}"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{" ".join(f"{v:.2f}" for v in vb)}" '
            f'width="{vb[2]:.0f}" height="{vb[3]:.0f}">\n<title>{title}</title>\n<g id="mark">\n{mark}\n</g>\n'
            f'<g id="wordmark"><path fill="{word}" d="{d(wp)}"/></g>\n</svg>\n'), vb


# ============================================================== favicon geometry (full-bleed tile, pixel grid)
FAV = {
    32: dict(tile=(0, 0, 32, 32, 7.2), fixed=(6, 6, 6, 20), front=(14, 10, 8, 16), r=1.8, gap=1.6, ang=20,
             back_lift=1.8, pivot_inset=(0, 1)),
    16: dict(tile=(0, 0, 16, 16, 3.6), fixed=(2, 3, 4, 10), front=(7, 5, 4, 8), r=1.0, gap=1.0, ang=22,
             back_lift=1.2, pivot_inset=(0, 0.5), wedge=[(12, 3.0), (13.9, 3.8), (13.0, 9.5), (12, 9.5)]),
}


def favicon_svg(size, title="Multisway"):
    k = FAV[size]
    Lf, Ff, Wf = mark_parts(fixed=k["fixed"], front=k["front"], r=k["r"], gap=k["gap"], ang=k["ang"],
                            back_lift=k["back_lift"], pivot_inset=k["pivot_inset"], center=None)
    if "wedge" in k:
        Wf = poly(k["wedge"])
    tx, ty, tw, th, tr = k["tile"]
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">
<title>{title}</title>
<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{DEFAULT_COLORS['bg_top']}"/><stop offset="1" stop-color="{DEFAULT_COLORS['bg_bottom']}"/></linearGradient></defs>
<path fill="url(#bg)" d="{d(rrect(tx, ty, tw, th, tr), 3)}"/>
<path fill="{SMALL_WAIT}" d="{d(Wf, 3)}"/>
<path fill="{P['blue-400']}" d="{d(Ff, 3)}"/>
<path fill="{P['mist-50']}" d="{d(Lf, 3)}"/>
</svg>
'''


# ============================================================== UI glyphs (custom, template)
def ui_glyphs():
    s = 1.25  # stroke, matches SF Symbols regular in 16 pt controls

    def ring(x, y, w, h, r):
        return diff(rrect(x, y, w, h, r), rrect(x + s, y + s, w - 2 * s, h - 2 * s, max(r - s, 0.4)))
    out = {}
    # stack switching: front window + the waiting window swinging in behind it (brand-derived)
    fx, fy, fw, fh = 2, 3.5, 9, 10.5
    Bk = rotate(rrect(fx, fy - 1.3, fw, fh, 2.0), 18, fx + fw, fy + fh - 0.5)
    wait = diff(Bk, offset_rrect(fx, fy, fw, fh, 2.0, 1.1))
    out["ms.stack.switch"] = union(ring(fx, fy, fw, fh, 2.0), wait)
    out["ms.stack.switch.fill"] = union(rrect(fx, fy, fw, fh, 2.0), wait)
    # linked resize: two zones sharing one boundary, with the grip that appears while dragging
    out["ms.zones.linked"] = union(ring(1, 3, 5.75, 10, 1.6), ring(9.25, 3, 5.75, 10, 1.6), rrect(7.25, 4.5, 1.5, 7, 0.75))
    out["ms.zones.linked.fill"] = union(rrect(1, 3, 5.75, 10, 1.6), rrect(9.25, 3, 5.75, 10, 1.6), rrect(7.25, 4.5, 1.5, 7, 0.75))
    return out


# ============================================================== build
def build():
    os.makedirs(PACK, exist_ok=True)

    # ---------------- source/
    write(p("source", "Multisway-AppIcon-master.svg"), appicon_master(title="Multisway app icon — editable master"))
    port = appicon_master(title="Multisway app icon — portable (no filters)", shadows=False, tile_shadow=False)
    port = port.replace(' xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" xmlns:sodipodi="http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd"', "")
    import re
    port = re.sub(r' inkscape:[a-z]+="[^"]*"', "", port)
    port = re.sub(r'\s*<filter id="[^"]+".*?</filter>', "", port, flags=re.S)
    port = port.replace(' clip-path="none"', "")
    write(p("source", "Multisway-AppIcon-portable.svg"), port)
    for sz in (32, 16):
        write(p("source", f"Multisway-AppIcon-small-{sz}px.svg"),
              appicon_small(sz, colors=dict(back_top=SMALL_WAIT)))
    write(p("source", "Multisway-mark-master.svg"), mark_svg("color", named=True, title="Multisway mark — editable master"))
    for cw in MARK_COLORWAYS:
        write(p("source", "mark", f"multisway-mark-{cw}.svg"), mark_svg(cw))
    lock_vb = None
    for cw in MARK_COLORWAYS:
        svg, lock_vb = lockup_svg(cw)
        write(p("source", "lockup", f"multisway-lockup-{cw}.svg"), svg)
    write(p("source", "Multisway-MenuBarIcon.svg"), glyph_svg("final2x", title="Multisway menu bar glyph (template, 18x16 pt)"))
    write(p("source", "Multisway-MenuBarIcon-1x.svg"), glyph_svg("final1x", title="Multisway menu bar glyph, 1x pixel-tuned (18x16 pt)"))
    for sz in (32, 16):
        write(p("source", f"favicon-{sz}px.svg"), favicon_svg(sz))
    shutil.copy(os.path.join(HERE, "fonts", "OFL.txt"), p("source", "fonts", "Inter-OFL.txt"))

    # ---------------- macOS app icon
    ais = p("macOS", "Assets.xcassets", "AppIcon.appiconset", "x")[:-2]
    master_svg = p("source", "Multisway-AppIcon-master.svg")
    small = {16: p("source", "Multisway-AppIcon-small-16px.svg"), 32: p("source", "Multisway-AppIcon-small-32px.svg")}
    px_files = {}
    for px in (1024, 512, 256, 128, 64):
        out = os.path.join(ais, f"_{px}.png")
        chrome_png(master_svg, out, px)
        px_files[px] = out
    for px in (32, 16):
        out = os.path.join(ais, f"_{px}.png")
        cairo_png(open(small[px]).read(), out, px, px)
        px_files[px] = out
    images = []
    for pt in (16, 32, 128, 256, 512):
        for sc in (1, 2):
            name = f"icon_{pt}x{pt}{'@2x' if sc == 2 else ''}.png"
            shutil.copy(px_files[pt * sc], os.path.join(ais, name))
            images.append({"filename": name, "idiom": "mac", "scale": f"{sc}x", "size": f"{pt}x{pt}"})
    shutil.copy(px_files[1024], p("macOS", "AppIcon-1024-flattened.png"))
    for f in os.listdir(ais):
        if f.startswith("_"):
            os.remove(os.path.join(ais, f))
    write(os.path.join(ais, "Contents.json"), json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    write(p("macOS", "Assets.xcassets", "Contents.json"), json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")

    # ---------------- menu bar template glyph
    mbs = p("macOS", "Assets.xcassets", "MenuBarIcon.imageset", "x")[:-2]
    w, h = MB["final2x"]["canvas"]
    cairo_png(glyph_svg("final1x"), os.path.join(mbs, "MenuBarIcon.png"), w, h)
    cairo_png(glyph_svg("final2x"), os.path.join(mbs, "MenuBarIcon@2x.png"), w * 2, h * 2)
    write(os.path.join(mbs, "Contents.json"), json.dumps({
        "images": [{"filename": "MenuBarIcon.png", "idiom": "universal", "scale": "1x"},
                   {"filename": "MenuBarIcon@2x.png", "idiom": "universal", "scale": "2x"}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"template-rendering-intent": "template"}}, indent=2) + "\n")

    # ---------------- Icon Composer
    ic = p("icon-composer", "Multisway.icon", "Assets", "x")[:-2]
    s, tf = mark_transform(mark_w=690, cy=512)
    layers = {"fixed-pane": (L, "#EEF2F8"), "front-window": (F, P["blue-400"]), "waiting-window": (W, P["slate-500"])}
    for name, (geom, col) in layers.items():
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">'
               f'<title>Multisway — {name}</title><g transform="{tf}"><path fill="{col}" d="{d(geom)}"/></g></svg>\n')
        write(os.path.join(ic, f"{name}.svg"), svg)
        write(p("icon-composer", "layers", f"{name}.svg"), svg)
        cairo_png(svg, p("icon-composer", "layers", f"{name}.png"), 1024, 1024)
    bg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024"><title>Multisway — background</title>'
          f'<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{DEFAULT_COLORS["bg_top"]}"/>'
          f'<stop offset="1" stop-color="{DEFAULT_COLORS["bg_bottom"]}"/></linearGradient></defs><rect width="1024" height="1024" fill="url(#bg)"/></svg>\n')
    write(p("icon-composer", "layers", "background.svg"), bg)
    cairo_png(bg, p("icon-composer", "layers", "background.png"), 1024, 1024)

    def srgb(hexc):
        r, g, b = (int(hexc[i:i + 2], 16) / 255 for i in (1, 3, 5))
        return f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"
    icon_json = {
        # no top-level "fill": when present, ictool/Icon Composer ignore the dark specialization (verified with ictool)
        "fill-specializations": [
            {"value": {"linear-gradient": [srgb(DEFAULT_COLORS["bg_top"]), srgb(DEFAULT_COLORS["bg_bottom"])]}},
            {"appearance": "dark", "value": {"linear-gradient": [srgb("#18243A"), srgb("#05080F")]}},
        ],
        "groups": [
            {"name": "Foreground", "layers": [
                {"image-name": "front-window.svg", "name": "front-window"},
                {"image-name": "fixed-pane.svg", "name": "fixed-pane"}],
             "shadow": {"kind": "neutral", "opacity": 0.5}, "translucency": {"enabled": True, "value": 0.25}, "specular": True},
            {"name": "Stack", "layers": [{"image-name": "waiting-window.svg", "name": "waiting-window"}],
             "shadow": {"kind": "neutral", "opacity": 0.5}, "translucency": {"enabled": True, "value": 0.15}},
        ],
        "supported-platforms": {"squares": ["macOS"]},
    }
    write(p("icon-composer", "Multisway.icon", "icon.json"), json.dumps(icon_json, indent=2) + "\n")
    ict = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
    for r in ("Default", "Dark", "ClearLight", "ClearDark", "TintedLight", "TintedDark"):
        out = p("icon-composer", "previews", f"Multisway-{r}.png")
        subprocess.run([ict, p("icon-composer", "Multisway.icon"), "--export-image", "--output-file", out, "--platform", "macOS",
                        "--rendition", r, "--width", "1024", "--height", "1024", "--scale", "1"], check=True, capture_output=True)

    # ---------------- web
    for cw in MARK_COLORWAYS:
        src = p("source", "mark", f"multisway-mark-{cw}.svg")
        shutil.copy(src, p("web", "mark", f"multisway-mark-{cw}.svg"))
        for wpx in (256, 512, 1024):
            hpx = round(wpx * VB[3] / VB[2])
            cairo_png(open(src).read(), p("web", "mark", f"multisway-mark-{cw}-{wpx}w.png"), wpx, hpx)
        src = p("source", "lockup", f"multisway-lockup-{cw}.svg")
        shutil.copy(src, p("web", "lockup", f"multisway-lockup-{cw}.svg"))
        for wpx in (600, 1200, 2400):
            hpx = round(wpx * lock_vb[3] / lock_vb[2])
            cairo_png(open(src).read(), p("web", "lockup", f"multisway-lockup-{cw}-{wpx}w.png"), wpx, hpx)
    fav = p("web", "favicon", "x")[:-2]
    shutil.copy(p("source", "favicon-32px.svg"), os.path.join(fav, "favicon.svg"))
    cairo_png(favicon_svg(16), os.path.join(fav, "favicon-16.png"), 16, 16)
    cairo_png(favicon_svg(32), os.path.join(fav, "favicon-32.png"), 32, 32)
    cairo_png(favicon_svg(32), os.path.join(fav, "favicon-48.png"), 48, 48)
    ico_imgs = [Image.open(os.path.join(fav, f"favicon-{s_}.png")) for s_ in (16, 32, 48)]
    ico_imgs[2].save(os.path.join(fav, "favicon.ico"), sizes=[(16, 16), (32, 32), (48, 48)], append_images=ico_imgs[:2])
    # full-bleed tiles for touch / PWA (iOS + Android apply their own masks)
    def bleed(size, mark_frac):
        s2, tf2 = mark_transform(mark_w=size * mark_frac, cx=size / 2, cy=size / 2)
        tf2 = tf2  # mark coords already centred
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}"><defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
                f'<stop offset="0" stop-color="{DEFAULT_COLORS["bg_top"]}"/><stop offset="1" stop-color="{DEFAULT_COLORS["bg_bottom"]}"/></linearGradient></defs>'
                f'<rect width="{size}" height="{size}" fill="url(#bg)"/><g transform="{tf2}"><path fill="{P["slate-500"]}" d="{d(W)}"/>'
                f'<path fill="{P["blue-400"]}" d="{d(F)}"/><path fill="{P["mist-50"]}" d="{d(L)}"/></g></svg>')
    cairo_png(bleed(180, 0.66), os.path.join(fav, "apple-touch-icon.png"), 180, 180)
    cairo_png(bleed(512, 0.66), os.path.join(fav, "icon-512.png"), 512, 512)
    cairo_png(bleed(512, 0.66), os.path.join(fav, "icon-192.png"), 192, 192)
    cairo_png(bleed(512, 0.52), os.path.join(fav, "icon-maskable-512.png"), 512, 512)
    write(os.path.join(fav, "site.webmanifest"), json.dumps({
        "name": "Multisway", "short_name": "Multisway", "theme_color": P["ink-900"], "background_color": P["ink-900"],
        "icons": [{"src": "/icon-192.png", "sizes": "192x192", "type": "image/png"},
                  {"src": "/icon-512.png", "sizes": "512x512", "type": "image/png"},
                  {"src": "/icon-maskable-512.png", "sizes": "512x512", "type": "image/png", "purpose": "maskable"}]}, indent=2) + "\n")
    write(os.path.join(fav, "head-snippet.html"), """<link rel="icon" href="/favicon.ico" sizes="48x48">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="icon" href="/favicon-32.png" type="image/png" sizes="32x32">
<link rel="icon" href="/favicon-16.png" type="image/png" sizes="16x16">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="manifest" href="/site.webmanifest">
<meta name="theme-color" content="#101B2D">
""")

    # ---------------- ui glyphs
    for name, path in ui_glyphs().items():
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="16" height="16"><title>{name}</title>'
               f'<path fill="#000000" d="{d(path, 3)}"/></svg>\n')
        write(p("ui", "custom", f"{name}.svg"), svg)
        iset = p("ui", "Symbols.xcassets", f"{name}.imageset", "x")[:-2]
        cairo_png(svg, os.path.join(iset, f"{name}.png"), 16, 16)
        cairo_png(svg, os.path.join(iset, f"{name}@2x.png"), 32, 32)
        shutil.copy(os.path.join(iset, f"{name}.png"), p("ui", "custom", f"{name}.png"))
        shutil.copy(os.path.join(iset, f"{name}@2x.png"), p("ui", "custom", f"{name}@2x.png"))
        write(os.path.join(iset, "Contents.json"), json.dumps({
            "images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "1x"},
                       {"filename": f"{name}@2x.png", "idiom": "universal", "scale": "2x"}],
            "info": {"author": "xcode", "version": 1}, "properties": {"template-rendering-intent": "template"}}, indent=2) + "\n")
    write(p("ui", "Symbols.xcassets", "Contents.json"), json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    print("built", PACK)


if __name__ == "__main__":
    build()
