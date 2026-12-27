// The Worker in front of the landing page on Cloudflare. Every request comes here first
// (run_worker_first in wrangler.jsonc), so every answer carries the security headers below. It:
//
// 1. answers GET /api/stars with the GitHub repository's star count, kept for half an hour, so the
//    page can show it without the visitor's browser contacting GitHub;
// 2. answers files under /media/ with byte ranges. A browser asks for part of a video when the
//    visitor drags the scrubber, and Safari won't play a video at all without them. If Cloudflare's
//    file serving answers the range itself (206), that is passed on; if it sends the whole file,
//    the part is cut out of it as it streams, so a request never holds a whole video in memory;
// 3. writes the newest version's number and size into the home page, from the repository's latest release, which is
//    also what the download button loads;
// 4. serves everything else straight from dist/.

// Each video's size in bytes, written by build.sh: Cloudflare's file serving hands the Worker a
// stream without a length, and a range answer has to state the whole file's size.
import MEDIA_SIZES from './media-sizes.json';

/**
 * The page's own inline scripts, by hash: the theme script in the <head> of index.html and of
 * privacy/index.html (404.html has the privacy page's, word for word). Change either script and its hash must change here too, or the browser will
 * refuse to run it (the console says so, with the hash it expected). Compute one with:
 *   printf '%s' "<the script's text>" | openssl dgst -sha256 -binary | base64
 */
const SCRIPT_HASHES = ["'sha256-UWCy6h1dfp6T6OAtHLtwKsDuFhxfQvR6DYEKK7IFoBw='", "'sha256-cywFOl/wykBlEOERjXhKWOhA4cpImkYOkGFwxjvQRzk='"];
/**
 * Cloudflare Web Analytics. Cloudflare puts this script into the pages itself (Web Analytics in the dashboard, automatic
 * setup) and it reports to /cdn-cgi/rum on this site, which connect-src 'self' covers. The docs name the first address.
 * The script that is really put in has a version after it (beacon.min.js/v…), which only the second one, with its slash,
 * lets through. Nothing else from that host may load.
 */
const BEACON = 'https://static.cloudflareinsights.com/beacon.min.js';

const CSP = [
  "default-src 'self'",
  `script-src 'self' ${SCRIPT_HASHES.join(' ')} ${BEACON} ${BEACON}/`,
  "frame-src 'none'",
  "connect-src 'self'",
  "img-src 'self' data:",
  "media-src 'self'",
  "style-src 'self'",
  "font-src 'self'",
  "object-src 'none'",
  "base-uri 'none'",
  "frame-ancestors 'none'",
  "form-action 'none'",
].join('; ');

const SECURITY_HEADERS = {
  'Content-Security-Policy': CSP,
  'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Cross-Origin-Opener-Policy': 'same-origin',
  'Permissions-Policy':
    'accelerometer=(), autoplay=(self), browsing-topics=(), camera=(), display-capture=(), fullscreen=(self), geolocation=(), gyroscope=(), hid=(), magnetometer=(), microphone=(), midi=(), payment=(), picture-in-picture=(self), serial=(), usb=(), xr-spatial-tracking=()',
};

export default {
  async fetch(request, env, ctx) {
    return secure(await route(request, env, ctx));
  },
};

/** The same answer with the security headers added. A header the answer already sets is kept. */
function secure(response) {
  const secured = new Response(response.body, response);
  for (const [name, value] of Object.entries(SECURITY_HEADERS)) {
    if (!secured.headers.has(name)) secured.headers.set(name, value);
  }
  return secured;
}

async function route(request, env, ctx) {
  const { pathname } = new URL(request.url);

  if (pathname === '/api/stars') return stars(ctx);

  // Other /api/ addresses stay a bare 404, not the 404 page.
  if (pathname.startsWith('/api/')) return new Response(null, { status: 404 });

  if (pathname === '/' && (request.method === 'GET' || request.method === 'HEAD')) return home(request, env, ctx);

  const file = await env.ASSETS.fetch(request);

  if (!pathname.startsWith('/media/') || request.method !== 'GET') return file;
  return mediaRange(request, file);
}

/** A video file, cut to the byte range the browser asked for. */
function mediaRange(request, file) {
  // Cloudflare's file serving answered the range itself (206), or with an error: pass it on.
  if (file.status !== 200) return file;

  const headers = new Headers(file.headers);
  headers.set('Accept-Ranges', 'bytes');
  const range = request.headers.get('Range');
  const asked = range && /^bytes=(\d*)-(\d*)$/.exec(range.trim());
  const size = MEDIA_SIZES[new URL(request.url).pathname] ?? Number(file.headers.get('Content-Length'));
  // No range, a range we don't understand, or no known length: the whole file, as it streams.
  if (!asked || (!asked[1] && !asked[2]) || !Number.isFinite(size) || size <= 0 || file.headers.has('Content-Encoding')) {
    return new Response(file.body, { status: 200, headers });
  }

  let start;
  let end;
  if (asked[1]) {
    start = Number(asked[1]);
    end = Math.min(asked[2] ? Number(asked[2]) : size - 1, size - 1);
  } else {
    // "bytes=-500" is the last 500 bytes.
    start = Math.max(0, size - Number(asked[2]));
    end = size - 1;
  }
  if (start > end || start >= size) {
    file.body?.cancel();
    headers.set('Content-Range', `bytes */${size}`);
    headers.delete('Content-Length');
    return new Response(null, { status: 416, headers });
  }
  headers.set('Content-Range', `bytes ${start}-${end}/${size}`);
  headers.delete('Content-Length');
  // A stream of a fixed length, so the answer states Content-Length (Safari wants it on a 206).
  const length = end - start + 1;
  const { readable, writable } = new FixedLengthStream(length);
  file.body.pipeThrough(byteSlice(start, end + 1)).pipeTo(writable).catch(() => {});
  return new Response(readable, { status: 206, headers });
}

/** A stream that passes on only bytes [from, to) of what goes through it, then stops. */
function byteSlice(from, to) {
  let at = 0;
  return new TransformStream({
    transform(chunk, controller) {
      const chunkStart = at;
      at += chunk.byteLength;
      if (at <= from || chunkStart >= to) {
        if (chunkStart >= to) controller.terminate();
        return;
      }
      controller.enqueue(chunk.subarray(Math.max(0, from - chunkStart), Math.min(chunk.byteLength, to - chunkStart)));
      if (at >= to) controller.terminate();
    },
  });
}

const REPOSITORY = 'https://api.github.com/repos/StewardMelvinTang/Multisway';
// shields.io answers from its own pool of GitHub tokens. GitHub's API allows 60 requests an hour
// to each address without a token, and Cloudflare's addresses are shared, so it often says no.
const SHIELDS = 'https://img.shields.io/github/stars/StewardMelvinTang/Multisway.json';
const STARS_KEY = 'https://multisway.com/api/stars';

async function stars(ctx) {
  const cache = caches.default;
  const kept = await cache.match(STARS_KEY);
  if (kept) return kept;

  let count;
  try {
    const answer = await fetch(REPOSITORY, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'multisway-site' },
    });
    if (answer.ok) count = (await answer.json()).stargazers_count;
    else console.error('stars: GitHub answered', answer.status);
  } catch (error) {
    console.error('stars: could not reach GitHub', error);
  }
  if (typeof count !== 'number') {
    try {
      const answer = await fetch(SHIELDS, { headers: { 'User-Agent': 'multisway-site' } });
      if (answer.ok) count = shieldsCount((await answer.json()).message);
      else console.error('stars: shields.io answered', answer.status);
    } catch (error) {
      console.error('stars: could not reach shields.io', error);
    }
  }
  if (typeof count !== 'number') {
    return new Response('{"ok":false}', {
      status: 502,
      headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
    });
  }

  const response = new Response(JSON.stringify({ stars: count }), {
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'public, max-age=1800' },
  });
  ctx.waitUntil(cache.put(STARS_KEY, response.clone()));
  return response;
}

// shields.io writes "1", "999", "1.2k" or "15k".
function shieldsCount(message) {
  const found = /^(\d+(?:\.\d+)?)(k)?$/i.exec(String(message || '').trim());
  if (!found) return undefined;
  return Math.round(Number(found[1]) * (found[2] ? 1000 : 1));
}

// The newest release. The page says "Latest" by itself, which is always true, because the button loads GitHub's latest
// release. The Worker writes the number over it when it knows it. A visitor waits for GitHub half a second at most, and
// only where no answer is kept yet; after that the kept one is used and renewed behind the scenes.
const RELEASE_KEY = 'https://multisway.com/api/release';
const RENEW = 30 * 60e3; // Ask GitHub again after half an hour, whether it answered the last time or not,
const TRUST = 24 * 3600e3; // and don't show a number GitHub hasn't confirmed for a day.
const PATIENCE = 500;

async function release(ctx) {
  const kept = await caches.default.match(RELEASE_KEY).then((answer) => answer?.json()).catch(() => null);
  if (!kept || Date.now() - kept.asked > RENEW) {
    const asking = askRelease(kept).catch(() => null);
    ctx.waitUntil(asking);
    if (!kept) return known(await Promise.race([asking, new Promise((done) => setTimeout(done, PATIENCE, null))]));
  }
  return known(kept);
}

const known = (it) => (it?.version && Date.now() - it.seen < TRUST ? it : null);

async function askRelease(kept) {
  const now = Date.now();
  let found = null;
  try {
    const answer = await fetch(`${REPOSITORY}/releases/latest`, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'multisway-site' },
      signal: AbortSignal.timeout(10e3),
    });
    if (answer.ok) {
      const { tag_name: tag, assets } = await answer.json();
      const file = Array.isArray(assets) ? assets.find((asset) => asset?.name === 'Multisway.dmg') : null;
      found = { version: versionOf(tag), size: file?.size };
    } else console.error('release: GitHub answered', answer.status);
  } catch (error) {
    console.error('release: could not reach GitHub', error);
  }
  if (!found?.version) {
    // GitHub's API often turns shared addresses away. The release's own page leads to its tag without it.
    try {
      const answer = await fetch('https://github.com/StewardMelvinTang/Multisway/releases/latest', {
        redirect: 'manual', headers: { 'User-Agent': 'multisway-site' }, signal: AbortSignal.timeout(10e3),
      });
      found = { version: versionOf(/\/releases\/tag\/([^/?#]+)$/.exec(answer.headers.get('Location') || '')?.[1]) };
    } catch (error) {
      console.error('release: could not reach GitHub', error);
    }
  }
  const it = found?.version ? { ...found, seen: now, asked: now } : { ...kept, asked: now };
  await caches.default.put(RELEASE_KEY, new Response(JSON.stringify(it), { headers: { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=604800' } }));
  return it;
}

/** "1.0.0" for the tag v1.0.0, as the app's About page writes it. Nothing for any other text. */
function versionOf(tag) {
  return /^v?(\d{1,4}\.\d{1,4}(?:\.\d{1,4})?)$/.exec(typeof tag === 'string' ? tag : '')?.[1];
}

/** "5 MB", as Finder counts. Nothing for a size that can't be right. */
function sizeOf(bytes) {
  return Number.isFinite(bytes) && bytes >= 1e6 && bytes < 1e9 ? `${Math.round(bytes / 1e6)} MB` : undefined;
}

/** The home page with the number in it. Its ETag names the number too, or a browser would keep a page with the old one. */
async function home(request, env, ctx) {
  const plain = new Request(request);
  plain.headers.delete('If-None-Match');
  plain.headers.delete('If-Modified-Since');
  const [file, it] = await Promise.all([env.ASSETS.fetch(plain), release(ctx).catch(() => null)]);
  if (file.status !== 200) return file;
  const size = sizeOf(it?.size);
  const headers = new Headers(file.headers);
  const tag = `W/"${(file.headers.get('ETag') || '').replace(/^W\/|"/g, '')}-${it?.version || 'latest'}-${(size || '').replace(' ', '')}"`;
  headers.set('ETag', tag);
  headers.delete('Last-Modified');
  if (request.headers.get('If-None-Match') === tag) {
    file.body?.cancel();
    return new Response(null, { status: 304, headers });
  }
  const page = new Response(file.body, { status: 200, headers });
  if (!it) return page;
  const write = (text) => ({ element(element) { element.setInnerContent(text); } });
  const rewriter = new HTMLRewriter().on('[data-version]', write(it.version));
  if (size) rewriter.on('[data-size]', write(size));
  return rewriter.transform(page);
}
