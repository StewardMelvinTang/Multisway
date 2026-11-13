"""macOS app icon artwork (1024 master + hand-tuned small cuts)."""
from brand import *

NS = ('xmlns="http://www.w3.org/2000/svg" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" '
      'xmlns:sodipodi="http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd"')

TILE = (100, 100, 824, 824, 185.4)       # Apple macOS icon grid body + corner radius
MARK_W = 584                              # mark width inside the 824 body
OPTICAL_LIFT = 8

DEFAULT_COLORS = dict(
    bg_top="#22344F", bg_bottom="#0B1322", glow=P["blue-400"],
    fixed_top="#FFFFFF", fixed_bottom=P["mist-200"],
    front_top=P["blue-300"], front_bottom=P["blue-500"],
    back_top=P["slate-400"], back_bottom="#4A5C82",
)


def layer(id_, label, body, extra=""):
    return f'<g id="{id_}" inkscape:groupmode="layer" inkscape:label="{label}"{extra}>\n{body}\n</g>'


def mark_transform(parts=None, mark_w=MARK_W, cx=512, cy=512 - OPTICAL_LIFT):
    parts = parts or MASTER_PARTS
    x0, y0, x1, y1 = bbox(*parts)
    s = mark_w / (x1 - x0)
    return s, f"translate({cx} {cy}) scale({s:.5f}) translate({-(x0 + x1) / 2:.3f} {-(y0 + y1) / 2:.3f})"


def appicon_master(colors=None, title="Multisway app icon", shadows=True, tile_shadow=True, named=True):
    c = dict(DEFAULT_COLORS, **(colors or {}))
    L, F, W = MASTER_PARTS
    s, tf = mark_transform()
    tx, ty, tw, th, tr = TILE
    tile = d(squircle(tx, ty, tw, th, tr))
    defs = f"""<defs>
  <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c['bg_top']}"/><stop offset="1" stop-color="{c['bg_bottom']}"/></linearGradient>
  <radialGradient id="glow" cx="0.62" cy="0.40" r="0.55"><stop offset="0" stop-color="{c['glow']}" stop-opacity="0.16"/><stop offset="1" stop-color="{c['glow']}" stop-opacity="0"/></radialGradient>
  <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.10"/><stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>
  <linearGradient id="fixed" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c['fixed_top']}"/><stop offset="1" stop-color="{c['fixed_bottom']}"/></linearGradient>
  <linearGradient id="front" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c['front_top']}"/><stop offset="1" stop-color="{c['front_bottom']}"/></linearGradient>
  <linearGradient id="back" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c['back_top']}"/><stop offset="1" stop-color="{c['back_bottom']}"/></linearGradient>
  <filter id="tileShadow" x="-20%" y="-20%" width="140%" height="150%"><feGaussianBlur in="SourceAlpha" stdDeviation="12"/><feOffset dy="12" result="b"/><feComponentTransfer><feFuncA type="linear" slope="0.32"/></feComponentTransfer><feMerge><feMergeNode/></feMerge></filter>
  <filter id="paneShadow" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="4.5"/></filter>
  <clipPath id="tileClip"><path d="{tile}"/></clipPath>
</defs>"""
    parts = []
    if tile_shadow:
        parts.append(layer("tile-shadow", "Tile shadow (macOS drop shadow)", f'<path d="{tile}" fill="#000" filter="url(#tileShadow)"/>'))
    parts.append(layer("background", "Background tile",
                       f'<path d="{tile}" fill="url(#bg)"/>\n<path d="{tile}" fill="url(#glow)"/>\n<path d="{tile}" fill="url(#sheen)"/>'))
    mark = []
    mark.append(layer("waiting-window", "Waiting window (stack, back)", f'<path d="{d(W)}" fill="url(#back)"/>'))
    if shadows:
        mark.append(layer("front-shadow", "Front window shadow",
                          f'<path d="{d(translate(F, 0, 3))}" fill="#03070D" opacity="0.55" filter="url(#paneShadow)"/>'))
    mark.append(layer("front-window", "Front window (stack, active)", f'<path d="{d(F)}" fill="url(#front)"/>'))
    if shadows:
        mark.append(layer("fixed-shadow", "Fixed pane shadow",
                          f'<path d="{d(translate(L, 0, 3))}" fill="#03070D" opacity="0.45" filter="url(#paneShadow)"/>'))
    mark.append(layer("fixed-pane", "Fixed pane (reference)", f'<path d="{d(L)}" fill="url(#fixed)"/>'))
    parts.append(f'<g id="mark" inkscape:label="Mark" transform="{tf}" clip-path="none">\n' + "\n".join(mark) + "\n</g>")
    return (f'<svg {NS} viewBox="0 0 1024 1024" width="1024" height="1024">\n<title>{title}</title>\n{defs}\n'
            + "\n".join(parts) + "\n</svg>\n")


# ------------------------------------------------------------------ small cuts (pixel-grid geometry)
SMALL = {
    32: dict(tile=(3, 3, 26, 26, 5.85), fixed=(7, 8, 5, 14), front=(14, 11, 7, 11), r=1.6, gap=1.5, ang=20,
             back_lift=1.5, pivot_inset=(0, 1), shadow=True),
    16: dict(tile=(1, 1, 14, 14, 3.15), fixed=(3, 4, 3, 8), front=(7, 6, 4, 6), r=0.9, gap=1.0, ang=22,
             back_lift=1.2, pivot_inset=(0, 0.5), shadow=False,
             # at 16 px the swung window is hand-placed as a leaning 1-2 px sliver instead of a rotated pane
             wedge=[(12, 4.0), (13.7, 4.6), (12.9, 10.0), (12, 10.0)]),
}


def small_parts(size):
    k = SMALL[size]
    return mark_parts(fixed=k["fixed"], front=k["front"], r=k["r"], gap=k["gap"], ang=k["ang"],
                      back_lift=k["back_lift"], pivot_inset=k["pivot_inset"], center=None)


def appicon_small(size, colors=None, title="Multisway app icon (small-size cut)"):
    c = dict(DEFAULT_COLORS, **(colors or {}))
    k = SMALL[size]
    L, F, W = small_parts(size)
    if "wedge" in k:
        W = poly(k["wedge"])
    tx, ty, tw, th, tr = k["tile"]
    tile = d(squircle(tx, ty, tw, th, tr), 3)
    sh = ""
    if k["shadow"]:
        sh = f'<path d="{d(translate(squircle(tx, ty, tw, th, tr), 0, 0.6), 3)}" fill="#000" opacity="0.28"/>\n'
    return f'''<svg {NS} viewBox="0 0 {size} {size}" width="{size}" height="{size}">
<title>{title}</title>
<defs>
  <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c['bg_top']}"/><stop offset="1" stop-color="{c['bg_bottom']}"/></linearGradient>
</defs>
{layer("tile-shadow", "Tile shadow", sh)}
{layer("background", "Background tile", f'<path d="{tile}" fill="url(#bg)"/>')}
{layer("waiting-window", "Waiting window", f'<path d="{d(W, 3)}" fill="{c['back_top']}"/>')}
{layer("front-window", "Front window", f'<path d="{d(F, 3)}" fill="{c['front_top'] if size <= 16 else P['blue-400']}"/>')}
{layer("fixed-pane", "Fixed pane", f'<path d="{d(L, 3)}" fill="{c['fixed_top']}"/>')}
</svg>
'''
