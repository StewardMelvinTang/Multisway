// The Worker in front of the landing page on Cloudflare. Every request comes here first
// (run_worker_first in wrangler.jsonc), so every answer carries the security headers below. It:
//
// 1. runs the sign-up at POST /api/waitlist (functions/api/waitlist.js);
// 2. answers GET /api/stars with the GitHub repository's star count, kept for half an hour, so the
//    page can show it without the visitor's browser contacting GitHub;
// 3. answers files under /media/ with byte ranges. A browser asks for part of a video when the
//    visitor drags the scrubber, and Safari won't play a video at all without them. If Cloudflare's
//    file serving answers the range itself (206), that is passed on; if it sends the whole file,
//    the part is cut out of it as it streams, so a request never holds a whole video in memory;
// 4. writes the Turnstile site key (the TURNSTILE_SITE_KEY variable) into the waitlist form, so
//    the key lives in the Worker's settings and not in the page's source;
// 5. serves everything else straight from dist/.

import { onRequestPost } from './functions/api/waitlist.js';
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
const TURNSTILE = 'https://challenges.cloudflare.com';
/**
 * Cloudflare Web Analytics. Cloudflare puts this script into the pages itself (Web Analytics in the dashboard, automatic
 * setup) and it reports to /cdn-cgi/rum on this site, which connect-src 'self' covers. The docs name the first address.
 * The script that is really put in has a version after it (beacon.min.js/v…), which only the second one, with its slash,
 * lets through. Nothing else from that host may load.
 */
const BEACON = 'https://static.cloudflareinsights.com/beacon.min.js';

const CSP = [
  "default-src 'self'",
  `script-src 'self' ${SCRIPT_HASHES.join(' ')} ${TURNSTILE} ${BEACON} ${BEACON}/`,
  `frame-src ${TURNSTILE}`,
  "connect-src 'self'",
  "img-src 'self' data:",
  "media-src 'self'",
  "style-src 'self'",
  "font-src 'self'",
  "object-src 'none'",
  "base-uri 'none'",
  "frame-ancestors 'none'",
  "form-action 'self'",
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

  if (pathname === '/api/waitlist') {
    if (request.method === 'POST') return onRequestPost({ request, env });
    return new Response('Method not allowed', { status: 405, headers: { Allow: 'POST' } });
  }

  // Other /api/ addresses stay a bare 404, not the 404 page.
  if (pathname.startsWith('/api/')) return new Response(null, { status: 404 });

  const file = await env.ASSETS.fetch(request);

  if ((file.headers.get('Content-Type') || '').startsWith('text/html')) return withSiteKey(file, env);
  if (!pathname.startsWith('/media/') || request.method !== 'GET') return file;
  return mediaRange(request, file);
}

/** The waitlist form gets the Turnstile site key as data-sitekey, which site.js reads. */
function withSiteKey(file, env) {
  const key = env.TURNSTILE_SITE_KEY;
  if (!key) return file;
  return new HTMLRewriter()
    .on('form#waitlist-form', {
      element(form) {
        form.setAttribute('data-sitekey', key);
      },
    })
    .transform(file);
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
