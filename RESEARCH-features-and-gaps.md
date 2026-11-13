# Multisway: competitor survey, problems and feature recommendations

Research date: 13 November 2026. Branch `codex/m5-workspace-profiles-and-window-move`, uncommitted working tree. The Core checks were compiled and run outside the repo and passed: "Multisway geometry, stack, drag and display recovery checks passed." The app was **not** run or driven. Claims about other products link to their source in the [Sources](#sources) list. Code findings give `file:line`, and each says whether it was **verified** by reading code or **inferred**.

## Summary

- **Stacks are no longer unique on their own.** Rectangle (free) now has "Cycle stacked windows" for windows in the same position [R1]. FancyZones cycles the windows in a zone with Win+PgUp/PgDn [W2]. Neither shows anything on screen. yabai and AeroSpace stack windows inside a tiling model [M10, M11]. Tack and GroupShelf put tabs on windows from different apps but have no zones [X1, X2]. Multisway's real edge is the *combination*: zones, a visible tab pill, linked resizing, stacks that rebuild themselves, and per-display profiles. No surveyed product has all of these.
- **Biggest gap:** keyboard parity. There are no halves, maximise, restore, or move-to-next-display commands, and the zone shortcuts change meaning when the layout changes. Rectangle and Windows users expect these on day one.
- **Biggest risks before a beta:** no hardened runtime, notarisation or updater; pointer, multi-display and macOS-tiling interaction never tested by hand; always-on input monitoring whose cost was measured only with an empty desktop.
- **Top recommendations:** (1) directional keyboard commands that respect stacks, (2) a keyboard-driven stack picker, (3) remembering each app's zone so stacks survive relaunches.

## 1. What Multisway is today (from code and docs)

- Menu bar app (`LSUIElement`, `project.pbxproj:257`), Swift 6, no packages, macOS 14 deployment target (`project.pbxproj:226`), version 0.1.0, not sandboxed (`project.pbxproj:255`).
- **Layouts:** 12 presets plus custom split-tree layouts with 1–8 zones and split fractions limited to 0.15–0.85 (`Core/WindowLayout.swift:346-358`). Edited in a full-screen editor. Each display has its own layout and divider adjustments.
- **Snapping:** menu commands, per-zone-number hotkeys (`Platform/KeyCombo.swift:89-122`), Shift title-bar drag with preview, Shift+⌘ spans, Shift+Return confirm, optional ⌥⌘ move-from-anywhere.
- **Stacks:** in memory only (`Core/WindowStacks.swift`). Next/previous hotkeys (⌃⌥E / ⌃⌥Q). A pill with tabs, hover-expand, docking, Dock-badge dots. Optional pills for background stacks. Auto-join adopts any standard window whose frame matches a zone within 2 pt (`Platform/WindowController+AutoJoin.swift:114-124`).
- **Linked resize:** drag the seam between snapped windows or a native edge. Minimum sizes are learned. Windows too big for a zone keep their size.
- **Other:** workspace profiles (layout assignments only), open at login, onboarding, Settings with eight panes.
- **Permissions:** Accessibility only. It installs a listen-only session event tap for mouse and modifier events whenever Accessibility is granted (`Platform/TitleBarDragMonitor.swift:93-121`), and an active tap only while move-from-anywhere is on (`Platform/PointerMoveMonitor.swift:149`).

## 2. Competitor survey

### 2.1 Table

| Product | Price model | Praised for | Common complaints | Overlap with stacks / tabbed zones |
|---|---|---|---|---|
| **Rectangle** [R1] | Free, open source | Shortcuts, edge snap, repeat-press size cycling, gaps, per-app ignore, URL scheme, JSON import/export | Native tiling clashes [M15]; stale-permission troubleshooting; no Spaces actions | **Yes, geometric.** "Cycle stacked windows" brings forward windows at the same position (optionally same size ±24 pt). No indicator; beeps if nothing is stacked. macOS 14+ |
| **Rectangle Pro** [R2, R3] | One-time, 10-day trial, 3 devices; price not shown (US$9.99 in 2022 [R4]) | Throw from anywhere, custom snap targets, stash, iCloud sync, workspace layouts that trigger on display connect, URL scheme | Closed source; few public reviews | Pin an app to a side, named app layouts; no tabbed zones |
| **Magnet** [M1] | $4.99 one-time (App Store) | Simplicity, edge zones, green-button menu, iCloud sync | Few found | None. macOS 13+ |
| **Moom 4** [M2–M5] | $15 one-time, direct only | Saved layouts (can launch apps since 4.2), custom grids, green-button palette, action chains | Learning curve; Hover clashes; no iCloud sync | Saved layouts only |
| **BetterSnapTool** [M6] | $1.99 (App Store) | Custom snap areas, modifier move/resize | Dated; some windows unsupported | None. macOS 12+ |
| **Swish** [M7, M8] | $16 one-time, Setapp | Trackpad gestures, grids, **divider drag resizes several windows** | Fixed grids, weak on ultrawides, BTT conflicts, breaks on new macOS | None; linked resize competitor |
| **Lasso** [M9] | Paid lifetime; price not readable | Grid-drag selection, saved layouts | None found | None. macOS 13+ |
| **Loop** [M12] | Free, GPLv3 | Radial menu, custom cycles, padding, stash, URL scheme | Accessibility-grant issues; no linked resize or workspaces (its own table) | None. macOS 13+ |
| **Raycast** [W14, W15] | WM free; Pro $10/mo or $96/yr for custom commands | Halves to sixths, repeat-press cycling, gaps, Create/Save Layout (≤8 windows, can open apps/URLs), adjacent windows share a divider | No drag snapping; custom commands ignore gaps; subscription | Layouts only |
| **Amethyst** [M13] | Free, MIT | Automatic layouts, YAML, JS custom layouts | Tiling glitches; slow tiling reports | "Fullscreen" layout is a whole-screen stack without an indicator |
| **yabai** [M10, M14] | Free, MIT | BSP tiling, CLI, signals | Needs SIP partly off; breaks with each macOS | **Yes.** `stack` layout, `window --stack`, `focus stack.next/prev`. No indicator; stackline (third-party pills) unmaintained since 2021 |
| **AeroSpace** [M11, M16] | Free, MIT, beta | i3 tree tiling, fast workspaces without SIP | Off-screen parking of hidden windows; breaking changes | **Yes.** Accordion layout; neighbours peek by 30 pt, no titles or icons. macOS 13+ |
| **Hammerspoon** [M17–M19] | Free, MIT | Unlimited scripting, `hs.grid`, Spoons | Everything is hand-written Lua; stale Spoons | stackline (see yabai) |
| **macOS tiling (15–27)** [M20–M22] | Built in | Edge and ⌥-drag tiling, green-button layouts, Fn-⌃ shortcuts, optional margins | Space-switch misfires, fiddly corners, minimum-size overlap [M23] | None; native tabs are one app only [M24] |
| **Stage Manager** [M25] | Built in | Groups recall a set of apps | One group per window; regressions [M26] | Whole-screen sets, not per-zone stacks |
| **Windows 11 Snap** [W3, W4] | Built in | Win+arrows, Win+Z flyout, Snap Assist, Snap Groups restored from taskbar/Alt-Tab, per-monitor window memory [W5] | Duplicate taskbar entries, partial group restore, flyout misses [W6–W8] | Groups are side-by-side sets, not stacks |
| **FancyZones** [W2] | Free (PowerToys) | Shift-drag (toggle), spans, gaps, layout hotkeys, last-known-zone for new windows, restore size on unsnap, per-monitor layouts, exclusions, canvas zones | Layout resets when monitor IDs change [W9]; no linked resize (#1193, 29 👍) [W10]; elevated and remote apps | **Yes.** Win+PgUp/PgDn cycles windows in a zone; **no tab strip or indicator** |
| **PowerToys Workspaces** [W11] | Free | Launch apps into saved positions | Windows visibly jump; snapped state not restored | Launch-and-place only |
| **DisplayFusion** [W12, W13] | Free tier; Pro $34–$49 one-time | Profiles, monitor splitting, per-monitor taskbars, triggers | No zones; heavy | None |
| **AquaSnap** [W16, W17] | Free personal; $29 | Magnetic snapping, **Ctrl-resize of neighbours**, group moving | Few found | None (tabs are TidyTabs) |
| **TidyTabs / Groupy 2** [W18–W21] | $29 / $9.99 | Tabs on any windows, auto-grouping, saved groups | Dated (TidyTabs); mis-sizing in FancyZones, mixed reviews (Groupy) | **Tabs, but no zones** |
| **Komorebi** [W22, W23] | Not verified | Tiling with `stack`, `cycle-stack`, a stackbar | — | **Yes, with a stackbar.** Now has a macOS port [W24] |
| **AltTab** [W25, W26] | Free GPL core; Pro $9.99 / $24.99 lifetime | Window-level switching with thumbnails | Screen Recording prompts, full-screen limits [W27] | None |
| **Contexts** [W28] | $9.99 | Window search, sidebar per Space | Infrequent releases | None |
| **BetterTouchTool** [W29–W31] | $15 / $25 lifetime | Snap areas with modifiers, gestures | Thin snap-area docs | None found |
| **Witch / rcmd** [W32, W33] | $14 / €15 | Window and tab switching / app focus by letter | — | Witch switches native tabs |
| **Tack, GroupShelf, TabWM, Contain, Window Fusion** [X1–X5] | $3.99–$19.99, TabWM free | Tabs across apps; GroupShelf cycles with ⌃⌥←/→ and has a split view | Tack "not a tiling window manager"; TabWM not notarised | **Cross-app tabs without zone layouts** |

### 2.2 Notes

- **Prior art for stacks.** Rectangle, FancyZones, yabai, AeroSpace, Amethyst and Komorebi all have "several windows in one place, cycle with a key." Only Komorebi (Windows) and the unmaintained stackline show a visual strip. Multisway's pill, auto-join and linked resizing are what is new. Marketing should not claim stacks themselves are new.
- **Windows' cleaner model.** The Windows tools split the problem: FancyZones has zones plus cycling, Groupy/TidyTabs have tabs, and Snap Groups restore a set. Multisway merges all three ideas. That merge is the story for switchers.
- **Native tiling (macOS 15–27).** Edge-drag tiling is on by default and uses the same gesture as third-party snap areas, so the advice is to give drags to one tool [M15, M27]. On macOS 27 the settings are "Drag windows to left or right edge of screen to tile", "Drag windows to menu bar to fill screen", "Hold ⌥ key while dragging windows to tile" and "Tiled windows have margins" [M22]. Multisway's Shift modifier avoids the plain-drag clash. Whether a Shift-drag released near a screen edge also fires native tiling is **unverified**.
- **Shortcut platform limit.** Since macOS 15, `RegisterEventHotKey` refuses combinations whose only modifiers are ⌥ or ⌥⇧ [P1, P2]. Apple partly relaxed this in 15.2, mainly for sandboxed apps [P3].
- **Price band.** Comparable one-time tools cost $2–$20 (Magnet, BetterSnapTool, Moom, Swish, Tack, GroupShelf). Rectangle is free and now has stack cycling. A paid Multisway has to sell the pill and the linked layout workflow, not snapping.
- **Spaces are hostile ground.** macOS 27 restructured the Spaces plist, which broke Spencer, and Apple DTS confirmed there is no public API [M28].

## 3. Problems found in Multisway (ranked)

Severity: **High** blocks a credible public beta or the core promise. **Medium** is a visible gap or likely bug. **Low** is polish.

### High

1. **Keyboard model falls short of Rectangle and Windows users' expectations.** *Verified.* The only window commands are `snapZone(n)`, `next` and `previous` (`Platform/KeyCombo.swift:89-122`). By default only zones 1 and 2 have shortcuts. Zone shortcuts are stored per zone *number*, not per position (HANDOFF-2026-11-12.md:142), so ⌃⌥3 means "right column" in Three Columns and a different place in Four Quarters (zone order depends on the split tree). There is no maximise, restore, centre, move-to-adjacent-zone, move-to-next-display, or layout-switch hotkey. Windows users expect Win+arrows, Win+Shift+arrows and Win+Up [W4], and Rectangle, Raycast and macOS itself ship halves, maximise and restore [R1, W14, M21].
2. **Not ready for distribution.** *Verified.* No `ENABLE_HARDENED_RUNTIME` in `project.pbxproj`, and notarisation requires it. Signing is ad hoc or self-signed (`Config/Signing.xcconfig`). There is no updater. The login item points at the build path (HANDOFF-2026-11-12.md:91). With ad hoc signing, every update loses the Accessibility grant (README.md:24). The README's own troubleshooting and Rectangle's README both show that stale grants are a frequent support issue [R1].
3. **Core behaviours never tested by hand.** *Verified from docs.* Physical drags, the pill, seam handles, restore on drag-out, Shift+Return confirm, merge in the editor, multi-display reconnect and the macOS 14 minimum are listed as unverified (HANDOFF.md:10, :69; HANDOFF-2026-11-12.md:173, :277, :429, :466). Coexistence with macOS tiling settings is not handled anywhere: no code reads or mentions them. A grep for "tiling" and `com.apple.WindowManager` found nothing.
4. **Always-on input listening; cost measured only on an empty desktop.** *Verified code, inferred cost.*
   - A listen-only session tap delivers every system-wide mouse-down, drag and up, plus every modifier change, to the main thread whenever Accessibility is granted (`Platform/TitleBarDragMonitor.swift:93-121`).
   - While a pill is visible, which is whenever a stacked window is focused, a global `mouseMoved` monitor runs (`Overlays/StackBar.swift:298-306`). A second one runs whenever any seam exists between snapped windows (`Overlays/ZoneDividers.swift:135-150`).
   - A 0.8 s `CGWindowList` timer runs when background pills are on (`App/MultiswayApp.swift:366-383`). A 3 s Dock Accessibility poll runs while any pill shows badges (`Overlays/StackBar.swift:72-85`).
   - The idle figures (12.5 MB, 0.045–0.059 ms CPU over 12 s; HANDOFF.md:72, HANDOFF-2026-11-12.md:236) are for "idle, no windows". The typical state, two snapped windows with a seam and a stack, is unmeasured.
5. **Stacks are not persistent, and auto-join can misfire.** *Verified code; effects inferred.*
   - Membership exists only in memory (`Core/WindowStacks.swift`) and is rebuilt only when a frame matches a zone to within 2 pt (`WindowController+AutoJoin.swift:114-124`).
   - False negatives: apps that size in steps (Terminal) never join (documented), and the stack *order* the user built is lost.
   - False positives: with the **Full Screen** layout, any window filled by the green button, macOS "Fill" or Rectangle joins that zone. With macOS "Tiled windows have margins" off, native half-tiles match **Equal Halves** exactly and join too.
   - These may be welcome, but they are surprising, and the only control is all-or-nothing (`Settings/Preferences.swift:63-66`).

### Medium

6. **The stack can't be reached from the keyboard or with VoiceOver.** *Verified/inferred.* M2 required "readable titles, visible selection, keyboard access" for the switcher (HANDOFF.md:45). The switcher was removed (HANDOFF-2026-11-12.md:143), leaving a mouse-only pill. The pill has accessibility labels (`Overlays/StackBar.swift:584, 719`), but it is a floating non-activating panel, and nothing announces a stack switch. You can't jump to the 4th window of a stack without pressing next three times.
7. **Focus from a background accessory app may be refused on macOS 14+.** *Inferred, needs a live check.* `focus` calls `NSRunningApplication.activate(options: [])` (`Platform/WindowController+Stacks.swift:105`). macOS 14 introduced cooperative activation, which can ignore activation requests from an app that is not active. The AX raise/main/focus fallback and three retries (`:107-112`) probably cover this, but cross-app cycling latency was never measured by hand.
8. **Recorder accepts shortcuts macOS 15+ refuses.** *Verified.* `KeyCombo` accepts any combination containing ⌥ (`Platform/KeyCombo.swift:33-34`), including ⌥-only and ⌥⇧ combinations that `RegisterEventHotKey` rejects on macOS 15 [P1]. The refusal is shown afterwards (`Settings/SettingsView.swift:513, 531`). The recorder should reject such combinations up front with an explanation.
9. **Dock badge dots rely on an undocumented attribute.** *Verified.* The code reads `"AXStatusLabel"` from the Dock's Accessibility tree every 3 s (`Platform/WindowController+DockBadges.swift:46`). This is fragile across macOS releases. The privacy wording should say that Multisway reads other apps' badge counts, even though they never leave the Mac.
10. **Background-pill visibility test ignores docking.** *Verified code, inferred effect.* `exposedStackZones` samples the zone centre and the top-middle at +24 pt (`Platform/WindowController.swift:277`). A pill docked to a side can therefore float over a window that covers only that edge.
11. **Display name and ID can drift apart.** *Verified code, rare.* `displayChoices` pairs `WindowDisplay.connected[i]` with `NSScreen.screens[i]` (`App/MultiswayApp.swift:387-393`), but `connected` uses `compactMap` (`Platform/WindowController.swift:20`). If any screen lacks `NSScreenNumber`, names shift onto the wrong IDs.
12. **No localisation.** *Verified.* All UI strings are literals, and there is no `.xcstrings` file. Localisation retrofits are cheaper before strings multiply.
13. **Onboarding covers less than the app does.** *Verified docs.* The welcome tour covers Shift-drag, stacking and switching. Spans (⇧⌘), Shift+Return, auto-join, linked resize, per-display layouts, background pills and move-from-anywhere are discoverable only from the README or Settings. The menu shows Next/Previous, the snap items, Layout and Workspaces (`App/MultiswayApp.swift:194-214`).

### Low

14. **Doc drift.** *Verified.*
    - README.md:36 still mentions "the switcher".
    - HANDOFF.md:60 describes **Resize Zones**, which was removed (HANDOFF-2026-11-12.md:147).
    - HANDOFF.md:68 says "Settings → Window Movement", but the pane is "Snapping & Movement" (`Settings/SettingsView.swift:15`).
    - HANDOFF-2026-11-12.md:45, :48 list removed menu items in the symbol table.
15. **Event-tap re-enable covers timeouts only.** *Verified.* The tap callback re-enables on `.tapDisabledByTimeout` but not `.tapDisabledByUserInput` (`Platform/TitleBarDragMonitor.swift:113-115`). Recovery depends on the next `refreshPermission()` call, which runs when the menu opens (`App/MultiswayApp.swift:255`).
16. **Concurrency enforced by convention.** *Verified.* `WindowController` is `@unchecked Sendable` with queue confinement documented, not checked (`Platform/WindowController.swift:57-63`). HANDOFF-2026-11-12.md:85 already suggests moving to actors.
17. **Layout limits.** *Verified.* Splits are limited to 15–85 % and to 8 zones (`Core/WindowLayout.swift:350-356`). That is fine for most users, but ultrawide users want more columns and thin sidebars (a Swish complaint [M8]; FancyZones canvas layouts [W2]).
18. **About links to `multisway.com`** (`Settings/SettingsView.swift:624`). Ownership of that domain was not verified. Confirm it before shipping.
19. **Shift is the only snap trigger** (`Core/TitleBarDrag.swift:47-50`). FancyZones offers "always on" and a mouse-button trigger [W2]. Trackpad users with three-finger drag may find a held key awkward (an observation, not tested).

## 4. Feature recommendations (ranked)

Effort assumes the current architecture: S ≈ a day or two, M ≈ about a week, L ≈ several weeks.

| # | Feature | Who does it | Why it fits stacks and layouts | Effort and files | Risks |
|---|---|---|---|---|---|
| 1 | **Directional zone commands:** move the focused window to the zone left/right/up/down; *at a zone it joins that stack*. At the screen edge it moves to the matching zone on the next display. Plus Full Zone/maximise toggle and Restore | Win+arrows / Win+Shift+arrows [W4]; FancyZones "Override Windows Snap" [W2]; Rectangle [R1]; macOS Fn-⌃ [M21] | Makes stacks fully keyboard-driven and gives switchers their muscle memory. Position-based, so no layout-dependent zone numbers | **M.** New pure neighbour lookup in `Core/WindowLayout.swift` (Core checks); `HotKeyAction` and `WindowCommand` in `KeyCombo.swift` / `WindowController.swift`; `+Placement.swift`; Settings Shortcuts; menu | Default keys must avoid macOS Fn-⌃ and ⌥-only limits [P1]; per-display neighbour logic needs real multi-monitor tests |
| 2 | **Stack picker on a hotkey:** expands the pill for the focused (or last-used) stack and takes ←/→, 1–9, type-to-filter and Return. Also "Pull out of stack" and "Send to stack…" | FancyZones cycles with no UI [W2]; Tack picker ⌃⌥⌘G [X1]; AltTab search [W25] | Restores the M2 keyboard and accessibility requirement; jump straight to window N; reuses pill rendering | **M.** `Overlays/StackBar.swift` (key panel mode), `+Stacks.swift`, new `HotKeyAction`s | A key-taking panel must not steal focus badly; announce switches for VoiceOver |
| 3 | **Remember each app's zone:** new windows of an app that was last snapped into a zone go back there and join its stack (opt-in per app or global). Persist stack order by bundle ID plus window index or title hint | FancyZones "Move newly created windows to the last known zone" [W2]; Windows window memory per monitor [W5] | Turns auto-join from "exact frame luck" into intent; fixes Terminal-style apps; keeps stacks across relaunch | **M–L.** New `Core` value (`ZoneMemory`), `+AutoJoin.swift`, `+Observation.swift`, Preferences, Settings | Storing titles is a privacy surface (store bundle IDs; titles optional, local only); surprise moves need an undo |
| 4 | **Workspaces that restore stacks** (and optionally launch apps), triggered by menu, hotkey or display connect | Rectangle Pro layouts with display triggers [R2]; Raycast layouts [W14]; Moom 4.2 [M4]; PowerToys Workspaces [W11]; Groupy Groupings [W21] | The README's flagship scenario (PDF left, Safari+Notes stacked right) becomes one action; profiles currently save layouts only | **L.** `+Workspaces.swift`, `Core` workspace model, launching via `NSWorkspace`, reuse of #3's matching | Windows visibly jump [W11]; documents and URLs need per-app handling; scope creep, so ship "place running windows" first |
| 5 | **Gaps and margins** between zones and at edges | FancyZones [W2], Rectangle [R1], Raycast [W14], Loop [M12], macOS "Tiled windows have margins" [M22] | Expected by every audience; makes seams visually obvious | **M.** `WindowLayout.geometry` inset; tolerance in `matchesWindowFrame`, seams, auto-join, `ZoneDividers` | Linked resize and seam hit-testing assume touching edges; needs Core checks for every inset path |
| 6 | **Snap Assist for stacks:** after a snap, offer a list (icon + title, no screenshots) of other windows to fill empty zones or add to this stack | Windows Snap Assist [W3] | Builds a stack in seconds; teaches stacking by doing | **M.** New overlay, `+Placement.swift`, window enumeration reused from auto-join | Thumbnails would need Screen Recording, so stay with icon and title |
| 7 | **Coexist with macOS tiling:** detect the native drag-tiling and margin settings, explain conflicts in onboarding and Settings, and deep-link to the pane | Rectangle author's guidance [M15, M27] | Prevents "it snapped twice" first-run confusion | **S.** `Settings/OnboardingView.swift`, `SettingsView.swift`, read `com.apple.WindowManager` defaults | Key names change between releases [M22]; read only, never write |
| 8 | **Per-app exclusions** (never snap, never auto-join, never stack) | FancyZones [W2], Rectangle [R1] | Removes the main auto-join false positives | **S.** Preferences, `+AutoJoin.swift`, drag monitors | None significant |
| 9 | **Automation surface:** `multisway://` URL scheme and App Intents (snap, cycle, apply workspace) | Rectangle / Rectangle Pro URL schemes [R1, R3]; Loop [M12]; Raycast deeplinks [W14] | Power users wire it into Shortcuts, Raycast and Stream Deck; no new UI | **S–M.** `App/` routing into the same `perform` path (AGENTS.md rule) | Must not bypass permission checks; validate input |
| 10 | **Layout quick-switch hotkeys** and "cycle layouts" | FancyZones Win+Ctrl+Alt+N [W2] | Stacks already survive layout changes through shared zone IDs | **S.** `KeyCombo.swift`, `+Layouts.swift`, Settings | Hotkey sprawl; keep unassigned by default |
| 11 | **Gather an app into a stack:** "stack all windows of this app here" | Komorebi `stack-all` [W22]; Groupy auto-grouping [W21] | One-key stack creation for browsers and editors | **S.** `+Placement.swift`, menu, hotkey | Many windows means many AX writes; bound it |
| 12 | **Configurable snap trigger** (Shift / always / ⌥ to match macOS / middle mouse) | FancyZones [W2]; BetterTouchTool per-area modifiers [W30] | Helps trackpad users and Windows switchers used to "always on" | **S–M.** `Core/TitleBarDrag.swift` (`DragSnapSelection`), drag monitors | "Always" collides with macOS edge tiling; ⌥ is the macOS tiling modifier |
| 13 | **Undo last placement** (frame and stack membership) | Rectangle and macOS "Restore" [R1, M21] | Safety net for auto-join and memory features | **S.** `WindowStacks` snapshot, one hotkey | Only one level is cheap to do well |

### Prioritised shortlist

**Top 5 next**
1. **Directional zone commands (#1):** the single biggest parity gap, and they make stacks keyboard-native.
2. **Stack picker hotkey (#2):** closes the M2 accessibility requirement and makes stacks of four or more usable.
3. **Distribution basics:** hardened runtime, Developer ID, notarisation, update check (problem 2). Without these there is no beta at all.
4. **Coexistence with macOS tiling plus a by-hand test pass (#7, problem 3):** first-run trust depends on it, and it costs little.
5. **Per-app exclusions (#8):** a cheap guard that makes auto-join and future zone memory safe.

**Consider later**
1. **Remember each app's zone (#3):** high value, but needs a privacy design and an undo first.
2. **Workspaces that restore stacks (#4):** the flagship scenario; build it on #3.
3. **Gaps (#5):** expected, but touches every geometry path; schedule after real-device testing.
4. **Automation surface (#9):** cheap leverage for power users once the commands settle.
5. **Snap Assist for stacks (#6):** a strong onboarding moment once the core is solid.

**Deliberately do not build**
- **Automatic tiling (BSP, accordion):** yabai, AeroSpace and Amethyst own it, and it contradicts "the rest of the layout stays put".
- **Virtual workspaces or Space control:** needs private APIs or SIP changes; macOS 27 broke Spencer [M28].
- **Thumbnail switcher or AltTab replacement:** needs Screen Recording and adds memory; AltTab does it well [W25].
- **Merging windows into one tabbed window** (title-bar tab injection): fragile across apps; Tack, Groupy and Window Fusion show the cost [X1, W21, X5].
- **Gesture engine or radial menu:** Swish, BetterTouchTool and Loop own it, and it conflicts with them [M7, W29, M12].
- **Monitor splitting or per-display taskbars:** a DisplayFusion niche [W12], far from stacks.

## 5. Open questions for the owner

1. **Updater versus no dependencies:** accept Sparkle as the one exception, or ship a minimal "new version available" check that links to a download page?
2. **Minimum macOS:** keep 14 (Rectangle's floor [R1]) and test it, or move to 15 and avoid testing old activation and hotkey behaviour?
3. **Zone shortcuts:** keep them per zone number, add position-based directional commands (#1), or both?
4. **Persisting stacks:** is storing bundle IDs, and optionally window titles, locally acceptable for zone memory (#3)?
5. **Auto-join defaults:** should the Full Screen layout and native-tiled windows ever auto-join?
6. **Pricing:** with Rectangle free and now cycling stacks, is the paid hook the pill plus linked resizing plus profiles?
7. **Gaps default:** off (current look) or a small default to match macOS margins?
8. **Domain and name:** is `multisway.com` owned (`Settings/SettingsView.swift:624`)?
9. **Localisation:** which languages first, if any, for the beta?

## 6. What could not be verified

- Nothing was run or driven: no live snapping, pill, focus latency or tiling-conflict checks. Core checks were the only execution.
- The CPU cost of the input monitors with active stacks and seams.
- Prices for Rectangle Pro and Lasso (pages rendered without numbers), Komorebi's licence and price, and Groupy's current price (third-party listing).
- Complaints for Magnet, Lasso, AquaSnap, Contexts and BetterTouchTool: few or none found.
- macOS Tahoe 26 tiling changes. The macOS 27 details come from Apple's settings page plus a user-compiled forum list [M22, M29].
- The Rectangle snap-area troubleshooting page was seen only as search snippets [M27].

## Sources

**Rectangle**
- [R1] https://github.com/rxhanson/Rectangle (stacked windows, URL scheme, macOS 14+; fetched)
- [R2] https://rectangleapp.com/pro
- [R3] https://github.com/rxhanson/RectanglePro-Community
- [R4] https://talk.macpowerusers.com/t/rectangle-pro-a-novel-if-not-unique-take-on-window-management/27303

**macOS tools and the system**
- [M1] https://apps.apple.com/us/app/magnet/id441258766
- [M2] https://manytricks.com/moom/
- [M3] https://mjtsai.com/blog/2024/08/21/moom-4
- [M4] https://manytricks.com/blog?p=6574
- [M5] https://talk.macpowerusers.com/t/moom-4-a-major-upgrade-to-the-moom-window-manager-for-mac/38183
- [M6] https://apps.apple.com/us/app/bettersnaptool/id417375580
- [M7] https://highlyopinionated.co/swish/
- [M8] https://www.producthunt.com/posts/swish-7/reviews
- [M9] https://thelasso.app/
- [M10] https://github.com/koekeishiya/yabai/blob/master/doc/yabai.asciidoc
- [M11] https://nikitabobko.github.io/AeroSpace/guide
- [M12] https://github.com/MrKai77/Loop
- [M13] https://github.com/ianyh/Amethyst
- [M14] https://github.com/AdamWagner/stackline
- [M15] https://dev.to/appish/mac-window-tiling-shortcuts-not-working-whats-actually-going-on-and-how-to-fix-it-4ckc
- [M16] https://github.com/nikitabobko/AeroSpace
- [M17] https://www.hammerspoon.org/
- [M18] https://hammerspoon.org/docs/hs.grid.html
- [M19] https://github.com/mogenson/PaperWM.spoon
- [M20] https://support.apple.com/guide/mac-help/tile-windows-mchlef287e5d/mac
- [M21] https://support.apple.com/guide/mac-help/mac-window-tiling-icons-keyboard-shortcuts-mchl9674d0b0/mac
- [M22] https://support.apple.com/guide/mac-help/change-window-tiling-settings-on-mac-mchl118087b0/27/mac/27
- [M23] https://www.macrumors.com/2024/06/12/macos-sequoia-window-tiling/
- [M24] https://support.apple.com/guide/mac-help/use-tabs-in-windows-mchla4695cce/mac
- [M25] https://support.apple.com/guide/mac-help/use-stage-manager-mchl534ba392/mac
- [M26] https://macstories.net/stories/macos-sonoma-the-macstories-review/8
- [M27] https://sites.google.com/view/rectangle-app/rectangle-snap-areas-not-working (search snippet only)
- [M28] https://developer.apple.com/forums/thread/830748
- [M29] https://forums.macrumors.com/threads/macos-27-all-the-little-things.2483520/

**Windows and adjacent tools**
- [W2] https://learn.microsoft.com/en-us/windows/powertoys/fancyzones
- [W3] https://support.microsoft.com/en-us/windows/snap-your-windows-885a9b1e-a983-a3b1-16cd-c531795e6241
- [W4] https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
- [W5] https://pureinfotech.com/enable-disable-remember-window-locations-windows-11/
- [W6] https://techcommunity.microsoft.com/discussions/windows11/snapped-window-groups-and-individual-windows/3842896/replies/3984681
- [W7] https://techcommunity.microsoft.com/discussions/windows11/snapped-window-group-only-opens-one-side-%E2%80%93-the-other-stays-minimized/4556207
- [W8] https://techcommunity.microsoft.com/t5/windows-11/why-do-snap-layouts-stop-appearing-when-i-hover-over-the/m-p/4558355
- [W9] https://github.com/microsoft/PowerToys/issues/16370
- [W10] https://github.com/microsoft/PowerToys/issues/1193
- [W11] https://learn.microsoft.com/en-us/windows/powertoys/workspaces
- [W12] https://www.displayfusion.com/Features/
- [W13] https://www.displayfusion.com/Purchase/
- [W14] https://manual.raycast.com/window-management
- [W15] https://www.raycast.com/pricing
- [W16] https://www.nurgo-software.com/products/aquasnap
- [W17] https://www.nurgo-software.com/pricing/aquasnap
- [W18] https://www.nurgo-software.com/products/tidytabs
- [W19] https://www.nurgo-software.com/pricing/tidytabs
- [W20] https://www.stardock.com/products/groupy/
- [W21] https://store.steampowered.com/app/2296360
- [W22] https://komorebi.lgug2z.com/usage/containers/
- [W23] https://newreleases.io/project/github/LGUG2Z/komorebi/release/v0.1.26
- [W24] https://komorebi.lgug2z.com/reference/komorebic-macos/
- [W25] https://alt-tab.app/
- [W26] https://alt-tab.app/pricing
- [W27] https://www.github.com/lwouis/alt-tab-macos/issues/1324
- [W28] https://contexts.co/
- [W29] https://folivora.ai/
- [W30] https://docs.folivora.ai/docs/101_window_snapping.html
- [W31] https://folivora.ai/buy
- [W32] https://manytricks.com/witch/
- [W33] https://lowtechguys.com/rcmd/presskit

**Cross-app tab tools**
- [X1] https://tack.website
- [X2] https://group-shelf.com
- [X3] https://github.com/jhnmks/TabWM
- [X4] https://setapp.com/apps/contain
- [X5] https://alexsoft.gumroad.com/l/windowfusion

**Platform**
- [P1] https://developer.apple.com/forums/thread/763878
- [P2] https://applech2.com/archives/20240925-apple-block-option-key-shortcut-on-macos-15-sequoia.html
- [P3] https://blog.eternalstorms.at/?p=6658
