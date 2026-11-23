# Multisway landing page

A static, single-page site with no build step:

- `index.html`, `styles.css` and `site.js`;
- `assets/` for the app icon and favicons;
- `media/` for the clips and the promo.

It follows the system's light or dark appearance and works without JavaScript. The page makes no requests to other sites: no web fonts, no analytics and no cookies. It isn't deployed anywhere, and the waitlist form isn't connected yet.

## Preview

```bash
python3 -m http.server 8765 --directory Website
```

Run this from the repository root, then open http://localhost:8765. Opening `index.html` straight from Finder also works, but some browsers won't play the clips from `file://`.

## Clips and the tour

The page plays five silent 16:10 loops (`hero`, `stack-switch`, `tab-drag`, `shift-snap` and `linked-resize`) and has a 45-second tour (`promo.mp4`). All of them are rendered from the Remotion project in `../Promo`. [CLIPS.md](CLIPS.md) has the file names, sizes and budgets.

To make them again:

```bash
Promo/scripts/render-loops.sh
```

```bash
Promo/scripts/render-promo.sh
```

How the page uses them (`site.js`):

- **Hero:** plays straight away.
- **Feature clips:** load only when they scroll into view, and pause off-screen.
- **Reduce Motion:** visitors see the poster and a play button.
- **Pause button:** every clip gets one.
- **Tour:** "Watch the tour" opens `promo.mp4` in a dialog, which loads nothing until it's clicked. Without JavaScript, the link opens the MP4 itself.

## Before publishing

Search `index.html` for `TODO(`:

- `TODO(waitlist)`: choose a form service and give the form an `action`. Until then, `site.js` stops the submit and says nothing was sent. If the service sets cookies or loads scripts, change the footer line that says the page sets none.
- `TODO(domain)`: canonical URL and Open Graph tags.
- `TODO(developer name)`: the name in the footer.
- `TODO(verify)`: HANDOFF calls macOS 14 a provisional minimum. The Requirements list shows it until a live check confirms it; the hero no longer mentions it.

## What every claim rests on

The page claims only what the README or HANDOFF backs up, and no speed or resource figures. Pin on Top and tab previews (milestone M7, deferred) are not mentioned.

| Claim on the page | Source |
|---|---|
| Snapping into a zone in use joins its stack; windows from any apps | README "Place and switch windows"; HANDOFF M1 |
| ⌃⌥Q / ⌃⌥E switch; ⌃⌥W picks by number or typed title; VoiceOver announces "Notes, 2 of 3" | README "Place and switch windows", "Drag to snap and pick a window" |
| A pill that opens on hover, or a tab bar | README "Pill or tab bar" |
| Waiting windows sit off-screen and keep running; Mission Control shows them | README "Hidden stack windows off-screen" |
| Drag a tab to another zone; bring it back to its own bar to cancel; ⌘ spans zones | README "Drag a tab to another zone" |
| Right-click a tab to split its zone or close the window; drop files on a tab | README "Drag to snap and pick a window", "Close a window from its tab" |
| Shift-drag to snap; ⌘ to span; the preview shows the area | README "Drag to snap and pick a window" |
| Snaps only with Shift, so it rarely meets macOS tiling; never changes tiling settings | README "macOS window tiling" |
| Zone shortcuts; ⌃⌥ + arrow to the next zone, even on another display; ⌃⌥↩ and ⌃⌥⌫ | README "Place and switch windows", "Move windows with the keyboard" |
| Move from anywhere, right-drag to resize, off until turned on | README "Move or resize a window from its content area"; HANDOFF-2026-11-12 Part 10 |
| Drag a divider and both sides resize, tab bars included; saved to the layout | HANDOFF M4; HANDOFF-2026-11-12 Parts 12 and 20 |
| 12 built-in layouts; layout editor with split, merge, resize and zone shortcuts | README "Place and switch windows", "Create and resize layouts" |
| Workspace profiles switch every display's layout | HANDOFF M5; README "Save a workspace profile" |
| A layout per display, restored on reconnect | README "Several displays" |
| Stacks restored after relaunch; stacks that rebuild themselves | README "Drag to snap and pick a window"; HANDOFF-2026-11-12 §4 and Part 12 |
| Split and combine zones | README; HANDOFF-2026-11-12 Parts 13, 16 and 17 |
| × on each tab closes one window; the app still asks to save | README "Close a window from its tab" |
| Sound badge without microphone or recording access; macOS 14.2 or later | README "Pill or tab bar"; HANDOFF-2026-11-12 Part 22 |
| Leave apps alone, completely or only from automatic stacking | README "Leave an app alone" |
| Steady through Dock and display changes; the Dock under the pointer moves nothing | README "Pill or tab bar", "Display and sleep recovery"; commits 45bc712 and 4450379 |
| Swift, SwiftUI and AppKit, no third-party packages | HANDOFF "Current foundation" |
| Hide the menu bar icon and shortcuts keep working | README "Settings and the welcome screen" |
| Accessibility is the only permission; asks only from its button; no Screen Recording | HANDOFF "Current foundation"; README "Settings and the welcome screen", "Drag a tab to another zone" |
| Stack list kept on the Mac, includes titles, can be turned off | README "Drag to snap and pick a window" |
| A private beta comes first | HANDOFF M6 "External beta" |

## Checked

These were checked in the built-in browser over the local server above:

- **Widths and themes:**
  - 1440 px in light;
  - 1280 px in dark;
  - 375 px in light and dark;
  - 320 px in dark.
- **Layout:** no horizontal scrolling at any of those widths.
- **Requests:** every request went to localhost.
- **Clips:** the hero plays on load, and the feature clips stay unloaded until they scroll into view.
- **Tour:** the dialog opens and plays.
- **Loops:** the first and last frames of each loop match closely (PSNR above 42 dB), so the loop has no visible jump.

Not checked: Safari and Firefox, Reduce Motion (the pane can't emulate it), VoiceOver, and an actual deployment.

Sources and licences: [CREDITS.md](CREDITS.md).
