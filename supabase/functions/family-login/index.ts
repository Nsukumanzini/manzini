const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

function json(status: number, data: Record<string, unknown>) {
  return Response.json(data, { status, headers: cors });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (request.method !== "POST") return json(405, { error: "Use POST to sign in." });

  const url = Deno.env.get("SUPABASE_URL");
  const adminKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !adminKey || !anonKey) return json(503, { error: "Sign-in is temporarily unavailable." });

  let input;
  try {
    const raw = await request.text();
    if (raw.length > 2048) return json(413, { error: "The request is too large." });
    input = JSON.parse(raw);
  } catch {
    return json(400, { error: "Enter your name and password." });
  }
  const intent = input?.intent;
  if (intent != null && intent !== "log_in" && intent !== "sign_up") {
    return json(400, { error: "Choose Log in or Sign up." });
  }
  const signingUp = intent === "sign_up";
  const invalid = () => json(401, {
    error: signingUp
      ? "That signup name or password could not be used. If you already signed up, choose Log in."
      : "That name or password does not match.",
  });
  const name = typeof input?.name === "string" ? input.name.trim() : "";
  const password = typeof input?.password === "string" ? input.password : "";
  if (!name || name.length > 120 || !password || new TextEncoder().encode(password).length > 72) {
    return invalid();
  }
  const headers = (key: string) => ({
    apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json",
  });
  const post = (path: string, key: string, body: Record<string, unknown>) =>
    fetch(`${url}/${path}`, {
      method: "POST", headers: headers(key), body: JSON.stringify(body),
      signal: AbortSignal.timeout(6500),
    });

  try {
    const target = await post("rest/v1/rpc/family_login_target", adminKey, {
      login_name: name, login_password: password,
    });
    if (!target.ok) return json(503, { error: "Sign-in is temporarily unavailable." });
    const [match] = await target.json();
    // Requests from previous releases did not include an intent.
    const account = match && (intent == null || match.pending === signingUp) ? match : undefined;
    // Use the password endpoint even when the name is unknown to keep error
    // handling uniform and let Supabase enforce its authentication rate limit.
    const email = account?.email ?? "unknown-account@manzini-family.example.com";
    if (account?.pending) {
      const created = await post("auth/v1/admin/users", adminKey, {
        email, password, email_confirm: true, user_metadata: { family_invite: password },
      });
      if (!created.ok && created.status !== 422 && created.status !== 409) {
        return json(503, { error: "Could not activate this account. Please try again." });
      }
    }
    const login = await post("auth/v1/token?grant_type=password", anonKey, { email, password });
    if (login.status === 429) return json(429, { error: "Too many attempts. Try again shortly." });
    if (login.status >= 500) return json(503, { error: "Sign-in is temporarily unavailable." });
    if (!account || !login.ok) return invalid();
    return json(200, await login.json());
  } catch {
    return json(503, { error: "Could not connect. Check your connection and try again." });
  }
});
