const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

function respond(status: number, body: Record<string, unknown>) {
  return Response.json(body, { status, headers });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return respond(405, { error: "Use POST to join." });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return respond(503, { error: "Invitations are temporarily unavailable." });

  let input;
  try {
    const raw = await request.text();
    if (raw.length > 4096) return respond(413, { error: "The request is too large." });
    input = JSON.parse(raw);
  } catch {
    return respond(400, { error: "Enter your invitation details." });
  }

  const email = typeof input?.email === "string" ? input.email.trim().toLowerCase() : "";
  const password = typeof input?.password === "string" ? input.password : "";
  const code = typeof input?.code === "string" ? input.code.trim().toLowerCase() : "";
  if (email.length > 254 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) ||
      password.length < 8 || new TextEncoder().encode(password).length > 72 ||
      !/^[0-9a-f]{48}$/.test(code)) {
    return respond(400, { error: "Enter your email, invitation code, and an 8–72 byte password." });
  }

  const adminHeaders = {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
    "Content-Type": "application/json",
  };

  try {
    const valid = await fetch(`${url}/rest/v1/rpc/family_invite_valid`, {
      method: "POST",
      headers: adminHeaders,
      body: JSON.stringify({ invite_email: email, invite_code: code }),
      signal: AbortSignal.timeout(8000),
    });
    if (!valid.ok) return respond(503, { error: "Invitations are temporarily unavailable." });
    if (await valid.json() !== true) {
      return respond(403, { error: "That invitation is invalid, expired, or already used." });
    }

    const account = await fetch(`${url}/auth/v1/admin/users`, {
      method: "POST",
      headers: adminHeaders,
      body: JSON.stringify({
        email,
        password,
        email_confirm: true,
        user_metadata: { family_invite: code },
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!account.ok) {
      if (account.status === 422 || account.status === 409) {
        return respond(409, { error: "This email may already be registered. Try signing in." });
      }
      const detail = await account.json().catch(() => ({}));
      console.error("Account creation failed", account.status, detail.error_code ?? detail.code);
      return respond(503, { error: "Could not finish joining. If you already joined, try signing in." });
    }
    return respond(201, { joined: true });
  } catch {
    return respond(503, { error: "Could not reach the family space. Try again." });
  }
});
