// The waitlist sign-up, as a Cloudflare Pages Function at POST /api/waitlist.
//
// It saves the address as a contact in Resend, then sends one thank-you email. The page calls it
// with fetch and gets JSON back; a browser without JavaScript posts the form and gets a small
// page back. Settings, under the Pages project's "Variables and Secrets":
//
//   RESEND_API_KEY       secret, required. A "Full access" key: a sending-only key can't add contacts.
//   RESEND_SEGMENT_ID    optional. Adds each contact to this Resend segment.
//   WAITLIST_FROM        optional. Defaults to "Multisway <hello@multisway.com>".
//   WAITLIST_REPLY_TO    optional. An address that someone reads. When set, the email offers
//                        "reply to be taken off the list".
//
// See Website/README.md for the set-up steps.

const RESEND = 'https://api.resend.com';
const USER_AGENT = 'multisway-waitlist/1.0'; // Resend turns away requests that have none.
const EMAIL_SHAPE = /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]{2,}$/;

const MESSAGES = {
  joined: 'You’re on the list. We’ve sent you a short hello.',
  invalid: 'That email address doesn’t look right.',
  failed: 'That didn’t go through. Please try again in a moment.',
};

export async function onRequestPost({ request, env }) {
  const wantsJSON = (request.headers.get('Accept') || '').includes('application/json');
  // A failure carries a short code that says where it stopped, shown after the message, so a
  // report of "it didn't work" can be traced without the logs. It never holds an address or a key.
  const reply = (status, key, code) => respond(status, key, wantsJSON, code);

  // Only this site's own page may post here.
  const origin = request.headers.get('Origin');
  if (origin && hostOf(origin) !== hostOf(request.url)) return reply(403, 'failed', 'origin');

  let fields;
  try {
    fields = await readFields(request);
  } catch {
    return reply(400, 'invalid');
  }

  // People never see the "hp_note" field, and its name means nothing to browser autofill.
  // A script that fills it in is told it worked.
  if (fields.hp_note) return reply(200, 'joined');

  const email = String(fields.email || '').trim().toLowerCase();
  if (email.length > 254 || !EMAIL_SHAPE.test(email)) return reply(400, 'invalid');

  if (!env.RESEND_API_KEY) {
    console.error('waitlist: RESEND_API_KEY is not set');
    return reply(503, 'failed', 'key-missing');
  }

  const contact = { email, unsubscribed: false };
  if (env.RESEND_SEGMENT_ID) contact.segments = [{ id: env.RESEND_SEGMENT_ID }];

  let saved;
  try {
    saved = await resend(env, '/contacts', contact);
  } catch (error) {
    console.error('waitlist: could not reach Resend', error);
    return reply(502, 'failed', 'resend-unreachable');
  }

  // 409 is taken to mean the address is already there. The answer is the same either way, so the
  // form never tells a stranger who is on the list.
  if (saved.status === 409) return reply(200, 'joined');
  if (!saved.ok) {
    const detail = await saved.text();
    console.error('waitlist: contact not saved', saved.status, detail);
    return reply(502, 'failed', `contact-${saved.status}${errorName(detail)}`);
  }

  // The address is saved, so this is a success even if the thank-you fails (the free plan stops
  // at 100 emails a day, for one). The key lets Resend send at most one per address per day.
  try {
    const sent = await resend(env, '/emails', thankYou(email, env), {
      'Idempotency-Key': `waitlist-welcome-${await sha256(email)}`,
    });
    if (!sent.ok) console.error('waitlist: thank-you not sent', sent.status, await sent.text());
  } catch (error) {
    console.error('waitlist: thank-you not sent', error);
  }

  return reply(200, 'joined');
}

// Anything but a POST.
export function onRequest() {
  return new Response('Method not allowed', { status: 405, headers: { Allow: 'POST' } });
}

function resend(env, path, body, headers = {}) {
  return fetch(RESEND + path, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.RESEND_API_KEY}`,
      'Content-Type': 'application/json',
      'User-Agent': USER_AGENT,
      ...headers,
    },
    body: JSON.stringify(body),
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
    html: `<!doctype html>
<html lang="en">
<body style="margin:0;padding:32px 16px;background:#f4f5f7;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif;color:#1b1d22;">
  <div style="max-width:520px;margin:0 auto;background:#ffffff;border-radius:16px;padding:32px;">
    <p style="margin:0 0 20px;font-size:20px;font-weight:700;">Multisway</p>
    <p style="margin:0 0 16px;font-size:16px;line-height:1.55;"><strong>${lines[0]}</strong></p>
    <p style="margin:0 0 16px;font-size:16px;line-height:1.55;">${lines[1]}</p>
    <p style="margin:0 0 16px;font-size:16px;line-height:1.55;">${lines[2]}</p>
    <p style="margin:24px 0 0;font-size:14px;line-height:1.5;color:#6a6f7a;">${lines[3]}</p>
    <p style="margin:8px 0 0;font-size:14px;line-height:1.5;"><a href="https://multisway.com" style="color:#2f6bdc;">multisway.com</a></p>
  </div>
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

function respond(status, key, wantsJSON, code) {
  const ok = status === 200;
  const message = code ? `${MESSAGES[key]} (Code: ${code})` : MESSAGES[key];
  if (wantsJSON) {
    return new Response(JSON.stringify({ ok, message }), {
      status,
      headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
    });
  }
  // Without JavaScript the browser leaves the page, so it gets a small one to land on.
  return new Response(
    `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${ok ? 'You’re on the list' : 'Something went wrong'} · Multisway</title>
<style>
  :root { color-scheme: light dark; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px;
         font: 17px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; }
  main { max-width: 420px; text-align: center; }
  h1 { font-size: 28px; margin: 0 0 12px; }
  p { margin: 0 0 20px; }
</style>
</head>
<body>
<main>
  <h1>${ok ? 'Thank you' : 'Sorry'}</h1>
  <p>${message}</p>
  <p><a href="/#waitlist">Back to Multisway</a></p>
</main>
</body>
</html>`,
    { status, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' } },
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

async function sha256(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}
