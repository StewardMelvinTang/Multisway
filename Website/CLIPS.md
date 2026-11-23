# Clips for the landing page

The page plays five short, silent, looping clips and offers a 45-second tour. All of them are animated recreations rendered from the Remotion project in [`../Promo`](../Promo/README.md); none are screen recordings.

| Clip | Where on the page | Length | Size | Files |
|---|---|---|---|---|
| `hero` | Top of the page | 10 s | 1920×1200 | `media/hero.webm`, `media/hero.mp4`, `media/hero-poster.jpg` |
| `stack-switch` | Stack windows from different apps | 7 s | 1280×800 | `media/stack-switch.webm`, `.mp4`, `-poster.jpg` |
| `tab-drag` | Drag tabs to other zones | 9 s | 1280×800 | `media/tab-drag.webm`, `.mp4`, `-poster.jpg` |
| `shift-snap` | Shift-drag to snap | 7 s | 1280×800 | `media/shift-snap.webm`, `.mp4`, `-poster.jpg` |
| `linked-resize` | Resize neighbours together | 5 s | 1280×800 | `media/linked-resize.webm`, `.mp4`, `-poster.jpg` |
| `promo` | "Watch the tour" dialog | 45 s | 1920×1080 | `media/promo.mp4`, `media/promo-poster.jpg` |

All loops are 16:10 at 30 fps. Each ends on its first frame, or cross-fades back to it, so it loops without a jump. The poster is frame 0. The page shows it before a clip plays, and instead of the clip when a visitor has Reduce Motion on.

## Rendering

```bash
Promo/scripts/render-loops.sh
```

```bash
Promo/scripts/render-promo.sh
```

The first renders all five loops and the second the tour and its poster. Pass names to the first to render only some, for example `Promo/scripts/render-loops.sh hero tab-drag`.

## Size budget

| File | Budget | Now |
|---|---|---|
| Hero MP4 or WebM | 4 MB | about 0.3 MB |
| Feature MP4 or WebM | 1.5 MB each | 0.2–0.5 MB |
| Poster JPEG | 150 KB each | 60–110 KB |
| Tour MP4 | 10 MB | 3.4 MB |

Flat motion graphics compress well. If text looks soft, lower `-crf` in the render scripts by 2; if a file goes over budget, raise it by 2.

## What each clip shows

- **`hero`**: Equal Halves, tab bar style. `Reference.pdf` stays on the left the whole time.
  - The browser, Notes and Terminal share the right half.
  - A click on the browser tab brings it forward.
  - ⌃⌥E twice brings Notes, then Terminal.
  - ⌃⌥W opens the picker; typing "Ide" and Return brings Notes back, which is the first frame.
- **`stack-switch`**: Narrow Left / Wide Right, pill style.
  - Terminal is Shift-dragged onto the right zone and joins the stack, and the pill grows a third tab.
  - The pill opens on hover, a click picks Notes, and ⌃⌥Q goes back to the browser.
- **`tab-drag`**: Equal Halves, tab bar style.
  1. The Terminal tab is pulled out, carried toward the left zone (which lights up) and brought back over its own tab bar. Letting go there changes nothing.
  2. It is pulled out again and dropped on the left zone, where it joins that zone's stack. The browser takes its place on the right.
  3. It is dragged from the left tab bar back to the right zone, which is the first frame.
- **`shift-snap`**: Three Columns.
  - With Shift held, the browser lights up the middle zone and snaps into it.
  - Notes is dragged with Shift; ⌘ is added over the middle zone and the window moved to the right zone. The highlight covers both, and Notes spans them.
- **`linked-resize`**: Equal Halves, tab bar style.
  - Hovering the seam shows the line, and dragging it resizes both windows and the right stack's tab bar. The grip shows while dragging.
  - Dragged back, the clip ends on its first frame.

## If you replace a clip with a real recording later

Keep the file names, the 16:10 size and the budgets above, and update the clip's `<figcaption>` in `index.html` if the recording shows something different.

**Privacy.** Tabs show window titles. Check every frame for names, email addresses, real file names, user and host names, notifications and browser history.

**Windows.** Use only test windows. `Tests/TabFixture` can open scriptable ones. Don't record with personal apps open.

**Screen setup.**
- Dark appearance, a plain dark wallpaper and Do Not Disturb.
- A 16:10 scaled resolution, such as "looks like 1440×900".
- Leave the Dock and Multisway settings as they are unless the shot needs otherwise.

**Recording and encoding.** Record with **⌘⇧5** and **Show Mouse Clicks** on, then encode with ffmpeg:

```bash
ffmpeg -i raw.mov -vf "scale=1280:800:flags=lanczos,fps=30" -c:v libx264 -preset slow -crf 20 -pix_fmt yuv420p -movflags +faststart -an media/<name>.mp4
```

```bash
ffmpeg -i raw.mov -vf "scale=1280:800:flags=lanczos,fps=30" -c:v libvpx-vp9 -crf 33 -b:v 0 -row-mt 1 -an media/<name>.webm
```

```bash
ffmpeg -i media/<name>.mp4 -frames:v 1 -q:v 4 media/<name>-poster.jpg
```
