# Generator (reference)

The SVGs in `source/` are the editable masters. These scripts are how they were generated, so geometry stays
consistent if you need to regenerate every size after an edit.

- `geo.py` – rounded rects, Apple continuous-corner squircle, rotation, boolean ops (skia-pathops)
- `brand.py` – palette + the mark geometry (`mark_parts`) — the single source of the shapes
- `appicon.py` – 1024 app-icon master and the hand-tuned 32 px / 16 px small cuts
- `menubar.py` – menu bar template glyph (pixel-snapped 1x and 2x drawings)
- `build_pack.py` – writes every export in this pack; `sheets.py` + `previews.swift` – preview sheets
- `verify.py` – the automated checks (writes `previews/verification-report.txt`)

Requirements: Python 3.11+, `pip install skia-pathops fonttools uharfbuzz cairosvg pillow` (cairosvg needs Homebrew
`cairo`; set `DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib`), Xcode 26+ (`actool`, `ictool`), Google Chrome (renders the
filtered 1024 master). `build_pack.py` expects Inter (see `source/fonts/`) instanced to `fonts/Inter-Display-600.ttf`
and calls a Chrome-based `render_png.py` helper that is not included. Set `RENDER_PNG` to its path before running.
