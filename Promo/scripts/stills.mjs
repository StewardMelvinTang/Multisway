// Renders stills at chosen T times (30 fps units) with one bundle and one browser.
//   node scripts/stills.mjs <out dir> <scale> <T> [T ...]
// The launch cut by default. For one of the landing page's loops, name it and its theme:
//   LOOP=stack THEME=dark node scripts/stills.mjs <out dir> <scale> <T> [T ...]
// where T then counts from the loop's own first frame.
import path from "node:path";
import { bundle } from "@remotion/bundler";
import { renderStill, selectComposition, openBrowser } from "@remotion/renderer";

const [out, scale, ...times] = process.argv.slice(2);
const loop = process.env.LOOP;
const id = loop ? "page-loop" : "launch";
const inputProps = loop ? { clip: loop, theme: process.env.THEME ?? "light" } : { blur: false };
const serveUrl = await bundle({ entryPoint: path.resolve("src/index.ts"), enableCaching: true });
const browser = await openBrowser("chrome");
const composition = await selectComposition({ serveUrl, id, inputProps, puppeteerInstance: browser });
for (const t of times) {
  const frame = Math.min(composition.durationInFrames - 1, Math.round(Number(t) * 2));
  await renderStill({ serveUrl, composition, frame, output: path.join(out, `${loop ? `${loop}-${inputProps.theme}-` : ""}t${t}.png`), scale: Number(scale), inputProps, puppeteerInstance: browser, imageFormat: "png" });
  console.log("still", t);
}
await browser.close({ silent: true });
