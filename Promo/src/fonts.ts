import { loadFont } from "@remotion/fonts";
import { staticFile } from "remotion";

// Both fonts are SIL Open Font License 1.1 (licence files next to them in public/fonts).
// Inter is the wordmark's typeface; the variable file has weight and optical-size axes, so
// `font-variation-settings: "opsz" 32` gives Inter Display for headings.
export const fontsLoaded = Promise.all([
  loadFont({
    family: "Inter Variable",
    url: staticFile("fonts/Inter-Variable-opsz.woff2"),
    weight: "100 900",
  }),
  loadFont({
    family: "JetBrains Mono",
    url: staticFile("fonts/JetBrainsMono-400.woff2"),
    weight: "400",
  }),
]);
