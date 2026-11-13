"""Menu bar template glyph: drawn for the menu bar in points (not a scaled app icon)."""
from brand import *

VARIANTS = {
    # name: canvas (w,h) in pt + geometry in pt
    "solid16": dict(canvas=(16, 16), fixed=(1.5, 2, 4, 12), front=(7, 4.5, 4.5, 9.5), r=1.25, gap=1.0, ang=18,
                    back_lift=1.0, pivot=(0, 0.5), style="solid"),
    "solid18": dict(canvas=(18, 16), fixed=(1.5, 2, 4.5, 12), front=(7.5, 4.5, 5, 9.5), r=1.25, gap=1.0, ang=18,
                    back_lift=1.0, pivot=(0, 0.5), style="solid"),
    "outline18": dict(canvas=(18, 16), fixed=(1.5, 2, 4.5, 12), front=(7.5, 4.5, 5, 9.5), r=1.5, gap=1.0, ang=18,
                      back_lift=1.0, pivot=(0, 0.5), style="outline", stroke=1.25),
    "mixed18": dict(canvas=(18, 16), fixed=(1.5, 2, 4.5, 12), front=(7.5, 4.5, 5, 9.5), r=1.5, gap=1.0, ang=18,
                    back_lift=1.0, pivot=(0, 0.5), style="mixed", stroke=1.25),
    # final, pixel-snapped drawings (no auto-centring): 2x on a 0.5 pt grid, 1x on a 1 pt grid
    "final2x": dict(canvas=(18, 16), fixed=(1.5, 2, 5, 12), front=(8, 4.5, 5.5, 9.5), r=1.6, gap=1.25, ang=18,
                    back_lift=1.2, pivot=(0, 0.5), style="solid", center=None),
    "final1x": dict(canvas=(18, 16), fixed=(2, 2, 5, 12), front=(8, 5, 5, 9), r=1.3, gap=1.0, ang=20,
                    back_lift=1.2, pivot=(0, 0.5), style="solid", center=None),
}


def glyph_path(v):
    k = VARIANTS[v]
    w, h = k["canvas"]
    L, F, W = mark_parts(fixed=k["fixed"], front=k["front"], r=k["r"], gap=k["gap"], ang=k["ang"],
                         back_lift=k["back_lift"], pivot_inset=k["pivot"], center=k.get("center", (w / 2, h / 2)))
    if k["style"] == "solid":
        return union(L, F, W)
    s = k["stroke"]

    def ring(p, rect, r):
        x, y, ww, hh = rect
        return diff(p, rrect(x + s, y + s, ww - 2 * s, hh - 2 * s, max(r - s, 0.3)))
    # recompute rect positions after centring: use bounds of each part
    def rect_of(p):
        x0, y0, x1, y1 = p.bounds
        return (x0, y0, x1 - x0, y1 - y0)
    if k["style"] == "outline":
        return union(ring(L, rect_of(L), k["r"]), ring(F, rect_of(F), k["r"]), W)
    # mixed: fixed pane outlined (the quiet reference), front window solid (the active one)
    return union(ring(L, rect_of(L), k["r"]), F, W)


def glyph_svg(v, title="Multisway"):
    w, h = VARIANTS[v]["canvas"]
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}">'
            f'<title>{title}</title><path fill="#000000" d="{d(glyph_path(v), 3)}"/></svg>\n')
