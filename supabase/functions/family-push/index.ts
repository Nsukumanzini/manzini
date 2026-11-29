import webPush from "npm:web-push@3.6.7";

type Subscription = {
  endpoint: string;
  keys: { p256dh: string; auth: string };
};

const pushHosts = new Set([
  "fcm.googleapis.com", "updates.push.services.mozilla.com",
  "web.push.apple.com", "notify.windows.com",
]);

function isPushService(endpoint: string) {
  try {
    const url = new URL(endpoint);
    return url.protocol === "https:" && !url.username && !url.password &&
      !url.port && (pushHosts.has(url.hostname) ||
        url.hostname.endsWith(".push.apple.com") ||
        url.hostname.endsWith(".notify.windows.com"));
  } catch {
    return false;
  }
}

function matchesSecret(value: string | null, expected: string) {
  if (!value || !expected || value.length !== expected.length) return false;
  let differences = 0;
  for (let i = 0; i < value.length; i++) {
    differences |= value.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  return differences === 0;
}

Deno.serve(async (request) => {
  const secret = request.headers.get("X-Family-Webhook");
  if (request.method !== "POST" || !secret || !/^[a-f0-9]{64}$/.test(secret)) {
    return new Response(null, { status: 403 });
  }
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return new Response(null, { status: 503 });

  const rpc = (name: string, body: Record<string, unknown>) =>
    fetch(`${url}/rest/v1/rpc/${name}`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(4000),
    });

  try {
    const raw = await request.text();
    if (raw.length > 512) return new Response(null, { status: 400 });
    const { kind, entry } = JSON.parse(raw);
    if (!["chats", "gallery"].includes(kind) || !Number.isSafeInteger(entry) || entry < 1) {
      return new Response(null, { status: 400 });
    }
    const delivery = await rpc("family_push_delivery", { kind, entry });
    if (!delivery.ok) return new Response(null, { status: 503 });
    const { keys, subscriptions } = await delivery.json();
    if (!matchesSecret(secret, keys?.family_push_webhook)) {
      return new Response(null, { status: 403 });
    }
    await Promise.allSettled((subscriptions as Subscription[])
      .filter((subscription) => isPushService(subscription.endpoint))
      .map(async (subscription) => {
        try {
          await webPush.sendNotification(subscription, JSON.stringify({ kind }), {
            TTL: 3600, timeout: 8000, topic: kind, urgency: "normal",
            vapidDetails: {
              subject: "https://manzini-family.vercel.app",
              publicKey: keys.family_push_public, privateKey: keys.family_push_private,
            },
          });
        } catch (error) {
          const status = (error as { statusCode?: number }).statusCode;
          if (status === 404 || status === 410) {
            await rpc("family_remove_expired_push", {
              address: subscription.endpoint, browser_auth: subscription.keys.auth,
            });
          } else {
            console.warn("Family web push failed", status ?? "connection");
          }
        }
      }));
    return new Response(null, { status: 204 });
  } catch {
    return new Response(null, { status: 503 });
  }
});
