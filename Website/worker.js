// The Worker in front of the landing page on Cloudflare. It does three things and leaves the rest
// to the static files in dist/:
//
// 1. POST /api/waitlist runs the sign-up in functions/api/waitlist.js.
// 2. Files under /media/ are answered with byte ranges. A browser asks for part of a video when
//    the visitor drags the scrubber, and Safari won't play a video at all without them. If
//    Cloudflare's file serving already answered with a part (206), that answer is passed on.
// 3. GET /api/stars answers with the GitHub repository's star count, kept for half an hour, so the
//    page can show it without the visitor's browser contacting GitHub.

import { onRequestPost } from './functions/api/waitlist.js';

export default {
  async fetch(request, env, ctx) {
    const { pathname } = new URL(request.url);

    if (pathname === '/api/stars') return stars(ctx);

    if (pathname === '/api/waitlist') {
      if (request.method === 'POST') return onRequestPost({ request, env });
      return new Response('Method not allowed', { status: 405, headers: { Allow: 'POST' } });
    }

    const file = await env.ASSETS.fetch(request);
    const range = request.headers.get('Range');
    if (!pathname.startsWith('/media/') || request.method !== 'GET' || file.status !== 200) {
      return file;
    }

    const headers = new Headers(file.headers);
    headers.set('Accept-Ranges', 'bytes');
    const asked = range && /^bytes=(\d*)-(\d*)$/.exec(range.trim());
    if (!asked || (!asked[1] && !asked[2])) {
      return new Response(file.body, { status: 200, headers });
    }

    const bytes = await file.arrayBuffer();
    const size = bytes.byteLength;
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
    headers.delete('Content-Encoding');
    if (start > end || start >= size) {
      headers.set('Content-Range', `bytes */${size}`);
      headers.delete('Content-Length');
      return new Response(null, { status: 416, headers });
    }
    headers.set('Content-Range', `bytes ${start}-${end}/${size}`);
    headers.set('Content-Length', String(end - start + 1));
    return new Response(bytes.slice(start, end + 1), { status: 206, headers });
  },
};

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
