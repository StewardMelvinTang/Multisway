"""Preview sheets: contact sheet, palette study, Icon Composer appearances, concepts. Usage: sheets.py <pack>"""
import os, sys, shutil, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw, ImageFont
from appicon import appicon_master, DEFAULT_COLORS
from brand import P as PAL

HERE = os.path.dirname(os.path.abspath(__file__))
PACK = os.path.abspath(sys.argv[1])
PV = os.path.join(PACK, "previews")
os.makedirs(PV, exist_ok=True)
F_B = os.path.join(HERE, "fonts", "Inter-Display-600.ttf")
F_R = os.path.join(HERE, "fonts", "Inter-Display-500.ttf")
SRGB = open("/System/Library/ColorSync/Profiles/sRGB Profile.icc", "rb").read()
AIS = os.path.join(PACK, "macOS/Assets.xcassets/AppIcon.appiconset")
MBS = os.path.join(PACK, "macOS/Assets.xcassets/MenuBarIcon.imageset")


def font(sz, bold=False):
    return ImageFont.truetype(F_B if bold else F_R, sz)


def save(im, name):
    im.convert("RGB").save(os.path.join(PV, name), icc_profile=SRGB, optimize=True)


def tint(im, rgb):
    a = im.convert("RGBA").getchannel("A")
    out = Image.new("RGBA", im.size, rgb + (0,))
    out.putalpha(a)
    return out


# ------------------------------------------------------------------ contact sheet (actual pixels)
def contact_sheet():
    W, H = 1400, 1620
    im = Image.new("RGBA", (W, H), (255, 255, 255, 255))
    dr = ImageDraw.Draw(im)
    ink, grey = (16, 27, 45), (90, 98, 110)
    dr.text((40, 28), "Multisway — contact sheet", font=font(34, True), fill=ink)
    dr.text((40, 74), "Shown at actual pixel size (1 image px = 1 screen px) unless marked “enlarged”. "
                      "Files: macOS/Assets.xcassets/AppIcon.appiconset and MenuBarIcon.imageset.", font=font(16), fill=grey)
    row = [("icon_512x512.png", "512 px", 40), ("icon_128x128.png", "128 px", 600), ("icon_32x32.png", "32 px", 780), ("icon_16x16.png", "16 px", 860)]
    bands = [((244, 245, 247), ink, (90, 98, 110), "App icon · light background"), ((28, 28, 31), (236, 239, 243), (160, 166, 175), "App icon · dark background")]
    for i, (bg, fg, sub, label) in enumerate(bands):
        y0 = 110 + i * 600
        dr.rectangle([0, y0, W, y0 + 590], fill=bg)
        dr.text((40, y0 + 16), label, font=font(19, True), fill=fg)
        base = y0 + 50 + 512
        for f, lab, x in row:
            ic = Image.open(os.path.join(AIS, f)).convert("RGBA")
            im.alpha_composite(ic, (x, base - ic.height))
            dr.text((x, base + 8), lab, font=font(15), fill=fg)
        # enlarged inspection of the hand-tuned small cuts
        for j, (f, k, lab) in enumerate([("icon_16x16.png", 8, "16 px × 8"), ("icon_32x32.png", 4, "32 px × 4")]):
            ic = Image.open(os.path.join(AIS, f)).convert("RGBA")
            e = ic.resize((ic.width * k, ic.height * k), Image.NEAREST)
            x = 980 + j * 180
            im.alpha_composite(e, (x, base - 128))
            dr.text((x, base + 8), lab + " (enlarged)", font=font(13), fill=sub)
    y0 = 1330
    dr.text((40, y0), "Menu bar glyph · template image (black on transparency; macOS tints it)", font=font(19, True), fill=ink)
    one = Image.open(os.path.join(MBS, "MenuBarIcon.png")).convert("RGBA")
    two = Image.open(os.path.join(MBS, "MenuBarIcon@2x.png")).convert("RGBA")
    bars = [((236, 236, 238), (0, 0, 0), "Light"), ((31, 31, 35), (255, 255, 255), "Dark"), ((10, 107, 242), (255, 255, 255), "Selected (accent)")]
    for i, (bg, fg, lab) in enumerate(bars):
        x = 40 + i * 440
        dr.rounded_rectangle([x, y0 + 40, x + 410, y0 + 150], 10, fill=bg)
        im.alpha_composite(tint(one, fg), (x + 30, y0 + 87))
        im.alpha_composite(tint(two, fg), (x + 90, y0 + 79))
        e = tint(two, fg).resize((two.width * 3, two.height * 3), Image.NEAREST)
        im.alpha_composite(e, (x + 180, y0 + 47))
        dr.text((x + 4, y0 + 158), f"{lab}: 1x (18×16 px) · 2x (36×32 px) · 2x enlarged ×3", font=font(13), fill=grey)
    dr.text((40, y0 + 196), "Solid fixed pane and front window (white on dark menu bars), weighted like the system icons · "
                             "tilted sliver = the next window in the stack.", font=font(15), fill=ink)
    dr.text((40, y0 + 224), "In context: previews/finder-context.png (Finder icon and list view, Dock) · previews/menubar-context@2x.png "
                             "(menu bar beside live SF Symbols, light/dark/selected).", font=font(15), fill=grey)
    save(im, "contact-sheet.png")


# ------------------------------------------------------------------ palette study
def palette_study():
    pals = [
        ("A · Ink + Blue (chosen)", {}),
        ("B · Ink + Mint (first version)", dict(glow="#52E2B6", front_top="#86F3D3", front_bottom="#2CC79A",
                                              back_top="#1F8F78", back_bottom="#146352")),
        ("C · Graphite + Grey", dict(bg_top="#3A3A3F", bg_bottom="#151517", glow="#B9BEC8", fixed_top="#F4F4F5",
                                     fixed_bottom="#CFCFD4", front_top="#C9CED8", front_bottom="#8E96A6",
                                     back_top="#6A7080", back_bottom="#484D5A")),
    ]
    tmpdir = os.path.join(HERE, "work", "pal")
    os.makedirs(tmpdir, exist_ok=True)
    W, H = 1200, 520
    im = Image.new("RGBA", (W, H), (255, 255, 255, 255))
    dr = ImageDraw.Draw(im)
    dr.text((30, 22), "Palette study — same geometry, three colourways", font=font(26, True), fill=(16, 27, 45))
    for i, (name, cols) in enumerate(pals):
        svg = os.path.join(tmpdir, f"p{i}.svg")
        merged = dict(DEFAULT_COLORS, **cols)
        open(svg, "w").write(appicon_master(colors=merged))
        png = os.path.join(tmpdir, f"p{i}.png")
        subprocess.run(["python3", "/Users/melvin/.claude/skills/logo-design/scripts/render_png.py", svg, "-o", png, "--size", "320",
                        "--backend", "chrome"], check=True, capture_output=True)
        ic = Image.open(png).convert("RGBA")
        x = 30 + i * 390
        im.alpha_composite(ic, (x, 70))
        im.alpha_composite(ic.resize((32, 32), Image.LANCZOS), (x + 330, 120))
        im.alpha_composite(ic.resize((64, 64), Image.LANCZOS), (x + 300, 170))
        dr.text((x + 10, 400), name, font=font(18, True), fill=(16, 27, 45))
    notes = ("Ink + Blue is calmer than the first mint version and matches the app's blue-grey screens. The tile stays dark ink,\n"
             "so the icon still reads differently from the bright blue tiles other window managers use. All-grey is the quietest\n"
             "option, but the front window no longer stands out from the waiting one at small sizes.")
    dr.text((30, 436), notes, font=font(15), fill=(70, 78, 90))
    save(im, "palette-study.png")


# ------------------------------------------------------------------ Icon Composer appearances
def ic_sheet():
    names = ["Default", "Dark", "ClearLight", "ClearDark", "TintedLight", "TintedDark"]
    W, H = 1260, 330
    im = Image.new("RGBA", (W, H), (226, 228, 232, 255))
    dr = ImageDraw.Draw(im)
    dr.text((20, 14), "Icon Composer project (Multisway.icon) — rendered with Xcode's ictool, macOS platform", font=font(19, True), fill=(16, 27, 45))
    for i, n in enumerate(names):
        ic = Image.open(os.path.join(PACK, "icon-composer", "previews", f"Multisway-{n}.png")).convert("RGBA").resize((190, 190), Image.LANCZOS)
        x = 20 + i * 206
        bg = (40, 40, 44, 255) if "Dark" in n else (226, 228, 232, 255)
        im.paste(Image.new("RGBA", (200, 250), bg), (x - 5, 52))
        im.alpha_composite(ic, (x, 60))
        dr.text((x + 4, 262), n, font=font(15, True), fill=(235, 235, 235) if "Dark" in n else (16, 27, 45))
    save(im, "icon-composer-appearances.png")


def concepts():
    src = os.path.join(HERE, "work", "sheet")
    os.makedirs(os.path.join(PV, "concepts"), exist_ok=True)
    shutil.copy(os.path.join(src, "concepts.png"), os.path.join(PV, "concepts.png"))
    for a, b in [("A.svg", "A-anchor-and-stack.svg"), ("B.svg", "B-sway.svg"), ("C.svg", "C-fixed-footprint.svg")]:
        shutil.copy(os.path.join(src, a), os.path.join(PV, "concepts", b))


if __name__ == "__main__":
    contact_sheet(); palette_study(); ic_sheet(); concepts()
    # tag every preview PNG as sRGB (AppKit/Chrome output is sRGB but untagged)
    for f in os.listdir(PV):
        if f.endswith(".png") and not f.startswith("."):   # skip AppleDouble sidecars on non-APFS volumes
            path = os.path.join(PV, f)
            im = Image.open(path)
            if not im.info.get("icc_profile"):
                im.save(path, icc_profile=SRGB, optimize=True)
    print("sheets done")
