// Stills of the studio cut at times in T (1/34 s), with one bundle and one browser (one tab, so
// equivalent to --concurrency=1).
//   node scripts/studio-stills.mjs <out dir> <scale> '<props json>' <T> [T ...]
// A time may be given as f<frame> instead (60 fps frame number).
import path from "node:path";
import { bundle } from "@remotion/bundler";
import { renderStill, selectComposition, openBrowser } from "@remotion/renderer";

// Remotion writes a bundle of about 200 MB into the temporary folder on every run and does not
// remove it. Keep it inside this project's ignored out/ folder and delete it at the end.
import fs from "node:fs";
const STILLS_TMP = path.resolve("out/.tmp");
fs.mkdirSync(STILLS_TMP, { recursive: true });
process.env.TMPDIR = STILLS_TMP;

const [out, scale, props, ...times] = process.argv.slice(2);
const inputProps = props ? JSON.parse(props) : {};
const serveUrl = await bundle({ entryPoint: path.resolve("src/index.ts"), enableCaching: true });
const browser = await openBrowser("chrome");
const composition = await selectComposition({ serveUrl, id: "studio", inputProps, puppeteerInstance: browser });
for (const t of times) {
  const frame = t.startsWith("f") ? Number(t.slice(1)) : Math.min(composition.durationInFrames - 1, Math.round((Number(t) * composition.fps) / 34));
  const t0 = Date.now();
  await renderStill({ serveUrl, composition, frame, output: path.join(out, `studio-${t}.png`), scale: Number(scale), inputProps, puppeteerInstance: browser, imageFormat: "png" });
  console.log("still", t, "frame", frame, `${Date.now() - t0} ms`);
}
await browser.close({ silent: true });
if (typeof serveUrl === "string" && serveUrl.startsWith(STILLS_TMP)) fs.rmSync(serveUrl, { recursive: true, force: true });
