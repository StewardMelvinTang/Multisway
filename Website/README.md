# Multisway landing page

A static, single-page site with no build step:

- `index.html`, `styles.css` and `site.js`;
- `assets/` for the app icon and favicons;
- `media/` for the trailer and the clips;
- `functions/api/waitlist.js`, the waitlist sign-up, and `worker.js` and `wrangler.jsonc`, which run it on Cloudflare;
- `build.sh`, which copies the published files into `dist/` for Cloudflare;
- `preview.py`, a small local server for previewing (not part of the site).

It follows the system's light or dark appearance and works without JavaScript. The page makes no requests to other sites: no web fonts, no analytics and no cookies. It is live at multisway.com, on Cloudflare Workers (see [Waitlist and hosting](#waitlist-and-hosting)).

## Preview

```bash
python3 Website/preview.py
```

Run this from the repository root, then open http://localhost:8765. Use this script, not `python3 -m http.server`: that server ignores byte-range requests, and without them a browser can play the trailer but can't jump to another point in it, so the scrubber does nothing. Any real web host answers range requests. The script also tells the browser to check for changes on every reload. Opening `index.html` straight from Finder also works, but some browsers won't play the clips from `file://`.

## Trailer and clips

The page shows the 69-second trailer (with music and sound effects) straight under the hero, and four silent clips, one per feature: `stack`, `switch`, `shape` and `move` (shown across the full column between the feature's sentence and its three points). Each video has a small H.264 file (`media/trailer.mp4` at 1080p, clips at 1440×714) and a 4K HEVC file (`media/trailer-4k.mp4`, `media/<clip>-<theme>-4k.mp4`); the page uses the 4K one on screens that can show it. The clips are drawn on the page's own background, in a light and a dark version that follow the page's theme, with no frame round them, and loop without a fade. All of it comes from the launch cut in `../Promo`; [CLIPS.md](CLIPS.md) has the file names, sizes, the rule for choosing a file, and Cloudflare's 25 MiB limit for one file.

To make them again after the launch cut changes:

```bash
Promo/scripts/render-launch-4k.sh
```

```bash
Promo/scripts/render-page-media.sh
```

How the page uses them (`site.js`):

- **Trailer:** a `<video>` with a poster that loads nothing until it is played. It gets a large play button, and "Watch the trailer" in the hero scrolls to it and starts it.
- **Trailer controls:** once it plays, the page's own bar replaces the browser's: play and pause, a scrubber that shows how much has loaded and the time under the pointer, the time, sound with a volume slider, and full screen. The bar steps aside after about two seconds without movement and returns when the pointer moves or the keyboard reaches it. A click on the picture plays or pauses and a double click goes full screen. Keys while the player has focus: Space or K, the arrows (5 seconds, volume), M and F. On a touch screen the first tap brings the bar back, and there is no volume slider. On an iPhone, full screen hands over to the system player. Without JavaScript the browser's own controls remain.
- **Zone and chapter tabs:** the trailer sits in a faint lit zone, like a window in one of Multisway's zones, and the window carries a tab bar whose tabs are the trailer's chapters (`.player-wrap`, `.chapters` in `styles.css`; `addChapters` and `addSnap` in `site.js`). A tab jumps to its chapter and plays from there; the current tab is lit and fills as its chapter plays. When the trailer first comes into view the zone lights up and the window settles into it once; with Reduce Motion it is simply at rest. The chapter start times are in `index.html` and come from `Promo/src/launch/timeline.ts`. Without the script the tab bar stays hidden.
- **Trailer hosted elsewhere:** not planned. The product owner decided on 2026-11-27 that the page keeps its own player even once the trailer is also on YouTube, so `data-embed` and `data-watch` stay empty. The switch is still there (the comment above the player in `index.html` describes it): with `data-embed` set, the page shows the poster and loads the host's player only when a visitor clicks, and adds one small line under the player naming the host. There is no line under the player otherwise. An embed brings the host's own controls; the page's bar belongs to the self-hosted video only.
- **Feature clips:** load only when they scroll into view, and pause off-screen.
- **4K files:** just before a video first plays, `sharpen` in `site.js` switches it to the file named in its `data-sharp` attribute when the screen can show the extra pixels and the browser can decode 4K HEVC in hardware ([CLIPS.md](CLIPS.md) has the rule). Nothing is switched earlier, because changing a video's source starts a download.
- **Reduce Motion:** visitors see each clip's poster and a play button, and the answers under "Questions" open at once.
- **Pause button:** every clip gets one.
- **Light and dark:** the page follows the system until a visitor uses the switch at the bottom of the footer; the choice is kept in the browser's local storage (not a cookie, and nothing is sent anywhere). A small script in the page's head applies it before the first paint. The dark colours are listed twice in `styles.css` (system setting, and the visitor's choice); keep the two lists the same.
- **Zone grid:** a faint grid behind the title. On a Mac with a pointer, the zone under it lights up and fades, as a zone does under a dragged window. Not on touch screens or with Reduce Motion.
- **Card spotlight:** the waitlist card shows a soft light under the pointer.
- **Questions:** each answer slides open and shut. Without JavaScript the `<details>` elements open and close on their own.

## How much the page says

The page is meant to be understood at a glance, so the visuals carry it and the text is short: about 380 words in the body, down from about 960.

- **Hero:** the title and one line. The line under the buttons ("In development…") is gone.
- **Each feature:** a heading, one sentence, the clip, then three points of a few words each, shown as chips.
- **Other features:** a list of six, each with an icon, a title and one line.
- **Questions:** four, with answers of one to three short sentences.
- **Removed:** the Requirements section and everything about the Accessibility permission, at the product owner's request; the hero clip, "How it works", "Made for the Mac" and the tour dialog from the first version.
- **Kept on purpose:** the one small line under the features that says the trailer and clips are recreations and names the two illustrated views. It is what keeps those views honest; removing it is the product owner's call.

The page no longer says where waiting windows go. The app parks them off-screen today, and that is planned to change, so the answer under "Questions" says only that they stay open and keep running.

## Before publishing

Search `index.html` for `TODO(`:

- **Waitlist and hosting:** follow [Waitlist and hosting](#waitlist-and-hosting) below. Until the Resend key is set, the form answers "That didn't go through".
- **Trailer seeking:** the trailer plays from the site, so the host must answer byte-range requests, or visitors can't jump around in it. `worker.js` answers them for the videos; the check is in the steps below.
- The canonical address and Open Graph tags name `https://multisway.com/`. The trailer ends on multisway.com, so the page should be live there before the trailer is published.
- `TODO(developer name)`: the name in the footer.

## Waitlist and hosting

The form posts to `/api/waitlist` on the same site. `site.js` sends it in the background and shows "You're on the list" in the card; without JavaScript the browser posts the form and gets a small page back. The function (`functions/api/waitlist.js`) saves the address as a contact in [Resend](https://resend.com) and then sends one thank-you email. It was chosen on 2026-11-29 to replace Buttondown, whose form sent visitors to Buttondown's own page and put its name on every email.

What the function does to limit misuse, in order:

- It turns away any post without an `Origin` header naming this site (browsers send one with every form post and fetch).
- It allows 5 tries a minute from one IP address (the `WAITLIST_LIMITER` rate-limit binding in `wrangler.jsonc`).
- A hidden field that only scripts fill in gets a fake "joined".
- It checks the Cloudflare Turnstile token with Cloudflare. With no `TURNSTILE_SECRET_KEY` set, nobody can sign up. The widget loads only once a visitor starts on the form, and shows itself only when Cloudflare wants a click. Without JavaScript there is no token, so the reply page asks the visitor to turn JavaScript on.
- It tells a visitor when an address is already on the list ("You're already on the list"), which the product owner accepted on 2026-11-29; that answer sends no second email. Resend is also asked to send at most one thank-you per address per day.

There is no confirm-your-email step. A double opt-in (the thank-you email carries a link, and the address joins the list only when it is clicked) would stop anyone from adding someone else's address at all; it is proposed, not built.

In the local preview, `preview.py` answers `/api/waitlist` itself: nothing is saved or sent. To run the real Worker locally, use `npm run dev` (below).

### Resend (once)

1. Create a Resend account. Its free plan, as read on 2026-11-29: 3,000 emails a month, 100 a day, 1,000 contacts.
2. **Domains → Add domain →** `multisway.com`. Resend lists DNS records; add them in the Cloudflare dashboard under the domain's **DNS** page (Resend may offer to add them for you through Cloudflare). Wait until Resend shows the domain as verified.
3. **API Keys → Create API key** with **Full access**. A sending-only key can't add contacts. Copy it once; it goes into Cloudflare in the next part, and nowhere else: not into this repository and not into a chat.
4. Optional: create a segment named "Waitlist" (Resend groups contacts into segments) and copy its id.

`hello@multisway.com` can send without having an inbox. To receive replies, turn on Cloudflare **Email Routing** for the domain and forward `hello@` to an address you read, then set `WAITLIST_REPLY_TO`.

### Cloudflare Workers

The site runs as a Cloudflare Worker named `multisway`, connected to this repository (created 2026-11-30). `wrangler.jsonc` tells Cloudflare what to publish: the files in `dist/`, with `worker.js` in front of every request. `worker.js` runs the sign-up, writes the Turnstile site key into the form, answers byte-range requests for the videos (streaming the part, never holding a whole file), and adds the security headers to every answer: a Content-Security-Policy, HSTS, Referrer-Policy, X-Content-Type-Options, X-Frame-Options, Cross-Origin-Opener-Policy and Permissions-Policy. The policy lets in only this site, plus `challenges.cloudflare.com` for Turnstile, and the two inline theme scripts by hash: change either script and update `SCRIPT_HASHES` in `worker.js`. `workers_dev` and `preview_urls` are off, so only multisway.com serves it.

The deploy tool is pinned: `package.json` and `package-lock.json` fix wrangler at one version, and `npm run deploy` runs that one.

In the Worker's **Settings → Build**:

- Branch: the branch that holds this folder.
- Root directory: `Website`
- Build command: `npm ci && sh build.sh`
- Deploy command: `npm run deploy`

In **Settings → Variables and Secrets**:

- `RESEND_API_KEY`: the key from Resend, added as a **secret** (encrypted). Required.
- `TURNSTILE_SECRET_KEY`: the Turnstile widget's secret key, added as a **secret**. Required: without it nobody can sign up.
- `TURNSTILE_SITE_KEY`: the widget's site key, as plain text. Required: without it the form has no check, and sign-ups fail.
- `RESEND_SEGMENT_ID`: the segment id. Optional.
- `WAITLIST_FROM`: optional; the default is `Multisway <hello@multisway.com>`.
- `WAITLIST_REPLY_TO`: optional; an address someone reads. When set, the email says "reply to be taken off the list".

Then attach `multisway.com` under **Settings → Domains & Routes → Add → Custom domain**. Menu names are as last known and may differ a little.

To run the Worker on this Mac, with the headers, the rate limit and Turnstile, put Cloudflare's published Turnstile test keys in `Website/.dev.vars` (ignored by git) and run `npm run dev`:

```
TURNSTILE_SITE_KEY=1x00000000000000000000AA
TURNSTILE_SECRET_KEY=1x0000000000000000000000000000000AA
```

Leave `RESEND_API_KEY` out of `.dev.vars`, so a local sign-up stops before Resend with "That didn't go through (Code: key-missing)".

### Check after the first deploy

- Sign up with your own address: the card should change to "You're on the list", the contact should appear in Resend, and the email should arrive.
- Sign up with the same address again. The card should say "You're already on the list", and no second email arrives. Resend's docs don't say what it answers for an address it already has; the function treats `409` as "already there". If the second try shows "That didn't go through", look at the Worker's log in Cloudflare (**Observability** or **Logs**) for the status Resend returned, and add it next to `409` in `waitlist.js`.
- Trailer seeking:

  ```bash
  curl -s -r 0-99 -o /dev/null -D - https://multisway.com/media/trailer.mp4 | head -1
  ```

  ```bash
  curl -s -r 0-99 -o /dev/null -D - https://multisway.com/media/trailer-4k.mp4 | head -1
  ```

  Each should print `206` (checked on 2026-12-02: both do). These send a normal request for the first 100 bytes, as a browser does; `curl -I` sends a HEAD request, which gets `200` even when seeking works. If a GET prints `200`, the scrubber can't jump and `worker.js` is not being reached for `/media/`; check `run_worker_first` in `wrangler.jsonc`.

The function and `worker.js` were tested in Node with Resend and Cloudflare's file serving stubbed out (new address, repeat, bad address, hidden field, another site's post, missing key, Resend failing, no JavaScript). It has not run on Cloudflare or against the real Resend yet.

The page no longer states a minimum macOS version or the permission the app needs. Add them back before a public release if the store page or download doesn't already say so.

## What every claim rests on

The page claims only what the README or HANDOFF backs up, and no speed or resource figures. Pin on Top and tab previews (milestone M7, deferred) are not mentioned.

| Claim on the page | Source |
|---|---|
| Snap windows into zones; several in one zone become a stack with tabs; windows from any apps | README "Place and switch windows"; HANDOFF M1 |
| Hold Shift and drag to snap | README "Drag to snap and pick a window" |
| Drag a tab to another zone | README "Drag a tab to another zone" |
| Tabs as a pill or a bar | README "Pill or tab bar" |
| Click a tab and that window comes forward in the same zone | README "Place and switch windows" |
| ⌃⌥Q / ⌃⌥E for the previous and next window; ⌃⌥W picks by number or title | README "Place and switch windows", "Drag to snap and pick a window" |
| 12 layouts; draw your own | README "Place and switch windows", "Create and resize layouts" |
| Drag a divider and both sides resize | HANDOFF M4; HANDOFF-2026-11-12 Parts 12 and 20 |
| Right-click a tab to split a zone | README "Drag to snap and pick a window", "Close a window from its tab" |
| One layout per display; an unplugged display gets its layout back, and its stacks move to the main display meanwhile | README "Several displays", "Display and sleep recovery" |
| ⌃⌥ + arrow moves a window to the next zone | README "Place and switch windows", "Move windows with the keyboard" |
| Files dropped on a tab open in that window's app; resting on a tab brings its window forward | Guide "Drag to snap and pick a window" (dropping files on tabs, spring-loading) |
| Workspace profiles change every display's layout | HANDOFF M5; README "Save a workspace profile" |
| Search data in the page head (WebSite and SoftwareApplication): name, "UtilitiesApplication", operating system "macOS" only | No price, rating or macOS version until they are decided and checked |
| Optional: hold ⌥⌘ and drag anywhere in a window to move it | README "Move or resize a window from its content area" (off by default; ⌥⌘ is the default keys) |
| Lightweight; built natively in Swift and SwiftUI, with no third-party packages | README, first line and "Run locally"; HANDOFF "Current foundation". No figures are claimed |
| Keep any app out of Multisway | README "Leave an app alone" |
| One stack holds windows from different apps; an app with a minimum window size keeps its smallest size | README "Place and switch windows" |
| Windows behind a tab stay open and keep running | README "Hidden stack windows off-screen" |
| Snaps only with Shift, so it rarely meets macOS tiling; never changes tiling settings | README "macOS window tiling" |
| A private beta comes first | HANDOFF M6 "External beta" |
| Free and open source under Apache 2.0; the code is on GitHub; you can build it yourself with Xcode | The product owner's decision on 2026-12-03; `LICENSE` and the repository README on `main` |
| The GitHub star count | `/api/stars` in `worker.js`, which asks GitHub's API (or shields.io when GitHub refuses) and keeps the answer for 30 minutes; the page shows it from 10 stars up; `preview.py` answers with a made-up count (1, or `STARS=1280`) |
| The trailer's own lines | `../Promo/README.md`, "What each line rests on" |

## Checked

These were checked on 2026-11-27 in the built-in browser over the local server above:

- **Widths and themes:** 1440 px and 375 px, each in light and dark.
- **Layout:** no horizontal scrolling at those widths (the chapter tabs scroll sideways inside their bar on a phone), and no console errors.
- **Requests:** every request went to localhost.
- **Trailer:** nothing loads until it is played; the large button and the hero's "Watch the trailer" both start it with sound. A chapter tab plays from its chapter, before and after the first play, with the 4K file at desktop size and the small one at phone width; each start time was checked against a frame of `trailer.mp4`.
- **Trailer hosted elsewhere:** tried with a local stand-in address in `data-embed`. The poster shows, no frame exists until the click, then the frame loads with `autoplay=1`, and one line under the player names the host and links to `data-watch`. The attribute was emptied again afterwards.
- **Clips:** they stay unloaded until they scroll into view, then play. A contact sheet of each clip was read for sliced tab titles; each loop's seam (last frames into first) was read frame by frame; the decoded background was compared with the page's colour in both themes.
- **Trailer controls:** with real clicks and keys at 1440 px: a click and a drag on the scrubber moved the video to those points, the time bubble followed the pointer, mute worked and a drag on the volume slider set the volume, the bar hid after about three idle seconds while playing and came back on movement, it stayed while paused, a click on the picture and Space each toggled once, Space paused straight after starting from the large button and from the hero's button without scrolling the page, the arrows, M and K worked, and the end shows "Play again". In one of four runs from the hero's button the video was found paused two seconds after starting, with nothing in the page having paused it; it did not happen again in the runs that logged every pause. At 375 px the bar fits with no overflow. Full screen could not be entered in this pane (it refuses the permission); its layout was looked at with a stand-in that applies the same styles.
- **Questions:** an answer's height was read on every frame while it opened and closed: it grows and shrinks steadily. A click part-way reverses it from where it is, and two or three quick clicks leave it in the state the arrow shows.

Not checked: Safari and Firefox (slider styling and full screen are where browsers differ most), real full screen in any browser, an iPhone or iPad, 320 px, Reduce Motion (the pane can't emulate it), VoiceOver, a real YouTube embed, and an actual deployment.

Sources and licences: [CREDITS.md](CREDITS.md).
