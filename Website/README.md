# Multisway landing page

A static site: the landing page, a privacy page and a 404 page. The files run as they are:

- `index.html`, `privacy/`, `404.html`, `styles.css` and `site.js`; `llms.txt`, `robots.txt` and `sitemap.xml` for search and answer engines;
- `assets/` for the app icon, the mark in colour (one file per theme), favicons and the folder in the window after a download;
- `media/` for the trailer and the clips;
- `appcast.xml`, once there is a release: what the app reads to find new versions. `Scripts/publish.sh` on `main` puts it here, signed; never edit it;
- `worker.js` and `wrangler.jsonc`, which run the site on Cloudflare;
- `build.sh`, which copies the published files into `dist/` for Cloudflare, the stylesheet without its comments;
- `preview.py`, a small local server for previewing (not part of the site).

It is light for everyone, whatever their system is set to; the switch in the footer makes it dark, and the browser remembers the choice. It works without JavaScript. The page itself makes no requests to other sites: no web fonts and no cookies. On multisway.com Cloudflare adds its Web Analytics script (see [Visits](#visits)). It is live at multisway.com, on Cloudflare Workers (see [Hosting](#hosting)).

## Preview

```bash
python3 Website/preview.py
```

Run this from the repository root, then open http://localhost:8765. Use this script, not `python3 -m http.server`: that server ignores byte-range requests, and without them a browser can play the trailer but can't jump to another point in it, so the scrubber does nothing. Any real web host answers range requests. The script also tells the browser to check for changes on every reload. Opening `index.html` straight from Finder also works, but some browsers won't play the clips from `file://`.

## The look

The page has the look of the new trailer (since December 2026): a calm studio in warm light grey, near-black type with the first word of a heading in blue, white glass for small things. The buttons are the glass ones of the page before it, at the owner's wish: lit from above, with a reflection across the top half and a darker lip they are pressed down onto. The colours are the ones measured from the film. Those that change with the theme are at the top of `styles.css`; the trailer's bar, the clips' pause button and the drawn app icons have fixed colours, written where they are used. The film exists only in light; the dark theme is made from the app icon, its ink for the studio and its light blue for the type.

- **One grid.** `--g` is a step of the title's fine grid, in whole pixels, and the page is `--cols` steps wide: 30 from a small tablet up (40 px each at 1440), 13 on a phone. The header, the title, the trailer, the clips and the panels all share those edges.
- **The drawing.** The film draws its headlines as a window layout: words in zones on the grid, one zone selected in solid blue, lines that run past the corners and a point where they meet. The page uses it twice and nowhere else: for the title and round the window under "Open source".
- **The title is the app** (`.board`): two zones, each a stack of windows with its tab bar on top, the front tab in one piece with its window. It opens once in 1.2 seconds with CSS alone (the left window opens in blue, then the blue goes over to the right one). Then the tabs work: a press brings that tab's window forward, a press on a window selects it (`site.js`), and where a visitor's text comes out wider than planned the words get smaller until they fit their windows. The blue window is a second copy of the words, white on blue, cut to shape; its words come from `data-word`, so the title is in the page once. On a phone the zones stand one above the other.
- **Tab bars.** The windows under "Open source" are Multisway's own tab bar. The header has the app icon, GitHub and the download, and no menu: the title right below it is a row of tabs already, and the footer links to the sections.
- **The download** (`.get`) is one card: the app icon, the button, a link to the release notes and four facts. The owner chose it on 28 December 2026.
- **Features.** The first one, `stack`, has its words above a clip across the full column at every width, because it is what Multisway is about. From 1080 px up the words of the other three stand beside their clip and change sides; below that they look like the first.
- **Keys.** Each key is its own cap, and it goes down and turns blue while the visitor holds that key.
- **Type:** the system font (SF Pro on Apple devices), as before; no font is loaded. The film's headlines are set in Inter, which looks much the same at these sizes.

## Trailer and clips

The page shows the 91-second trailer (with music and sound effects) straight under the hero, and four silent clips, one per feature: `stack`, `switch`, `shape` and `move`: `stack` across the column, the others beside their words from 1080 px up and across the column on narrower windows. They come from the launch film of December 2026; `stack` has a scene of its own in the same look, which begins on an ordinary desktop with two free windows. Each video has a small H.264 file (`media/trailer.mp4` at 1080p, `media/<clip>.mp4` at 1440×714) and a sharp HEVC file (named in the video's `data-sharp`); the page uses the sharp one on screens that can show it. The film is light only, so there is one version of each, on the light page and on the dark one. [CLIPS.md](CLIPS.md) has the file names and sizes, the rule for choosing a file, Cloudflare's 25 MiB limit for one file, the rules new files have to keep, and what every clip shows.

How the page uses them (`site.js`):

- **Trailer:** a `<video>` with a poster that loads nothing until it is played. It gets a large play button; a click anywhere on the still starts it too.
- **Trailer controls:** once it plays, the page's own bar, a strip of white glass, replaces the browser's: play and pause, a scrubber that shows how much has loaded and the time under the pointer, the time, sound with a volume slider, and full screen. The bar steps aside after about two seconds without movement and returns when the pointer moves or the keyboard reaches it. A click on the picture plays or pauses and a double click goes full screen. Keys while the player has focus: Space or K, the arrows (5 seconds, volume), M and F. On a touch screen the first tap brings the bar back, and there is no volume slider. On an iPhone, full screen hands over to the system player. Without JavaScript the browser's own controls remain.
- **Snap:** the trailer is a window in a zone. When it first comes into view the zone lights up in blue and the window settles into it once, then the zone goes out (`.player-wrap`, `addSnap` in `site.js`); with Reduce Motion it is simply at rest.
- **Chapter tabs:** not on the page since 5 December 2026, but the code for them is there and has the new look (`.chapters` in `styles.css`, `addChapters` in `site.js`). To bring them back, put this before the `<figure class="player">`, with the start times in seconds: `<div class="chapters" role="group" aria-label="Chapters" hidden><button class="chapter" type="button" data-at="0"><span class="chapter-fill"></span><span class="chapter-label">Intro</span></button>…</div>`.
- **Trailer hosted elsewhere:** not planned. The product owner decided on 2026-11-27 that the page keeps its own player even once the trailer is also on YouTube, so `data-embed` and `data-watch` stay empty. The switch is still there (the comment above the player in `index.html` describes it): with `data-embed` set, and the host added to `frame-src` in `worker.js` (without that the site's security policy blocks its player; the local preview has no such policy), the page shows the poster and loads the host's player only when a visitor clicks, and adds one small line under the player naming the host. There is no line under the player otherwise. An embed brings the host's own controls; the page's bar belongs to the self-hosted video only.
- **Feature clips:** load only when they scroll into view, and pause off-screen. A still lies over each until it has drawn its first frame; the browser picks the still's size and loads it as the clip comes near (`<picture>` in `index.html`). The one of `stack` is the clip's first picture, or, with Reduce Motion or without JavaScript, both stacks finished.
- **Sharp files:** just before a video first plays, `sharpen` in `site.js` switches it to the file named in its `data-sharp` attribute when the screen can show the extra pixels and the browser can decode 4K HEVC in hardware ([CLIPS.md](CLIPS.md) has the rule). Nothing is switched earlier, because changing a video's source starts a download.
- **Reduce Motion:** visitors see each clip's still and a play button, and the answers under "Questions" open at once.
- **Pause button:** every clip gets one, and the clip stops on the frame it shows. Where a browser refuses to play a clip by itself (an iPhone in Low Power Mode) it is a play button.
- **Light and dark:** the page follows the system until a visitor uses the switch at the bottom of the footer; the choice is kept in the browser's local storage (not a cookie, and nothing is sent anywhere). A small script in the page's head applies it before the first paint. The dark colours are listed twice in `styles.css` (system setting, and the visitor's choice); keep the two lists the same.
- **Grid cells:** on a Mac with a pointer, the cell of the fine grid under it lights up and fades, under the title and round the code window. Not on touch screens or with Reduce Motion.
- **Other features:** the zone under the pointer lights up, as a zone does under a dragged window.
- **Download:** the button at the top, "Free Download", scrolls to the card; the card's button loads the file. A window (`.started`) then shows what to do next: open the disk image, drag the icon into Applications. It also has the link "Download again" and one to the owner's Buy Me a Coffee page. The × or Escape closes it, and so does a click beside it. The button is a plain link: without JavaScript it loads the file and no window opens. The section's old address, `#waitlist`, still leads to it.
- **Version and size:** the page itself says "Latest" and "5 MB". `worker.js` writes the newest release's own number and size over them (`data-version`, `data-size`). It asks GitHub at most every half hour; a visitor waits for that half a second at most, and only when nothing is known yet. If GitHub gives no answer, the last one stays for a day, then the page's own words are back. The local preview always shows the page's own words.
- **Questions:** each answer slides open and shut. Without JavaScript the `<details>` elements open and close on their own. `/#macos-warning` opens "Why does macOS warn me about my data?". The app links to it, so that address must never change.

## How much the page says

The page is meant to be understood at a glance, so the visuals carry it and the text is short: about 400 words, and about as many again under "Questions".

- **Hero:** the title, what Multisway is in one line, and two short sentences. The names on the title's tabs (Reference.pdf, Inbox and so on) are the windows in the trailer; they are part of the drawing and hidden from screen readers.
- **Each feature:** a heading, one sentence, the clip, then three points of a few words each, shown as the trailer's hint capsules.
- **Other features:** six zones of one layout, each with a small drawing, a title and a sentence or two.
- **Questions:** eleven, with answers of one to five short sentences.
- **Removed:** the Requirements section, at the product owner's request (the permission the app needs is one answer under "Questions"); the hero clip, "How it works", "Made for the Mac" and the tour dialog from the first version.
- **Kept on purpose:** the one small line in the footer that says the trailer and clips are animated to resemble the real app and some scenes are illustrative. It is what keeps those views honest; removing it is the product owner's call.

## Before publishing

- **The download:** the card's button loads `Multisway.dmg` from GitHub's newest release. The address (`releases/latest/download/Multisway.dmg`) works only once there is a release, so publish that first.
- **Trailer seeking:** the trailer plays from the site, so the host must answer byte-range requests, or visitors can't jump around in it. `worker.js` answers them for the videos; the check is in the steps below.
- The canonical address and Open Graph tags name `https://multisway.com/`.

## Hosting

The page had a waitlist for the beta until the first release. Its form, its function and Cloudflare's Turnstile check are in the history of this folder, before the commit "Offer the download instead of the waitlist". The addresses are still in [Resend](https://resend.com), for the launch email.

### Cloudflare Workers

The site runs as a Cloudflare Worker named `multisway`, connected to this repository (created 2026-11-30). `wrangler.jsonc` tells Cloudflare what to publish: the files in `dist/`, with `worker.js` in front of every request. `worker.js` answers byte-range requests for the videos (streaming the part, never holding a whole file), writes the newest version into the home page, and adds the security headers to every answer: a Content-Security-Policy, HSTS, Referrer-Policy, X-Content-Type-Options, X-Frame-Options, Cross-Origin-Opener-Policy and Permissions-Policy. The policy lets in only this site, the script of Cloudflare Web Analytics and the two inline theme scripts by hash: change either script and update `SCRIPT_HASHES` in `worker.js`. `workers_dev` and `preview_urls` are off, so only multisway.com serves it.

The deploy tool is pinned: `package.json` and `package-lock.json` fix wrangler at one version, and `npm run deploy` runs that one.

In the Worker's **Settings → Build**:

- Branch: the branch that holds this folder.
- Root directory: `Website`
- Build command: `npm ci && sh build.sh`
- Deploy command: `npm run deploy`

It needs no variables or secrets. The ones from the waitlist (`RESEND_API_KEY`, `TURNSTILE_SECRET_KEY`, `TURNSTILE_SITE_KEY`, `WAITLIST_REPLY_TO`) can be deleted in **Settings → Variables and Secrets**. Keep Email Routing on, so `hello@multisway.com` still arrives.

Then attach `multisway.com` under **Settings → Domains & Routes → Add → Custom domain**. Menu names are as last known and may differ a little.

To run the Worker on this Mac, with the headers, run `npm run dev`.

### Check after the first deploy

- The download:

  ```bash
  curl -sIL https://github.com/StewardMelvinTang/Multisway/releases/latest/download/Multisway.dmg | grep -i '^HTTP'
  ```

  The last line should say `200`.
- Trailer seeking:

  ```bash
  curl -s -r 0-99 -o /dev/null -D - https://multisway.com/media/trailer.mp4 | head -1
  ```

  ```bash
  curl -s -r 0-99 -o /dev/null -D - https://multisway.com/media/trailer-1440p.mp4 | head -1
  ```

  Each should print `206` (checked on 2026-12-02 with the files of that time: both did). These send a normal request for the first 100 bytes, as a browser does; `curl -I` sends a HEAD request, which gets `200` even when seeking works. If a GET prints `200`, the scrubber can't jump and `worker.js` is not being reached for `/media/`; check `run_worker_first` in `wrangler.jsonc`.

The page says that Multisway needs a Mac with Apple silicon and macOS 14 or later. The app is also built for Intel, but the product owner decided on 2026-12-27 to promise Apple silicon only for now.

## Visits

Cloudflare Web Analytics counts visits since the product owner's decision on 2026-12-27. There is no code for it in the pages: Cloudflare puts its script in as they are delivered (dashboard, **Web Analytics → Manage site**), the local preview doesn't have it, and `worker.js` lets exactly that script through. It reports to `/cdn-cgi/rum` on this site. It uses no cookies. The dashboard shows visits and page views, not people: somebody who comes twice counts twice, and visitors with an ad blocker aren't counted.

The privacy page says what is counted. Keep the two in step, also if the setting that leaves out visitors in the EU is chosen.

## What every claim rests on

The page claims only what the README, the guide or HANDOFF backs up, and no speed or resource figures. (On `main` the README's sections named here have moved to `docs/GUIDE.md`, under the same titles.) Pin on Top and tab previews (milestone M7, deferred) are not mentioned.

| Claim on the page | Source |
|---|---|
| Snap windows into zones; several in one zone become a stack with tabs; windows from any apps | README "Place and switch windows"; HANDOFF M1 |
| Hold Shift and drag to snap | README "Drag to snap and pick a window" |
| Drag a tab to another zone | README "Drag a tab to another zone" |
| Show tabs as a bar or a small pill | README "Pill or tab bar" |
| Click a tab and that window comes forward in the same zone | README "Drag to snap and pick a window" |
| ⌃⌥Q / ⌃⌥E for the previous and next window; ⌃⌥W picks by number or title | README "Place and switch windows", "Drag to snap and pick a window" |
| 12 layouts; make your own | README "Place and switch windows", "Create and resize layouts" |
| Drag a divider and both sides resize | HANDOFF M4; HANDOFF-2026-11-12 Parts 12 and 20 |
| Right-click a tab to split a zone | README "Drag to snap and pick a window" |
| One layout per display; an unplugged display gets its layout back, and its stacks move to the main display and stay there | README "Several displays", "Display and sleep recovery" |
| ⌃⌥ + arrow moves a window to the next zone | README "Move windows with the keyboard" |
| Files dropped on a tab open in that window's app; resting on a tab brings its window forward | Guide "Drag to snap and pick a window" (dropping files on tabs, spring-loading) |
| Workspace profiles change every display's layout | HANDOFF M5; README "Save a workspace profile" |
| Search data in the page head (WebSite, SoftwareApplication, SoftwareSourceCode and FAQPage): name, "UtilitiesApplication", price 0, the download, macOS 14 or later, Apple silicon | `LSMinimumSystemVersion` in the app; the release on GitHub. No rating until there is one |
| Optional: hold ⌃⌥ and drag anywhere in a window to move it | README "Move or resize a window from its content area" (off by default; ⌃⌥ is the default keys) |
| Lightweight; built natively in Swift and SwiftUI, with Sparkle as the only third-party part | README on `main`, "Also built in"; HANDOFF "Current foundation"; "lightweight": `AGENTS.md`. No figures are claimed |
| Keep any app out of Multisway | README "Leave an app alone" |
| Touch on a touchscreen Mac, or an iPad over Sidecar, on macOS 27 | Guide "Close a window from its tab" (By touch) |
| Every shortcut and the keys for moving from anywhere can be changed, Shift for snapping can't; a snap shortcut for each zone | Guide "Place and switch windows", "Move windows with the keyboard", "Move or resize a window from its content area", "Create and resize layouts" |
| Swift 95 %, Python and shell 5 % | GitHub's own count of `main` on 27 December 2026: 1.57 of 1.66 MB |
| One stack holds windows from different apps; an app with a minimum window size keeps its smallest size | README "Place and switch windows" |
| What the permission is called on each macOS; the guide that shows each click | Guide "The permission" |
| What the app reads and keeps; the keyboard only during a drag | Guide "The permission" (Your keyboard); `StackMemory.swift`, `readDockBadges`, the speaker on tabs |
| It goes online only for updates, once a day after a yes | `SoftwareUpdate.swift`; Sparkle asks at the second start. No other code on `main` goes online |
| It doesn’t read photos, messages, mail or passwords | A search of `Multisway/` on `main` on 27 December 2026 |
| Free and open source under Apache 2.0; the code is on GitHub; you can build it yourself with Xcode | The product owner's decision on 2026-12-03; `LICENSE` and the repository README on `main` |
| The GitHub star count | `/api/stars` in `worker.js`, which asks GitHub's API (or shields.io when GitHub refuses) and keeps the answer for 30 minutes; the page shows it from 10 stars up; `preview.py` answers with a made-up count (1, or `STARS=1280`) |
| The trailer's chapter titles and hints | The rows above. Also Guide "Drag a tab to another zone" (an icon dragged out of a pill; a window dropped on the line between two zones leaves its stack), "Close a window from its tab" (by touch) and "Several displays" |
| "Free Download", "Download for Mac", and "Download for free" at the end of the trailer | The release on GitHub |
| Version and size on the download card | The newest release on GitHub, through `worker.js`. "5 MB" in the page is version 1.0.0's file, 5.3 MB: change it if a file is much larger |

## Checked

The page with the new look and the new film, on 24 and 25 December 2026, over the local server above:

- **Browsers:** Chromium and WebKit (the engine of Safari), both from Playwright, and Microsoft Edge 159, all without a window.
- **Widths and themes:** looked at from top to bottom at 1440, 1024 and 390 px in light and dark. Every width from 320 to 1320 px, and every 40th from there to 2560, in Chromium and WebKit: nothing scrolls sideways, with a visible scrollbar or without.
- **By script, in all three browsers:** the title's tabs, the keycaps, the trailer (the large button, a click beside it, K, M, arrows, scrubber), the clips and their pause buttons, opening and closing an answer, the open-source tabs and their arrow keys, the sign-up against the local stand-in, that the page is light on a Mac set to dark, the dark switch and that it is remembered, Reduce Motion, and the page without JavaScript. Every request went to localhost, and the console stayed empty.
- **Trailer and clips:** a sharp screen gets the sharp files in Edge and WebKit, one file per clip, and with several on screen at once at most one frame in a hundred was dropped, at 60 frames a second. A still gives way to its clip without an empty frame, and each clip's last frame leads into its first. A press on pause stops a clip on its frame. When autoplay is refused, when a sharp file breaks off half way, and when a clip is scrolled past before it has loaded, the visitor still sees a picture and a button that tells the truth. On a line of 5 or 10 Mbit/s the clips change to their small files; on a fast one they keep the sharp ones round after round. A double click on the large play button plays the film.
- **In Chromium and WebKit:** a tab pressed in the middle of the title's opening, the window resized after a press, text enlarged up to 2.2 times in the title and the sign-up at 17 widths, a stylesheet that arrives late, the sign-up's error and answer, and Cloudflare's check with a stand-in (nothing is loaded before a visitor starts on the form, and nothing moves when it is). In Chromium only: Increase Contrast, Windows' contrast themes and the page on paper.
- **Contrast:** measured from the rendered page behind every piece of text, in both themes: 4.8:1 or better at rest, 4.6:1 or better under the pointer. axe-core reports no violations on the three pages.
- **Speed:** Lighthouse as a slow phone, five runs each over HTTP/2, against the page before: the same score (100), the first picture after 0.94 seconds against 0.90, and about 365 KB in all against 263, because the new stills are heavier (350 measured, plus 14 for the `stack` still that was made a day later). That is with the stylesheet as `build.sh` publishes it. Outside Lighthouse, WebKit and Edge load 135 and 192 KB of pictures before any scrolling on a phone (143 before), 372 and 532 KB on a laptop (414 before): Edge fetches the second clip's still early. On a line as slow as 3G Edge loads more, because how many of the clips' stills come early is the browser's choice.

Not checked: Safari itself and Firefox, real full screen, an iPhone or iPad (Low Power Mode was only imitated), VoiceOver, a browser's translation, Turnstile's own box on this layout, and an actual deployment.

Checked on the page before it, on 27 November 2026, in parts that have not changed since: the player's scrubbing, volume and idle behaviour with real clicks and keys, and an answer's height on every frame while it opens and closes.

Sources and licences: [CREDITS.md](CREDITS.md).
