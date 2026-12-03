<p align="center">
  <a href="https://multisway.com">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset=".github/assets/banner-dark.png">
      <img src=".github/assets/banner-light.png" alt="Multisway: stack windows from any app, switch with a tab. A native window manager for macOS." width="100%">
    </picture>
  </a>
</p>

<p align="center">
  <img src="https://visitor-badge.laobi.icu/badge?page_id=StewardMelvinTang.Multisway" alt="Visitors">
  <a href="https://github.com/StewardMelvinTang/Multisway/stargazers"><img src="https://img.shields.io/github/stars/StewardMelvinTang/Multisway?style=flat&logo=github&label=Stars&color=2F63CC" alt="GitHub stars"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-2F63CC" alt="License: Apache-2.0"></a>
  <a href="https://github.com/StewardMelvinTang/Multisway/commits/main"><img src="https://img.shields.io/github/last-commit/StewardMelvinTang/Multisway?label=last%20commit&color=2F63CC" alt="Last commit"></a>
  <br>
  <img src="https://img.shields.io/badge/macOS-native-101B2D?logo=apple&logoColor=white" alt="Native macOS app">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/dependencies-none-101B2D" alt="No third-party packages">
  <a href="https://multisway.com/#waitlist"><img src="https://img.shields.io/badge/private%20beta-join%20the%20waitlist-2F63CC" alt="Private beta: join the waitlist"></a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/melvintanggames"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy me a coffee" height="44"></a>
</p>

<p align="center">
  Snap windows into zones on your Mac. Put several in one zone and they get tabs, like a browser.
  <br>
  <b><a href="https://multisway.com">Website</a> · <a href="https://multisway.com/#trailer">Trailer</a> · <a href="https://multisway.com/#waitlist">Join the beta</a></b>
</p>

<p align="center">
  <a href="https://multisway.com/#trailer">
    <img src=".github/assets/trailer.jpg" alt="Watch the 69-second trailer on multisway.com" width="88%">
  </a>
  <br>
  <sub>▶ Watch the 69-second trailer on <a href="https://multisway.com/#trailer">multisway.com</a></sub>
</p>

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/assets/stack-dark.jpg">
        <img src=".github/assets/stack-light.jpg" alt="A window dragged with Shift held joins the stack in the right zone">
      </picture>
      <h3>Stack windows from any app</h3>
      Snap a second window into a zone and the two become a stack. Hold <kbd>⇧</kbd> and drag to snap, or drag a tab to another zone.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/assets/switch-dark.jpg">
        <img src=".github/assets/switch-light.jpg" alt="Clicking tabs brings each window forward in the same zone">
      </picture>
      <h3>Switch in place</h3>
      Click a tab and that window comes forward in the same spot. <kbd>⌃⌥Q</kbd> and <kbd>⌃⌥E</kbd> step through the stack; <kbd>⌃⌥W</kbd> picks by number or title.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/assets/shape-dark.jpg">
        <img src=".github/assets/shape-light.jpg" alt="The layout changes and the stacks follow their zones">
      </picture>
      <h3>Shape the layout</h3>
      Pick one of 12 layouts, or draw your own. Drag a divider to resize both sides, or right-click a tab to split a zone.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/assets/move-dark.jpg">
        <img src=".github/assets/move-light.jpg" alt="A window moved by dragging from the middle of its content">
      </picture>
      <h3>Move and resize from anywhere</h3>
      Hold <kbd>⌥⌘</kbd> and drag anywhere inside a window; right-drag to resize. Off until you turn it on in Settings.
    </td>
  </tr>
</table>

**Also built in:** keyboard moves between zones, windows that span several zones, touch on a touchscreen Mac or an iPad over Sidecar, workspace profiles that change every display's layout at once, a layout per display, and a list of apps Multisway leaves alone. Built natively in Swift and SwiftUI, with no third-party packages.

<sub>The trailer and pictures are animated recreations of the app.</sub>

## Status

Multisway is in private beta and there's no download yet. [Join the waitlist](https://multisway.com/#waitlist) to hear when there's a spot, or build it yourself below.

## Run locally

You need a Mac with Xcode 27 or later.

1. Open `Multisway.xcodeproj`, choose the **Multisway** scheme and **My Mac**, and press <kbd>⌘R</kbd>.
2. Multisway appears in the menu bar. Open **Settings → Permissions** and allow Accessibility access, which it needs to move windows.

Or from Terminal:

```sh
xcodebuild -project Multisway.xcodeproj -scheme Multisway -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/Multisway-Local" build
```

`Scripts/install-local.sh` builds a Release copy into `/Applications`. The [guide](docs/GUIDE.md) covers signing so the permission survives rebuilds, every feature in detail, and the Core checks.

## Documentation

- [Guide](docs/GUIDE.md): building, and how each feature behaves
- [HANDOFF.md](HANDOFF.md): milestones and what each one has to pass
- [M3-VERIFICATION.md](M3-VERIFICATION.md): Release measurements and physical test steps

## License

Multisway is released under the [Apache License 2.0](LICENSE).
