// Stills of any composition at T times (30 fps units), with one bundle and one browser.
//   node scripts/xstills.mjs <composition> <out dir> <scale> '<props json>' <T> [T ...]
import path from "node:path";
import { bundle } from "@remotion/bundler";
import { renderStill, selectComposition, openBrowser } from "@remotion/renderer";

// Remotion writes a bundle of about 200 MB into the temporary folder on every run and does not
// remove it. Keep it inside this project's ignored out/ folder and delete it at the end.
import fs from "node:fs";
const STILLS_TMP = path.resolve("out/.tmp");
fs.mkdirSync(STILLS_TMP, { recursive: true });
process.env.TMPDIR = STILLS_TMP;

const [id, out, scale, props, ...times] = process.argv.slice(2);
const inputProps = props ? JSON.parse(props) : {};
const serveUrl = await bundle({ entryPoint: path.resolve("src/index.ts"), enableCaching: true });
const browser = await openBrowser("chrome");
const composition = await selectComposition({ serveUrl, id, inputProps, puppeteerInstance: browser });
const k = composition.fps / 30;
for (const t of times) {
  const frame = Math.min(composition.durationInFrames - 1, Math.round(Number(t) * k));
  await renderStill({ serveUrl, composition, frame, output: path.join(out, `${id}-t${t}.png`), scale: Number(scale), inputProps, puppeteerInstance: browser, imageFormat: "png" });
  console.log("still", t);
}
await browser.close({ silent: true });
if (typeof serveUrl === "string" && serveUrl.startsWith(STILLS_TMP)) fs.rmSync(serveUrl, { recursive: true, force: true });
