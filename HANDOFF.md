# Multisway engineering handoff

Multisway is a native Mac menu bar utility. The first workflow is to keep a reference window visible while cycling through working windows that share another part of the screen. Example: a PDF on the left, Safari and Notes stacked on the right. Switching to Notes leaves the PDF and the right-hand zone in place.

## Current foundation

- Origin: `https://github.com/StewardMelvinTang/Multisway.git`. This is the product repository, separate from the MacWindowZone prototype.
- Open `Multisway.xcodeproj` and use the shared **Multisway** scheme.
- Swift 6 language mode, SwiftUI menu and Settings, and Apple frameworks. The one third-party package is Sparkle, for updates. Build settings use a provisional macOS 14 minimum and bundle ID `com.multisway.app`. Verify the minimum OS with a live test before listing it publicly.
- The native menu bar app supports snapping, stacks, shortcuts, drag previews, custom layouts, linked resizing, workspace profiles, and optional movement from a window’s content area. **Settings → Permissions** shows whether macOS allows it to arrange windows and opens the right page in System Settings.
- **Development machine:** Apple Silicon, macOS 27.3, Xcode 27.3 (27C47), Swift 6.4.4. Use the [guide’s build command](docs/GUIDE.md#run-locally) to keep DerivedData in the checkout's `.build/` folder. At setup time, Xcode reported a CoreSimulator version mismatch. This project targets **My Mac**.
- The checked-in default is ad hoc signing. On the development Mac, `Config/Local.xcconfig` (not checked in) signs builds with a self-signed certificate named `Multisway Local Signing`, so Accessibility access survives rebuilds; see the [guide](docs/GUIDE.md#keep-accessibility-access-across-rebuilds). How the public download is made is in the guide under [Releasing](docs/GUIDE.md#releasing).
- M1 and M2 are in milestone branches. The M5 branch carries the M3 recovery, stack pill, and M4 layout work. [M3 verification](M3-VERIFICATION.md) records the hardware checks still open.
- Start milestone work from the foundation on `main`. On some external drives, macOS leaves `._*` sidecars inside `.git`. If Git reports an invalid ref or pack index starting with `._`, inspect `.git` for those sidecars before changing refs or objects.

## Where code should live

| Area | Responsibility |
| --- | --- |
| `Multisway/App/` | App lifecycle, menu commands, and connecting the window-management code to the UI. |
| `Multisway/Settings/` | Native SwiftUI settings and permission UI. Store user preferences locally as they become necessary. |
| `Multisway/Platform/` | Accessibility permission and, in M1, the calls that find, move, and focus real windows. Keep cross-process handles inside this boundary. |
| `Multisway/Core/` | Add this in M1 for layout geometry and stack membership. Use ordinary Swift values so geometry and policy can be checked without moving real windows. |
| `Multisway/Overlays/` | Add this when the first stack control or snap preview is needed. Use AppKit panels for window ordering and activation behavior. |

Keep a window's identity separate from its title, frame, and app icon. A window title can change, and two windows from the same app can look similar. Keep zone identity separate from the display's current usable rectangle so a Dock change can recalculate geometry without deleting membership. Treat platform failures as expected outcomes. If a window closes or rejects a resize, the UI should stay usable and reflect what actually happened.

Keep the app quiet at idle. Start with direct actions and available workspace or Accessibility notifications. Where macOS needs time to settle, use bounded retries associated with the affected window and cancel them when the user's action or display changes. Profile a Release build with an empty desk and with active stacks. Record CPU, wakeups, memory, and shortcut-to-focus latency on the same machine before choosing numeric targets.

## Implementation milestones

### M1 — Place and switch real windows on one display

1. Add two built-in layouts, starting with halves and a wide/narrow split. Use the current display's usable bounds.
2. Find the focused standard window, then snap it to a chosen zone through a menu command. Add configurable shortcuts once the menu path works.
3. Let an explicit snap into an occupied zone join that zone's stack. Add next and previous actions. Bring forward the exact window, including when multiple windows belong to the same app. Keep the other zones in place.
4. Reconcile membership when a window closes or moves out. Verify native app focus and handle permission denial or revocation gracefully.

**Done when:** On one display, keep a PDF visible on the left and cycle Safari and Notes on the right, then repeat with two Safari windows. Close the front window and verify the remaining one is usable. Check expected geometry and stack ordering separately from the live app checks.

### M2 — Title-bar snapping and the visible switcher

- Add a lightweight preview during an intentional title-bar drag. Highlight the target zone and dismiss the preview on cancel or when the pointer leaves the target.
- Show a small switcher for a zone with multiple windows. Use readable titles, visible selection, keyboard access, and brief motion that respects Reduce Motion.
- Verify grabbing a snapped window, dropping outside a zone, and choosing a window from the switcher. Use a physical mouse or trackpad for drag acceptance.

**Done when:** You can set up and cycle the M1 layout with a mouse or keyboard. Drag-out preserves the pointer anchor and an abandoned drag leaves no overlay.

### M3 — Display and session reliability

- Test mixed-scale displays, Dock relocation, unplugging or reconnecting a display, sleep or unlock, and apps with minimum window sizes.
- Preserve stack membership through usable-frame changes and transient AX failures. Bring a managed window back into reach if its display disappears.

**Done when:** The layout and stack remain usable after those real-world transitions. The [M3 verification notes](M3-VERIFICATION.md) track the Release measurements, device setup, and remaining physical checks.

### M4 — Custom layouts and linked resizing

- The native editor builds named layouts from split trees. Layouts retain zone IDs as proportions change and save the selected layout for relaunch.
- Hover where two snapped windows meet to reveal a thin draggable line. The center grip fades in after the drag begins. Dragging the native window edge also resizes neighboring zones. (A **Resize Zones** menu command that showed grips for empty zones was removed on November 12, 2026.) Both use the same resize transaction and retain stack order and selection. If a neighboring window rejects a native edge drag, the grabbed window realigns to the last accepted boundary on release. Display and session transitions recover to the accepted layout.
- Debug and Release builds and Core checks passed on My Mac. Four disposable AppKit windows followed both grips through simulated mouse events. The upper stack kept its order and selection, and the lower window's minimum size stopped the divider at the last accepted position. Simulated sleep during a drag left the windows at the saved position after wake. A fresh app process loaded the named layout and its adjusted proportions.
- For physical acceptance, start from **Wide Left / Two Right** in the editor and save it under a new name. Snap a PDF left, Safari and Notes upper right, and another window lower right. Drag both grips, switch the upper stack in both directions, then relaunch and reselect the saved layout. Try Escape during a drag and repeat on an external display.

### M5 — Workspace profiles and move from anywhere

- Save, apply, rename, and delete workspace profiles from the menu bar. The profile stores references to existing layouts by stable display ID and retains assignments for missing displays. When a profile removes a zone, its stack joins the zone containing its former center. Merged stacks stay together when switching back.
- Per-display assignments use the same reflow as layout changes. Linked resizing updates all displays using the edited saved layout. Preset adjustments are temporary and local to the display.
- **Settings → Snapping & Movement** enables the optional move chord, initially **⌥⌘** (**⌃⌥** since 1.0). The Quartz session event filter claims a matching mouse-down or first drag event on a standard movable window. The Accessibility worker coalesces movement updates. Escape cancels the move, and the filter drains the claimed mouse sequence through mouse-up.
- Core checks and local Debug and Release builds passed. Disposable windows exercised both dividers, switching from three zones to two and back, and relaunch persistence. Simulated input verified chord capture, filter pass-through with the feature off or the chord absent, Escape, disable during drag, sleep interruption, and Shift snapping into an existing stack. The foreground guard skipped the native input injection test. Physical mouse and trackpad input and monitor reconnection remain open.
- The pill follows the same style of continuous motion as the MacWindowZone reference and can dock to either side of its zone. For pointer movement, Multisway identifies the top-level window from Window Server geometry and resolves it asynchronously. Pointer drops use a shorter snap animation than keyboard commands. Linked resizing verifies window frame writes in groups.
- An isolated Edge browser profile passed simulated move and drop tests. The native title-bar path also recognized a simulated Edge move and made it eligible for the zone preview. The probe measured about 11–13 ms from simulated release to verified placement in two runs. Those timings exclude physical input and macOS trackpad gesture recognition. Disposable windows verified inner-edge pill docking and linked resizing with a minimum-size limit.
- In two 12-second idle samples of the same Release build, moving from anywhere off and on used 0.045 and 0.059 ms of CPU time respectively. Both recorded five interrupt wakeups, and package idle wakeups were one and three. The active tap was present only with the feature on. This is a spot check.
- For physical acceptance, save a named three-zone layout, snap Safari and Notes into its upper-right zone, and save the workspace. Apply a second profile, return to the first, and check stack switching. Turn on move from anywhere and drag a disposable window from inside its content. Release the chord before mouse-up, then repeat and press Escape.

### M6 — External beta

- Check the pre-beta motion pass on a physical Mac. Try Shift previews, snapping, and reversing a stack bar hover, then repeat with Reduce Motion enabled.
- Review source and asset provenance, then prepare Developer ID signing, notarization, and the beta download.
- Run a fresh-user install and permission check. Include a support path and test updates before expanding the beta.
- Evaluate the open-ended trial and one-time purchase idea after users have tried the core workflow.

Hold Command during a Shift drag to span zones on one display. The anchor and the hovered zone define a rectangular selection of whole zones. A spanning window belongs to one stack identified by its selected zones, separate from stacks in the individual zones.

Physical three-finger tests on the development Mac captured a 676–759 ms gap between the last drag event and mouse-up on slow drops. During Move from Anywhere, Return with Shift held confirms the highlighted region without waiting for mouse-up. The event filter keeps ownership of the mouse sequence through the eventual release.

Full app and document restoration is separate from workspace profiles. A global Alt-Tab replacement remains a candidate.

### M7 — Pin on Top and tab previews (deferred)

Deferred on November 19, 2026. Both features need the Screen Recording permission, and the product owner must approve that permission before work starts. Offer it as an opt-in: Multisway works fully without it and asks only when the user turns one of these features on in Settings.

- **Tab previews:** hovering a tab or pill entry for about 0.4 s shows a small snapshot of that window below it.
  - Many apps stop drawing while their window is hidden behind another, so take one snapshot as a window is switched away from and show it on hover.
  - Refresh live while the window is visible, using ScreenCaptureKit (`SCScreenshotManager`, macOS 14).
  - No work at idle, and no preview while dragging.
- **Pin on Top:** like PowerToys Always On Top, a hotkey keeps the focused window above everything and marks it with an accent-colored outline.
  - **Ruled out:** macOS has no public way to change another app's window layer, and private window-server calls need SIP off.
  - **Tested and failed (November 19, 2026):** keeping the window raised with Accessibility alone. With two test apps and the window order sampled every 2 ms:
    - `AXRaise` never put the background app's window above the active app's.
    - Briefly activating the pinned app put its window on top for about 25 ms. Handing activation back covered it again by about 50 ms, flashed, and dropped the active app's key focus for 20–40 ms.
  - **Remaining design, a floating copy:** Multisway streams the window into its own floating panel and brings the real window forward when the pointer reaches it.
    - Costs: a live stream while pinned (CPU and battery), the system recording indicator, and a frame or two of lag in the copy.
    - Build previews first, since they add the permission check and the capture that the copy reuses.
- Recent macOS versions periodically ask users to re-confirm Screen Recording for apps that capture outside the system picker. Check this on the target macOS version before settling the design.

**Done when:**
- With the permission granted, previews appear on hover and a pinned window stays visible above other apps.
- Without the permission, Multisway behaves exactly as it does today.
- Idle CPU and wakeups with nothing pinned match the current Release baseline.

## Prototype and provenance

The MacWindowZone prototype documents the earlier snap and restore workflow. The fuller version in the prior **Clone and validate MacWindowZone** chat records stacks, linked resizing, and the display/session edge cases above. Use those observations as product requirements. Implement Multisway in this repo from those behaviors and documented platform APIs. The prototype's AnyDrag-derived event rewriting is outside the first milestones. Track the origin and license of any third-party assets or dependencies and review them before external distribution.

## Continuing engineering

Settings cleanup (December 11, 2026, `feature/settings-cleanup`, approved by the product owner): General has one **App** section (Open at login, Show in menu bar; Updates joins it with the release pipeline); the Welcome button lives on About only (gone since December 27, 2026: Reset brings the welcome screen back); Appearance is one group (theme and zone highlight); the **Reduce motion** toggle is gone and `MotionPreference.reduce` follows the macOS setting alone; Window Stacks is Style, Behaviour, Tabs (close buttons, one Badges row), then only the chosen style's group; Snapping & Movement is Snapping (restore size, ⇧-drag help), Move and resize from anywhere, **App Exceptions** and macOS tiling. App Exceptions (`Core/AppExceptions.swift`) replaces `appExclusions` and `pointerExclusions` with one list under `appExceptions`, merged once on first load; the old keys are kept.

Off-screen parking of hidden stack windows (the "Move hidden windows off-screen" setting, `StackParking` and `WindowController+Parking`) was removed on December 6, 2026 (`feature/settings-cleanup`). Hidden windows now always wait behind the selected one, and the cover pass raises the selection back when an app comes forward; this was already the behaviour with the setting off. `ClickRecorder`, which the focus-intent check uses, moved to `Platform/ClickRecorder.swift`.

Maximized windows (`feature/maximized-stacks`, December 11, 2026): **Settings → Window Stacks → Maximized Windows** adds Stack maximized windows and Green button maximizes, both off by default; see the [guide](docs/GUIDE.md#maximized-windows). The whole-screen stack is `ZoneID.screen(display)`, a reserved key that `WindowLayout.region` resolves to the usable area, so layout changes never move it. With the setting on, the span over every zone is canonicalized to it (`MaximizedStacks.stackZone`), so one rectangle has one stack; the Full Screen layout's zone keeps its own stack. Decisions are in `Core/MaximizedStacks.swift` (checked in Core checks); the platform side is `WindowController+Maximized.swift` and `TitleBarClickMonitor.swift` (a filtering session tap that holds a candidate press, asks Accessibility on its own queue and replays it if it isn't the green button). Since December 27, 2026 the first is under Window Stacks → Behavior, the second under Snapping & Movement → Maximizing (`Settings/MaximizingSection.swift`). Follow-up after the first test (same day): our green-button handling toggles (`MaximizedStacks.click`; restore goes to the zone, the frame before Multisway maximized, or the in-memory last normal frame, `LastNormalFrames`); per-tool override buttons let Multisway take the green button while a tool runs whose own handling the user turned off. December 14: the title-bar double-click setting was removed (macOS's own Zoom or Fill is preferred; the stored `doubleClickTitleBarMaximizes` value is no longer read and is left alone), and a whole-screen member below the tab bar that another toggle (macOS's double-click, Vorssaint, Supercharge) makes fill the whole screen is now restored and leaves the stack (`MaximizedStacks.restoresOnFullFrame`) instead of being accepted at the full size, which had put the tab bar over its title bar. Green button maximizes has two options, on by default: Animate maximize and restore (`FrameAnimation`, `animateFrame`; since December 15 driven by time and paced by the display's refresh rate, with no per-app ban) and Restore size when dragged (`restoreOnDrag`, asked by `TitleBarDragMonitor` once a plain drag moves the window). Not tested live yet (the installed copy was running): the animation on heavy apps, a title-bar drag resized mid-drag (whether each app's drag keeps the grab spot), the green button on real apps, macOS's double-click on whole-screen windows, tools starting and quitting, two displays, relaunch with a saved whole-screen stack, and idle cost with the tap installed.

Maximize reliability (`feature/maximize-reliability`, December 22, 2026): the green-button tap returns to the front when another app's tap gets ahead of it (`EventTapOrder`, `EventTapWatch`); Multisway no longer stands aside for other tools, and Settings asks when the setting is turned on while one runs (this replaces the per-tool override described above); a zone's member maximized on any display joins that display's whole-screen stack, also while it waits for recovery (`moveToScreenStack`); a member that is really elsewhere (`WindowStacks.Member.isAway`) reserves no tab strip. The window under a press is the one macOS says it lands on (`pressedWindow`, `TitleBarDrag.pressTarget(hit:own:)`), not the first by layer: a click-through overlay at layer 102 (Skydive) had hidden every window on its display from the green button, title-bar drags, move and resize from anywhere and `ClickRecorder`. After a display disconnects, an out-of-rotation member still moves along with its stack, so it can come back to it, unless it is maximized.

Stack background (`feature/version-1.0`, December 23 and 24, 2026): the pill and the tab bar share `StackBackdrop` (`Overlays/StackBar.swift`): Liquid Glass (macOS 26 and later), a frosted `NSVisualEffectView` blending behind the window, or nothing, each with a window's grey (over it, or on the glass pill under it). **Settings → Window Stacks → Background** chooses (`StackBackground`, key `stackBackground`); Opacity, now 0 to 100 %, sets how strong the grey is. Before, it faded the blur too, so the sharp background showed through, and the icons and titles, which now keep their strength. Stored opacities are kept, but look different. What to know before changing it:
- Glass lies behind the content. Content inside a glass effect is recoloured by it, app icons included. It is `.regular`: `.clear` ignores the system-wide Liquid Glass setting. Interactive glass shows nothing on a press of our buttons either and isn't used.
- macOS draws glass lit (bright lines along the top and bottom, a dark one at the round ends, a shadow, its own tint, a clearer view through it) only in an active window. The panels never are, except while the stack picker has the keyboard; by itself the glass would then show its inactive form: a fine dark line all round, no shadow, no tint. `StackPanel` therefore answers AppKit's undocumented question `_hasActiveAppearance` itself (`litGlass`). The App Store does not allow that, so the AppStore configuration leaves it out (`APPSTORE` in its compilation conditions) and has the plain edge. Whoever doesn't like the lit glass, or finds it too clear over text, can choose Frosted or Solid. No public setting was found that changes it on macOS 27.3 (style masks, window levels, panel properties, `materialActiveAppearance`, `appearsActive`, `controlActiveState`). `becomeMain()` does it, but Apple's documentation says never to call it, only one window at a time keeps it, and macOS takes it back at the next window or app switch.
- That line lies one pixel outside the shape, the bright ones inside it. A cut around the glass leaves a pixel of room for it (the tab bar, and the pill with a touch screen connected).
- On the pill the grey lies under the glass, so the edge stays whole; the glass takes some of it away, so there is more of it (`tint(opacity:underGlass:)`). On the tab bar it lies over the glass, short of the edge: under it, the glass mixed in the window below, and the bar faded toward its bottom and corners.
- The buttons are glass of their own (`ButtonBackground`), not in a `GlassEffectContainer`, which merges them into the pill. A tab's × is drawn smaller than its click area.
- The tab bar's glass goes on 40 pt under the window and is cut to the strip; with an edge of its own at the window it drew a line between the two. The tab bar shows no shadow, because its panel ends at the strip. The pill draws its own, and its panel leaves room for the one macOS adds while the stack picker is open. With a touch screen connected, the pill's shadow is a panel of its own (`PillShadow`), directly under the pill.
- The window server decides who gets a click on the tab bar from what it draws. Icons, titles and AppKit views count, a colour filled by SwiftUI and glass don't, and a cut around several views isn't seen. So the grey is an AppKit view (`BackgroundTint`) with the alpha in its colour and a cut of its own, and under glass another, all but invisible one covers the whole bar. Before, with Reduce Transparency on, only icons and titles took clicks. The pill sets `ignoresMouseEvents` instead, by its drawn shape, also while the stack picker is open (with a touch screen connected, a finger's tap in a corner beside a round end of a still pill is used up, and one beside the open picker too). Check the area again after any change here (`NSWindow.windowNumber(at:belowWindowWithWindowNumber:)` over a grid).
- The backdrop takes no touches; the pill's `contentShape` does, so a finger can tap and drag it anywhere.
- The dragged-tab ghost (`TabLift`) still uses a SwiftUI material.

Switching while Settings is open (`feature/version-1.0`, December 23, 2026): macOS refuses `NSRunningApplication.activate` from a regular app that isn't active, which Multisway is while Settings or the welcome window shows its Dock icon. The chosen window came to the front, the old app kept the focus, and the mark jumped back for about a second. `AppActivation.bringForward` now asks for it everywhere: when macOS refuses, the Process Manager's `SetFrontProcessWithOptions` with "front window only" does it (deprecated, looked up at run time). Setting `kAXFrontmostAttribute` also works, but brings all of the app's windows forward, over other stacks. A switch whose app isn't in front at the first look asks the Process Manager once more, unless the app has been in front since: then the user went back (`FocusIntent.isAbandoned`). While a switch is under way, and after one that couldn't move the focus, the mark stays on the chosen window as long as that is in front on screen (`markedInsteadOf`, `UnconfirmedSwitch`).

Docked pill (`feature/version-1.0`, December 24, 2026): its tabs started at the pill's left edge and left 8 pt free on the right (times the size setting). `TouchPill.tabs` now gives them the same room on both sides; drawing, clicks, file drops and each tab's × all go by it.

Closing by touch (`feature/version-1.0`, December 24, 2026): on a pill opened by a finger each app's × took 36 pt at the end of its cell, however narrow the cell. With many apps in a narrow zone (8 in 504 pt, 5 in 341 pt) it lay over the icon, and a tap meant for the app closed its window. On a docked pill with rows lower than 36 pt it reached into the next row and closed that app's window. `TouchPill.closeTarget` leaves the × out unless the app keeps 36 pt beside it (**Close Window** stays in the app's menu) and makes it no higher than its row. After the tap that opened the pill, or showed the tabs' ×, a × takes no tap for 0.5 s (`TouchPill.State.takesClose`): the second tap of a double tap landed on one that had only just appeared. Checked with simulated taps on every third point of every app, not yet with a finger.

Three small fixes (December 26, 2026):
- With a touch screen connected the pill had no shadow, because its panel is then exactly as large as the pill. The shadow is now a panel of its own under it (`PillShadow`).
- A picture dragged from a web page is no file, so the tabs ignored it. Now a tab's window comes forward under it after the spring-loading delay, and the drag goes on into that window. It can't be dropped on the tab itself (`TabStrip.content`).
- A window dragged out of its stack left the mark on the next tab, although the window behind it is what one sees. `memberBehind` reads which one that is before the window leaves. An app shows no × while it is dragged out.

Permission since macOS 27.3 (December 26, 2026): the names, the small window beside System Settings and what happens when only some apps are allowed are in the [guide](docs/GUIDE.md#the-permission). What to know before changing it:
- Only `WindowAccess.current` decides. With **Choose Apps** macOS still creates a filtering event tap, but it stays silent, and `CGPreflightPostEventAccess` keeps its old answer until a restart.
- The small window tells the steps apart by the sizes of the sheets, as other projects measured them on macOS 27.3 (26C62): 540 × 338 with the two buttons, 540 × 712 or more with the five points, 460 × 343 behind **Choose Apps**, 260 wide for the password. If a new macOS changes them, it marks the wrong step, but its list still has every click.
- It must never take the keyboard (the password field would stay empty) or lie on a sheet.
- Not tried with a real grant yet: the whole way on 27.3 with a signed build, whether a running Multisway notices the change from some apps to all apps at once, and macOS 14 to 27.2.

Keys (December 27, 2026): with **Move by dragging anywhere** or **Resize by right-dragging** on, an event tap that always stayed got every key typed in any app, just to find Escape and Return during a drag. Now `DragKeys` has a tap for keys only from the press to the release, or until Escape or Return is let go. The title-bar drag listens for Escape only once a window really moves with Shift held, or an edge between two windows is dragged. Before that its timer only asks macOS whether Escape, Shift or ⌘ is down. What to know before changing it:
- No tap and no global monitor for keys outside a drag. The guide promises that.

Settings refresh (December 27, 2026, `feature/settings-refresh`): short explanations stand behind question marks (`HelpMark`, by click or hover) instead of under each setting. Backgrounds are Liquid Glass, Frosted and Solid (stored as `plain`, as before). What to know before changing it:
- The pictures above Style and Snapping are drawn, not films. A script (`StackScript`, `SnapScript` in `Settings/SettingsPictures.swift`) turns the time into a `MiniScene`, and `MiniDesktop` draws it, light or dark, with nothing painted around the display. The windows in it are drawn once and then only moved.
- They play while Settings is the window in use and the picture is in view. When another window is used they go on to the end of their round, 12 seconds at most, and rest at the beginning. When nobody can see them (scrolled away, or the window closed, hidden, minimized or covered) they stop at once. Nothing runs while they rest. With Reduce Motion they are stills.
- The sidebar is macOS's own frosted material (`SidebarMaterial`), so the colors behind the window shine through it. macOS makes it plain in a window that isn't in use and with Reduce Transparency. The content beside it paints nothing.
- The app icons in the pictures are our own drawings. The marks of GitHub, YouTube and Instagram on the About page come from Simple Icons (CC0 1.0). They belong to their owners and lead only to our own pages there.
- Reset (`MultiswayApp+Reset.swift`) deletes the whole settings domain as the last thing before Multisway quits, and a small shell command opens it again. Everything Multisway stores has to stay in that domain, or reset has to learn about it. A Debug build has the same domain as the installed copy: don't press the button there.

Welcome screen (December 27, 2026, `feature/welcome-screen`): one drawn sheet with five pages side by side on a grid of 41 pt (`OnboardingView`). It slides, and the footer stands still. What to know before changing it:
- All five pages exist all the time. Those out of sight are disabled and hidden from VoiceOver. Nothing runs in them: the tour's clock goes only while its page is in place and the window can be seen (`TourPage.runs`), and macOS is asked about the permission once a second only on the page for it.
- `TourScene(at:)` turns the script's time into positions, `TourStage` draws them. A click on a step mixes the scene it leaves with the one it goes to, so nothing jumps.
- `LayoutShape` describes a layout with five numbers. So one built-in layout can turn into another without zones lying on each other. A new one that isn't built like that needs another picture. CoreChecks notices it.
- On the pages for the permission and the end the blue button means something new. Until the page has arrived it does nothing, so a double click on Continue opens nothing.
- The Shift key on the last page goes down with the real one from macOS 15 on.
- Colors are the website's (`Sheet`). The window is light on every Mac.

Event taps (December 27, 2026): every tap that can keep clicks or keys from the apps is a `FilterTap`. macOS passes events through such a tap one by one and waits for each answer. What to know before changing it (measured on macOS 27.3):
- End a tap with `FilterTap.end`. It waits until no event is in the tap, then switches it off, then removes it. Switched off too early, the next event overtakes one that still waits. Removed too early, the waiting one is lost. That happened to a click now and then when the green button's tap was made anew. Until it is gone the tap still asks its monitor, so a stopped monitor has to let everything through.
- Give a held press back with `FilterTap.giveBack`. What was already on its way goes behind it. Otherwise a release that waits in the tap reaches the app before its press, and the app thinks the button is still down.
- An event keeps its first mark (`eventSourceUserData`), setting another one does nothing. Its `timestamp` is when it happened, but for events that a program sends it can be later: they get it when macOS comes to them. So a program's second click can look newer than its first one, which was given back after it was sent. `FilterTap` therefore also compares which click in a row it is.
- When Multisway doesn't answer for a second, macOS gives up on the tap. What came within that second behind the waiting event is gone, what comes later goes past the tap. `FilterTap` switches it on again and sends a release that got lost. Otherwise a drag goes on without the button, or an app thinks the button is still down. If the apps already have something newer, it drops the old event.
- The green button's tap is found by its number (`eventTapID`), not by what it listens to. The tap of **Move by dragging anywhere** listens to the same clicks.
- What a held click waits for comes by the run loop (`MainLoop.run`), never by the main queue. An alert (`runModal`) or a menu (`popUp`) that is opened from a block on the main queue stops that queue until it is closed, while the taps keep getting clicks. In 1.0.0 (79) the alert after a failed **Check Now** did that: every held click stayed without an answer and without its time limit, and only the next click set it free. The right-click menu of a tab did the same.
- So nothing with a loop of its own starts from the main queue: use `MainLoop.openAlert` or `MainLoop.openMenu`. An alert waits until no menu and no other alert is open. A menu also opens while an alert is open. Sparkle opens three alerts from the main queue, so `UpdateWindows` moves them. They come in front on every Space, but the keyboard stays with the app in use.
- Sparkle asks for an administrator's password on the main thread, and nothing can be done meanwhile. That happens only to people who may not replace the app themselves. `FilterTap.rest` switches the taps off for as long. A drag that is going on at that moment ends.
- An app that answers late: with the hold keys, and where the green button usually is, the click is held for up to a second (`FilterTap.patience`), and the app is asked again until it answers. An app that is too busy to answer is also too busy to use the click, because its main thread does both. Then the app gets the click unchanged, and the log says why. Near the green button but not on it, the limit is 0.15 s. A clear no ends the wait at once. On the desktop and in apps that are left alone, the click isn't held at all.
- A click is held for a second altogether, not for a second by each tap that sees it. A drag that was given back is the app's: nobody asks about it again.
- What the monitor at the head gets twice, because another tap of Multisway behind it gave it back, passes there without a question (`FilterTap.waits`).
- A lot can happen in a second. A click held for moving or resizing goes to nobody if another window is under it by then, or if another mouse button was pressed since (`FilterTap.isOutdated`). Escape drops it too. Whatever else ends the wait (a shortcut, another Space, quitting) gives it back.
- A click near the green button may be meant for the app, so it isn't dropped for a newer one. What is clicked next in the same app waits behind it and is looked at when its turn comes (`TitleBarClickMonitor.line`), so nothing changes places. More clicks on the same green button go with the first and count as one. The window changes only when nothing waits any more, because the other clicks were meant for it as it was.
- Only a click where the green button usually is, is worth a wait one can feel. Any other one waits behind it for 0.15 s at most, otherwise keys and scrolling would overtake it. Then all that waits goes to the app in its order. The same happens when the app doesn't answer in time, when a window is dragged, and for a click in another app or a right-click, which then comes last. Only the press and the release of the right button come to this tap. Its moves can arrive before the press in that case, which means nothing to an app.
- A click that is still held 1.3 s after it came goes to nobody: Multisway was frozen, and newer clicks may have gone past.
- A click that is given back late goes to where it was made. If the button is up again, the pointer has moved on and is put back to where it is.

Displays without a layout of their own use Equal Halves (`LayoutLibrary.unassigned`, December 14, 2026); `LayoutLibrary.selectedID` is no longer a display fallback and is kept only for the one-time pin (`WorkspaceLibrary.pinUnassigned`, flag `unassignedDisplaysPinned`).

The November 12 change set (brand icons, file split of `WindowController` and `MultiswayApp`, open at login, auto-joining stacks) is described in [HANDOFF-2026-11-12.md](HANDOFF-2026-11-12.md).

Use the checkout and the `.build/` build in the [guide](docs/GUIDE.md#run-locally). Preserve the local M3 baseline and run the Core checks before live testing. Keep changes on the milestone branch for review, and obtain separate authorization to commit, push, or publish.
