# Multisway icon pack

The production icon pack for **Multisway** (`com.multisway.app`, provisional macOS 14 deployment target). It includes the app icon,
menu bar glyph, Icon Composer project, web marks, favicons and in-app symbols. Everything is generated from one set of
geometry, so all sizes match.

**Recommended concept: B — "Sway".** A tall fixed pane stands beside the active window. Behind that window, the next
window in its stack swings into view. The mark expresses Multisway's defining moment: the reference holds still while the
working window changes.

![Contact sheet](previews/contact-sheet.png)

---

## 1. Concept choice

Three silhouettes were drawn in black and checked at real 64, 32 and 16 px before any colour was added
(`previews/concepts.png`, SVGs in `previews/concepts/`):

| | Concept | Idea | Verdict |
|---|---|---|---|
| A | Anchor & Stack | Fixed pane beside two diagonally offset panes | Clearest at 16 px, but the offset-copy shape is generic (it reads as "duplicate") |
| **B** | **Sway** | **Fixed pane stays upright. The waiting window swings in behind the front one** | **Most ownable. The tilt adds motion and ties the shape to the name. It still reads as windows** |
| C | Fixed Footprint | Two zones form one constant footprint. The stack changes inside the right zone | Stresses stable zones, but can read as the letters "In" or "h" at small sizes |

B was developed because only B shows *switching*, not just *stacking*. The upright pane is the reference (your PDF),
the bright pane is the window you brought forward, and the tilted pane is the next one in the stack. The tilt is the
detail that makes the mark ownable, and it carries the meaning in one colour without a gradient or shadow.
Distinctiveness was checked against the window-manager icon installed on this Mac, which uses a blue tile and an
upright pane grid. Multisway uses a dark ink tile, one calm blue pane and a tilted card instead.

## 2. Asset inventory

```
Multisway-Icon-Pack/
├── README.md
├── source/                                  editable vectors
│   ├── Multisway-AppIcon-master.svg         1024 master: named layers (Inkscape/Illustrator/Figma), gradients, shadow filters
│   ├── Multisway-AppIcon-portable.svg       same artwork, no filters / no editor namespaces (portable SVG)
│   ├── Multisway-AppIcon-small-32px.svg     hand-tuned pixel-grid cut used for 32 px slots
│   ├── Multisway-AppIcon-small-16px.svg     hand-tuned pixel-grid cut used for the 16 px slot
│   ├── Multisway-mark-master.svg            standalone mark, named groups (fixed-pane / front-window / waiting-window)
│   ├── mark/multisway-mark-{color, color-on-dark, mono-dark, mono-light}.svg
│   ├── lockup/multisway-lockup-{color, color-on-dark, mono-dark, mono-light}.svg   outlined wordmark lockups
│   ├── Multisway-MenuBarIcon.svg            menu bar glyph vector (18×16 pt, 2x drawing)
│   ├── Multisway-MenuBarIcon-1x.svg         1x pixel-tuned drawing of the same glyph
│   ├── favicon-32px.svg, favicon-16px.svg   favicon cuts
│   ├── fonts/Inter-OFL.txt                  licence of the wordmark typeface
│   └── generator/                           scripts that produced every file (reference; see its README)
├── macOS/
│   ├── Assets.xcassets/                     ← the integration deliverable
│   │   ├── Contents.json
│   │   ├── AppIcon.appiconset/              10 sRGB PNGs (16–512 pt @1x/@2x) + Contents.json
│   │   └── MenuBarIcon.imageset/            MenuBarIcon.png (18×16) + @2x (36×32), template + Contents.json
│   ├── AppIcon-1024-flattened.png           flattened 1024 master export
│   └── integration/
│       ├── add_asset_catalog.py             patches Multisway.xcodeproj (tested, see §10)
│       └── StatusItemIcon.swift.txt         status-item code to paste
├── icon-composer/
│   ├── Multisway.icon/                      genuine Icon Composer project (icon.json + Assets/*.svg)
│   ├── layers/                              the same foreground layers as SVG + transparent PNG, plus background.svg/png
│   └── previews/                            ictool renders: Default, Dark, ClearLight, ClearDark, TintedLight, TintedDark
├── web/
│   ├── mark/      mark SVG + transparent PNG (256/512/1024 w) × 4 colourways
│   ├── lockup/    horizontal lockup SVG + transparent PNG (600/1200/2400 w) × 4 colourways
│   └── favicon/   favicon.svg, favicon-16/32/48.png, favicon.ico, apple-touch-icon.png, icon-192/512.png,
│                  icon-maskable-512.png, site.webmanifest, head-snippet.html
├── ui/
│   ├── custom/            ms.stack.switch(.fill), ms.zones.linked(.fill): SVG + template PNG 16 pt @1x/@2x
│   └── Symbols.xcassets/  the same four glyphs as template image sets (optional second catalog)
└── previews/
    ├── contact-sheet.png              app icon at 16/32/128/512 px + menu bar glyph (actual pixels)
    ├── finder-context.png             Finder icon view, list view and Dock, light + dark
    ├── menubar-context@2x.png / @1x   menu bar beside live SF Symbols: light, dark, selected, accent, wallpaper
    ├── icon-composer-appearances.png  all six Icon Composer renditions
    ├── palette-study.png              Ink + Blue vs the first mint version and an all-grey option
    ├── ui-symbol-map.png              symbol map, light + dark
    ├── concepts.png, concepts/        the three explored silhouettes
    └── verification-report.txt        output of the automated checks
```

## 3. Palette

| Token | HEX | RGB | Use |
|---|---|---|---|
| ink-950 | `#0A111E` | 10 17 30 | deepest background |
| **ink-900** | **`#101B2D`** | 16 27 45 | **primary dark** — wordmark on light, one-colour dark mark, web theme colour |
| ink-800 | `#1A2942` | 26 41 66 | raised dark surfaces |
| **mist-50** | **`#F4F7FB`** | 244 247 251 | **primary light** — fixed pane and wordmark on dark |
| mist-200 | `#D3DCE8` | 211 220 232 | fixed-pane shading |
| blue-300 | `#8DB6FA` | 141 182 250 | front-window highlight |
| **blue-400** | **`#6A9BF2`** | 106 155 242 | **brand accent** — front window on dark |
| blue-500 | `#4A7DE0` | 74 125 224 | front-window shading |
| blue-600 | `#3D70D6` | 61 112 214 | front window on light backgrounds (4.7:1 vs white) |
| slate-400 | `#8497B8` | 132 151 184 | waiting window in the app icon |
| slate-500 | `#6C82A8` | 108 130 168 | waiting window on dark |
| slate-700 | `#44587C` | 68 88 124 | waiting window on light (7.2:1 vs white) |

App icon gradients: tile `#22344F → #0B1322` (top → bottom); fixed pane `#F1F5FA → #C2CDDC`;
front window `#8DB6FA → #4A7DE0`; waiting window `#8497B8 → #4A5C82`; small cuts use waiting window `#8497B8`.
The icon first shipped as Ink + Mint. It was changed to **Ink + Blue** on November 12, 2026 because the mint read as
too loud; the calmer blue also matches the app's welcome screen. `previews/palette-study.png` compares it with the
mint version and an all-grey option. The tile stays dark ink, which keeps the icon apart from the bright blue tiles
other window managers use. Blue is the most common colour in this category, so the tilt and the dark tile now carry
more of the distinctiveness than the colour does.

## 4. Usage notes

- **The three shapes are the logo.** Do not reorder the panes, straighten the tilt, add traffic-light dots, add letters,
  or add arrows. In one colour, the 12-unit gap around the front window does the work. Keep it as a real cut-out (all
  SVGs use real holes, not white shapes).
- **Colourways.** Use `color` on light backgrounds, `color-on-dark` on ink or dark photos, and `mono-dark` / `mono-light`
  for single-ink, embossing, watermarks and anything below about 24 px on a light page.
- **Clear space.** Keep space equal to the width of the fixed pane on every side of the mark or lockup.
- **Minimum sizes.** Use the mark at 24 px or larger. Below that, use the favicon cut (`web/favicon/`). Use the
  horizontal lockup at 120 px wide or larger on screen and 30 mm in print.
- **Lockup construction.** Cap height is 0.56 × the mark height, the caps are centred on the mark, and the
  mark-to-word gap is ⅔ of the fixed-pane width. Never use the lockup inside the app icon tile.
- **App icon vs. menu bar.** The menu bar glyph is drawn for 18×16 pt as solid shapes (fixed pane, front window and a
  tilted sliver for the waiting window), weighted like the system's Wi-Fi and battery icons. An earlier outlined version
  read as too thin. It is a template image: black in the file, shown white on dark menu bars and selected states.
  Never shrink the app icon into the menu bar, and never colour the template glyph.
- **Small sizes.** The 16 px and 32 px app-icon slots use separate pixel-grid drawings, not downscales. At 16 px, the
  swinging window is a 1–2 px leaning sliver. If you edit the master, re-check them (`source/generator/`).

## 5. Wordmark typeface and licences

- **Typeface:** Inter, variable font from Google Fonts. File `ofl/inter/Inter[opsz,wght].ttf`, version 4.001
  (git-66647c0bb), source https://github.com/google/fonts/tree/main/ofl/inter. Instance: `opsz 32` (Display),
  `wght 600` (SemiBold), tracking −1 %, kerning on. **Licence: SIL Open Font License 1.1** (`source/fonts/Inter-OFL.txt`).
  The lockups are **outlined** (no live text), so no font is needed to use them. Use Inter Display SemiBold for matching
  website headings.
- **Artwork:** original geometry drawn for Multisway (rounded rectangles, Apple's continuous-corner tile construction and
  one 15° rotation). No library or third-party artwork was traced. Ownership is yours. A professional trademark
  search was **not** done. Run one before registering the mark.
- **SF Symbols** in the symbol map are Apple's. Use them only through the system APIs (`NSImage(systemSymbolName:)` /
  `Image(systemName:)`), never as logos or exported artwork.
- **Previews:** `finder-context.png` and the menu bar previews contain Apple's system icons and SF Symbols, drawn live for
  review. Keep these images internal and don't publish them.

## 6. Add it to Xcode (implementation agent)

`Multisway.xcodeproj` uses explicit groups (objectVersion 56) and has **no Resources build phase yet**, so the catalog
must be added to the project, not only copied into the folder.

1. Copy `macOS/Assets.xcassets` to `Multisway/Assets.xcassets` in the checkout.
2. Add it to the **Multisway** target, using either method:
   - **Xcode:** drag `Assets.xcassets` into the *Multisway* group and tick target membership *Multisway*. Xcode creates
     the Resources build phase.
   - **Script (tested):** from the checkout root, run
     `python3 path/to/Multisway-Icon-Pack/macOS/integration/add_asset_catalog.py Multisway.xcodeproj/project.pbxproj`.
     The script adds the file reference, the build file and a `PBXResourcesBuildPhase`, and sets
     `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` for Debug and Release. It is idempotent.
3. **Select AppIcon as the app icon source.** Go to Target ▸ General ▸ *App Icons and Launch Screen* ▸ App Icon =
   `AppIcon`. This is the build setting `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`, which the script already sets.
   With `GENERATE_INFOPLIST_FILE = YES`, Xcode writes `CFBundleIconFile` / `CFBundleIconName` itself, so don't edit
   the Info.plist.
4. **Load the menu bar glyph as a template image** in `MultiswayApp.swift`, replacing the `rectangle.split.2x1` lines.
   This code is also in `macOS/integration/StatusItemIcon.swift.txt`:

   ```swift
   let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
   let icon = NSImage(named: "MenuBarIcon")
       ?? NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Multisway")
   icon?.isTemplate = true                       // macOS tints it for light, dark and selected states
   icon?.accessibilityDescription = "Multisway"  // keeps the VoiceOver label the SF Symbol had
   item.button?.image = icon
   item.button?.imagePosition = .imageOnly
   item.button?.setAccessibilityLabel("Multisway")
   item.button?.toolTip = "Multisway"
   ```
   `template-rendering-intent: template` is already set in the image set. `isTemplate = true` is kept as a safeguard.
   `applyAppearance(_:)` changes `button.appearance`, and template images follow it automatically.
5. Build with the README's `xcodebuild` command, then check Finder ▸ Get Info and the menu bar in light and dark mode.
   If the old icon persists, run `killall Dock` (icon caches).

**Optional, macOS 26+ (Liquid Glass):** add `icon-composer/Multisway.icon` to the target and set the App Icon to
`Multisway`. `actool` compiles it with a fallback `Multisway.icns` for older systems (tested, see §10). Keep the
`AppIcon` catalog as the dependable deliverable while the target is macOS 14. Choose one icon source per target.

**Optional, in-app glyphs:** add `ui/Symbols.xcassets` the same way, or copy its image sets into `Assets.xcassets`.

## 7. Icon Composer

`icon-composer/Multisway.icon` is a real Icon Composer document, authored as `icon.json` + SVG layers and opened by
Xcode's `ictool`. Open it in **Xcode ▸ Open Developer Tool ▸ Icon Composer** to adjust the glass, shadows or tint
behaviour.

Layer order, top to bottom. The canvas is 1024 × 1024, full bleed, and the system applies the shape:

| Group | Layer | File | Fill | Material |
|---|---|---|---|---|
| Foreground | front-window | `front-window.svg` | `#52E2B6` | translucency 0.25, specular on, neutral shadow 0.5 |
| Foreground | fixed-pane | `fixed-pane.svg` | `#EEF2F8` | (same group) |
| Stack | waiting-window | `waiting-window.svg` | `#1F8F78` | translucency 0.15, neutral shadow 0.5 |
| Background | fill | — | linear `#22344F → #0B1322`; dark appearance `#18243A → #05080F` | — |

System material effects (glass, specular, shadow, translucency) live **only** in `icon.json`. The SVG layers are flat
solid artwork with no blur or gradient, so they can also be imported by hand. To rebuild the project manually, make
a new Icon Composer document, set the background fill above, and drag `layers/front-window.svg` and
`layers/fixed-pane.svg` into group 1 and `layers/waiting-window.svg` into group 2. Leave each layer's position at
(0, 0) and scale at 100 %, because the artwork is already placed on the 1024 canvas. Rendered appearances are in
`previews/icon-composer-appearances.png`.

## 8. Web

Put the contents of `web/favicon/` at the site root and paste `head-snippet.html` into `<head>`. `favicon.svg` is the
full-colour tile, which reads on light and dark tab bars. `apple-touch-icon.png` and `icon-*.png` are full-bleed
because iOS and Android apply their own masks. `icon-maskable-512.png` keeps the mark inside the 80 % safe zone. Use
`web/lockup/multisway-lockup-color.svg` in the site header on light pages, the `color-on-dark` version on ink sections,
and `web/mark/` where the name is already present.

## 9. In-app symbol map

Familiar actions use SF Symbols. Custom glyphs are drawn only where the feature needs its own visual. Status follows
the product brief: **Working**, **In development**, **Planned**. Preview: `previews/ui-symbol-map.png`.

| Feature | Status | Symbol | Source |
|---|---|---|---|
| Stack switching | Working | `ms.stack.switch` · `ms.stack.switch.fill` (selected) | **custom**: front window + swinging waiting window, from the brand mark |
| Zones (custom zones) | In development | `rectangle.split.3x1` | SF Symbol |
| Split horizontally (top / bottom) | In development | `rectangle.split.1x2` | SF Symbol |
| Split vertically (side by side) | In development | `rectangle.split.2x1` | SF Symbol |
| Linked resize | In development | `ms.zones.linked` · `ms.zones.linked.fill` (active) | **custom**: two zones sharing one edge with the drag grip. No arrows |
| Presets | In development | `rectangle.3.group` | SF Symbol |
| Saved layouts | In development | `square.and.arrow.down.on.square` | SF Symbol (bonus row) |
| Workspace profiles | Planned | `rectangle.stack.badge.person.crop` | SF Symbol |

The custom glyphs are 16 pt templates with a 1.25 pt stroke, drawn to sit next to SF Symbols at regular weight, as SVG
plus 1x/2x PNG. Every SF Symbol above rendered on this Mac. As far as I know, all exist in SF Symbols 4 or earlier,
so all should work on macOS 13+. Confirm each one in the SF Symbols app's availability panel before shipping.
*Note:* the checkout's README already documents workspace profiles and "Move windows from anywhere". The status column
follows the brief you gave, so adjust it if those features have since shipped.

## 10. Verification — what was actually run

| Check | Result |
|---|---|
| Concepts in black at real 64/32/16 px; `svg_audit` on all three | done (`previews/concepts.png`) |
| 16 px and 32 px app-icon cuts inspected pixel by pixel; half-pixel edges snapped, 16 px waiting window redrawn as a sliver | done (`contact-sheet.png`, enlarged insets) |
| Menu bar glyph against live SF Symbols at 1x and 2x: light, dark, selected (light/dark), accent-selected, tinted wallpaper. Solid, outline and mixed variants compared; outline chosen (your request) | done (`menubar-context@2x.png`, `@1x.png`) |
| Finder icon view, list view (16 pt) and Dock (64 pt), light + dark, with real system icons | done (`finder-context.png`) |
| `verify.py`: PNG dimensions per `Contents.json`, RGBA + transparent margins, sRGB ICC profile on every PNG, template glyph pure black, 1x/2x logical sizes equal, every `Contents.json` filename present and no unreferenced files, every SVG parsed + rendered (no live text, no rasters, no filters outside the master), `favicon.ico` sizes, manifest icon sizes, `.icon` layer files | **43 passed, 0 failed** (`previews/verification-report.txt`) |
| `actool` compile of `macOS/Assets.xcassets`, `--minimum-deployment-target 14.0 --app-icon AppIcon` | 0 warnings, 0 errors → `AppIcon.icns` + `Assets.car` |
| `assetutil --info` on that `Assets.car` | `MenuBarIcon` present, 2 renditions, Template Mode = template |
| `actool` compile of `ui/Symbols.xcassets` | 0 warnings, 0 errors |
| `ictool` renders of `Multisway.icon` (6 macOS renditions); dark fill specialization confirmed with a test colour | done (`icon-composer/previews/`) |
| `actool` compile of `Multisway.icon` at macOS 14 target | → `Multisway.icns` fallback + `Assets.car` |
| **Integration build** on a temp copy of the checkout: `add_asset_catalog.py` + the status-item code, then `xcodebuild … -configuration Debug build` | **BUILD SUCCEEDED**. The bundle contains `AppIcon.icns` and `Assets.car`, and Info.plist has `CFBundleIconName = AppIcon`. `Bundle.image(forResource: "MenuBarIcon")` loads 18×16 pt, 1x + 2x reps, `isTemplate = true` |

**Not done:** I did not launch the app or screenshot the real menu bar, because that needs Screen Recording permission;
the menu bar previews are faithful AppKit mocks. I did not open the Icon Composer GUI; the project was validated
with `ictool` and `actool` instead. I did not test on macOS 14 hardware; Xcode 27.2 on macOS 27 was used. Your checkout
was not modified.
