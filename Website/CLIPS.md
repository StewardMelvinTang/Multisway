# Trailer and clips for the landing page

The page shows the trailer and four short, silent, looping clips. The trailer is the launch film of 25 December 2026, and three clips are chapters of it. `stack` has a scene of its own, made a day later in the same picture and with the same windows. They are animated recreations of the app; none are screen recordings.

| File | Where on the page | Length | Small file (H.264) | Sharp file (HEVC) | Still |
|---|---|---|---|---|---|
| `trailer` | Under the hero | 90.6 s, AAC audio | `media/trailer.mp4`, 1920×1080, 60 fps | `media/trailer-1440p.mp4`, 2560×1440, 60 fps | `media/trailer-poster-1280.webp` (phones) and `-2560.webp` (wide windows); `media/trailer-poster.jpg` (1920×1004) is the picture for link previews |
| `stack` | Stack windows from any app | 17.4 s | `media/stack.mp4`, 1440×714, 30 fps | `media/stack-2400.mp4`, 2400×1190, 60 fps | `media/stack-poster-1120.webp` (phones) and `-2240.webp` (wide windows); with Reduce Motion or without JavaScript `media/stack-still-1120.webp` and `-2240.webp` |
| `switch` | Switch in place | 11.7 s | `media/switch.mp4` | `media/switch-2400.mp4` | `media/switch-poster-1120.webp`, `-2240.webp` |
| `shape` | Shape the layout | 11.9 s | `media/shape.mp4` | `media/shape-2400.mp4` | `media/shape-poster-1120.webp`, `-2240.webp` |
| `move` | Move and resize from anywhere | 8.7 s | `media/move.mp4` | `media/move-2400.mp4` | `media/move-poster-1120.webp`, `-2240.webp` |

## How the page uses them

- **Two files per video.** The markup names the small H.264 file, which every browser plays and which is enough for a phone. `site.js` switches a video to the file in its `data-sharp` just before it first plays, when all of these hold: the window is at least 900 px wide and 600 px tall, the video is drawn on more device pixels than the small file has (for the trailer the screen's width counts, because it can go full screen), the browser says it can decode 4K HEVC smoothly in hardware (`navigator.mediaCapabilities`), and the visitor has not asked to save data and is not on a connection as slow as 2G. If the sharp file fails to load, or breaks off while it plays, the video goes on from the same place with the small one. So does a clip whose sharp file comes too slowly: once it has run dry twice or stood for two seconds, it and the clips after it use the small file (on such a line several sharp ones at once stand still more than they move). Without JavaScript the trailer plays its small file and the clips show their stills.
- **Why the sharp files are not 4K.** The clips: beside its words a clip is 880 px wide at 1440 and 968 at most, so 1936 device pixels on a 2× screen, and up to three play at once. At that size 2400 px look the same as 4K (compared frame by frame), load in half the time and take 40 % of the decoding. The trailer: Cloudflare takes no file over 25 MiB. At 90.6 seconds that leaves 2.1 Mbit/s for the picture, too little for 4K at 60 fps. The player is at most 2640 device pixels wide (on a 2× screen), which 2560 × 1440 all but fills; only full screen on a large display would show more.
- **Why HEVC and not AV1 or WebM:** Macs decode HEVC in hardware, which several sharp videos at 60 fps need to play smoothly. AV1 gave a similar size in a trial, but only recent Macs decode it in hardware. VP9 came out more than twice the size of H.264 for the clips.
- **One version.** The film exists only in light, and so do the clips. A light frame stands well on the dark page, as the trailer does. (The clips before these had a dark version too, and `site.js` changed them with the theme.)
- **Stills.** In each clip a still lies over the video (`<picture>` in `index.html`) until the video has drawn its first frame. It stays with Reduce Motion, without JavaScript, if a clip can't load, and where the browser refuses to play a clip by itself (an iPhone in Low Power Mode); the button on the clip then says play. `stack` has two: normally its first picture, because it begins with free windows and a still with full stacks would jump as it starts; with Reduce Motion, where it waits for a click, and without JavaScript, where it never plays, the finished stacks. The browser picks one of the two sizes and loads it only as the clip comes near; how near is its own choice, so on a phone the second clip's still, or all four, can load before any scrolling. The trailer's still is the video's `poster`, because it is in the first view: the markup names the phone's, `site.js` puts in the wide one, and `index.html` preloads the right one with the same media query. On a wide window both get loaded (45 KB more than needed). After the first press a copy of it stays on top until the film has come out of black.
- **Frame:** `stack` goes across the full column, 1200 px wide at 1440 and 1320 at most. From 1080 px up the page shows the other clips beside their words, 880 px wide at 1440 and 968 at most; on narrower windows they go across the full column too. It has a rounded frame with a hairline. The caption and the three hints are text on the page.

## Rules for the files

- **Both files, always.** A Mac with a Retina display plays the sharp one, so a sharp file left over from an older film would show that film there.
- **A changed film gets a new address.** When a file is replaced under its old name, raise the number after `?v=` in `index.html` (for the trailer in three places: the source, the link in it and `data-sharp`). The parts of a video that a browser asks for come without a rule on how long to keep them, so it could go on showing the old film, or mix the two. The trailer is at `?v=2` since 28 December 2026: "Floating window" at 23 s, and ⌃⌥ as the keys from 57 to 63 s.
- **Encoding:** MP4 with `-movflags +faststart` and BT.709 tags. The small files are H.264 (clips 30 fps, the trailer 60), the sharp ones HEVC, 10-bit, 60 fps, tagged `hvc1` (WebKit doesn't play `hev1` and falls back to the small file). The small ones keep to H.264 levels that older phones decode in hardware: 4.0 for the clips, 4.2 for the trailer. The clips have no sound.
- **Shape:** 1440 × 714 for the clips (2400 × 1190 for the sharp file) and 16:9 for the trailer. A clip is the film's full width without the strip above the Mac, where the caption stands in the film (1920 × 952 from 98 px down).
- **Loop:** the page repeats a clip with a plain cut, so its last frame has to lead into its first. No dissolves: two pictures on top of each other look like a mistake.
- **No words in the picture:** the page has the caption and the hints. `switch` alone shows the keycaps that go down with each press, because they are the only sign of what makes the windows change. On a phone a clip is about 350 px wide, so type that should be read there has to be 44 px at 1440.
- **Corners:** in a 1440 px wide picture, nothing important within 60 px of a corner, or in the lower right 200 × 200 px, where the pause button is. A phone sets these numbers: there the button and the corners take up more of the clip.
- **Stills:** a clip's still is a moment when nothing moves and the point of the clip can be seen, since visitors with Reduce Motion see nothing else. (`stack` has a second set for them, `stack-still`; its poster is the first frame.) For the trailer it is the film's final scene, at the owner's wish (25 December): the devices at the left, the name and its two lines at the right. It is the 4K film's frame at 84.15 s, the last one before the film's own button comes in, because that button promises a download that doesn't exist yet. It is cut to 3600 × 2025 (`crop=3600:2025:0:120`), so that the devices are larger. The play button stands in the middle; on a phone it is 48 px, so that it doesn't cover the app icon. It is the first big picture a visitor waits for: keep the small one near 50 KB and the large one near 130 KB. The picture for link previews stands alone, so there the name belongs in it: the same two stacks under "This is Multisway", in the 1.91:1 that most sites cut to, with the rest taken off the foot. (Not the film's end card, as long as its button promises a download that doesn't exist.)
- **Tones of the stills.** macOS draws a video tagged BT.709 with that standard's camera curve (about a gamma of 1.961), so its mid-tones come out lighter than a picture's: 117 of 255 is drawn as 126. With plain stills the wallpaper turned lighter in one step as a clip began, so each clip's still is given the same curve before it is encoded (`Promo/scripts/page-still.py`). Measured in Edge and WebKit, still and video are now at most two levels apart.
- **When the pictures change,** change the words that describe them: the five `<figcaption>`s and the link picture's description (`og:image:alt`, `twitter:image:alt`) in `index.html`, the same description in `privacy/index.html`, and "What each clip shows" below. When the trailer's length changes: `data-duration` in `index.html`, the start of the trailer's `<figcaption>`, `llms.txt`, `README.md` and the table above. On `main`, the repository's own `README.md` shows the trailer and the clips too: the length in two places, the pictures in `.github/assets/` (`trailer.jpg`, and a light and a dark one for each clip) and their alt texts.

## Making them

```bash
FILM=/full/path/to/the-4k-film.mp4 Promo/scripts/render-page-media.sh
```

```bash
Promo/scripts/render-page-loops.sh
```

The first makes the trailer's two files and its pictures from the finished film: about a quarter of an hour. The second renders the four clips in 4K and encodes them, with their stills: about an hour and three quarters on a Mac with 16 GB of memory. The page's sharp files are encoded from the same frames with `scale=2400:1190` in place of 3840:1904 and 4.6 MB as the aim. For `stack` the aim is 7.6 MB, with `zones=0,209,b=1.5/984,1045,b=1.5` in the x265 settings: it is half as long again, and those frames show the wallpaper, whose fine clouds need more than windows do. `CLIPS="move"` renders only some, and `SCALE=0.75 MEDIA=/tmp/x` gives a quick look in about 25 minutes, without the sharp files. The frames stay in `Promo/out/page` and are used again; if the film's code is newer than they are, the script stops and says so. What happens in the clips is in `Promo/src/v5/clips.tsx`, and for `stack` in `Promo/src/v5/stackclip.tsx`; the film itself comes from `Promo/scripts/render-v5.sh`. The poster of `stack` is its frame 0. The finished stacks of `stack-still` are frame 600, drawn once more with the property `bare`, which leaves the pointer out. The script hands every clip's still to `page-still.py`, which makes both sizes in the tones of the video.

## Size limit and budget

Cloudflare refuses a deploy that contains a file over 25 MiB (26.2 MB), and the branch it builds from deploys on every push. Only the two trailer files are near that; the scripts work their bitrate out from the film's length, and stop with an error if any file is over the limit. A longer film gets a lower bitrate, not a bigger file.

| File | Budget | Now |
|---|---|---|
| Sharp trailer (HEVC, with audio) | under 25 MiB, a hard limit | 25.5 MB |
| Small trailer (H.264, with audio) | under 25 MiB, a hard limit | 25.5 MB |
| Sharp clip (HEVC) | 5 MB each, `stack` 8 MB | 4.5–4.6 MB, `stack` 8.0 MB |
| Small clip (H.264) | 3 MB each, `stack` 4 MB | 1.2–3.0 MB, `stack` 3.6 MB |
| Clip still, 1120 and 2240 px | 80 KB and 190 KB each | 48–71 KB and 127–182 KB |
| Trailer still, 1280 and 2560 px | 60 KB and 140 KB | 45 KB and 114 KB |
| Link picture | 300 KB | 256 KB |

A visitor downloads one file per video, and a clip only once it is scrolled to. The sharp clips are encoded in two passes to a set size, because by quality alone the fine grain of the backdrop takes far more. The small ones go by quality: if text looks soft in one, lower its `-crf` by 2; if it goes over budget, raise it by 2.

## What each clip shows

- **`stack`:** two free windows lie on the wallpaper. Reference and then Inbox are dragged with Shift held, each to its zone, and fill it: one window in a zone has no tabs. Calendar opens and is dropped on Reference: the first stack, and the tab bar comes. Five more apps open and go into the zones on their own, each adding a tab. The chat tab is dragged from the right stack to the left zone. The style button turns both tab bars into pills; in the left pill This week is clicked, and then that pill's own style button, which brings both tab bars back. The desktop is swiped to the next one, with two free windows, and that is the first picture. (The change from few windows to many is not a change of desktop: the app keeps one stack for a zone, whatever desktop its windows are on, so both desktops would show the same tabs.)
- **`switch`:** the view moves in on the right stack and two tabs are clicked; the view tilts and the stack fans out while Next is pressed three times and Previous three times. The stack closes, and a click on Photos leads back to the first frame.
- **`shape`:** five layouts in turn with windows filling the new zones, a drag on the line between two windows, Split Below from a tab's menu, and back to the first layout.
- **`move`:** a folder window opens over the zones, is dragged from the middle of its content with ⌃⌥ held, and made larger with two right-drags. Then it is closed.

Two of these views are illustrations, and one small line under the features says so: the fanned stack (in the app the other windows stay hidden behind the front one), and windows going into zones on their own, at the start of the trailer, in the middle of `stack` and when a layout is chosen (in the app you put them there, with the mouse or with ⌃⌥1 and ⌃⌥2, and new zones start empty).

## The trailer on a video host

Before uploading the trailer anywhere, read "Music" in [Promo/THIRD-PARTY.md](../Promo/THIRD-PARTY.md): what the song's licence forbids (registering the film's sound with Content ID, for one) and where to send a claim. The page keeps its own player after that (decided on 2026-11-27), so nothing on the page changes when the trailer goes up elsewhere.

## If you replace a clip with a real recording later

Keep the file names, the sizes and the budgets above, and make both files and both stills for each clip (or take `data-sharp` off its `<video>` in `index.html` if there is no sharp one). Change `width`, `height` and the `.clip` aspect ratio in `styles.css` together if the size has to differ. Update the clip's `<figcaption>` in `index.html` if the recording shows something different, and the line under the features that says the clips are recreations.

**Privacy.** Tabs show window titles. Check every frame for names, email addresses, real file names, user and host names, notifications and browser history.

**Windows.** Use only test windows. `Tests/TabFixture` can open scriptable ones. Don't record with personal apps open.

**Screen setup.** Light appearance, a plain light wallpaper and Do Not Disturb. Leave the Dock and Multisway settings as they are unless the shot needs otherwise.

**Recording and encoding.** Record with **⌘⇧5** and **Show Mouse Clicks** on, crop to about 2:1, then encode with ffmpeg (MP4 only, as above):

```bash
ffmpeg -i raw.mov -vf "crop=iw:iw*714/1440,scale=1440:714:flags=lanczos,fps=30" -c:v libx264 -preset veryslow -level 4.0 -crf 25 -pix_fmt yuv420p -x264-params colorprim=bt709:transfer=bt709:colormatrix=bt709 -movflags +faststart -an media/<name>.mp4
```

```bash
ffmpeg -i raw.mov -vf "crop=iw:iw*714/1440,scale=2400:1190:flags=lanczos,fps=60,format=yuv420p10le" -c:v libx265 -preset slow -crf 24 -tag:v hvc1 -x265-params colorprim=bt709:transfer=bt709:colormatrix=bt709 -movflags +faststart -an media/<name>-2400.mp4
```

The still, two seconds in, straight from the recording:

```bash
ffmpeg -ss 2 -i raw.mov -vf "crop=iw:iw*714/1440" -frames:v 1 <still>.png
```

```bash
cwebp -q 80 -m 6 -sharp_yuv -resize 1120 0 <still>.png -o media/<name>-poster-1120.webp
```

```bash
cwebp -q 80 -m 6 -sharp_yuv -resize 2240 0 <still>.png -o media/<name>-poster-2240.webp
```
