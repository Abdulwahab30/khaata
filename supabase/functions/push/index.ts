// Sends an FCM push for each new row in public.notifications.
// Invoked by a Database Webhook (INSERT) carrying the x-webhook-secret header.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { importPKCS8, SignJWT } from 'npm:jose@5';

const env = (k: string) => {
  const v = Deno.env.get(k);
  if (!v) throw new Error(`Missing secret ${k}`);
  return v;
};

async function fcmAccessToken(sa: { client_email: string; private_key: string }) {
  const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
    .setProtectedHeader({ alg: 'RS256' })
    .setIssuer(sa.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(await importPKCS8(sa.private_key, 'RS256'));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
  });
  if (!res.ok) throw new Error(`Google auth failed: ${res.status}`);
  return (await res.json()).access_token as string;
}

Deno.serve(async (req) => {
  if (req.headers.get('x-webhook-secret') !== env('WEBHOOK_SECRET')) {
    return new Response('forbidden', { status: 403 });
  }
  const { record } = await req.json();
  const db = createClient(env('SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'));

  // Re-read the row: the request body is only trusted for the id.
  const { data: n } = await db.from('notifications').select().eq('id', record?.id).maybeSingle();
  if (!n) return new Response('no notification');

  const kind = n.type.startsWith('expense') || n.type.startsWith('book') ? 'expense' : n.type.startsWith('settlement') ? 'settlement' : 'invite';
  const { data: settings } = await db.from('user_settings').select('notify').eq('user_id', n.user_id).maybeSingle();
  if (settings?.notify?.[kind] === false) return new Response('muted');

  const { data: devices } = await db.from('device_tokens').select('token').eq('user_id', n.user_id);
  if (!devices?.length) return new Response('no devices');

  const sa = JSON.parse(env('FCM_SERVICE_ACCOUNT'));
  const access = await fcmAccessToken(sa);
  for (const { token } of devices) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: n.title, body: n.body },
          data: { route: n.route ?? '/notifications' },
          android: { notification: { tag: n.id } }, // a redelivered webhook replaces, not stacks
        },
      }),
    });
    if (res.status === 404) await db.from('device_tokens').delete().eq('token', token); // uninstalled
    else if (!res.ok) console.error('FCM send failed', res.status, await res.text());
  }
  return new Response('sent');
});
