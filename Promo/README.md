# Multisway film, page clips and earlier cuts

This folder is a [Remotion](https://www.remotion.dev) project. It renders:

- the film, 90.6 seconds in 4K with music and sound effects (composition `v5`, `src/v5/`): the trailer on the landing page in `../Website`;
- the landing page's four clips (compositions `v5-clip-*`, `src/v5/clips.tsx`): three chapters of the film that loop without a cut or a fade, and `stack`, which has a scene of its own (`src/v5/stackclip.tsx`);
- the 69-second launch cut (composition `launch`) and its four feature loops on a light or dark background (`page-loop`, `src/launch/page.tsx`), which the page showed until December 2026;
- the 80-second promo, with the same music (composition `promo`), an earlier and longer take that is no longer on the page;
- five older looping clips (compositions under "Loops"), which the page used before and no longer does.

Everything on screen is an animated recreation drawn in React. No screen recordings, real windows or Screen Recording permission are involved. This folder is not part of the Xcode project.

## Set up

Node.js 20.19 or later is needed, and so is ffmpeg (`brew install ffmpeg`) for the render scripts.

```bash
scripts/setup.sh
```

```bash
scripts/fetch-music.sh
```

The second command downloads the promo's music from Mixkit into `public/music/`. The track isn't kept in Git, because Mixkit's terms don't allow sharing the file on its own (see [CREDITS.md](CREDITS.md)). `render-promo.sh` runs it for you when the file is missing.

The repository is on an exFAT SSD, where `node_modules` is slow and about 15 times larger. So `setup.sh` installs the packages in `~/Library/Caches/Multisway/promo` and links `node_modules` to them, the same way DerivedData is kept on internal storage. Run `npm install` there, not here; the script explains how to add a package.

## Preview

```bash
npx remotion studio
```

The Studio opens at http://localhost:3000. Its main entries:

- `v5` and `v5-clip-*`: the film and the page's clips at 60 fps. They need the pictures of the devices (`public/studio/`, about 2 GB of PNGs made in Blender) and the film's sound, which are not in Git (`.gitignore` says why).
- `launch`: the 69-second launch cut at 60 fps, with music and sound effects.
- `promo`: the 80-second video at 60 fps, with music.
- **Loops**: five older clips at 30 fps, no longer on the page.

## Render

```bash
scripts/render-loops.sh
```

This writes `hero`, `stack-switch`, `tab-drag`, `shift-snap` and `linked-resize` to `out/loops`, each as an MP4, a WebM and a poster JPEG. The landing page used these before it switched to clips cut from the launch cut; nothing uses them now. Pass clip names to render only some of them, for example `scripts/render-loops.sh hero`.

```bash
scripts/render-promo.sh
```

This writes `out/promo.mp4` (1920×1080, 60 fps, H.264 with AAC audio) and `out/promo-poster.jpg`. The page no longer plays the promo.

```bash
scripts/render-launch.sh
```

For the 4K version (3840×2160 at 60 fps, drawn at twice the size, not upscaled):

```bash
scripts/render-launch-4k.sh
```

It writes `out/launch-4k-master.mp4` (a near-lossless master, about 300 MB), `out/launch-4k.mp4` (about 105 MB, for sharing and for uploading to a video host) and `out/launch-4k-poster.png`. It took 43 minutes on a 16 GB Mac. It renders three frames at a time with the flip's motion-blur wrapper turned off: at 4K the wrapper runs the browser out of memory and spoils frames, and it has no visible effect in this film (below, "Added for the launch cut").

To look at single frames without rendering the film, `node scripts/stills.mjs <folder> <scale> <T> [<T> ...]` renders stills of the launch cut at the given times (in 30 fps units, as in `src/launch/timeline.ts`) with one bundle and one browser.

`scripts/render-launch.sh` writes the 1080p launch cut to `out/launch.mp4` (plus a master and a poster). Neither script touches `../Website/media`: the page shows the film of `src/v5/` now, not the launch cut.

The film (compositions `v5` and `v5-clip-*`, `src/v5/`) is rendered by `scripts/render-v5.sh`, whose head explains its options. For the page, its two files and posters are made from the finished 4K film (about half an hour, most of it the two HEVC passes):

```bash
FILM=out/v5/film-4k60.mp4 scripts/render-page-media.sh
```

The page's four clips have no headline and no hint chips. Three are chapters of the film, rendered again; `stack` has its own scene and begins on an ordinary desktop with two free windows (about two hours for all four in 4K on a 16 GB Mac):

```bash
scripts/render-page-loops.sh
```

They loop without a cut or a fade: each ends in something one does in the app that leads back to its first picture (`src/v5/clips.tsx`). To check a new ending, compare the last frame with the first; only single letters may differ, by less than a pixel.

High-quality masters go to `out/`, which Git ignores. All five loops render in about 40 seconds on the development Mac, and the promo in about 4 minutes.

## Layout

| Path | What it holds |
|---|---|
| `src/stage/` | One set of scene parts, sized in points so the same scene renders at any size. `Screen` (desktop, wallpaper, menu bar, camera), `Window` (the stand-in apps, with extra detail in the launch cut; lift and tilt while dragged), `StackBars` (pill and tab bar), `Overlays` (pointer, zone highlight, lifted tab, divider and grip, Layout menu), `Mark` (the mark, part by part), `Text` (kinetic type), `Fx` (backdrop, grain, flash) |
| `src/loops/` | The five older loops, no longer on the page. Each one ends on its first frame, or cross-fades back to it |
| `src/promo/` | The promo, one file per section: `opening.tsx` (cold open and logo), `product.tsx` (the continuous desktop), `features.tsx` (feature list and two displays), `end.tsx` (end card). `kit.tsx` has the display, captions, keycaps, drags and the zone morph; `Promo.tsx` puts the sections, motion blur and music together |
| `src/launch/` | The launch cut, one file per section: `open.tsx` (the pile and the flip), `stack.tsx`, `switch.tsx`, `shape.tsx` (with the second display), `move.tsx`, `touch.tsx` (the laptop's pills and the hand), `end.tsx`. `space.tsx` is the 3D stage (a display with its wallpaper and bezel, and layers above it); `devices.tsx` draws the laptop base and monitor stand it can grow into; `camera.ts` is the camera path; `kit.tsx` has the camera easing, the backdrop, the chapter header, the hint chip and the pointer; `timeline.ts` has the section starts and the chapter sentences; `sound.ts` lists the sound cues and `sfx.gen.ts` (generated) the effects' lengths; `Launch.tsx` puts it together |
| `public/sfx/` | The launch cut's sound effects, generated by `scripts/make-sfx.mjs` |
| `src/lib/` | `motion.ts` (easing curves, analytic springs, continuous Hermite paths, drift), `time.ts` (the T clock and the music's beat grid), `anim.ts` (the loops' older keyframe helpers), `layout.ts` (zone geometry) |
| `public/` | The brand marks and lockups from the icon pack, the fonts with their licences, and `music/` (fetched, not in Git) |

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
- **Video overlays that aren't app UI:** the zone grid morphing through layouts and the rolling layout name are illustrations for the video. In the picker scene the typed letters appear as keycaps; the app shows the filter by dimming tabs that don't match, as the video does.
- **Motion is smoothed for video.** Dragged windows trail the pointer slightly and lean into the motion, raised windows dissolve to the front over a few frames, and stack switches cross-fade. The app snaps windows without these flourishes; it doesn't bounce them either, so window springs never overshoot.
- **Apps, windows and fonts are stand-ins.** The scenes use invented apps ("Reference.pdf", a browser on example.com, "Ideas" notes and a Terminal) with original icons, neutral window controls and Inter instead of the system font.

## Promo storyboard (80.3 s, 60 fps, cut to the music)

The music is "Funkee Monkeee" (Mixkit), 120 BPM: one beat is 0.5 s and one bar 2 s, the first beat 0.247 s in. Every scene starts on a bar, and the arrivals (snaps, clicks, the logo) land on beats. `scripts/analyze-music.mjs` prints the beat grid and checks the energy lifts at 8.25, 24.25 and 56.25 s.

| Time (bars) | Scene | On screen |
|---|---|---|
| 0:00–0:08 (1–4) | Cold open | A reference PDF; windows pile on top on the beats ("You keep a reference open." → "Then the work *piles up.*"). Windows keep coming to the front and a label says "Your reference keeps getting **buried.**". The desk blurs back for "Give every window **its own place.**", the words filling a box |
| 0:08–0:12 (5–6) | Logo | On the drop, the box morphs into the mark's fixed pane; the front window draws in glowing outlines and fills; the waiting window swings in on the beat; "Multisway" slides out from behind the mark, a light sweeps it; the camera flies through the front window (motion blur) |
| 0:12–0:16 (7–8) | Layouts | The desktop settles into its display. The zone grid morphs through seven layouts, one per beat, with the name rolling below. "12 built-in layouts. *Or draw your own.*" |
| 0:16–0:24 (9–12) | Snapping | Shift-drag: the PDF lifts, trails the pointer and settles into the left zone; the browser into the right. "Hold Shift. *Drop it in a zone.*" |
| 0:24–0:34 (13–17) | Stacks | Notes and Terminal join the right stack; the pill springs in and grows; the camera glides in; hover opens the pill, a click picks Notes, ⌃⌥E twice. "Stack windows from any app. *Switch in place.*" |
| 0:34–0:40 (18–20) | Pill or tab bar | The display shrinks into one glowing panel; the pill morphs into a tab bar; × on hover; tab clicks; the panel grows back. "Pill or tab bar. *Your call.*" |
| 0:40–0:48 (21–24) | Tab drag | The Terminal tab is dragged into the left zone and joins it; the browser tab is pulled out and brought back to cancel. "Drag a tab *to another zone.*" → "Changed your mind? *Bring it back.*" |
| 0:48–0:56 (25–28) | Keyboard | ⌃⌥W and typing "Doc" pick the browser; ⌃⌥← sends it into the left stack and back with ⌃⌥→. "Pick a window *by typing its title.*" → "Or move it *with ⌃⌥ and an arrow.*" |
| 0:56–1:08 (29–34) | Also built in | On the biggest lift the display swings right in 3D (motion blur). A list lights item by item while it plays: the Layout menu, a divider drag, Split Below from a tab's menu, then Stacks that come back and Leave apps alone |
| 1:08–1:12 (35–36) | Displays | A second display slides in; its windows snap into Three Columns on the beats. "Each display keeps *its own layout.*" |
| 1:12–1:20 (37–40) | End card | The PDF, browser and notes fly off the display and become the mark's three shapes; the wordmark emerges; tagline and "Join the private beta waitlist" rise; the cursor clicks on the beat; a light sweeps the button; the music fades out |

### What each caption rests on

| Caption or scene | Source |
|---|---|
| 12 built-in layouts, or draw your own | README "Place and switch windows", "Create and resize layouts" |
| Hold Shift, drop it in a zone | README "Drag to snap and pick a window" |
| Stack windows from any app; the pill; ⌃⌥E | README "Place and switch windows", "Drag to snap and pick a window" |
| Pill or tab bar; the style button; × on hover | README "Pill or tab bar", "Close a window from its tab" |
| Drag a tab to another zone; bring it back to cancel | README "Drag a tab to another zone" |
| Pick a window by typing its title (⌃⌥W) | README "Drag to snap and pick a window" |
| Move it with ⌃⌥ and an arrow; it joins the stack there | README "Move windows with the keyboard" |
| Resize neighbours together | HANDOFF M4; README "Create and resize layouts" |
| Split Below from a tab's menu | README "Drag to snap and pick a window" |
| Stacks that come back; leave apps alone | README "Drag to snap and pick a window", "Leave an app alone" |
| Each display keeps its own layout | README "Several displays" |
| Join the private beta waitlist | HANDOFF M6 |

## Launch cut storyboard (68.9 s, 60 fps, cut to the music)

The launch cut is a second take on the promo, made after the 80-second version was reviewed: shorter, with the product on screen within five seconds and one idea per section. The 80-second promo is unchanged; the page now plays the launch cut as its trailer and no longer offers the promo.

**What it changes, and why.** The 25 reference trailers were looked at again for how they open: the first twelve seconds of each, one frame per second, so the times below are approximate. Nineteen of them spend most of that time on people (a founder talking, or a sketch) or on footage and text cards. These six are led by motion graphics or the product:

| Trailer | Opens with | Name or product first seen | The problem, in the first 12 s |
|---|---|---|---|
| Alkera | Its name, then a short line over fast cuts | Name at 0 s | One four-word line, then a second line |
| Neomatter | A founder for about 2 s, then documents piling up | Mark at about 10 s | Shown (the pile), then one line |
| Studio 3.0 | A logo build | Name at about 3 s, product at about 6 s | Skipped |
| Jinko | A prompt typed into a search bar | About 1 s | Skipped |
| Sona8 | The product with a caption | 0 s | One caption |
| Suno Studio | Footage with product close-ups | Name at 0 s, product at about 1 s | Skipped |

- None of the six explains the problem in more than a line or two. The 80-second promo used four sentences and twelve seconds before its first product scene.
- Neomatter is the closest precedent for this cut's opening: a pile, one line, then the name. It takes about ten seconds; this cut takes four, because the pile is already the product's subject.
- So the launch cut shows the problem without explaining it (windows pile up on the first one, and the camera swings round to show how deep the pile is), asks one question ("Where did that window go?"), and answers on the music's first lift with the title ("This is Multisway.") while the same windows come round in two stacks.
- Web search results on launch videos were skimmed as well; they agree on a short hook and showing the product early, but they are agency and vendor posts, so they count as opinion ([CREDITS.md](CREDITS.md)).

**How the opening was tested.** Not on people. Two fresh AI reviewers, given stills and no other context, were asked what the product is and what problem it solves:

- From seven stills of the first seven seconds (an earlier version with seven windows in the pile), the reviewer named the problem and the product correctly and asked how the windows got there. The first chapter was moved up to answer that.
- From sixteen stills across the whole film, the reviewer described the three-chapter structure and each feature, read the fanned stack as an illustration (after wondering for a moment whether it was a real 3D switcher), and called the pile "tame". The pile was then enlarged to nine windows that arrive faster and faster.
- From eight stills of the nine-window opening, the reviewer named the product and the problem (high confidence that it is a window tiler, medium on the stacking), rated the mess 3 out of 5 ("staged, not chaotic") and said the tab bars, the part that sets the app apart, were the smallest thing on screen after the flip. The pile now fills in sooner, and after the flip the camera moves in on the tab bars while each tab lights up. That last change has only been checked by eye, not re-tested.

**Second pass, after the product owner watched it (2026-11-27).** These were changed on their notes, and checked on stills and frame sequences only:

- The first line is now a question, "Where did that window go?", and "This is Multisway." fills the frame on the lift before moving down.
- Chapter titles no longer fill the frame: each chapter's whole sentence appears at once, centred above the display, and the three progress marks are gone.
- The display has its own warm wallpaper and a bezel, so it no longer blends into the dark backdrop.
- The layout section shows windows snapping into each layout's zones, without layout names.
- Next and Previous turn the fanned stack with one reversible move.
- Camera moves start and end at rest on a stronger easing curve, and a move in on the display takes the header with it, so the header is out of frame during close-ups. The close-up on the tab bars after the flip (added after the first pass's third cold read) became a smaller move that keeps the whole display in the frame.
- The ending has a laptop and a monitor on the left and the mark, wordmark, tagline and button on the right. The windows no longer turn into the mark.
- The hint chip is larger, and the backdrop and end card no longer pulse on the beat.

**Third pass, on the product owner's next notes (2026-11-27).** The desktop's menu bar had no font set and fell back to a serif; it is Inter now. The "Click a tab." chip is gone, the chip's glass is more transparent, the resize line reads "One drag resizes both windows.", and the second-display scene has its own header. The laptop and monitor are rebuilt in 3D, in silver, and appear as soon as the camera pulls back (the laptop was then redrawn twice: with a realistic keyboard deck, after the owner called the first one unrealistic, and then as projected vector art, because the edge where two CSS 3D planes met came out jagged); the end card follows directly, two bars earlier, with its delays shortened by a quarter, a credit line, and a band of light that crosses the logo. Sound effects were added throughout (next section). The film is 3 s shorter. Checked on stills, frame sequences and audio measurements.

**Fourth pass (2026-11-27).** The product owner watched that cut with sound, liked it, and asked for small changes: clicks, pops and keys 13 % louder; the header's changes made consistent (it now stays put and changes one way only); "multisway.com" on the end card, small under the button and then, after the click, as the button's own label; and the credit line a second later.

One fresh AI reviewer then read sixteen stills of the new first eight seconds, with no other context. It named the product as a window organiser (medium confidence), could not tell which window "that window" was (3 out of 5 for the line), rated the mess 2 out of 5 ("a staged, neat cascade") and said the change from mess to order is hidden behind the title. In answer, the first window is now outlined from the first frame so it can be followed into the pile, several windows hang off the display's edges, and the title holds the frame for 1.2 s instead of 1.5 s with a lighter blur. Those answers were checked by eye only. The title still covers the moment the display comes round; that was the product owner's request, and the Stack chapter right after it shows how windows get into a stack.

The track starts two bars (4 s) in, so its lifts land at 0:04, 0:20 and 0:52: the flip, the Switch chapter, and the monitor's windows snapping in. Until 2026-12-01 the cut was 57 s and the click on the waitlist button sat on the third lift; the Move and Touch sections were added then, at the product owner's request, and tightened after they watched the first version (Move to three bars, Touch to three with a drag added, a longer pill demonstration in Stack). The track has no lift after bar 27, so the end card arrives on its next four-bar phrase (bar 31) and the click two bars later. Bars below are the cut's own.

| Time (bars) | Section | On screen |
|---|---|---|
| 0:00–0:04 (1–2) | Pile | One window, outlined; eight more land on it within two and a half seconds, some hanging off the display's edges. The camera pulls back and swings round while the windows separate in depth, and the outlined window glows at the bottom of the pile. "Where did that window go?" |
| 0:04–0:08 (3–4) | Flip and title | On the lift the display turns edge-on and comes round with the same nine windows in two stacks with tab bars. "This is **Multisway.**" fills the frame while the mark builds, then moves down; the camera comes a little closer, with the whole display in the frame, and each of the nine tabs lights up in turn |
| 0:08–0:20 (5–10) | **Stack** windows from any app. | A window that has just opened is Shift-dragged onto the right zone and joins its stack. A tab is dragged to the left zone and joins that stack. The style button turns the tab bars into pills; Photos is clicked in the right pill and comes to the front; the button turns them back |
| 0:20–0:32 (11–16) | **Switch** in place. | Three tabs are clicked on the beats. The camera tilts and the stack's windows fan out behind the front one; ⌃⌥E four times and ⌃⌥Q once turn the stack. Flat again: ⌃⌥W, "B", "U", Return picks Budget |
| 0:32–0:44 (17–22) | **Shape** the layout. | Four layouts, a bar each (Three Columns, Wide Left / Two Right, Four Quarters, Six Grid): the zones light up, the two stacks follow their zones and windows from the right stack snap into the new ones, then everything returns. A drag on the line between two windows resizes both. Split Below from a tab's menu makes a third zone |
| 0:44–0:50 (23–25) | **Move** and resize from anywhere. | A window that belongs to no zone opens over the three zones. With ⌥⌘ held, the pointer presses in the middle of its content and carries it into the left zone; from the same spot, with the same keys, a right-drag pulls its lower right corner out. A small mouse beside the pointer shows which button is held |
| 0:50–0:54 (26–27) | **Each display** keeps its own layout. | The camera pulls back and the display grows into a laptop (the deck unfolds from the hinge) while a monitor slides in beside it. The monitor's windows snap into Three Columns on the beats of the biggest lift (bar 27). The display already has the laptop's taller menu bar and camera capsule (they are there from the first frame) |
| 0:54–1:00 (28–30) | **Tap and drag** on a touchscreen Mac. | The camera goes in on the laptop's screen and its stacks change to pills. A touch, drawn as a frosted disc with a bright ring, taps the upper right stack's pill, which opens at a finger's size with every app's × showing; it taps Ideas, which comes to the front; then it drags Photos out of the pill into the zone below, which lights up and takes the window as a second stack. Rings spread on the glass at every touch. The pill shrinks a second after the drop |
| 1:00–1:09 (31–35) | End card | The laptop and the monitor step to the left. The mark builds on the right; the wordmark, the tagline and "Join the private beta waitlist" follow, with "multisway.com" under the button and "Developed by Melvin Tang" a moment later; a band of light crosses the logo. The cursor clicks the button at bar 33: its label rolls away and the address rises into the button. The light crosses once more, and the music fades |

### Sound effects

Every effect is generated by `scripts/make-sfx.mjs` into `public/sfx/` (52 short files) from seeded noise and sine waves: clicks, keys, pops, swishes, snaps, soft landings, tab ticks, card flicks, whooshes, a riser, a low impact and a shimmer. Nothing is downloaded or recorded. Effects are short or unpitched, so they cannot clash with the music's key, and every family that repeats has variants.

- **Cues** are in `src/launch/sound.ts`. Each one names an effect, a level and the moment it should be heard, and that moment comes from the same constants that drive the picture (the pile's landings, each chip and key press, each click and drop, each window that snaps, the end card's steps). A whoosh is added for every camera move, loudest where the camera is fastest.
- **Levels:** `SFX_GAIN` in `Launch.tsx` scales all effects at once; each cue's own level is in `sound.ts`. Two raises followed the product owner's listens, both in `sound.ts`: clicks, pops and keys play 13 % above their cue's level (`BOOST`), and then everything except the swooshes (the camera's whooshes, the swishes on sliding text and windows, and the riser) plays a further 25 % louder (`RAISE`). The music's level is unchanged; it peaks near -6 dBFS, which leaves room for the effects.
- **Listening to them alone:** `scripts/render-launch.sh` also writes `out/launch-sfx-only.mp4`, the picture with the effects and no music.
- **How they were judged.** They were designed and checked by measurement; the product owner then listened twice and asked for the two raises above. After both (measured on the 57 s cut; the cues of the Move and Touch sections, added later, use the same effects and levels and have not been measured or listened to by the product owner): all 153 cues produce sound in their span; the 28 hits with nothing else sounding around them start within 8.3 ms of their cue (mean 2.4 ms; a frame is 16.7 ms); and the mix peaks at -4.4 dBFS, so it does not clip. Against the music at the same moment, the median level is about -5 dB for keys, -6 dB for snaps, -7 dB for pops, -9 dB for clicks, -11 dB for tab ticks, -13 dB for the shimmer, -14 dB for swishes and -9 to -11 dB for whooshes. The pile's landings sit about 2 dB above the music, because the track's intro is quiet; they are the first thing to turn down if the opening feels loud. Recorded effects can replace any file in `public/sfx/` under the same name; the lead time of each is in `src/launch/sfx.gen.ts`.

### What each line rests on

| Line or scene | Source |
|---|---|
| Stack windows from any app; Hold Shift. Drop it on a zone. | README "Place and switch windows", "Drag to snap and pick a window" |
| Drag a tab to another zone | README "Drag a tab to another zone" (the window becomes the selection of the stack it joins) |
| Pill or tab bar. One click. | README "Pill or tab bar" (the style buttons on the tab bar and the expanded pill flip one setting) |
| Where did that window go?; This is Multisway. | No feature claim |
| Switch in place; ⌃⌥E next, ⌃⌥Q previous (tabs are clicked without a caption) | README "Place and switch windows" |
| ⌃⌥W, type part of its title, Return | README "Drag to snap and pick a window"; the highlight goes to the first match (`StackBar.swift`, `pickerMatches`) |
| 12 built-in layouts. Or draw your own. | README "Place and switch windows", "Create and resize layouts" |
| One drag resizes both windows. | HANDOFF M4; README "Create and resize layouts" ("Drag the line or the window edge to resize both zones together"; tab bars follow while you drag) |
| Split a zone from any tab | README "Drag to snap and pick a window" (Split Below; the next window takes the stack's selection; the split-off window comes to the front) |
| Each display keeps its own layout (the header over the laptop and the monitor) | README "Several displays" |
| Stack and switch windows on your Mac; Join the private beta waitlist | The page's tagline; HANDOFF M6 |
| Developed by Melvin Tang | The product owner's credit, added at their request |
| multisway.com | The product's address, given by the product owner (it is not yet used anywhere else in the repository) |

### Simplifications in the launch cut

Added with the Move and Touch sections (2026-12-01):

- **Touch is drawn from the README, not from a device.** The touch section follows "By touch" in the app's README as it stood on the touch branch, which was not yet merged into `main`. The product owner had tried it with an iPad over Sidecar, not on a touchscreen Mac. The touch is drawn as a disc, not a hand: the product owner chose it from ten options on 2026-12-01. The nine hand drawings are still in `touch.tsx` (`LOOKS`), and the `hand` prop of `launch` picks one, for example `--props='{"hand":"skin-light"}'`. The laptop's camera housing is a plain black capsule, shaped after a close-up photo the product owner supplied.
- **The menu bar is clear.** In the launch cut the menu bar has no tinted strip: the wallpaper runs to the top of the screen and only the text is drawn, with a soft shadow (`MenuBar`'s `clear`). The product owner asked for the darker band to go on 2026-12-01. The promo and the loops keep the tinted bar.
- **Brighter look (2026-12-01).** At the product owner's request the wallpaper (`Dusk` in `space.tsx`) is brighter and has a sun, three lit ridges, cloud streaks and a few stars, and the backdrop (`Backdrop` in `kit.tsx`) is a deeper blue with stronger pools of colour and a lighter vignette. The floating display has a warm and a cool bloom round it. Windows cover the wallpaper in most scenes, so most of the lift comes from the backdrop.
- **The lifted app rides just above the fingertip** in the touch drag, so the finger does not hide it. In the app it is centred on the touch.
- **The rings and the disc under the finger** are annotations; the app draws nothing where it is touched.
- **The stacks change to pills without a click** as the camera goes in for the touch section. In the app that takes a click on a style button, per stack.
- **The mouse beside the pointer** in the Move section is an annotation that shows which button is held. The app draws nothing there.
- **Move and resize are off by default** in the app (Settings → Snapping & Movement); the film shows them without that step.

Those listed under "How faithful the recreations are" apply, and these are added:

- **The flip is an edit.** The pile turning into two stacks is a before and after. Nothing in the app arranges windows by itself; the Stack chapter that follows shows how they get there.
- **The fanned stack is a diagram.** In the Switch chapter the camera tilts and the stack's other windows are drawn fanned out behind the front one, the way the mark draws its waiting window. In the app only the selected window is in the zone: the others wait just off-screen, or directly behind it with **Move hidden windows off-screen** turned off.
- **The exploded pile is a camera trick.** Windows on a Mac don't sit at different distances; the gaps show the stacking order.
- **Tab bars from the start.** The tidy desktop uses the Tab bar style because titles read better on video. The default style is the pill, shown in the Stack chapter on both stacks, as if **Show tabs on every stack** were on.
- **The layout step-through is an illustration.** Changing the layout in the app keeps each stack in its zone and leaves new zones empty; windows get there when you snap them. The film shows four windows of the right stack snapping into the new zones one after another and returning to the stack at the end, so each layout can be seen filled. The zones light up the way they do during a drag.
- **A new window appears with a pop**, and the windows on the second display drop into place, instead of each app's own opening animation.
- **The laptop and the monitor are drawings** made in code. The screens are planes of the 3D stage (`space.tsx`); the laptop's base and the monitor's stand are vector art (`devices.tsx`), projected with the same camera and perspective so they line up with the screens. The laptop is drawn in the style of a MacBook, at the product owner's request: a silver lid and deck as deep as the lid is tall, a black keyboard well with the usual six-row layout, speaker grilles, a large trackpad and a body with thickness. It carries no logo and uses no Apple image or asset. The monitor has a neck and a foot. The wallpaper is an original gradient with three dune shapes.
- **The sound effects are synthetic.** No recording of a mouse, a keyboard or a Mac is used; `scripts/make-sfx.mjs` builds every effect from noise and sine waves.
- **More stand-in apps.** Mail, Tables, Chat, Calendar, Editor, Gallery, Player, Atlas and Canvas join the four from the promo, all invented, with original icons.
- **Quieter detail inside the apps** (asked for on 2026-12-02, "a bit more going on, but nothing that draws the eye"). The launch cut turns on `WindowDetail` (`src/stage/Window.tsx`): a running head, a highlighted line and a figure caption in the PDF; a lock, breadcrumbs and a code sample in the browser; tags, an edit time and a quote in Notes; `git status` and a status line in Terminal; avatars, times, an attachment and a quoted reply in Mail; real numbers, a formula bar, a total and sheet tabs in Tables; a day label, avatars, a read receipt and a slowly pulsing typing indicator in Chat; hours and a current-time line in Calendar; more code, changed-line marks, a blinking caret, a minimap and a status bar in the editor; a header and simple scenes in Gallery; a moving progress bar, times and an up-next list in Player; blocks, a slow ring at the start, a search field, zoom buttons and a route card in Atlas; layers and fills in Canvas. All of it is low-contrast, and none of it uses Multisway's own blue. The promo and the loops leave it off.
- **The camera capsule is there from the start.** The main display is the laptop's screen for the whole film (asked for on 2026-12-02): its menu bar is 38 pt tall with a black capsule in the middle, 6 pt from the top and 6 pt from the menu bar's lower edge. The scenes are still laid out under a 24 pt menu bar, and the desktop below the taller one is squeezed by 1.6 %, so every zone, window and pointer moves down with the usable area. The capsule is drawn on its own layer above the windows, pointer and highlights, so nothing on the desktop is drawn over it; it is shrunk towards the camera's eye by that layer's height, so it sits exactly where it would on the screen itself. Without that, the camera's perspective lifted it about 2 pt above the middle of the menu bar in close-ups (the product owner saw it sitting high, 2026-12-02); measured on 4K stills it is now centred, 12 px above and below at the wide view and 18 and 19 px in the close-ups. The monitor keeps a 24 pt menu bar and has no camera.

## Motion techniques

- **Springs:** analytic damped springs (`spr`) for everything that arrives: windows (critically damped, no bounce), interface pops and type (slight overshoot), keycaps (more overshoot), with retargeting (`sprTo`) for selections that move twice.
- **Continuous paths:** the pointer and the camera follow Hermite splines (`glide1`, `glide2`) through their waypoints. Velocity is continuous, and they ease only where a pause is meant (a click, a drop).
- **One camera:** the product section is one continuous desktop. The camera glides between features with a slow organic drift and is never fully still.
- **Shared elements:** the card's box becomes the mark's fixed pane; the display shrinks into the isolation panel and grows back; the pill morphs into the tab bar; three windows become the mark.
- **Physical drags:** windows trail the pointer, lean into horizontal motion, lift (scale and deeper shadow) and settle on release; zone highlights spring in.
- **Kinetic type:** words rise with a spring as their blur clears, leave with a softer staggered lift, and new captions arrive while the old ones leave. Boxes grow behind words; letters slide out from behind the mark; a light sweeps the wordmark and the button.
- **Depth:** a perspective tilt on the displays, a blurred background behind the card, a glowing rim on the isolated panel, drifting light orbs and grain in the background.
- **Music:** cuts on bars, arrivals on beats, soft beat pulses in the background and the logo glow, a flash on the drop, and a fade-out over the last bar.
- **60 fps** for smooth UI motion, with **motion blur** only on the two whip moves (the fly-through and the swing to the feature list), so UI text stays sharp everywhere else.
- **Smoothness check:** `scripts/smoothness.mjs` measures the change between frames across the whole render and flags one-frame jumps.

Where the ideas came from: 25 startup launch trailers were studied for technique only; nothing from them is used ([MOTION-SPEC.md](MOTION-SPEC.md)). From Alkera came the label with an inverse box and the words filling a box; from ElevenLabs Studio 3.0 the stroke-drawn logo, the fly-through, the isolated panel and the feature list; from Trellis and Routant the two-tone captions; from Luca IQ the letters sliding out from behind the mark and the cursor clicking the call to action.

Added for the launch cut:

- **A 3D stage** (`src/launch/space.tsx`): the display is a plane and windows sit on layers above it, so the camera can orbit, the layers can come apart, and a turn through edge-on can swap what is on the display.
- **Projected vector art for the devices** (`src/launch/devices.tsx`): the laptop's base and the monitor's stand are computed with the stage's own transform and perspective and drawn as SVG paths in the frame's pixels. Two CSS 3D planes that share an edge leave a jagged line there, and edges inside a steeply turned plane bow; vector paths have neither problem.
- **Depth of field** in the tilted views: windows away from the focus are slightly blurred and darkened.
- **One camera for the whole film** (`camera.ts`): it rests at each keyed view and eases to the next on one cubic-bezier curve (0.56, 0, 0.14, 1), with zoom interpolated geometrically, so every move starts and ends at rest. At rest the display is either wholly inside the frame, or the camera is pushed in on the right stack with the frame's left edge on a boundary between two tabs of the left stack; text crosses the frame's edge only while the camera is moving.
- **The header never moves:** the chapter's sentence sits centred above the display for the whole chapter, whatever the camera does; close-ups are framed so the display's top edge stays below it. It changes only between chapters, always the same way: the old sentence lifts out and fades, then the new one rises in from below. (An earlier version moved it with the camera and faded it in close-ups, which made it leave and return differently each time.)
- **One reversible stack turn** (`switch.tsx`): every window's place in the fanned stack follows from one number, the turns so far. The window leaving the front fades out in front of the stack while its copy fades in at the back, so nothing passes through another window, and Previous is Next run backwards.
- **Scrims, not text shadows:** large type sits on a gradient scrim; nothing clips a shadow and there is no large soft shadow for the encoder to break up.
- **One hint chip** replaces captions and keycaps: what to do now, with its keys, pressing on the beat. It moves and fades but is never filtered, which left a boxy halo around the glass.
- **No motion blur, in fact.** The flip is wrapped in `CameraMotionBlur`, but the scenes take their time as a prop from `Launch`, not from a hook inside the wrapper, so its ten samples are the same frame and the flip is not blurred. This was found while rendering in 4K: frames rendered with the wrapper off match the 1080p render (34 to 51 dB through the flip, like the rest of the film). The wrapper is left in so the 1080p render stays exactly as the product owner approved it. A real blur was tried at 4K (ten moments per frame, rendered separately and averaged); it works and smears the turn, which is a different look from the approved one, so it was not used.
- **Steady light:** the backdrop and the end card's glow don't pulse on the beat, and tab highlights stay inside their tabs.

## Changing the copy

- **Captions:** the `CAPTIONS` list in each section file (`product.tsx`, `features.tsx`); the cold open's lines are in `opening.tsx`.
- **End card:** `EndCard` in `src/promo/end.tsx`.
- **Launch cut:** chapter sentences are the `CHAPTERS` list in `src/launch/timeline.ts`; hints are the `*_HINTS` lists in `stack.tsx`, `switch.tsx`, `shape.tsx`, `move.tsx` and `touch.tsx`; the opening question is `QUESTION` in `open.tsx` and the title is in `OpeningLines` there; the end card (tagline, credit line, button, the `URL`) is `src/launch/end.tsx`. Sound levels are `SFX_GAIN` in `Launch.tsx` and the cues in `sound.ts`.
- **Timings:** in T (30 fps frames), written with `bar(n)` and `beat(n)` from `src/lib/time.ts` so they stay on the music. Each section keeps its timeline as constants at the top of its file.
- **Rules:** keep claims to what `HANDOFF.md` and the README back up. Pin on Top and tab previews are deferred (milestone M7) and don't appear.

Sources and licences: [CREDITS.md](CREDITS.md).
