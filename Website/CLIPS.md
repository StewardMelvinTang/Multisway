# Trailer and clips for the landing page

The page shows the trailer and four short, silent, looping clips. The trailer is cut from the launch cut rendered by the Remotion project in [`../Promo`](../Promo/README.md); the clips are chapters of the same film, rendered again on the page's own background (composition `page-loop`). They are animated recreations of the app; none are screen recordings.

| File | Where on the page | Length | Small file (H.264) | 4K file (HEVC) | Poster |
|---|---|---|---|---|---|
| `trailer` | Under the hero | 69 s, AAC audio | `media/trailer.mp4`, 1920×1080, 60 fps | `media/trailer-4k.mp4`, 3840×2160, 60 fps | `media/trailer-poster-1280.webp` (phones) and `media/trailer-poster-2560.webp` (wide windows), made from `media/trailer-poster-2x.jpg` (2560×1440); `media/trailer-poster.jpg` (1920×1080) is the link preview picture |
| `stack` | Stack windows from any app | 12.8 s | `media/stack-light.mp4` and `media/stack-dark.mp4`, 1440×714, 30 fps | `media/stack-light-4k.mp4` and `media/stack-dark-4k.mp4`, 3840×1904, 60 fps | `media/stack-<theme>-poster-1120.webp` (phones) and `-2240.webp` (wide windows), made from `media/stack-<theme>-poster.jpg` (2240×1111) |
| `switch` | Switch in place | 13.8 s | `media/switch-<theme>.mp4` | `media/switch-<theme>-4k.mp4` | `media/switch-<theme>-poster.jpg` |
| `shape` | Shape the layout | 13.1 s | `media/shape-<theme>.mp4` | `media/shape-<theme>-4k.mp4` | `media/shape-<theme>-poster.jpg` |
| `move` | Move and resize from anywhere | 7.3 s | `media/move-<theme>.mp4` | `media/move-<theme>-4k.mp4` | `media/move-<theme>-poster.jpg` |

- **Two files per video.** The markup names the small H.264 file, which every browser plays and which is enough for a phone. `site.js` switches a video to its 4K file just before it first plays, when all of these hold: the window is at least 900 px wide and 600 px tall, the video is drawn on more device pixels than the small file has, the browser says it can decode 4K HEVC smoothly in hardware (`navigator.mediaCapabilities`), and the visitor has not asked to save data. If the 4K file fails to load or play, the video goes back to the small one. Without JavaScript the small files play. This was tested in Chromium (the desktop app's browser) on the development Mac only; in Safari and on other machines the browser's own answer decides, and it has not been watched there.
- **Why HEVC and not AV1 or WebM:** Macs decode HEVC in hardware, which 4K at 60 fps needs to play smoothly, and the 4K trailer fits under Cloudflare's file limit with it: 24.7 MB, against 105 MB for the H.264 4K file in `Promo/out` (which is encoded at a higher quality, so the two are not like for like). AV1 gave a similar size in a trial, but only recent Macs decode it in hardware. VP9 came out more than twice the size of H.264 for these clips.
- **Clips:** each is one chapter of the trailer at its full width, drawn on the page's background (`#F4F7FB` light, `#0A111E` dark, the page's `--bg`) with no chapter header and no coloured light round the display, and with the header's strip cut off the top. That makes them about 2:1, and the page shows each one across the full column, between its feature's sentence and its three points, with no frame: the edges fade out, so a close-up that runs the screen off the side has no hard edge, and a background a level or two off the page's (video is stored in YUV, so it rounds) doesn't show. The 4K file is the rendered frames as they are, not resized; the page draws a clip at most 2240 device pixels wide on a 2× screen.
- **Light and dark:** every clip has both versions. The markup names the light files; `site.js` picks the version for the page's theme before a clip first loads and swaps it in place (same moment, still playing) when the theme changes. Without JavaScript the light poster shows. All files are tagged BT.709; in Chromium the decoded background is within two levels of the page's colour in both themes. Safari has not been checked.
- **Seamless loops:** a chapter ends in a different state from where it starts, so each clip plays its chapter, holds while the camera eases back to its first framing (1.2 s; in `stack`, `switch` and `shape` the first and last framings are nearly the same, so this is mostly a still pause), then dissolves the windows back to the first frame (0.6 s) and starts again, with no fade. Every clip starts and ends at a moment when nothing on the screen moves, so the loop never freezes a moving picture or jumps into one. In `move` the dissolve takes away the freed window and puts its tab back in the stack, where the clip takes it out again; in the other three, windows dissolve from their last arrangement back to their first. `switch` starts on its chapter's first frame, with the camera moving in from the whole display.
- **Posters:** a clip's poster is a still from the middle of the clip, rendered as a picture (not taken from the video, so its colours are exact), in both themes. The page shows it before the clip loads, and instead of the clip when a visitor has Reduce Motion on. The trailer's poster is the title over the two stacks. The page shows WebP copies of the JPEGs, one for phones and one twice as wide (`site.js` picks it, and `index.html` preloads the trailer's with the same media query). Make them with `cwebp -q 80 -m 6 -sharp_yuv -resize 1120 0 <name>-<theme>-poster.jpg -o <name>-<theme>-poster-1120.webp`, and the same without `-resize` for `-2240.webp` (the trailer: 1280 and 2560, from `trailer-poster-2x.jpg`).

## Making them

```bash
Promo/scripts/render-launch-4k.sh
```

```bash
Promo/scripts/render-page-media.sh
```

```bash
Promo/scripts/render-page-loops.sh
```

The first renders the launch cut at 3840×2160 into `Promo/out` (43 minutes on the development Mac); the second cuts the trailer and its posters from that master into `media/` (about 25 minutes, most of it the two HEVC passes over the trailer). The third renders the four clips in both themes at 4K, with their posters (about an hour); `CLIPS="move" THEMES="dark"` renders only some. Each clip's stretch of the film is in `Promo/src/launch/page.tsx`.

The trailer's chapter tabs on the page (`index.html`, `.chapters`) hold the chapter start times too. If the film is re-cut, change them there as well as the clip stretches in `page.tsx`.

## Size limit and budget

Cloudflare refuses a deploy that contains a file over 25 MiB (26.2 MB), and this branch deploys on every push. The 4K trailer is the only file near that: the script works its bitrate out from the film's length to land near 24.6 MB, and stops with an error if any file in `media/` is over the limit. A longer film gets a lower bitrate, not a bigger file.

| File | Budget | Now |
|---|---|---|
| 4K trailer (HEVC, with audio) | under 25 MiB, a hard limit | 24.7 MB (2.7 Mbit/s video) |
| Small trailer (H.264, with audio) | 23 MB | 22.1 MB |
| 4K clip (HEVC) | 9 MB each | 3.5–8.5 MB (3.2–5.2 Mbit/s) |
| Small clip (H.264) | 2 MB each | 0.9–1.9 MB |
| Clip poster JPEG | 200 KB each | 109–191 KB |
| Trailer poster JPEG | 250 KB | 247 KB (the 1920×1080 one: 165 KB) |

The budgets were raised by about 10 % when the windows gained their quieter in-app detail (clock, status bars, small text), which costs bits at the same quality. They were raised again, the 4K clip by 1 MB and the poster by 30 KB, when the clips became seamless loops on the page's background: each clip gained the 1.8 s that takes it back to its first frame, Switch and Shape run to the end of their chapters, and a light poster costs more than the old dark one. A visitor downloads one file per video (one theme, small or 4K), never more. If text looks soft in a clip, lower its `-crf` in the script by 2; if a file goes over budget, raise it by 2. `Promo/out/launch-4k.mp4` (about 105 MB, H.264) is the file for uploading to a video host, not for this page.

## What each clip shows

- **`stack`** (bars 5–10 of the trailer): a calendar window opens over two stacks and is Shift-dragged onto the right zone, joining its stack. A chat tab is dragged to the left zone. The style button turns the tab bars into pills, Photos is clicked in the pill, and the button turns them back.
- **`switch`** (bars 11–16): the view moves in from the whole display and three tabs are clicked; the view tilts and the stack fans out while Next is pressed four times and Previous once; then the picker, "BU" and Return bring the Budget window forward.
- **`shape`** (bars 17–22): four layouts in turn with windows filling the new zones, a drag on the line between two windows, and Split Below from a tab's menu.
- **`move`** (bars 23–25): told differently from the trailer (`PageMove` in `Promo/src/launch/move.tsx`). The Browser tab is dragged out of the left stack and let go on the line between the zones, which frees its window in the middle of the screen; it is then dragged from the middle of its content with ⌥⌘ held, and resized with a right-drag from the same spot. The trailer's Move chapter still opens a new window instead.

Two of these views are illustrations, and one small line under the features says so: the fanned stack (in the app only the front window is in the zone), and windows filling a new layout's zones on their own (new zones start empty). `../Promo/README.md` lists every simplification.

## The trailer on a video host

The 80-second promo that the page used to offer as a "tour" is no longer on the page; its file is kept as `Promo/out/promo.mp4`.

Before uploading the trailer anywhere, read the music licence note in [`../Promo/CREDITS.md`](../Promo/CREDITS.md). The page keeps its own player after that (decided on 2026-11-27), so nothing on the page changes when the trailer goes up elsewhere.

## If you replace a clip with a real recording later

Keep the file names, the sizes and the budgets above, and make both files for each clip (or take `data-sharp` off its `<video>` in `index.html` if there is no 4K one). Change `width`, `height` and the `.clip` aspect ratio in `styles.css` together if the size has to differ. Update the clip's `<figcaption>` in `index.html` if the recording shows something different, and the line under the features that says the clips are recreations.

**Privacy.** Tabs show window titles. Check every frame for names, email addresses, real file names, user and host names, notifications and browser history.

**Windows.** Use only test windows. `Tests/TabFixture` can open scriptable ones. Don't record with personal apps open.

**Screen setup.**
- Dark appearance, a plain dark wallpaper and Do Not Disturb.
- Leave the Dock and Multisway settings as they are unless the shot needs otherwise.

**Recording and encoding.** Record with **⌘⇧5** and **Show Mouse Clicks** on, crop to about 2:1, then encode with ffmpeg (MP4 only, as above):

```bash
ffmpeg -i raw.mov -vf "crop=iw:iw*714/1440,scale=1440:714:flags=lanczos,fps=30" -c:v libx264 -preset slow -crf 24 -pix_fmt yuv420p -movflags +faststart -an media/<name>.mp4
```

```bash
ffmpeg -i media/<name>.mp4 -ss 2 -frames:v 1 -q:v 4 media/<name>-poster.jpg
```
