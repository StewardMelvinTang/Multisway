"""Verify the Multisway icon pack. Usage: verify.py <pack> <report.txt>"""
import io, json, os, re, subprocess, sys, tempfile
import xml.etree.ElementTree as ET
from PIL import Image, ImageCms
import cairosvg

PACK = os.path.abspath(sys.argv[1])
REPORT = sys.argv[2]
lines, fails = [], []


def ok(msg):
    lines.append("PASS  " + msg)


def bad(msg):
    lines.append("FAIL  " + msg)
    fails.append(msg)


def rel(p):
    return os.path.relpath(p, PACK)


def icc_desc(im):
    icc = im.info.get("icc_profile")
    if not icc:
        return None
    return ImageCms.getProfileDescription(ImageCms.ImageCmsProfile(io.BytesIO(icc))).strip()


def check_set(setdir, expect_template, expect_sizes=None):
    cj = json.load(open(os.path.join(setdir, "Contents.json")))
    files_on_disk = {f for f in os.listdir(setdir) if f != "Contents.json" and not f.startswith(".")}
    referenced = set()
    for img in cj["images"]:
        f = img.get("filename")
        if not f:
            continue
        referenced.add(f)
        path = os.path.join(setdir, f)
        if not os.path.exists(path):
            bad(f"{rel(setdir)}: Contents.json references missing file {f}")
            continue
        im = Image.open(path)
        sc = int(img["scale"][0])
        if "size" in img:
            w, h = (float(v) for v in img["size"].split("x"))
            exp = (int(w * sc), int(h * sc))
        else:
            exp = expect_sizes[f] if expect_sizes else im.size
        if im.size != exp:
            bad(f"{rel(path)}: {im.size} != expected {exp}")
        else:
            ok(f"{rel(path)}: {im.size[0]}×{im.size[1]} px matches {img.get('size', '')} @{sc}x")
        if im.mode != "RGBA":
            bad(f"{rel(path)}: mode {im.mode}, expected RGBA")
        a = im.convert("RGBA").getchannel("A")
        lo, hi = a.getextrema()
        if lo != 0:
            bad(f"{rel(path)}: no fully transparent pixels")
        desc = icc_desc(im)
        if not desc or "sRGB" not in desc:
            bad(f"{rel(path)}: ICC profile {desc!r} is not sRGB")
        if expect_template:
            rgb = im.convert("RGBA")
            px = [rgb.getpixel((x, y)) for y in range(rgb.height) for x in range(rgb.width) if rgb.getpixel((x, y))[3] > 0]
            if any(p[:3] != (0, 0, 0) for p in px):
                bad(f"{rel(path)}: template image has non-black pixels")
        else:
            # app icon: corners transparent (icon shape + margin), centre opaque
            W, H = im.size
            c = im.convert("RGBA")
            if c.getpixel((0, 0))[3] != 0 or c.getpixel((W - 1, H - 1))[3] != 0 or c.getpixel((W // 2, H // 2))[3] != 255:
                bad(f"{rel(path)}: unexpected alpha layout for an app icon")
    for f in sorted(files_on_disk - referenced):
        bad(f"{rel(setdir)}: unreferenced file {f} (actool would warn)")
    if files_on_disk == referenced:
        ok(f"{rel(setdir)}/Contents.json: {len(referenced)} filenames referenced, all present, no orphans")
    return cj


# ---------------------------------------------------------------- asset catalogs
ais = os.path.join(PACK, "macOS/Assets.xcassets/AppIcon.appiconset")
cj = check_set(ais, False)
slots = sorted((i["size"], i["scale"]) for i in cj["images"])
need = sorted((f"{s}x{s}", sc) for s in (16, 32, 128, 256, 512) for sc in ("1x", "2x"))
(ok if slots == need else bad)(f"AppIcon has all 10 macOS slots (16–512 pt @1x/@2x): {slots == need}")
check_set(os.path.join(PACK, "macOS/Assets.xcassets/MenuBarIcon.imageset"), True,
          {"MenuBarIcon.png": (18, 16), "MenuBarIcon@2x.png": (36, 32)})
mb = json.load(open(os.path.join(PACK, "macOS/Assets.xcassets/MenuBarIcon.imageset/Contents.json")))
(ok if mb.get("properties", {}).get("template-rendering-intent") == "template" else bad)("MenuBarIcon template-rendering-intent = template")
one = Image.open(os.path.join(PACK, "macOS/Assets.xcassets/MenuBarIcon.imageset/MenuBarIcon.png"))
two = Image.open(os.path.join(PACK, "macOS/Assets.xcassets/MenuBarIcon.imageset/MenuBarIcon@2x.png"))
(ok if (two.size[0] / 2, two.size[1] / 2) == one.size else bad)(f"MenuBarIcon 1x/2x logical sizes match: {one.size} pt")
for d in sorted(os.listdir(os.path.join(PACK, "ui/Symbols.xcassets"))):
    if d.endswith(".imageset") and not d.startswith("."):
        n = d[:-9]
        check_set(os.path.join(PACK, "ui/Symbols.xcassets", d), True, {f"{n}.png": (16, 16), f"{n}@2x.png": (32, 32)})

m = Image.open(os.path.join(PACK, "macOS/AppIcon-1024-flattened.png"))
(ok if m.size == (1024, 1024) and m.mode == "RGBA" else bad)(f"macOS/AppIcon-1024-flattened.png {m.size} {m.mode} ({icc_desc(m)})")

# ---------------------------------------------------------------- every PNG
pngs = []
for root, _, files in os.walk(PACK):
    for f in files:
        if f.lower().endswith(".png") and not f.startswith("."):
            pngs.append(os.path.join(root, f))
nontransparent_ok = ("previews", "web/favicon/apple-touch-icon", "web/favicon/icon-", "icon-composer/layers/background", "icon-composer/previews")
for pth in sorted(pngs):
    im = Image.open(pth)
    r = rel(pth)
    if im.mode not in ("RGBA", "LA") and not r.startswith(("previews",)):
        bad(f"{r}: mode {im.mode} has no alpha")
    if im.mode == "RGBA" and not r.startswith(nontransparent_ok):
        if im.getchannel("A").getextrema()[0] != 0:
            bad(f"{r}: expected transparent background")
    desc = icc_desc(im)
    if not r.startswith("icon-composer/previews") and (not desc or "sRGB" not in desc):
        bad(f"{r}: missing sRGB profile ({desc})")
ok(f"checked {len(pngs)} PNG files for alpha + sRGB profile")

# ---------------------------------------------------------------- SVGs
svgs = []
for root, _, files in os.walk(PACK):
    for f in files:
        if f.lower().endswith(".svg") and not f.startswith("."):
            svgs.append(os.path.join(root, f))
for pth in sorted(svgs):
    r = rel(pth)
    try:
        ET.parse(pth)
    except ET.ParseError as e:
        bad(f"{r}: XML parse error {e}")
        continue
    txt = open(pth).read()
    if "<text" in txt:
        bad(f"{r}: contains live <text>")
    if "<image" in txt:
        bad(f"{r}: embeds a raster <image>")
    if "filter=" in txt and "AppIcon-master" not in r:
        bad(f"{r}: uses SVG filters outside the editable master")
    try:
        png = cairosvg.svg2png(bytestring=txt.encode(), output_width=128)
        a = Image.open(io.BytesIO(png)).convert("RGBA").getchannel("A")
        if a.getextrema()[1] == 0:
            bad(f"{r}: renders empty")
    except Exception as e:
        bad(f"{r}: render error {e}")
ok(f"parsed and rendered {len(svgs)} SVG files (cairosvg); none use live text or embedded rasters")

# ---------------------------------------------------------------- ICO / manifest
ico = Image.open(os.path.join(PACK, "web/favicon/favicon.ico"))
sizes = sorted(ico.info.get("sizes", []))
(ok if sizes == [(16, 16), (32, 32), (48, 48)] else bad)(f"favicon.ico sizes {sizes}")
man = json.load(open(os.path.join(PACK, "web/favicon/site.webmanifest")))
for icon in man["icons"]:
    f = os.path.join(PACK, "web/favicon", icon["src"].lstrip("/"))
    w, h = (int(v) for v in icon["sizes"].split("x"))
    im = Image.open(f)
    (ok if im.size == (w, h) else bad)(f"site.webmanifest → {icon['src']} is {im.size[0]}×{im.size[1]}")

# ---------------------------------------------------------------- Icon Composer
icj = json.load(open(os.path.join(PACK, "icon-composer/Multisway.icon/icon.json")))
for g in icj["groups"]:
    for l in g["layers"]:
        f = os.path.join(PACK, "icon-composer/Multisway.icon/Assets", l["image-name"])
        (ok if os.path.exists(f) else bad)(f"Multisway.icon layer {l['image-name']} present")

# ---------------------------------------------------------------- actool
with tempfile.TemporaryDirectory() as td:
    cmd = ["xcrun", "actool", os.path.join(PACK, "macOS/Assets.xcassets"), "--compile", td, "--platform", "macosx",
           "--minimum-deployment-target", "14.0", "--app-icon", "AppIcon", "--output-partial-info-plist",
           os.path.join(td, "partial.plist"), "--warnings", "--errors", "--notices", "--output-format", "human-readable-text"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    out = (res.stdout + res.stderr).strip()
    warn = [l for l in out.splitlines() if re.search(r"(warning|error):", l)]
    produced = sorted(os.listdir(td))
    if res.returncode == 0 and not warn and "AppIcon.icns" in produced and "Assets.car" in produced:
        ok(f"actool (macOS 14.0 target) compiled macOS/Assets.xcassets → {', '.join(produced)}; 0 warnings/errors")
    else:
        bad(f"actool rc={res.returncode} produced={produced} output:\n{out}")
    info = subprocess.run(["xcrun", "assetutil", "--info", os.path.join(td, "Assets.car")], capture_output=True, text=True).stdout
    try:
        entries = json.loads(info)
        mbe = [e for e in entries if e.get("Name") == "MenuBarIcon"]
        tmpl = {e.get("Template Mode") for e in mbe}
        (ok if mbe and tmpl == {"template"} else bad)(f"Assets.car: MenuBarIcon renditions={len(mbe)} template mode={tmpl}")
    except Exception as e:
        bad(f"assetutil parse failed: {e}")
    icns = os.path.join(td, "AppIcon.icns")
    if os.path.exists(icns):
        conv = os.path.join(td, "icns.png")
        subprocess.run(["sips", "-s", "format", "png", icns, "--out", conv], capture_output=True)
        ok(f"AppIcon.icns readable by sips → {Image.open(conv).size}")
    for cat in ("ui/Symbols.xcassets",):
        td2 = os.path.join(td, "ui"); os.makedirs(td2)
        r2 = subprocess.run(["xcrun", "actool", os.path.join(PACK, cat), "--compile", td2, "--platform", "macosx",
                             "--minimum-deployment-target", "14.0", "--warnings", "--errors", "--output-format", "human-readable-text"],
                            capture_output=True, text=True)
        w2 = [l for l in (r2.stdout + r2.stderr).splitlines() if re.search(r"(warning|error):", l)]
        (ok if r2.returncode == 0 and not w2 else bad)(f"actool compiled {cat}: rc={r2.returncode}, {len(w2)} warnings/errors")

with open(REPORT, "w") as f:
    f.write("Multisway icon pack — automated verification\n")
    f.write(f"{len(lines) - len(fails)} passed, {len(fails)} failed\n\n")
    f.write("\n".join(lines) + "\n")
print(f"{len(lines) - len(fails)} passed, {len(fails)} failed")
for x in fails:
    print("FAIL", x)
