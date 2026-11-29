// The Worker in front of the landing page on Cloudflare. It does two things and leaves the rest
// to the static files in dist/:
//
// 1. POST /api/waitlist runs the sign-up in functions/api/waitlist.js.
// 2. Files under /media/ are answered with byte ranges. A browser asks for part of a video when
//    the visitor drags the scrubber, and Safari won't play a video at all without them. If
//    Cloudflare's file serving already answered with a part (206), that answer is passed on.

import { onRequestPost } from './functions/api/waitlist.js';

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);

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
