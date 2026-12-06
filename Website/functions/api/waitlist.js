// The waitlist sign-up at POST /api/waitlist. worker.js, the site's Cloudflare Worker, calls it.
//
// Before anything else it checks, in this order, and turns the request away if one fails:
//   1. the request comes from this site's own page (an Origin header naming multisway.com);
//   2. the sender's address (CF-Connecting-IP) is under the rate limit (WAITLIST_LIMITER);
//   3. the Cloudflare Turnstile token in the form is valid, checked with Cloudflare (siteverify).
//      This fails closed: with no TURNSTILE_SECRET_KEY set, nobody can sign up.
// Then it saves the address as a contact in Resend and sends one thank-you email. The page calls
// it with fetch and gets JSON back. Without JavaScript the form still posts, but there is no
// Turnstile token, so the reply page asks the visitor to turn JavaScript on.
//
// Settings, under the Worker's Settings → Variables and Secrets:
//   RESEND_API_KEY        secret, required. Must be able to add contacts and send email.
//   TURNSTILE_SECRET_KEY  secret, required. The Turnstile widget's secret key.
//   TURNSTILE_SITE_KEY    plain text, required. The widget's site key; worker.js writes it into the form.
//   RESEND_SEGMENT_ID     optional. Adds each contact to this Resend segment.
//   WAITLIST_FROM         optional. Defaults to "Multisway <hello@multisway.com>".
//   WAITLIST_REPLY_TO     optional (set in wrangler.jsonc). An address that someone reads. When set,
//                         the email offers "reply to be taken off the list".
//   WAITLIST_LIMITER      binding, from wrangler.jsonc.
//
// See Website/README.md for the set-up steps.

const RESEND = 'https://api.resend.com';
const SITEVERIFY = 'https://challenges.cloudflare.com/turnstile/v0/siteverify';
const USER_AGENT = 'multisway-waitlist/1.0'; // Resend turns away requests that have none.
const EMAIL_SHAPE = /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]{2,}$/;

const MESSAGES = {
  joined: 'You’re on the list. We’ve sent you a short hello.',
  already: 'You’re already on the list. We’ll email you when the private beta opens.',
  invalid: 'That email address doesn’t look right.',
  failed: 'That didn’t go through. Please try again in a moment.',
  busy: 'Too many tries from here. Please wait a minute and try again.',
  check: 'Please complete the quick check above the button, then try again.',
  nojs: 'Joining needs JavaScript, for a quick check that keeps out spam. Please turn it on and try again.',
};

export async function onRequestPost({ request, env }) {
  const wantsJSON = (request.headers.get('Accept') || '').includes('application/json');
  // A failure carries a short code that says where it stopped, shown after the message, so a
  // report of "it didn't work" can be traced without the logs. It never holds an address or a key.
  const reply = (status, key, code) => respond(status, key, wantsJSON, code);

  // Only this site's own page may post here. Browsers send Origin with every form post and fetch.
  const origin = request.headers.get('Origin');
  if (!origin || hostOf(origin) !== hostOf(request.url)) return reply(403, 'failed', 'origin');

  // A handful of tries a minute from one address.
  const ip = request.headers.get('CF-Connecting-IP') || '';
  if (env.WAITLIST_LIMITER) {
    const { success } = await env.WAITLIST_LIMITER.limit({ key: ip || 'unknown' });
    if (!success) return reply(429, 'busy');
  } else {
    console.error('waitlist: WAITLIST_LIMITER binding is missing');
  }

  let fields;
  try {
    fields = await readFields(request);
  } catch {
    return reply(400, 'invalid');
  }

  // People never see the "hp_note" field, and its name means nothing to browser autofill.
  // A script that fills it in is told it worked.
  if (fields.hp_note) return reply(200, 'joined');

  // Cloudflare Turnstile. No secret configured means no sign-ups, rather than unchecked ones.
  if (!env.TURNSTILE_SECRET_KEY) {
    console.error('waitlist: TURNSTILE_SECRET_KEY is not set');
    return reply(503, 'failed', 'check-missing');
  }
  const token = String(fields['cf-turnstile-response'] || '');
  if (!token) return reply(400, wantsJSON ? 'check' : 'nojs');
  const human = await turnstile(env.TURNSTILE_SECRET_KEY, token, ip);
  if (human === null) return reply(502, 'failed', 'check-unreachable');
  if (!human) return reply(403, 'check');

  const email = String(fields.email || '').trim().toLowerCase();
  if (email.length > 254 || !EMAIL_SHAPE.test(email)) return reply(400, 'invalid');

  if (!env.RESEND_API_KEY) {
    console.error('waitlist: RESEND_API_KEY is not set');
    return reply(503, 'failed', 'key-missing');
  }

  const contact = { email, unsubscribed: false };
  if (env.RESEND_SEGMENT_ID) contact.segments = [{ id: env.RESEND_SEGMENT_ID }];

  // An address that is already on the list gets its own answer and no second email. That does
  // tell whoever types an address whether it is on the list, which the product owner accepted.
  let saved;
  try {
    const known = await resend(env, `/contacts/${encodeURIComponent(email)}`);
    if (known.ok) return reply(200, 'already');
    saved = await resend(env, '/contacts', contact);
  } catch (error) {
    console.error('waitlist: could not reach Resend', error);
    return reply(502, 'failed', 'resend-unreachable');
  }

  // Two sign-ups at the same moment can both miss the look-up; Resend refuses the second.
  if (saved.status === 409) return reply(200, 'already');
  if (!saved.ok) {
    // Only the status and Resend's error name are logged: its message can repeat the address.
    const name = errorName(await saved.text());
    console.error('waitlist: contact not saved', saved.status, name);
    return reply(502, 'failed', `contact-${saved.status}${name}`);
  }

  // The address is saved, so this is a success even if the thank-you fails (the free plan stops
  // at 100 emails a day, for one). The key lets Resend send at most one per address per day.
  try {
    const sent = await resend(env, '/emails', thankYou(email, env), {
      'Idempotency-Key': `waitlist-welcome-${await sha256(email)}`,
    });
    if (!sent.ok) console.error('waitlist: thank-you not sent', sent.status, errorName(await sent.text()));
  } catch (error) {
    console.error('waitlist: thank-you not sent', error);
  }

  return reply(200, 'joined');
}

// Anything but a POST.
export function onRequest() {
  return new Response('Method not allowed', { status: 405, headers: { Allow: 'POST' } });
}

/** Cloudflare's answer for a Turnstile token: true, false, or null when it can't be asked. */
async function turnstile(secret, token, ip) {
  const form = new FormData();
  form.append('secret', secret);
  form.append('response', token);
  if (ip) form.append('remoteip', ip);
  try {
    const answer = await fetch(SITEVERIFY, { method: 'POST', body: form });
    if (!answer.ok) {
      console.error('waitlist: Turnstile answered', answer.status);
      return null;
    }
    const outcome = await answer.json();
    if (!outcome.success) console.error('waitlist: Turnstile check failed', (outcome['error-codes'] || []).join(','));
    return outcome.success === true;
  } catch (error) {
    console.error('waitlist: could not reach Turnstile', error);
    return null;
  }
}

// With a body this is a POST, without one a GET.
function resend(env, path, body, headers = {}) {
  return fetch(RESEND + path, {
    method: body ? 'POST' : 'GET',
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY}`,
      'Content-Type': 'application/json',
      'User-Agent': USER_AGENT,
      ...headers,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
}

function thankYou(email, env) {
  const replyTo = env.WAITLIST_REPLY_TO;
  const leave = replyTo
    ? 'Changed your mind? Reply to this email and we’ll take you off the list.'
    : 'If you didn’t sign up, you can ignore this email.';
  const lines = [
    'Thanks for joining the Multisway waitlist.',
    'Multisway is a native window manager for macOS: snap windows into zones, and put several in one zone to get tabs, like a browser.',
    'It isn’t out yet. We’ll email you when there’s a spot for you in the private beta, and again at launch. Nothing else.',
    leave,
  ];
  const message = {
    from: env.WAITLIST_FROM || 'Multisway <hello@multisway.com>',
    to: [email],
    subject: 'You’re on the Multisway waitlist',
    text: `${lines.join('\n\n')}\n\nMultisway\nhttps://multisway.com\n`,
    // Tables and inline styles, because mail apps ignore most CSS. The one picture is the app
    // icon, served from this site; the email reads the same with pictures turned off.
    html: `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light">
<title>You’re on the Multisway waitlist</title>
</head>
<body style="margin:0;padding:0;background:#f4f5f7;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">We’ll email you when there’s a spot for you in the private beta.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#f4f5f7;">
<tr><td align="center" style="padding:40px 16px;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:520px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif;color:#1b1d22;">
    <tr><td align="center" style="padding:0 0 20px;">
      <img src="https://multisway.com/assets/app-icon-256.png" width="72" height="72" alt="Multisway" style="display:block;border:0;width:72px;height:72px;">
    </td></tr>
    <tr><td style="background:#ffffff;border-radius:18px;padding:36px 32px 32px;">
      <p style="margin:0 0 8px;font-size:13px;line-height:1.4;font-weight:600;letter-spacing:0.08em;text-transform:uppercase;color:#2f6bdc;text-align:center;">Multisway waitlist</p>
      <h1 style="margin:0 0 20px;font-size:26px;line-height:1.25;font-weight:700;text-align:center;color:#1b1d22;">You’re on the list</h1>
      <p style="margin:0 0 16px;font-size:16px;line-height:1.6;">${lines[0]}</p>
      <p style="margin:0 0 16px;font-size:16px;line-height:1.6;">${lines[1]}</p>
      <p style="margin:0 0 28px;font-size:16px;line-height:1.6;">${lines[2]}</p>
      <table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:0 auto;">
        <tr><td style="background:#1b1d22;border-radius:999px;">
          <a href="https://multisway.com" style="display:inline-block;padding:12px 24px;font-size:15px;line-height:1.2;font-weight:600;color:#ffffff;text-decoration:none;">See how it works</a>
        </td></tr>
      </table>
    </td></tr>
    <tr><td align="center" style="padding:20px 16px 0;font-size:13px;line-height:1.55;color:#6a6f7a;">
      ${lines[3]}<br>
      <a href="https://multisway.com" style="color:#6a6f7a;">multisway.com</a>
    </td></tr>
  </table>
</td></tr>
</table>
</body>
</html>`,
  };
  if (replyTo) message.reply_to = replyTo;
  return message;
}

async function readFields(request) {
  if ((request.headers.get('Content-Type') || '').includes('application/json')) {
    const body = await request.json();
    return body && typeof body === 'object' ? body : {};
  }
  return Object.fromEntries(await request.formData());
}

// The style of the small page a browser without JavaScript lands on. Its hash goes in that page's
// Content-Security-Policy, so the style may run while no other inline style or script can.
const REPLY_STYLE = `
  :root { color-scheme: light dark; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px;
         font: 17px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; }
  main { max-width: 420px; text-align: center; }
  h1 { font-size: 28px; margin: 0 0 12px; }
  p { margin: 0 0 20px; }
`;
let replyStyleHash;

async function respond(status, key, wantsJSON, code) {
  const ok = status === 200;
  const message = code ? `${MESSAGES[key]} (Code: ${code})` : MESSAGES[key];
  if (wantsJSON) {
    return new Response(JSON.stringify({ ok, message }), {
      status,
      headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
    });
  }
  // Without JavaScript the browser leaves the page, so it gets a small one to land on.
  replyStyleHash ??= await base64Sha256(REPLY_STYLE);
  return new Response(
    `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${ok ? 'You’re on the list' : 'Something went wrong'} · Multisway</title>
<style>${REPLY_STYLE}</style>
</head>
<body>
<main>
  <h1>${ok ? 'Thank you' : 'Sorry'}</h1>
  <p>${message}</p>
  <p><a href="/#waitlist">Back to Multisway</a></p>
</main>
</body>
</html>`,
    {
      status,
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        'Content-Security-Policy': `default-src 'none'; style-src 'sha256-${replyStyleHash}'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'`,
      },
    },
  );
}

// The name Resend gives an error, such as "restricted_api_key", if its answer has one.
function errorName(detail) {
  try {
    const name = JSON.parse(detail).name;
    return typeof name === 'string' && /^[a-z0-9_]{1,60}$/i.test(name) ? `-${name}` : '';
  } catch {
    return '';
  }
}

function hostOf(address) {
  try {
    return new URL(address).host;
  } catch {
    return '';
  }
}

async function base64Sha256(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return btoa(String.fromCharCode(...new Uint8Array(digest)));
}

async function sha256(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}
