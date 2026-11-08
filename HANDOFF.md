# Multisway engineering handoff

Multisway is a native Mac menu bar utility. The first workflow is to keep a reference window visible while cycling through working windows that share another part of the screen. Example: a PDF on the left, Safari and Notes stacked on the right. Switching to Notes leaves the PDF and the right-hand zone in place.

## Current foundation

- Local checkout: `/Volumes/SHARED SSD 2/CODING/Multisway`.
- Origin: `https://github.com/StewardMelvinTang/Multisway.git`. This is the separate private product repository.
- Open `Multisway.xcodeproj` and use the shared **Multisway** scheme.
- Swift 6 language mode, SwiftUI menu and Settings, and Apple frameworks with zero third-party packages. Build settings use a provisional macOS 14 minimum and bundle ID `com.multisway.app`. Verify the minimum OS with a live test before listing it publicly.
- The shell shows a native menu bar item and provides a permission status and explicit request button in Settings. Window movement, stacks, layouts, and shortcuts are the next work.
- **Development machine:** Apple Silicon, macOS 27.2, Xcode 27.2 (27B52), Swift 6.4.2. Use the [README build command](README.md#run-locally) to keep DerivedData on the internal drive. At setup time, Xcode reported a CoreSimulator version mismatch. This project targets **My Mac**.
- The current app is ad hoc signed for local use. Developer ID signing and notarization belong to the distribution milestone.
- Baseline verified on this Mac: Debug and Release built for arm64, both signatures passed strict verification, and the Release app started. Check the Settings interaction and Accessibility grant manually before testing M1.
- Start milestone work from the foundation on `main`. The SSD generated `._*` sidecars inside `.git` during cloning. If Git reports an invalid ref or pack index starting with `._`, inspect `.git` for those sidecars before changing refs or objects.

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
- Decide whether named layouts and a shared resize divider belong in the first public build based on daily use. Treat layout presets and reopening particular documents as separate work.

**Done when:** The layout and stack remain usable after those real-world transitions. Save the Release performance measurements and capture the device and display setup used.

### M4 — External beta

- Review source and asset provenance, then prepare Developer ID signing, notarization, and the beta download.
- Run a fresh-user install and permission check. Include a support path and test updates before expanding the beta.
- Evaluate the open-ended trial and one-time purchase idea after users have tried the core workflow.

Always-on-top, move or resize from anywhere, composite zones, full workspace restoration, and a global Alt-Tab replacement are follow-up candidates.

## Prototype and provenance

The reconnected SSD copy at `/Volumes/SHARED SSD 2/CODING/MacWindowZone` documents the earlier snap and restore workflow. The fuller prototype in the prior **Clone and validate MacWindowZone** chat records stacks, linked resizing, and the display/session edge cases above. Use those observations as product requirements. Implement Multisway in this repo from those behaviors and documented platform APIs. The prototype's AnyDrag-derived event rewriting is outside the first milestones. Track the origin and license of any third-party assets or dependencies and review them before external distribution.

## Prompt for the engineer

> Work in `/Volumes/SHARED SSD 2/CODING/Multisway`. Read AGENTS.md, README.md, and HANDOFF.md. Start the branch `m1/window-placement-and-stacks` from the `main` foundation and check the baseline on My Mac. Implement M1 only. Start with menu-driven placement and one stack, then add shortcuts. Build and report the checks you can run and the physical Mac steps I should try. Use the MacWindowZone behaviors as reference and keep the implementation independent.
