"""Geometry helpers: rounded rects, rotation, boolean ops (skia-pathops), SVG path output."""
import math
import pathops
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

K = 0.5522847498  # cubic circle constant


def rrect(x, y, w, h, r):
    """Rounded rect as pathops.Path (clockwise in SVG coords)."""
    r = min(r, w / 2, h / 2)
    p = pathops.Path()
    pen = p.getPen()
    c = r * (1 - K)
    pen.moveTo((x + r, y))
    pen.lineTo((x + w - r, y))
    pen.curveTo((x + w - c, y), (x + w, y + c), (x + w, y + r))
    pen.lineTo((x + w, y + h - r))
    pen.curveTo((x + w, y + h - c), (x + w - c, y + h), (x + w - r, y + h))
    pen.lineTo((x + r, y + h))
    pen.curveTo((x + c, y + h), (x, y + h - c), (x, y + h - r))
    pen.lineTo((x, y + r))
    pen.curveTo((x, y + c), (x + c, y), (x + r, y))
    pen.closePath()
    return p


def squircle(x, y, w, h, r):
    """Apple-style continuous-corner rounded rect (PaintCode iOS 7 construction)."""
    p = pathops.Path()
    pen = p.getPen()
    X0, Y0, X1, Y1 = x, y, x + w, y + h

    def tr(sx, sy, ox, oy):  # corner-local transform helper
        return lambda a, b: (ox + sx * a * r, oy + sy * b * r)

    # Each corner described in local units from the corner, going clockwise.
    seq = [
        (-1.52866471, 0, 'L'),
        ((-1.08849323, 0), (-0.86840689, 0.02104395), (-0.66993427, 0.06549600), 'C'),
        (-0.63149399, 0.07491100, 'L'),
        ((-0.37282392, 0.16905899), (-0.16905899, 0.37282392), (-0.07491100, 0.63149399), 'C'),
        (-0.06549600, 0.66993427, 'L'),
        ((-0.02104395, 0.86840689), (0, 1.08849323), (0, 1.52866471), 'C'),
    ]

    def corner(f):
        for s in seq:
            if s[-1] == 'L':
                pen.lineTo(f(s[0], s[1]))
            else:
                pen.curveTo(f(*s[0]), f(*s[1]), f(*s[2]))

    # local coords (a,b): a along incoming edge (negative = before corner), b along outgoing edge
    pen.moveTo((X0 + 1.52866471 * r, Y0))
    corner(lambda a, b: (X1 + a * r, Y0 + b * r))  # top-right
    corner(lambda a, b: (X1 - b * r, Y1 + a * r))  # bottom-right
    corner(lambda a, b: (X0 - a * r, Y1 - b * r))  # bottom-left
    corner(lambda a, b: (X0 + b * r, Y0 - a * r))  # top-left
    pen.closePath()
    return p


def transform(path, a, b, c, d, e, f):
    out = pathops.Path()
    path.draw(TransformPen(out.getPen(), (a, b, c, d, e, f)))
    return out


def rotate(path, deg, cx, cy):
    t = math.radians(deg)
    co, si = math.cos(t), math.sin(t)
    # x' = co*x - si*y + cx - co*cx + si*cy
    return transform(path, co, si, -si, co, cx - co * cx + si * cy, cy - si * cx - co * cy)


def translate(path, dx, dy):
    return transform(path, 1, 0, 0, 1, dx, dy)


def scale(path, s, cx=0, cy=0):
    return transform(path, s, 0, 0, s, cx - s * cx, cy - s * cy)


def union(*paths):
    return pathops.op(paths[0], paths[0], pathops.PathOp.UNION) if len(paths) == 1 else _fold(paths, pathops.PathOp.UNION)


def _fold(paths, op):
    acc = paths[0]
    for p in paths[1:]:
        acc = pathops.op(acc, p, op)
    return acc


def diff(a, *bs):
    acc = a
    for b in bs:
        acc = pathops.op(acc, b, pathops.PathOp.DIFFERENCE)
    return acc


def inter(a, b):
    return pathops.op(a, b, pathops.PathOp.INTERSECTION)


def offset_rrect(x, y, w, h, r, g):
    return rrect(x - g, y - g, w + 2 * g, h + 2 * g, r + g)


def d(path, prec=2):
    pen = SVGPathPen(None, ntos=lambda v: (f"{v:.{prec}f}").rstrip('0').rstrip('.'))
    path.draw(pen)
    return pen.getCommands()


def bounds(path):
    return path.bounds


def poly(points):
    p = pathops.Path()
    pen = p.getPen()
    pen.moveTo(points[0])
    for pt in points[1:]:
        pen.lineTo(pt)
    pen.closePath()
    return p
