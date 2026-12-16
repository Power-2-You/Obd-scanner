// Email sign-up for people WITHOUT an account (the "tips and new product news"
// box in the app).
//
// PUBLIC endpoint: anyone can call it, so it is deployed without JWT
// verification. The Supabase config for this is:
//
//   [functions.capture-lead]
//   verify_jwt = false
//
// or, when deploying with the CLI:
//
//   supabase functions deploy capture-lead --no-verify-jwt
//
// Secrets (supabase secrets set ...):
//   KLAVIYO_PRIVATE_KEY, KLAVIYO_LIST_ID  Klaviyo (use a double opt-in list: see README)
//   IP_HASH_SALT   random string; the client address is only ever stored as
//                  SHA-256(address + salt)
//   ALLOWED_ORIGIN the website origin allowed to call this from a browser, e.g.
//                  https://mygaragehero.com (native apps send no Origin header)
//
// Subscribe:    POST { email, first_name?, source, consent: true,
//                      consent_text_version, website: "" }
// Unsubscribe:  POST { action: "unsubscribe", email, token }
//
// "website" is a honeypot: real people never see it, so it is always empty.
// A bot that fills it gets a normal-looking 200 and nothing happens.
//
// Per-address cooldown: once Klaviyo has been asked to subscribe an address, the
// same address cannot make this function call Klaviyo again for 24 hours
// (leads.last_klaviyo_attempt_at). This stops one stranger's address being used
// to make Klaviyo send confirmation emails over and over (the loop would be:
// subscribe, unsubscribe with the token this function hands back, subscribe...).
// A request inside the cooldown gets the SAME success response as a first
// sign-up and changes nothing else, so it reveals nothing. A failed Klaviyo call
// clears the cooldown, so a real person can retry straight away. klaviyo_status
// still means only "Klaviyo accepted the request": whether the person has
// CONFIRMED depends on the list's opt-in mode, which this code cannot see (see
// README, "Launch blockers that need a product decision").
//
// Responses are minimal JSON and never echo personal data.
import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import {
  CUSTOM_SOURCE,
  importProfile,
  klaviyoConfig,
  removeFromList,
  subscribeEmail,
} from "../_shared/klaviyo.ts";
import { cleanText, EMAIL_PATTERN, json, readJson } from "../_shared/http.ts";

const RATE_LIMIT = 5;
const RATE_WINDOW_MS = 10 * 60 * 1000;
const ADDRESS_COOLDOWN_MS = 24 * 60 * 60 * 1000;

const encoder = new TextEncoder();

function hex(bytes: ArrayBuffer): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function sha256Hex(text: string): Promise<string> {
  return hex(await crypto.subtle.digest("SHA-256", encoder.encode(text)));
}

/** Proof that the caller is the phone that signed this address up. */
async function unsubscribeToken(salt: string, email: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(salt),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return hex(
    await crypto.subtle.sign(
      "HMAC",
      key,
      encoder.encode(`unsubscribe:${email}`),
    ),
  );
}

function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function clientAddress(req: Request): string {
  return req.headers.get("cf-connecting-ip") ??
    req.headers.get("x-real-ip") ??
    req.headers.get("x-forwarded-for")?.split(",")[0].trim() ??
    "unknown";
}

Deno.serve(async (req: Request) => {
  // Browsers: only the site's own origin. Native apps send no Origin at all.
  const allowedOrigin = Deno.env.get("ALLOWED_ORIGIN");
  const origin = req.headers.get("Origin");
  const cors: Record<string, string> = {};
  if (origin) {
    if (!allowedOrigin || origin !== allowedOrigin) {
      return json(403, { ok: false });
    }
    cors["Access-Control-Allow-Origin"] = origin;
    cors["Access-Control-Allow-Headers"] =
      "authorization, apikey, content-type, x-client-info";
    cors["Access-Control-Allow-Methods"] = "POST, OPTIONS";
    cors["Vary"] = "Origin";
  }
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: cors });
  }
  if (req.method !== "POST") return json(405, { ok: false }, cors);

  const body = await readJson(req);
  if (body === null) return json(400, { ok: false, error: "invalid" }, cors);

  // Honeypot: look successful, do nothing.
  if (typeof body.website === "string" && body.website.trim() !== "") {
    return json(200, { ok: true }, cors);
  }

  const email = typeof body.email === "string"
    ? body.email.trim().toLowerCase()
    : "";
  if (email.length < 3 || email.length > 254 || !EMAIL_PATTERN.test(email)) {
    return json(400, { ok: false, error: "invalid_email" }, cors);
  }

  const salt = Deno.env.get("IP_HASH_SALT");
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const cfg = klaviyoConfig();
  if (!salt || !url || !serviceKey || !cfg) {
    console.error("capture-lead: required secrets are not set");
    return json(503, { ok: false }, cors);
  }
  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false },
  });

  // ---- unsubscribe -------------------------------------------------------
  if (body.action === "unsubscribe") {
    const token = typeof body.token === "string" ? body.token : "";
    const expected = await unsubscribeToken(salt, email);
    if (!sameText(token, expected)) return json(403, { ok: false }, cors);

    // The token proves the caller submitted this address, not that they own
    // it (anyone can submit any address and get a token back). So undo only
    // what this sign-up did: take the address off the app's list. Consent
    // itself is withdrawn by the person with the link in any email footer.
    const result = await removeFromList(cfg, email);
    if (!result.ok) {
      console.error("capture-lead: unsubscribe failed", result.status);
      return json(502, { ok: false }, cors);
    }
    await admin.from("leads")
      .update({
        klaviyo_status: "unsubscribed",
        unsubscribed_at: new Date().toISOString(),
      })
      .eq("email", email);
    return json(200, { ok: true }, cors);
  }

  // ---- subscribe ---------------------------------------------------------
  const version = body.consent_text_version;
  if (
    body.consent !== true || typeof version !== "number" ||
    !Number.isInteger(version) || version < 1 || version > 10000
  ) {
    return json(400, { ok: false, error: "consent_required" }, cors);
  }
  const firstName = cleanText(body.first_name, 60);
  const source = typeof body.source === "string" &&
      /^[a-z][a-z0-9_-]{0,31}$/.test(body.source)
    ? body.source
    : "app";

  // Rate limit per hashed client address, counted on the leads table itself.
  const ipHash = await sha256Hex(clientAddress(req) + salt);
  const since = new Date(Date.now() - RATE_WINDOW_MS).toISOString();
  const { count, error: countError } = await admin.from("leads")
    .select("id", { count: "exact", head: true })
    .eq("ip_hash", ipHash)
    .gte("last_seen_at", since);
  if (countError) {
    console.error("capture-lead: rate limit check failed", countError.code);
    return json(500, { ok: false }, cors);
  }
  if ((count ?? 0) >= RATE_LIMIT) {
    return json(429, { ok: false, error: "rate_limited" }, cors);
  }

  const nowMs = Date.now();
  const now = new Date(nowMs).toISOString();
  const { data: existing, error: findError } = await admin.from("leads")
    .select("id, klaviyo_status").eq("email", email).maybeSingle();
  if (findError) {
    console.error("capture-lead: lookup failed", findError.code);
    return json(500, { ok: false }, cors);
  }

  if (existing?.klaviyo_status === "subscribed") {
    await admin.from("leads").update({ last_seen_at: now, ip_hash: ipHash })
      .eq("id", existing.id);
    return json(200, { ok: true, status: "already_subscribed" }, cors);
  }

  // New address, or one that was unsubscribed / never finished: record the
  // fresh consent first, then tell Klaviyo. Writing last_klaviyo_attempt_at in
  // the same statement is what claims the 24-hour slot.
  const record = {
    email,
    first_name: firstName ?? null,
    source,
    consent_text_version: version,
    consent_at: now,
    ip_hash: ipHash,
    klaviyo_status: "pending",
    last_seen_at: now,
    last_klaviyo_attempt_at: now,
    unsubscribed_at: null,
  };
  let saved;
  if (existing) {
    // Atomic: only a row whose last attempt is missing or older than the
    // cooldown is updated, so two requests at once cannot both reach Klaviyo.
    const cutoff = new Date(nowMs - ADDRESS_COOLDOWN_MS).toISOString();
    const claimed = await admin.from("leads").update(record)
      .eq("id", existing.id)
      .or(
        `last_klaviyo_attempt_at.is.null,last_klaviyo_attempt_at.lt.${cutoff}`,
      )
      .select("id");
    if (!claimed.error && (claimed.data ?? []).length === 0) {
      // Cooling down: same answer as a fresh sign-up, nothing sent to Klaviyo.
      await admin.from("leads").update({ last_seen_at: now, ip_hash: ipHash })
        .eq("id", existing.id);
      return json(200, {
        ok: true,
        status: "subscribed",
        token: await unsubscribeToken(salt, email),
      }, cors);
    }
    saved = claimed;
  } else {
    saved = await admin.from("leads").insert(record);
  }
  if (saved.error) {
    if (saved.error.code === "23505") {
      // Two requests for the same address at once: the other one wins.
      return json(200, { ok: true, status: "already_subscribed" }, cors);
    }
    console.error("capture-lead: save failed", saved.error.code);
    return json(500, { ok: false }, cors);
  }

  const imported = await importProfile(cfg, {
    email,
    firstName,
    properties: {
      app_source: CUSTOM_SOURCE,
      app_lead_source: source,
      app_email_marketing: true,
      app_email_consent_at: now,
      app_email_consent_text_version: version,
    },
  });
  const subscribed = imported.ok ? await subscribeEmail(cfg, email) : imported;
  await admin.from("leads")
    .update(
      subscribed.ok
        ? { klaviyo_status: "subscribed" }
        // Klaviyo did not take it: free the address to be tried again.
        : { klaviyo_status: "failed", last_klaviyo_attempt_at: null },
    )
    .eq("email", email);
  if (!subscribed.ok) {
    console.error("capture-lead: Klaviyo failed", subscribed.status);
    return json(502, { ok: false, error: "upstream" }, cors);
  }

  return json(200, {
    ok: true,
    status: "subscribed",
    token: await unsubscribeToken(salt, email),
  }, cors);
});
