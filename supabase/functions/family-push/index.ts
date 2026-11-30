import webPush from "npm:web-push@3.6.7";
import { firebaseAccessToken, sendAndroid, type FirebaseAccount } from "./firebase.ts";

type Payload = { kind: string; id: number; photo?: number; peer?: number; eventCount?: number; updateKind?: string; title?: string; body?: string };

function description(payload: Payload) {
  switch (payload.kind) {
    case "updates": {
      switch (payload.updateKind) {
        case "event": return "There’s a new event on the family calendar.";
        case "notice": return "Your family organizer posted a notice.";
        case "report": return "A gallery post needs organizer review.";
        case "like": return "Someone liked your gallery post.";
        default: return "You have a new family update.";
      }
    }
    case "gallery": return "A new photo is in the family gallery.";
    case "comments": return "There’s a new comment on a family photo.";
    case "calendar": {
      const count = payload.eventCount ?? 0;
      if (count === 0) return "There are no family events today.";
      if (count === 1) return "You have 1 family event today.";
      return `You have ${count} family events today.`;
    }
    default: return payload.peer ? "You have a new direct message." : "There’s a new message in the family chat.";
  }
}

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
    if (!["chats", "gallery", "comments", "calendar", "updates"].includes(kind) || !Number.isSafeInteger(entry) || entry < 1) {
      return new Response(null, { status: 400 });
    }
    const delivery = await rpc("family_push_delivery", { kind, entry });
    if (!delivery.ok) return new Response(null, { status: 503 });
    const { keys, subscriptions, android, payload } = await delivery.json();
    if (!matchesSecret(secret, keys?.family_push_webhook)) {
      return new Response(null, { status: 403 });
    }
    if (!payload) return new Response(null, { status: 204 });
    const push = payload as Payload;
    const data = {
      ...push,
      title: push.title || (kind === "calendar" ? "Family calendar" : "Manzini Family"),
      body: push.body || description(push),
    };
    const browserSends = Promise.allSettled((subscriptions as Subscription[])
      .filter((subscription) => isPushService(subscription.endpoint))
      .map(async (subscription) => {
        try {
          await webPush.sendNotification(subscription, JSON.stringify(data), {
            TTL: kind === "calendar" ? 64800 : 86400,
            timeout: 8000,
            topic: `family-${kind}-${entry}`,
            urgency: "high",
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
    const androidSends = (async () => {
      if (!(android as string[])?.length || !keys.family_firebase_service_account) return;
      try {
        const account = JSON.parse(keys.family_firebase_service_account) as FirebaseAccount;
        const token = await firebaseAccessToken(account);
        const androidData = Object.fromEntries(Object.entries(push).map(([key, value]) => [key, String(value)]));
        const notification = { title: data.title, body: data.body };
        await Promise.allSettled((android as string[]).map(async (address) => {
          try {
            if (await sendAndroid(account, token, address, notification, androidData) === "expired") {
              await rpc("family_remove_android_push", { address });
            }
          } catch {
            console.warn("Family Android push was rejected.");
          }
        }));
      } catch {
        console.warn("Family Android push authorization failed.");
      }
    })();
    await Promise.all([browserSends, androidSends]);
    return new Response(null, { status: 204 });
  } catch {
    return new Response(null, { status: 503 });
  }
});
