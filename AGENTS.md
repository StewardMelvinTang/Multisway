# Multisway engineering rules

Multisway is a lightweight native macOS utility for placing windows in zones and switching between windows in a stack. Read [HANDOFF.md](HANDOFF.md) for milestone scope and acceptance criteria and [docs/GUIDE.md](docs/GUIDE.md) for the local build command and how each feature behaves.

## Implementation

- Work on one agreed milestone at a time. Keep unrelated changes out of the branch. Raise changes to supported macOS versions, permissions, product behavior, or release scope with the product owner.
- Keep one native Swift app target for now. Use SwiftUI for standard UI and AppKit for floating panels. Keep Accessibility handles and cross-process operations in `Platform/`. Keep geometry and stack policy in `Core/` as Swift values that can be tested independently.
- Route menu, shortcut, and overlay actions through the same implementation. Give stack membership one owner. Keep window and zone identity separate from mutable titles, frames, and display geometry.
- Keep background work quiet. Prefer system events and explicit actions. Bound and cancel retries when newer input or display changes invalidate them. Keep potentially slow window queries away from the UI path where feasible.
- Write clear Swift at the call site. Add dependencies and abstractions only for a concrete need in the current milestone. Use MacWindowZone behavior as a reference for an independent implementation and record the source and license of third-party code and assets.

## Verification

- Build the shared **Multisway** scheme on **My Mac** and keep DerivedData in the checkout's ignored `.build/` folder (`-derivedDataPath .build/Multisway-Local`). If the checkout is on an external drive and Git reports invalid refs or pack index errors, check its metadata for AppleDouble (`._*`) files.
- Test changed geometry and stack behavior directly. Verify window focus, permission changes, physical dragging, and display transitions on a live Mac when the milestone calls for them. Report automated and manual checks separately.
- Measure idle CPU, wakeups, memory, and interaction latency in comparable Release builds before claiming a performance improvement.
- Use a milestone branch from `main`. Commit, push, or publish when the user authorizes that action.
