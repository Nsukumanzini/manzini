const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

const reply = (status: number, body: Record<string, unknown>) =>
  Response.json(body, { status, headers: cors });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (request.method !== "POST") return reply(405, { error: "Use POST." });

  const authorization = request.headers.get("Authorization");
  const url = Deno.env.get("SUPABASE_URL");
  const adminKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !adminKey || !anonKey) return reply(503, { error: "Account management is unavailable." });
  if (!authorization) return reply(401, { error: "Sign in again." });

  const admin = (path: string, method: string, body: Record<string, unknown>) =>
    fetch(`${url}/${path}`, {
      method,
      headers: { apikey: adminKey, Authorization: `Bearer ${adminKey}`, "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(6500),
    });
  try {
    const raw = await request.text();
    if (raw.length > 1024) return reply(400, { error: "Invalid account request." });
    const { target, action } = JSON.parse(raw);
    if (!Number.isSafeInteger(target) || target < 1 || !["disable", "reset"].includes(action)) {
      return reply(400, { error: "Choose a family account and action." });
    }
    const user = await fetch(`${url}/auth/v1/user`, {
      headers: { apikey: anonKey, Authorization: authorization },
      signal: AbortSignal.timeout(6500),
    });
    if (!user.ok) return reply(401, { error: "Sign in again." });
    const { id: actor } = await user.json();
    const session = await fetch(`${url}/rest/v1/rpc/family_can_manage`, {
      method: "POST", headers: { apikey: anonKey, Authorization: authorization, "Content-Type": "application/json" },
      body: "{}", signal: AbortSignal.timeout(6500),
    });
    if (!session.ok || await session.json() !== true) return reply(403, { error: "Sign in again." });

    const path = "rest/v1/rpc/family_manage_member";
    const locked = await admin(path, "POST", { actor, target, operation: action });
    if (!locked.ok) {
      const { code } = await locked.json();
      return code === "42501"
        ? reply(403, { error: "Only an organizer can manage this account." })
        : reply(409, { error: "Account management is already in progress. Try again shortly." });
    }
    if (action === "disable") return reply(200, { disabled: true });
    const { user_id, disabled_at } = await locked.json();
    const password = Array.from(crypto.getRandomValues(new Uint8Array(18)),
      (byte) => byte.toString(16).padStart(2, "0")).join("");
    const update = await admin(`auth/v1/admin/users/${user_id}`, "PUT", { password });
    if (!update.ok) return reply(503, { error: "The account is disabled. Retry to finish resetting its password." });
    const finished = await admin(path, "POST", { actor, target, operation: "finish_reset", expected_lock: disabled_at });
    if (!finished.ok) return reply(409, { error: "Could not finish recovery. Try again." });
    return reply(200, { password });
  } catch {
    return reply(503, { error: "Could not complete the account request. Try again." });
  }
});
