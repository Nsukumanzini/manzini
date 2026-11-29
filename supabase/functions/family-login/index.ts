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
  if (intent != null && intent !== "log_in" && intent !== "sign_up" && intent !== "register") {
    return json(400, { error: "Choose Log in or Register." });
  }

  const registering = intent === "register";
  const name = typeof input?.name === "string" ? input.name.trim() : "";
  const password = typeof input?.password === "string" ? input.password : "";
  const birthday = input?.birthday;
  const unavailable = () => json(503, {
    error: registering ? "Registration is temporarily unavailable. Try again." : "Sign-in is temporarily unavailable.",
  });
  const invalid = () => json(401, { error: "That name or password does not match." });
  const nameTaken = () => json(409, { error: "That nickname is already taken. Choose another or log in." });

  if (!name || name.length > 120 || !password || new TextEncoder().encode(password).length > 72) {
    return registering
      ? json(400, { error: "Enter a nickname and a password of at least 8 characters." })
      : invalid();
  }
  if (registering && ([...name].length > 60 || password.length < 8
      || typeof birthday !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(birthday)
      || birthday < "1900-01-01" || birthday > new Date().toISOString().slice(0, 10)
      || Number.isNaN(Date.parse(birthday))
      || new Date(birthday).toISOString().slice(0, 10) !== birthday)) {
    return json(400, { error: "Enter a nickname, a valid birth date, and a password of at least 8 characters." });
  }

  const post = (path: string, key: string, body: Record<string, unknown>) =>
    fetch(`${url}/${path}`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(6500),
    });
  const checkName = () => post("rest/v1/rpc/family_registration_available", adminKey, { nickname: name });

  try {
    let email: string;
    let hasAccount = true;
    if (registering) {
      const registered = await post("rest/v1/rpc/family_prepare_registration", adminKey, { nickname: name });
      if (!registered.ok) return unavailable();
      const receipt = await registered.json();
      if (!receipt) return nameTaken();
      email = receipt.email;
      const created = await post("auth/v1/admin/users", adminKey, {
        email, password, email_confirm: true,
        user_metadata: {
          family_registration_receipt: receipt.proof,
          family_nickname: name,
          family_birthday: birthday,
        },
      });
      if (created.status === 429) return json(429, { error: "Too many attempts. Try again shortly." });
      if (!created.ok) {
        // A concurrent request can reserve this nickname before the Auth insert.
        const after = await checkName();
        return after.ok && await after.json() === false ? nameTaken() : unavailable();
      }
    } else {
      const target = await post("rest/v1/rpc/family_login_target", adminKey, {
        login_name: name, login_password: password,
      });
      if (!target.ok) return unavailable();
      const [match] = await target.json();
      const account = intent === "sign_up" && !match?.pending ? undefined : match;
      hasAccount = !!account;
      // A matching pending account is the preauthorized organizer. Use the
      // original starter password for first sign-in, then consume it atomically.
      email = account?.email ?? "unknown-account@manzini-family.example.com";
      if (account?.pending) {
        const created = await post("auth/v1/admin/users", adminKey, {
          email, password, email_confirm: true, user_metadata: { family_invite: password },
        });
        if (!created.ok && created.status !== 422 && created.status !== 409) return unavailable();
      }
    }

    const login = await post("auth/v1/token?grant_type=password", anonKey, { email, password });
    if (login.status === 429) return json(429, { error: "Too many attempts. Try again shortly." });
    if (login.status >= 500) return unavailable();
    if (!hasAccount || !login.ok) return invalid();
    const session = await login.json();
    if (!registering) {
      const access = await post("rest/v1/rpc/family_ban_message", adminKey, {
        account_id: session.user.id,
      });
      if (!access.ok) return unavailable();
      const restriction = await access.json();
      if (typeof restriction === "string") {
        return json(403, { code: "account_disabled", error: restriction });
      }
    }
    return json(200, session);
  } catch {
    return json(503, { error: "Could not connect. Check your connection and try again." });
  }
});
