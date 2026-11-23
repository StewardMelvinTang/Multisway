# Multisway promo and page loops

This folder is a [Remotion](https://www.remotion.dev) project. It renders:

- the 45-second promo;
- the five looping clips on the landing page in `../Website`.

Everything on screen is an animated recreation drawn in React. No screen recordings, real windows or Screen Recording permission are involved. This folder is not part of the Xcode project.

## Set up

Node.js 20.19 or later is needed, and so is ffmpeg (`brew install ffmpeg`) for the render scripts.

```bash
scripts/setup.sh
```

The repository is on an exFAT SSD, where `node_modules` is slow and about 15 times larger. So `setup.sh` installs the packages in `~/Library/Caches/Multisway/promo` and links `node_modules` to them, the same way DerivedData is kept on internal storage. Run `npm install` there, not here; the script explains how to add a package.

## Preview

```bash
npx remotion studio
```

The Studio opens at http://localhost:3000 and has three entries:

- `promo`: the 45-second video.
- **Promo-Scenes**: each promo scene on its own.
- **Loops**: the page clips.

## Render

```bash
scripts/render-loops.sh
```

This writes `hero`, `stack-switch`, `tab-drag`, `shift-snap` and `linked-resize` to `../Website/media`. Each clip gets an MP4, a WebM and a poster JPEG, at the names and sizes `../Website/CLIPS.md` lists. Pass clip names to render only some of them, for example `scripts/render-loops.sh hero`.

```bash
scripts/render-promo.sh
```

This writes `../Website/media/promo.mp4` (1920×1080, H.264, silent) and `promo-poster.jpg`.

High-quality masters go to `out/`, which Git ignores. All five loops render in about 40 seconds on the development Mac, and the promo in about 30.

## Layout

| Path | What it holds |
|---|---|
| `src/stage/` | One set of scene parts, sized in points so the same scene renders at any size. `Screen` (desktop, wallpaper, menu bar, camera), `Window` (four stand-in apps), `StackBars` (pill and tab bar), `Overlays` (pointer, keycaps, zone highlight, lifted tab, divider and grip, Layout menu), `Logo` (the animated mark and lockup) |
| `src/loops/` | The five page loops. Each one ends on its first frame, or cross-fades back to it |
| `src/promo/` | The promo's scenes, captions and end card |
| `src/lib/` | Keyframe helpers and zone geometry |
| `public/` | The brand marks and lockups from the icon pack, and the fonts with their licences |

## How faithful the recreations are

The pill, tab bar, zone highlight, lifted tab and divider grip follow the measurements in the app's overlay code (`Multisway/Overlays/StackBar.swift`, `ZonePreview.swift`, `TabLift.swift` and `ZoneDividers.swift`):

- the pill row is 30 pt tall, or 34 pt expanded;
- collapsed tabs are 30 pt wide and expanded tabs 130 pt;
- the tab bar strip is 30 pt;
- windows have a 16 pt corner radius;
- the selection is marked with a 16 × 2 accent bar;
- the zone highlight has a 14 pt radius.

The behaviour shown follows the README:

- **Snapping:** Shift-drag to snap, ⌘ to span zones, and a short snap animation on a pointer drop.
- **Stacks:** only the selected window sits in the zone.
- **Shortcuts:** ⌃⌥Q and ⌃⌥E, and the ⌃⌥W picker with its type-to-filter.
- **Style switch:** the button on the expanded pill switches to the tab bar.
- **Tab drag:** the lifted icon shows its title only over another zone. Dropping a tab back over its own bar changes nothing.
- **Linked resizing:** the grip shows once a divider drag begins.
- **Layout menu:** the twelve built-in layouts, with their names and diagrams.

Details checked against the source:

- **Zone labels:** the highlight's label reads "Left Zone" or "Right Zone", the title `ZonePreview` builds.
- **Selection after a tab leaves:** when the selected last tab leaves a stack, the selection wraps to the first window (`WindowStacks.remove`), which is what `tab-drag` shows.

Simplifications:

- **The pill stays visible throughout.** `stack-switch` and the promo's stack scene behave as if **Show tabs on every stack** were on. By default, the pill hides while a window outside the stack has focus.
- **No labels in `shift-snap`.** It shows the zone highlight without a label. The app names zones after their split ("Left", "Right"), so in Three Columns the middle zone's label would read oddly.
- **The Layout menu opens directly.** The promo opens it straight from the menu bar glyph. In the app it is the **Layout** submenu of the menu bar item's menu.
- **Apps, windows and fonts are stand-ins.** The scenes use invented apps ("Reference.pdf", a browser on example.com, "Ideas" notes and a Terminal) with original icons, neutral window controls and Inter instead of the system font.

## Promo storyboard (45 s, 30 fps)

| Time | Scene | Caption |
|---|---|---|
| 0:00–0:04 | Windows pile up over the reference PDF | "Your reference keeps getting buried." |
| 0:04–0:11 | Shift-drag: the PDF snaps into the left zone, the browser into the right | "Hold Shift. Drop it in a zone." |
| 0:11–0:19 | Notes and Terminal join the right stack. The pill grows and opens on hover, a click picks Notes, and ⌃⌥E twice switches to Terminal, then the browser | "Stack windows from any app." / "Switch in place." |
| 0:19–0:26 | The pill's style button turns it into a tab bar; zoom in, × on hover, tab clicks | "Pill or tab bar." / "Your call." |
| 0:26–0:34 | The Terminal tab is dragged to the left zone and joins it; the browser tab is pulled out and brought back to its bar, and nothing changes | "Drag a tab to another zone." / "Changed your mind? Bring it back." |
| 0:34–0:40 | The Layout menu with all twelve layouts; then a divider drag resizes both stacks | "12 layouts, or draw your own." / "Resize neighbours together." |
| 0:40–0:45 | The mark swings together into the lockup, then the tagline and the waitlist | "Stack and switch windows on your Mac." · "Join the private beta waitlist" |

The promo has no music or voice. To add a track, use `<Audio>` from `@remotion/media` and record its source and licence in `CREDITS.md`.

## Changing the copy

- **Captions:** the `CAPTIONS` list in `src/promo/Promo.tsx`.
- **End card:** `EndCard` in `src/promo/Promo.tsx`.
- **Timings:** each scene's timings are constants at the top of its section in `src/promo/scenes.tsx`.
- **Rules:** keep claims to what `HANDOFF.md` and the README back up. Pin on Top and tab previews are deferred (milestone M7) and don't appear.

Sources and licences: [CREDITS.md](CREDITS.md).
