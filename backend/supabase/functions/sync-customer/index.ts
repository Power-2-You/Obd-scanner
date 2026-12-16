// Tells Klaviyo about the signed-in customer's CURRENT marketing consent.
//
// Called by the app after any consent change or product registration (and
// retried with backoff until it succeeds). It is safe to call any number of
// times: the outcome depends only on the consent records and on what Klaviyo
// has already been told.
//
// Which record is "the latest" (server time, not the phone's clock):
//   a withdrawal counts from when the server RECEIVED it (recorded_at);
//   a grant counts from the EARLIER of when the person chose (at) and when the
//   server received it. A tie goes to the withdrawal, then to the higher id.
//   (A database trigger also clamps `at`; this is the same rule, repeated here
//   so a phone with a wrong clock can never decide the outcome either way.)
//
// When Klaviyo is told what (this is what keeps it from undoing an unsubscribe
// made with the link in an email footer, which this backend cannot see):
//   withdrawal  sent on EVERY run (harmless to repeat; the wrong way round is not).
//   grant       sent ONLY when it is newer than the last grant Klaviyo was
//               successfully told about (public.klaviyo_push_state), so an edit
//               to a profile or product never re-subscribes anyone. A failed
//               push records nothing, so the next run retries it. A grant that
//               is older than the guest sign-up's unsubscribed_at for the same
//               address (leads) is not sent either; only a NEWER grant is.
//               SMS: a changed phone number is not subscribed until there is a
//               new grant record (consent belongs to a number).
//   Assumption to confirm on your Klaviyo account: a subscribe call counts as
//   fresh consent, so it would re-subscribe a profile that had unsubscribed
//   (at once on a single opt-in list; after a confirmation email on double).
//
// Deploy:  supabase functions deploy sync-customer          (JWT required)
// Secrets: supabase secrets set KLAVIYO_PRIVATE_KEY=... KLAVIYO_LIST_ID=...
//
// Who is asking comes from the caller's own sign-in token, never from the body.
// What to do comes from the caller's consent_log rows, read with the caller's
// own client, so row-level security applies. The body can only carry:
//   mode        "full" | "minimal" (default minimal)
//   first_name  used when the profile is not backed up
//   (phone      ignored: texts only ever go to the number verified in
//               Supabase Auth, see verifiedPhone)
//
//   full     the app has account backup on: also read the customer's profile
//            and products from the database and send state, postcode, owned
//            products and answers - but ONLY if they agreed to "personalised
//            offers".
//   minimal  backup is off: send nothing but email, first name, the consent
//            flags (and the phone number if text messages were agreed to),
//            and clear any personalised properties sent earlier.
//
// Nothing personal is logged or echoed back.
import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import {
  CUSTOM_SOURCE,
  importProfile,
  klaviyoConfig,
  type KlaviyoResult,
  subscribeEmail,
  subscribeSms,
  unsubscribeEmail,
  unsubscribeSms,
} from "../_shared/klaviyo.ts";
import { cleanText, json, readJson, verifiedPhone } from "../_shared/http.ts";

type Kind = "marketing_email" | "marketing_sms" | "personalised_offers";

interface ConsentRow {
  /** consent_log.id: server-assigned and only ever grows. */
  id: number;
  kind: Kind;
  granted: boolean;
  text_version: number;
  /** When the person chose (set by the phone; the database clamps it). */
  at: string;
  /** When the server received the record. */
  recorded_at: string;
}

/** When the record counts from, in ms. See the rule at the top of the file. */
function decidedAt(r: ConsentRow): number {
  const at = Date.parse(r.at);
  const recorded = Date.parse(r.recorded_at);
  if (Number.isNaN(recorded)) return at;
  if (Number.isNaN(at)) return recorded;
  return r.granted ? Math.min(at, recorded) : recorded;
}

/** ISO form of decidedAt, falling back to now if the record has no usable time. */
function decidedAtIso(r: ConsentRow): string {
  const t = decidedAt(r);
  return new Date(Number.isFinite(t) ? t : Date.now()).toISOString();
}

/** Does [a] replace [b] as the record that decides? A tie goes to the withdrawal. */
function replaces(a: ConsentRow, b: ConsentRow): boolean {
  const ka = decidedAt(a);
  const kb = decidedAt(b);
  if (ka !== kb) return ka > kb;
  if (a.granted !== b.granted) return !a.granted;
  return a.id > b.id;
}

/** The deciding record per kind. */
function latestPerKind(rows: ConsentRow[]): Partial<Record<Kind, ConsentRow>> {
  const out: Partial<Record<Kind, ConsentRow>> = {};
  for (const r of rows) {
    const cur = out[r.kind];
    if (!cur || replaces(r, cur)) out[r.kind] = r;
  }
  return out;
}

function answersFor(raw: unknown): Record<string, string[]> | null {
  if (raw === null || typeof raw !== "object") return null;
  const out: Record<string, string[]> = {};
  for (const [q, v] of Object.entries(raw as Record<string, unknown>)) {
    const values = (v as { values?: unknown })?.values;
    if (Array.isArray(values)) {
      out[q.slice(0, 48)] = values.filter((x) => typeof x === "string")
        .slice(0, 10).map((x) => (x as string).slice(0, 48));
    }
  }
  return Object.keys(out).length > 0 ? out : null;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405, { ok: false });

  const authorization = req.headers.get("Authorization") ?? "";
  if (!authorization.toLowerCase().startsWith("bearer ")) {
    return json(401, { ok: false });
  }

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) {
    console.error("sync-customer: Supabase environment is missing");
    return json(500, { ok: false });
  }

  // Identify the caller from THEIR token.
  const asUser = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const { data: auth, error: authError } = await asUser.auth.getUser();
  if (authError || !auth.user) return json(401, { ok: false });
  const user = auth.user;
  const email = user.email?.trim().toLowerCase();
  if (!email) return json(400, { ok: false });
  // Only an address the person has proved they own is ever (un)subscribed.
  // Supabase's "Confirm email" setting should already guarantee this; this
  // check keeps it true if that setting is ever switched off.
  if (!user.email_confirmed_at) return json(403, { ok: false });

  const body = await readJson(req);
  if (body === null) return json(400, { ok: false });
  const full = body.mode === "full";

  // What did they agree to? (Their own rows, via row-level security.)
  const { data: log, error: logError } = await asUser
    .from("consent_log")
    .select("id, kind, granted, text_version, at, recorded_at")
    .order("recorded_at", { ascending: false })
    .order("id", { ascending: false })
    // The database caps a person at 1000 records, so this is all of them.
    .limit(1000);
  if (logError) {
    console.error("sync-customer: could not read consent", logError.code);
    return json(500, { ok: false });
  }
  const latest = latestPerKind((log ?? []) as ConsentRow[]);
  const emailConsent = latest.marketing_email;
  const smsConsent = latest.marketing_sms;
  const offersConsent = latest.personalised_offers;
  if (!emailConsent && !smsConsent && !offersConsent) {
    // They have never made a marketing choice: there is nothing to tell Klaviyo.
    return json(200, { ok: true, skipped: true });
  }

  const cfg = klaviyoConfig();
  if (!cfg) {
    console.error("sync-customer: Klaviyo secrets are not set");
    return json(503, { ok: false });
  }

  // Backed-up profile, only in full mode.
  let row: Record<string, unknown> | null = null;
  let productNames: string[] = [];
  if (full) {
    const customer = await asUser.from("customers")
      .select("first_name, phone, state, postcode, answers")
      .eq("user_id", user.id).maybeSingle();
    row = customer.data as Record<string, unknown> | null;
    const owned = await asUser.from("owned_products")
      .select("product_name").order("registered_at", { ascending: true })
      .limit(50);
    productNames = (owned.data ?? [])
      .map((p: { product_name: string }) => p.product_name.slice(0, 120));
  }

  const anyGranted = [emailConsent, smsConsent, offersConsent]
    .some((c) => c?.granted);
  const firstName = anyGranted
    ? (cleanText(body.first_name, 60) ?? cleanText(row?.first_name, 60))
    : undefined;
  // Only a number Supabase Auth has verified with a one-time code is ever
  // used for texts. The request body and the backed-up profile are typed by
  // the caller, who could otherwise opt a stranger's number in or out.
  const phone = verifiedPhone(user);

  const personalise = full && offersConsent?.granted === true;
  const properties: Record<string, unknown> = {
    app_source: CUSTOM_SOURCE,
    // Evidence of what was agreed and when, kept beside the profile.
    app_email_marketing: emailConsent?.granted ?? false,
    app_sms_marketing: smsConsent?.granted ?? false,
    app_personalised_offers: offersConsent?.granted ?? false,
    ...(emailConsent
      ? {
        app_email_consent_at: emailConsent.at,
        app_email_consent_text_version: emailConsent.text_version,
      }
      : {}),
    ...(smsConsent
      ? {
        app_sms_consent_at: smsConsent.at,
        app_sms_consent_text_version: smsConsent.text_version,
      }
      : {}),
    // Personalisation data: only with the "personalised offers" consent, and
    // cleared again when it is withdrawn or backup is switched off.
    state: personalise ? (row?.state ?? null) : null,
    postcode: personalise ? (row?.postcode ?? null) : null,
    owned_products: personalise && productNames.length > 0
      ? productNames
      : null,
    answers: personalise ? answersFor(row?.answers) : null,
  };

  const failures: string[] = [];
  const run = async (
    label: string,
    p: Promise<KlaviyoResult>,
  ): Promise<boolean> => {
    const r = await p;
    if (!r.ok) {
      failures.push(label);
      console.error(`sync-customer: ${label} failed`, r.status);
    }
    return r.ok;
  };

  // The service role reads/writes the tables clients cannot touch (leads,
  // klaviyo_push_state). Nothing here ever hands it to the caller.
  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false },
  });

  // Which grants has Klaviyo already been told about? Only needed when there is
  // a grant to maybe send. If it cannot be read we send NO grant (fail closed)
  // and report a failure so the app retries.
  const pushedUpTo: Partial<Record<Kind, number>> = {};
  let pushStateKnown = true;
  if (emailConsent?.granted || smsConsent?.granted) {
    const state = await admin.from("klaviyo_push_state")
      .select("kind, last_pushed_consent_id").eq("user_id", user.id);
    if (state.error) {
      console.error(
        "sync-customer: could not read push state",
        state.error.code,
      );
      pushStateKnown = false;
      failures.push("push-state");
    } else {
      for (const s of state.data ?? []) {
        pushedUpTo[s.kind as Kind] = Number(s.last_pushed_consent_id);
      }
    }
  }
  const alreadyPushed = (c: ConsentRow) => {
    const last = pushedUpTo[c.kind];
    return last !== undefined && c.id <= last;
  };
  const recordPush = async (c: ConsentRow) => {
    const saved = await admin.from("klaviyo_push_state").upsert({
      user_id: user.id,
      kind: c.kind,
      last_pushed_consent_id: c.id,
      last_pushed_at: new Date().toISOString(),
    }, { onConflict: "user_id,kind" });
    if (saved.error) {
      // Klaviyo has the grant, but without the marker the next run would send it
      // again: report a failure so the app retries until the marker is saved.
      console.error("sync-customer: could not record push", saved.error.code);
      failures.push("record-push");
    }
  };
  /** Did a guest sign-up for this address unsubscribe AFTER this grant? null = could not tell. */
  const unsubscribedAfter = async (c: ConsentRow): Promise<boolean | null> => {
    const lead = await admin.from("leads").select("unsubscribed_at")
      .eq("email", email).maybeSingle();
    if (lead.error) {
      console.error("sync-customer: could not read lead", lead.error.code);
      failures.push("lead-lookup");
      return null;
    }
    const at = lead.data?.unsubscribed_at
      ? Date.parse(lead.data.unsubscribed_at as string)
      : NaN;
    return !Number.isNaN(at) && decidedAt(c) <= at;
  };

  // 1. The profile itself (only the phone when text messages are agreed to).
  await run(
    "import",
    importProfile(cfg, {
      email,
      firstName,
      phone: smsConsent?.granted ? phone : undefined,
      properties,
    }),
  );

  // 2. Email consent: the deciding record says what Klaviyo should hold.
  if (emailConsent?.granted) {
    if (pushStateKnown && !alreadyPushed(emailConsent)) {
      const stale = await unsubscribedAfter(emailConsent);
      if (stale === true) {
        console.warn(
          "sync-customer: email grant is older than an unsubscribe; not re-subscribing",
        );
      } else if (stale === false) {
        if (await run("subscribe-email", subscribeEmail(cfg, email))) {
          await recordPush(emailConsent);
        }
      }
    }
  } else if (emailConsent) {
    await run("unsubscribe-email", unsubscribeEmail(cfg, email));
    // Keep guest sign-ups for the same address in step. The time is the
    // withdrawal's own, so repeating this never moves it later.
    const lead = await admin.from("leads")
      .update({
        klaviyo_status: "unsubscribed",
        unsubscribed_at: decidedAtIso(emailConsent),
      })
      .eq("email", email);
    if (lead.error) {
      console.error("sync-customer: could not update lead", lead.error.code);
    }
  }

  // 3. SMS consent: needs the phone number either way.
  if (smsConsent) {
    if (smsConsent.granted && phone) {
      if (pushStateKnown && !alreadyPushed(smsConsent)) {
        if (await run("subscribe-sms", subscribeSms(cfg, email, phone))) {
          await recordPush(smsConsent);
        }
      }
    } else if (!smsConsent.granted && phone) {
      await run("unsubscribe-sms", unsubscribeSms(cfg, phone));
    } else if (smsConsent.granted) {
      console.error("sync-customer: text consent without a phone number");
    }
  }

  // Safe to call again: a grant is only sent once per consent record (until a
  // push fails), and everything else is idempotent.
  return failures.length === 0
    ? json(200, { ok: true })
    : json(502, { ok: false });
});
