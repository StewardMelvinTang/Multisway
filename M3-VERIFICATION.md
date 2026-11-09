# M3 display and session verification

November 8, 2026. Apple M5 MacBook Pro (Mac17,2), macOS 27.2 (26B123), Xcode 27.2 (27B52), arm64 Release. The built-in Liquid Retina XDR display was the only connected display. It reported 3024 × 1964 physical pixels and a 2× backing scale. The session used 1800 × 1169 logical points with 1800 × 1073 usable points.

## Verified

- The Core checks covered negative display origins, preserving stack order and selection during a merge, and keeping the title bar of an oversized window reachable.
- A live AppKit fixture used simulated display snapshots. Removing its simulated display moved both windows into the same zone on the built-in display. An 800 ms stop of the fixture process made Accessibility unresponsive during the move. After the process resumed, recovery preserved both windows, their order, and shortcut switching.
- In-process screen sleep and wake notifications exercised the app's handlers. A fixture window moved while recovery was paused, then returned to its zone on wake with both tabs in their original order.
- A smaller simulated usable area narrowed a zone to 656 points. A window with an 800-point minimum stayed reachable at its previous width while its sibling reflowed. Both stayed in the stack.

## Release measurements

M2 is commit `78500a2`. These samples were taken before the pre-beta motion pass. Idle samples used the shared Release scheme, with each process given four seconds to settle. The stack samples used equivalent optimized local probes with two fixture windows in a stack. The automatic bar was available while the fixture was focused, and foreground focus was not monitored during the full sample. Each sample was 20 seconds. macOS process usage counters supplied the CPU time, wakeups and end-of-sample physical memory footprint.

| Condition | Build | CPU time | Interrupt wakeups | Package idle wakeups | Footprint |
| --- | --- | ---: | ---: | ---: | ---: |
| Idle, no stacks | M2 | 0.033 ms | 5 | 0 | 12.38 MiB |
| Idle, no stacks | M3 | 0.042 ms | 6 | 2 | 12.36 MiB |
| Idle, two windows stacked | M2 | 0.211 ms | 7 | 0 | 16.84 MiB |
| Idle, two windows stacked | M3 | 0.021 ms | 3 | 0 | 17.06 MiB |

Shortcut timing used eight in-process Carbon hotkey dispatches per optimized build with the fixture app foregrounded. The probe sampled the fixture's Accessibility focus at 5 ms intervals. The measured median and range were 6.50 ms (5.52–9.69 ms) for M2 and 6.44 ms (5.89–6.78 ms) for M3. This measures dispatch to observable focus and is a baseline for the fixture setup. The sample sizes and polling interval do not support a performance improvement claim.

## Physical acceptance still open

1. Snap a PDF left and Safari and Notes right on an external display. Use a display with a different scale from the built-in screen. Switch between the right-side tabs and with Control–Option–3 and Control–Option–4.
2. Move the Dock to another edge. Confirm both zones reflow and the stack retains its tab order. Try an app whose minimum size exceeds its zone and confirm its title bar remains reachable.
3. Disconnect the external display. Confirm both sides move to the primary display and the right stack still switches. Reconnect the display and confirm the migrated windows stay on the primary display.
4. Sleep and wake the Mac, then lock and unlock it. Confirm Multisway resumes switching the same windows and shows tabs only over the focused stack.

M3 uses the existing layouts. Named layouts and a shared divider are deferred until there is daily-use feedback to guide the beta scope.
