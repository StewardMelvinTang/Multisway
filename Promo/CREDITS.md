# Credits and licences

This file is about the earlier cuts (`launch`, `promo`, the loops) and about the software and fonts everything here shares. What the film (`v5`) and the page's clips use besides, its music, sounds, photographs and desktop picture, is in [THIRD-PARTY.md](THIRD-PARTY.md); where the film differs from a section below, the section says so.

## Software

| Package | Version | Licence | Use |
|---|---|---|---|
| [Remotion](https://www.remotion.dev) (`remotion`, `@remotion/cli`) | 4.0.546 | Remotion License: free for individuals, for-profit organisations of up to 3 employees, and non-profits; a Company License is needed above that ([terms](https://www.remotion.dev/docs/license), copy in `node_modules/remotion/LICENSE.md`) | Renders the video |
| `@remotion/fonts` | 4.0.546 | MIT | Loads the local font files |
| `@remotion/motion-blur` | 4.0.546 | MIT | Motion blur on the promo's two whip moves. It is also wrapped round the launch cut's flip, where it has no visible effect (see `README.md`) |
| `@remotion/media` | 4.0.546 | Remotion License (as above) | Plays the music in the render |
| React, React DOM | 19.3.1 | MIT | Scene markup |
| TypeScript 5.9.3 (Apache-2.0), ESLint 10.15.0 (MIT), Prettier 3.8.1 (MIT), `@types/react` 19.3.0 (MIT), `@types/web` 0.0.166 (Apache-2.0), `@remotion/eslint-config-flat` 4.0.546 (MIT) | as listed | as listed | Development only |

Multisway's developer is an individual, so the free Remotion licence applies today. Check the terms again if a company with more than 3 employees ends up owning or producing the videos. The notice says the licence will change slightly in Remotion 5.0.

## Fonts (in `public/fonts`)

| Font | File | Source | Licence |
|---|---|---|---|
| Inter (variable, `opsz` and `wght` axes, Latin subset) | `Inter-Variable-opsz.woff2` | [Fontsource](https://fontsource.org/fonts/inter) package `@fontsource-variable/inter` 5.3.0, from [rsms/inter](https://github.com/rsms/inter) | SIL Open Font License 1.1 (`Inter-OFL.txt`) |
| JetBrains Mono Regular (Latin subset) | `JetBrainsMono-400.woff2` | [Fontsource](https://fontsource.org/fonts/jetbrains-mono) package `@fontsource/jetbrains-mono` 5.3.0, from [JetBrains/JetBrainsMono](https://github.com/JetBrains/JetBrainsMono) | SIL Open Font License 1.1 (`JetBrainsMono-OFL.txt`) |

Inter is also the wordmark's typeface (see the icon pack README). No Apple font is bundled.

**In the film** the headlines, captions, tab bars and pills are Inter. The stand-in apps' windows and the menu bar are drawn in the fonts of the Mac that renders, named in `src/explore/real/`: the system font (San Francisco, as `system-ui`), Menlo for code, Avenir Next on a web page, Charter in documents, Georgia for one sign. They appear in the pictures only; no font file is copied, bundled or served.

The earlier cuts name no Apple font. One gap: the Inter subset has no ⌃ ⌥ ⇧ ↩, so wherever those characters are typed the renderer fills them from a fallback font on the Mac that renders. The launch cut draws the four symbols as its own SVG paths instead (`Keycap` in `src/launch/kit.tsx`); the 80-second promo's keycaps still type them.

## Artwork (earlier cuts)

The film adds window controls in the system's red, yellow and green, photographs (all CC0) and a rendered mountain landscape as the desktop picture. Its laptop and display are our own Blender models, measured after Apple's devices, without a logo; no picture, model or file of Apple's is in it.

- **Brand marks and lockups** (`public/brand/`): copied unchanged from `Multisway-Icon-Pack/source/mark` and `source/lockup`. This is original artwork made for Multisway. `Mark` in `src/stage/Mark.tsx` rebuilds the mark from the pack's master geometry (`source/generator/brand.py`) so each part can be animated. At rest it matches `multisway-mark-color-on-dark.svg` exactly: a pixel diff at 552 px found 0.00 % mismatch (checked 2026-11-26).
- **Menu bar glyph**: the path from `Multisway-Icon-Pack/source/Multisway-MenuBarIcon.svg`.
- **Everything else is original, drawn for these scenes in code**: the app icons for the stand-in apps, windows, both wallpapers (the promo's ink-blue one and the launch cut's warm one with dunes), the launch cut's laptop (drawn in the style of a MacBook, with no logo and no Apple image or asset) and monitor, pointer, keycaps and the pill and tab bar recreations.
- **Nothing from Apple or other parties**: no Apple app icons, SF Symbols, Apple logo, Apple wallpapers or third-party images. The window controls are neutral dots, not the system's coloured buttons.
- **MacWindowZone**: the scenes use none of its code, branding or assets.

## Reference trailers

The promo's pacing and motion techniques (A–G in `README.md`) were studied from 25 startup launch videos.
- **Where they are:** a local folder outside the repository.
- **What was studied:** frame timing and easing, measured with the reanimate skill's tools.
- **What was used:** no footage, frames, audio, logos, typefaces or copy from them appear in the promo or the page.
- **Reference frames:** kept under `Promo/.reanimate/`, which Git ignores, and not distributed.

## Music (earlier cuts; the film's is in THIRD-PARTY.md)

| Item | Detail |
|---|---|
| Track | "Funkee Monkeee" by Michael Ramir C. |
| Source | Mixkit, https://mixkit.co/free-stock-music/funk/ (file https://assets.mixkit.co/music/1140/1140.mp3, 98 s, 256 kbps MP3, 3,140,589 bytes; the site's Download button serves the same file) |
| Licence | Mixkit Stock Music Free License, https://mixkit.co/license/#musicFree (read 2026-11-26) |
| Allowed | Commercial and non-commercial use; web and social video, online ads, YouTube, podcasts; modifying (we trim and fade it); no attribution required |
| Not allowed | TV or radio broadcast, CDs and DVDs, video games, remixing it into a music-only track, claiming it as your own, registering it with a rights-management service (Content ID and similar) |
| User Terms | https://mixkit.co/terms/ (revised 2025-10-02): don't make an Item available to third parties on its own, so the MP3 isn't committed; `scripts/fetch-music.sh` downloads it |

If a platform raises a claim on the music, Mixkit asks for the details at team@mixkit.co. The promo uses the first 80 s of the track, faded out over the last 2.5 s. The launch cut uses the same file from 4 s to about 61 s, with a short fade in and the same fade out. The page loops are silent.

## Sound effects (launch cut)

All 52 effects in `public/sfx/` are original: `scripts/make-sfx.mjs` synthesises them from seeded noise and sine waves each time it runs. No sample, recording or sound library is used, so there is no third-party licence. The 80-second promo has no sound effects.

## How the launch cut's opening was researched

Nothing from these sources is used; they informed the structure only (see "Launch cut storyboard" in `README.md`).

- **The 25 reference trailers again**, this time for their first twelve seconds: when the product first appears, how many words come before it, and whether the problem is shown, told or skipped. The contact sheets stay local.
- **Launch-video guidance found by web search on 2026-11-27.** Only the search tool's summaries of these pages were read, not the pages themselves, and they are agency and vendor posts, so they were treated as opinion: [Atlassian on product launch videos](https://www.atlassian.com/blog/loom/product-launch-video), ["The 8-second rule" on DEV](https://dev.to/cvchelles/the-8-second-rule-why-most-saas-demos-lose-viewers-instantly-2elg), [Advids on hooks](https://advids.co/insights/the-art-of-the-hook-capturing-attention-instantly-in-plg-saas-youtube-videos), [Yans Media on explainer openings](https://www.yansmedia.com/blog/explainer-video-hook-techniques), [Open Design on building a launch video around one promise](https://open-design.ai/blog/product-launch-video-storytelling/), [Arcade's roundup of launch videos](https://www.arcade.software/post/product-launch-video-examples).
