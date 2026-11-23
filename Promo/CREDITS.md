# Credits and licences

## Software

| Package | Version | Licence | Use |
|---|---|---|---|
| [Remotion](https://www.remotion.dev) (`remotion`, `@remotion/cli`) | 4.0.546 | Remotion License: free for individuals, for-profit organisations of up to 3 employees, and non-profits; a Company License is needed above that ([terms](https://www.remotion.dev/docs/license), copy in `node_modules/remotion/LICENSE.md`) | Renders the video |
| `@remotion/fonts` | 4.0.546 | MIT | Loads the local font files |
| React, React DOM | 19.3.1 | MIT | Scene markup |
| TypeScript 5.9.3 (Apache-2.0), ESLint 10.15.0 (MIT), Prettier 3.8.1 (MIT), `@types/react` 19.3.0 (MIT), `@types/web` 0.0.166 (Apache-2.0), `@remotion/eslint-config-flat` 4.0.546 (MIT) | as listed | as listed | Development only |

Multisway's developer is an individual, so the free Remotion licence applies today. Check the terms again if a company with more than 3 employees ends up owning or producing the videos. The notice says the licence will change slightly in Remotion 5.0.

## Fonts (in `public/fonts`)

| Font | File | Source | Licence |
|---|---|---|---|
| Inter (variable, `opsz` and `wght` axes, Latin subset) | `Inter-Variable-opsz.woff2` | [Fontsource](https://fontsource.org/fonts/inter) package `@fontsource-variable/inter` 5.3.0, from [rsms/inter](https://github.com/rsms/inter) | SIL Open Font License 1.1 (`Inter-OFL.txt`) |
| JetBrains Mono Regular (Latin subset) | `JetBrainsMono-400.woff2` | [Fontsource](https://fontsource.org/fonts/jetbrains-mono) package `@fontsource/jetbrains-mono` 5.3.0, from [JetBrains/JetBrainsMono](https://github.com/JetBrains/JetBrainsMono) | SIL Open Font License 1.1 (`JetBrainsMono-OFL.txt`) |

Inter is also the wordmark's typeface (see the icon pack README). The video uses no Apple system fonts.

## Artwork

- **Brand marks and lockups** (`public/brand/`): copied unchanged from `Multisway-Icon-Pack/source/mark` and `source/lockup`. This is original artwork made for Multisway. The `SwayMark` and `Lockup` components rebuild the mark from the pack's master geometry (`source/generator/brand.py`) so it can be animated. At the end of the animation it matches `multisway-mark-color-on-dark.svg`.
- **Menu bar glyph**: the path from `Multisway-Icon-Pack/source/Multisway-MenuBarIcon.svg`.
- **Everything else is original, drawn for these scenes in code**: the app icons for the stand-in apps, windows, wallpaper, pointer, keycaps and the pill and tab bar recreations.
- **Nothing from Apple or other parties**: no Apple app icons, SF Symbols, Apple logo, Apple wallpapers or third-party images. The window controls are neutral dots, not the system's coloured buttons.
- **MacWindowZone**: the scenes use none of its code, branding or assets.

## Audio

None. The promo and loops are silent.
