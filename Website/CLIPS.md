# Trailer and clips for the landing page

The page shows the trailer and three short, silent, looping clips. All of them are cut from the launch cut rendered by the Remotion project in [`../Promo`](../Promo/README.md). They are animated recreations of the app; none are screen recordings.

| File | Where on the page | Length | Size | Files |
|---|---|---|---|---|
| `trailer` | Under the hero | 57 s, 60 fps, AAC audio | 1920×1080 | `media/trailer.mp4`, `media/trailer-poster.jpg` |
| `stack` | Stack windows from any app | 10.6 s | 1440×714 | `media/stack.mp4`, `media/stack-poster.jpg` |
| `switch` | Switch in place | 10.9 s | 1440×714 | `media/switch.mp4`, `media/switch-poster.jpg` |
| `shape` | Shape the layout | 10.9 s | 1440×714 | `media/shape.mp4`, `media/shape-poster.jpg` |

- **Clips:** each is one chapter of the trailer at its full width and at 30 fps, with only the strip that holds the chapter's header cut off the top. That makes them about 2:1, and the page shows each one across the full column, between its feature's sentence and its three points. The sides are not cropped, because the trailer's close-ups put the frame's left edge between two tabs and a narrower crop would slice a tab's title. A chapter ends in a different state from where it starts, so each clip fades in from and out to the backdrop colour and loops on that.
- **Posters:** a clip's poster is a frame from the middle of the clip. The page shows it before the clip loads, and instead of the clip when a visitor has Reduce Motion on. The trailer's poster is the title over the two stacks.
- **No WebM:** for these clips VP9 came out more than twice the size of H.264, which every current browser plays.

## Making them

```bash
Promo/scripts/render-launch.sh
```

```bash
Promo/scripts/render-page-media.sh
```

The first renders the launch cut into `Promo/out`; the second cuts the trailer, the three clips and the posters from it into `media/`. Clip times and the crop are at the top of the second script.

## Size budget

| File | Budget | Now |
|---|---|---|
| Trailer MP4 (with audio) | 20 MB | about 16.8 MB |
| Feature MP4 | 1.5 MB each | 0.8–1.2 MB |
| Poster JPEG | 150 KB each | 45–140 KB |

If text looks soft, lower `-crf` in the script by 2; if a file goes over budget, raise it by 2. The 4K render (`Promo/out/launch-4k.mp4`, about 74 MB) is for uploading to a video host, not for this page.

## What each clip shows

- **`stack`** (bars 5–10 of the trailer): a calendar window opens over two stacks and is Shift-dragged onto the right zone, joining its stack. A chat tab is dragged to the left zone. The style button turns the tab bars into pills and back.
- **`switch`** (bars 11–16): three tabs are clicked; the view tilts and the stack fans out while Next is pressed four times and Previous once; then the picker, "BU" and Return bring the Budget window forward.
- **`shape`** (bars 17–22): four layouts in turn with windows filling the new zones, a drag on the line between two windows, and Split Below from a tab's menu.

Two of these views are illustrations, and one small line under the features says so: the fanned stack (in the app only the front window is in the zone), and windows filling a new layout's zones on their own (new zones start empty). `../Promo/README.md` lists every simplification.

## The trailer on a video host

The 80-second promo that the page used to offer as a "tour" is no longer on the page; its file is kept as `Promo/out/promo.mp4`.

Before uploading the trailer anywhere, read the music licence note in [`../Promo/CREDITS.md`](../Promo/CREDITS.md). The page keeps its own player after that (decided on 2026-11-27), so nothing on the page changes when the trailer goes up elsewhere.

## If you replace a clip with a real recording later

Keep the file names, the 1440×714 size and the budgets above. Change `width`, `height` and the `.clip` aspect ratio in `styles.css` together if the size has to differ. Update the clip's `<figcaption>` in `index.html` if the recording shows something different, and the line under the features that says the clips are recreations.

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
