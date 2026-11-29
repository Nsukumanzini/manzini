export type FirebaseAccount = {
  project_id: string;
  client_email: string;
  private_key: string;
};

const encode = (value: string | Uint8Array) => {
  const bytes = typeof value === "string" ? new TextEncoder().encode(value) : value;
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

let cached: { project: string; value: string; expires: number } | undefined;

export async function firebaseAccessToken(account: FirebaseAccount) {
  if (cached?.project === account.project_id && cached.expires > Date.now() + 60000) return cached.value;
  const endpoint = "https://oauth2.googleapis.com/token";
  const now = Math.floor(Date.now() / 1000);
  const pem = account.private_key.replace(/-----[^-]+-----|\s+/g, "");
  const key = await crypto.subtle.importKey("pkcs8",
    Uint8Array.from(atob(pem), (char) => char.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const claim = encode(JSON.stringify({ alg: "RS256", typ: "JWT" })) + "." + encode(JSON.stringify({
    iss: account.client_email, aud: endpoint, iat: now, exp: now + 3600,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
  }));
  const signature = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(claim)));
  const response = await fetch(endpoint, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: claim + "." + encode(signature),
    }),
    signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) throw new Error(`Firebase authorization failed (${response.status})`);
  const token = await response.json();
  if (typeof token.access_token !== "string") throw new Error("Missing Firebase access token");
  cached = { project: account.project_id, value: token.access_token, expires: Date.now() + Number(token.expires_in) * 1000 };
  return cached.value;
}

export async function sendAndroid(account: FirebaseAccount, accessToken: string, token: string,
                                  notification: { title: string; body: string }, data: Record<string, string>) {
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`, {
    method: "POST",
    headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ message: {
      token, data: { ...data, title: notification.title, body: notification.body },
      android: { priority: "HIGH", ttl: data.kind === "calendar" ? "64800s" : "86400s" },
    } }),
    signal: AbortSignal.timeout(8000),
  });
  if (response.ok) return "sent";
  const failure = await response.json().catch(() => ({}));
  if (failure.error?.details?.some((detail: { errorCode?: string }) => detail.errorCode === "UNREGISTERED")) {
    return "expired";
  }
  throw new Error(`Firebase delivery failed (${response.status})`);
}
