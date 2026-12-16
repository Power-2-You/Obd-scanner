// Run:  cd backend/supabase/functions/sync-customer && deno test --allow-env --allow-net=127.0.0.1 .
//
// Drives the real handler with a stand-in for fetch that answers the Supabase
// and Klaviyo requests it makes, so the whole decision (what to send to
// Klaviyo for which consent state) is exercised without a network.
import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1.0.19";

let handler!: (req: Request) => Response | Promise<Response>;
Object.defineProperty(Deno, "serve", {
  configurable: true,
  value: (h: typeof handler) => {
    handler = h;
    return {};
  },
});

const SUPABASE = "http://127.0.0.1:1";
Deno.env.set("SUPABASE_URL", SUPABASE);
Deno.env.set("SUPABASE_ANON_KEY", "anon-test");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
Deno.env.set("KLAVIYO_PRIVATE_KEY", "pk_test_secret");
Deno.env.set("KLAVIYO_LIST_ID", "LIST");
await import("./index.ts");

interface World {
  consent: Record<string, unknown>[];
  customer: Record<string, unknown> | null;
  products: Record<string, unknown>[];
  userStatus: number;
  klaviyoStatus: number;
  /** The guest sign-up row for tom@example.com, if there is one. */
  lead: { unsubscribed_at: string | null } | null;
  leadReadStatus: number;
  /** klaviyo_push_state rows; the fake keeps them like the real table. */
  pushed: { kind: string; last_pushed_consent_id: number }[];
  pushReadStatus: number;
  pushWriteStatus: number;
  /** false = the account's email address was never confirmed. */
  emailConfirmed: boolean;
  /** The phone number Supabase Auth has verified with a code (E.164), if any. */
  authPhone?: string | null;
}

// deno-lint-ignore no-explicit-any
const klaviyoCalls: { path: string; body: any }[] = [];
const leadUpdates: unknown[] = [];
const pushWrites: Record<string, unknown>[] = [];
let consentQuery = "";

function install(world: World) {
  klaviyoCalls.length = 0;
  leadUpdates.length = 0;
  pushWrites.length = 0;
  globalThis.fetch =
    (async (input: Request | URL | string, init?: RequestInit) => {
      const req = new Request(input, init);
      const url = new URL(req.url);
      const json = (body: unknown, status = 200) =>
        new Response(JSON.stringify(body), {
          status,
          headers: { "content-type": "application/json" },
        });
      if (url.hostname === "a.klaviyo.com") {
        klaviyoCalls.push({
          path: url.pathname.replace("/api", ""),
          body: JSON.parse(await req.text()),
        });
        return new Response("{}", { status: world.klaviyoStatus });
      }
      if (url.pathname === "/auth/v1/user") {
        return world.userStatus === 200
          ? json({
            id: "user-1",
            email: "Tom@Example.com",
            aud: "authenticated",
            ...(world.emailConfirmed
              ? { email_confirmed_at: "2026-09-01T00:00:00Z" }
              : {}),
            // Supabase Auth stores the number without the "+".
            ...(world.authPhone
              ? {
                phone: world.authPhone.slice(1),
                phone_confirmed_at: "2026-09-02T00:00:00Z",
              }
              : { phone: "" }),
          })
          : json({ message: "bad jwt" }, world.userStatus);
      }
      if (url.pathname === "/rest/v1/consent_log") {
        consentQuery = url.search;
        return json(world.consent);
      }
      if (url.pathname === "/rest/v1/customers") {
        return json(world.customer ? [world.customer] : []);
      }
      if (url.pathname === "/rest/v1/owned_products") {
        return json(world.products);
      }
      if (url.pathname === "/rest/v1/leads" && req.method === "PATCH") {
        leadUpdates.push(JSON.parse(await req.text()));
        return new Response(null, { status: 204 });
      }
      if (url.pathname === "/rest/v1/leads" && req.method === "GET") {
        return world.leadReadStatus === 200
          ? json(world.lead ? [world.lead] : [])
          : json({ code: "XX000", message: "boom" }, world.leadReadStatus);
      }
      if (url.pathname === "/rest/v1/klaviyo_push_state") {
        if (req.method === "GET") {
          return world.pushReadStatus === 200
            ? json(world.pushed)
            : json({ code: "XX000", message: "boom" }, world.pushReadStatus);
        }
        if (req.method === "POST") {
          if (world.pushWriteStatus !== 201) {
            return json(
              { code: "XX000", message: "boom" },
              world.pushWriteStatus,
            );
          }
          const row = JSON.parse(await req.text());
          pushWrites.push(row);
          world.pushed = world.pushed.filter((r) => r.kind !== row.kind);
          world.pushed.push({
            kind: row.kind,
            last_pushed_consent_id: row.last_pushed_consent_id,
          });
          return new Response(null, { status: 201 });
        }
      }
      return json({ message: `unexpected ${req.method} ${url.pathname}` }, 500);
    }) as typeof fetch;
}

function world(over: Partial<World> = {}): World {
  const w: World = {
    consent: [],
    customer: null,
    products: [],
    userStatus: 200,
    klaviyoStatus: 202,
    lead: null,
    leadReadStatus: 200,
    pushed: [],
    pushReadStatus: 200,
    pushWriteStatus: 201,
    emailConfirmed: true,
    ...over,
  };
  install(w);
  return w;
}

const T1 = "2026-10-01T00:00:00Z";
const T2 = "2026-10-05T00:00:00Z";
const T3 = "2026-10-09T00:00:00Z";
const FUTURE = "2030-01-01T00:00:00Z";
let nextId = 1;
/** A consent_log row. recorded_at defaults to `at` (an honest, online phone). */
const rec = (
  kind: string,
  granted: boolean,
  at: string,
  recorded_at: string = at,
  id: number = nextId++,
) => ({ id, kind, granted, at, recorded_at, text_version: 1 });

function call(
  body: unknown = {},
  auth = "Bearer user-token",
): Promise<Response> | Response {
  return handler(
    new Request("https://example.test/sync-customer", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        ...(auth ? { Authorization: auth } : {}),
      },
      body: JSON.stringify(body),
    }),
  );
}

const paths = () => klaviyoCalls.map((c) => c.path);
const attrs = (path: string) =>
  klaviyoCalls.find((c) => c.path === path)!.body.data.attributes;

Deno.test("needs a signed-in caller", async () => {
  world();
  assertEquals((await call({}, "")).status, 401);
  world({ userStatus: 401 });
  assertEquals((await call()).status, 401);
  assertEquals(klaviyoCalls.length, 0);
  const get = await handler(
    new Request("https://example.test/", { method: "GET" }),
  );
  assertEquals(get.status, 405);
});

Deno.test("an account whose email was never confirmed is never sent to Klaviyo", async () => {
  // Defence in depth: if "Confirm email" were ever switched off in the Supabase
  // dashboard, anyone could sign up with a stranger's address and use this
  // function to subscribe or unsubscribe that address at Klaviyo.
  world({
    emailConfirmed: false,
    consent: [rec("marketing_email", true, T1)],
  });
  const r = await call();
  assertEquals(r.status, 403);
  assertEquals(klaviyoCalls.length, 0);
});

Deno.test("someone who never chose anything is not sent to Klaviyo", async () => {
  world();
  const res = await call({ mode: "minimal", first_name: "Tom" });
  assertEquals(await res.json(), { ok: true, skipped: true });
  assertEquals(klaviyoCalls.length, 0);
});

Deno.test("a yes to email: profile, then a subscribe - nothing personalised", async () => {
  world({ consent: [rec("marketing_email", true, T1)] });
  const res = await call({ mode: "minimal", first_name: "Tom" });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { ok: true });
  assertEquals(paths(), [
    "/profile-import/",
    "/profile-subscription-bulk-create-jobs/",
  ]);
  const p = attrs("/profile-import/");
  assertEquals(p.email, "tom@example.com");
  assertEquals(p.first_name, "Tom");
  assertFalse("phone_number" in p);
  assertEquals(p.properties.app_email_marketing, true);
  assertEquals(p.properties.app_sms_marketing, false);
  assertEquals(p.properties.app_email_consent_at, T1);
  assertEquals(p.properties.state, null);
  assertEquals(p.properties.owned_products, null);
  assertEquals(p.properties.answers, null);
  const sub = attrs("/profile-subscription-bulk-create-jobs/");
  assertEquals(sub.profiles.data[0].attributes.email, "tom@example.com");
  assertEquals(leadUpdates.length, 0);
});

Deno.test("the latest record decides: a withdrawal unsubscribes and drops the name", async () => {
  world({
    consent: [
      rec("marketing_email", false, T2),
      rec("marketing_email", true, T1),
    ],
  });
  const res = await call({ mode: "minimal", first_name: "Tom" });
  assertEquals(res.status, 200);
  assertEquals(paths(), [
    "/profile-import/",
    "/profile-subscription-bulk-delete-jobs/",
  ]);
  assertFalse("first_name" in attrs("/profile-import/"));
  assertEquals(attrs("/profile-import/").properties.app_email_marketing, false);
  assertEquals(
    leadUpdates.length,
    1,
    "a matching guest sign-up is marked unsubscribed",
  );
  assertEquals(
    (leadUpdates[0] as { klaviyo_status: string }).klaviyo_status,
    "unsubscribed",
  );
});

Deno.test("a grant and a withdrawal at the same instant: the withdrawal wins", async () => {
  world({
    consent: [
      rec("marketing_email", true, T1),
      rec("marketing_email", false, T1),
    ],
  });
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-delete-jobs/");
});

Deno.test("repeating a call does not subscribe again: the grant was already delivered", async () => {
  const w = world({ consent: [rec("marketing_email", true, T1, T1, 1)] });
  await call({ mode: "minimal", first_name: "Tom" });
  assertEquals(paths(), [
    "/profile-import/",
    "/profile-subscription-bulk-create-jobs/",
  ]);
  assertEquals(pushWrites.length, 1);
  assertEquals(pushWrites[0].user_id, "user-1");
  assertEquals(pushWrites[0].kind, "marketing_email");
  assertEquals(pushWrites[0].last_pushed_consent_id, 1);

  install(w); // same database, fresh call log: the person edits their profile
  const again = await call({ mode: "minimal", first_name: "Tom" });
  assertEquals(again.status, 200);
  assertEquals(paths(), ["/profile-import/"], "no second subscribe");
  assertEquals(pushWrites.length, 0);
});

Deno.test("text messages: subscribe with the phone, withdraw by the phone, never without one", async () => {
  world({
    consent: [rec("marketing_sms", true, T1)],
    authPhone: "+61412345678",
  });
  await call({ mode: "minimal", first_name: "Tom" });
  assertEquals(attrs("/profile-import/").phone_number, "+61412345678");
  const sub = attrs("/profile-subscription-bulk-create-jobs/");
  assertEquals(
    sub.profiles.data[0].attributes.subscriptions.sms.marketing.consent,
    "SUBSCRIBED",
  );
  assertFalse("email" in (sub.profiles.data[0].attributes.subscriptions));

  world({ consent: [rec("marketing_sms", true, T1)] });
  await call({ mode: "minimal" }); // consent but no number
  assertEquals(paths(), ["/profile-import/"]);
  assertFalse("phone_number" in attrs("/profile-import/"));

  world({
    consent: [rec("marketing_sms", false, T2), rec("marketing_sms", true, T1)],
    authPhone: "+61412345678",
  });
  await call({ mode: "minimal" });
  assertEquals(paths(), [
    "/profile-import/",
    "/profile-subscription-bulk-delete-jobs/",
  ]);
  const del = attrs("/profile-subscription-bulk-delete-jobs/");
  assertEquals(del.profiles.data[0].attributes, {
    phone_number: "+61412345678",
  });
  assertFalse(
    "phone_number" in attrs("/profile-import/"),
    "no number is kept after withdrawal",
  );
});

Deno.test("a phone number nobody has verified is never sent to Klaviyo", async () => {
  // Anyone signed in could otherwise type a stranger's number and opt it in
  // or out of texts. Only the number Supabase Auth verified with a code
  // counts; the request body and the backed-up profile are ignored.
  world({
    consent: [rec("marketing_sms", true, T1)],
    customer: { phone: "+61411111111" },
  });
  await call({ mode: "full", phone: "+61422222222" });
  assertEquals(paths(), ["/profile-import/"]);
  assertFalse("phone_number" in attrs("/profile-import/"));

  world({
    consent: [rec("marketing_sms", false, T2), rec("marketing_sms", true, T1)],
  });
  await call({ mode: "minimal", phone: "+61422222222" });
  assertFalse(paths().includes("/profile-subscription-bulk-delete-jobs/"));
});

Deno.test("the verified number is used, whatever the request says", async () => {
  world({
    consent: [rec("marketing_sms", true, T1)],
    authPhone: "+61412345678",
  });
  await call({ mode: "minimal", phone: "+61422222222" });
  assertEquals(attrs("/profile-import/").phone_number, "+61412345678");
  const sub = attrs("/profile-subscription-bulk-create-jobs/");
  assertEquals(sub.profiles.data[0].attributes.phone_number, "+61412345678");
});

Deno.test("a malformed phone is ignored", async () => {
  world({ consent: [rec("marketing_sms", true, T1)] });
  await call({ mode: "minimal", phone: "0412345678" });
  assertEquals(paths(), ["/profile-import/"]);
});

Deno.test("personalised offers + full mode sends state, postcode, products and answers", async () => {
  world({
    consent: [rec("personalised_offers", true, T1)],
    customer: {
      first_name: "Tom",
      phone: null,
      state: "QLD",
      postcode: "4000",
      answers: {
        road_worries: { values: ["flat_tyre", "breakdown"], answered_at: T1 },
        junk: "x",
      },
    },
    products: [{ product_name: "Boost N' Inflate Pro" }],
  });
  await call({ mode: "full" });
  const p = attrs("/profile-import/");
  assertEquals(p.first_name, "Tom");
  assertEquals(p.properties.state, "QLD");
  assertEquals(p.properties.postcode, "4000");
  assertEquals(p.properties.owned_products, ["Boost N' Inflate Pro"]);
  assertEquals(p.properties.answers, {
    road_worries: ["flat_tyre", "breakdown"],
  });
  assertEquals(p.properties.app_personalised_offers, true);
  assertEquals(
    paths(),
    ["/profile-import/"],
    "no marketing channel was agreed to",
  );
});

Deno.test("without the personalised-offers consent profile data is never sent", async () => {
  world({
    consent: [rec("marketing_email", true, T1)],
    customer: {
      first_name: "Tom",
      state: "QLD",
      postcode: "4000",
      answers: {},
    },
    products: [{ product_name: "IQ" }],
  });
  await call({ mode: "full" });
  const p = attrs("/profile-import/");
  assertEquals(p.first_name, "Tom");
  assertEquals(p.properties.state, null);
  assertEquals(p.properties.postcode, null);
  assertEquals(p.properties.owned_products, null);
  assertEquals(p.properties.answers, null);
});

Deno.test("minimal mode ignores the stored profile and clears personalised data", async () => {
  world({
    consent: [rec("personalised_offers", true, T1)],
    customer: {
      first_name: "Stale",
      state: "QLD",
      postcode: "4000",
      answers: {},
    },
    products: [{ product_name: "IQ" }],
  });
  await call({ mode: "minimal", first_name: "Tom" });
  const p = attrs("/profile-import/");
  assertEquals(p.first_name, "Tom");
  assertEquals(p.properties.state, null);
  assertEquals(p.properties.owned_products, null);
});

Deno.test("Klaviyo failing makes the call fail so the app retries", async () => {
  world({ consent: [rec("marketing_email", true, T1)], klaviyoStatus: 500 });
  const res = await call({ mode: "minimal" });
  assertEquals(res.status, 502);
  assertEquals(await res.json(), { ok: false });
});

Deno.test("answers never echo personal data", async () => {
  world({
    consent: [rec("marketing_email", true, T1), rec("marketing_sms", true, T1)],
  });
  const res = await call({
    mode: "minimal",
    first_name: "Tom",
    phone: "+61412345678",
  });
  const text = JSON.stringify(await res.json());
  assertFalse(text.includes("tom"));
  assertFalse(text.includes("Tom"));
  assertFalse(text.includes("61412"));
  assert(res.headers.get("cache-control")?.includes("no-store"));
});

Deno.test("missing Klaviyo secrets is a clear failure, not a crash", async () => {
  world({ consent: [rec("marketing_email", true, T1)] });
  Deno.env.delete("KLAVIYO_PRIVATE_KEY");
  try {
    assertEquals((await call({ mode: "minimal" })).status, 503);
  } finally {
    Deno.env.set("KLAVIYO_PRIVATE_KEY", "pk_test_secret");
  }
});

// ---------------------------------------------------------------------------
// Which record is the latest: server time, not the phone's clock.
// ---------------------------------------------------------------------------

Deno.test("a grant stamped in the future by a fast phone cannot beat a later withdrawal", async () => {
  world({
    consent: [
      // Recorded on day 1 by a phone whose clock said 2030.
      rec("marketing_email", true, FUTURE, T1, 1),
      // Withdrawn properly on day 5.
      rec("marketing_email", false, T2, T2, 2),
    ],
  });
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-delete-jobs/");
  assertFalse(paths().includes("/profile-subscription-bulk-create-jobs/"));
});

Deno.test("an offline grant that reaches the server late does not overturn a withdrawal made in between", async () => {
  world({
    consent: [
      rec("marketing_email", false, T2, T2, 1), // withdrawn on day 5
      rec("marketing_email", true, T1, T3, 2), // chosen day 1, arrived day 9
    ],
  });
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-delete-jobs/");
});

Deno.test("a withdrawal from a slow phone clock still beats a grant the server heard of earlier", async () => {
  world({
    consent: [
      rec("marketing_email", true, T2, T2, 1), // other device, accurate clock
      rec("marketing_email", false, T1, T3, 2), // slow clock, received last
    ],
  });
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-delete-jobs/");
});

Deno.test("a genuinely newer grant wins over an older withdrawal", async () => {
  world({
    consent: [
      rec("marketing_email", false, T1, T1, 1),
      rec("marketing_email", true, T2, T2, 2),
    ],
  });
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-create-jobs/");
  assertEquals(pushWrites[0].last_pushed_consent_id, 2);
});

Deno.test("the same instant on the server clock: the withdrawal wins whatever the ids", async () => {
  world({
    consent: [
      rec("marketing_email", false, T1, T1, 1),
      rec("marketing_email", true, T1, T1, 2),
    ],
  });
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-delete-jobs/");
});

Deno.test("all of a person's records are read, newest-received first", async () => {
  world({ consent: [rec("marketing_email", true, T1)] });
  await call({ mode: "minimal" });
  assert(consentQuery.includes("recorded_at"));
  assert(consentQuery.includes("limit=1000"));
});

// ---------------------------------------------------------------------------
// Klaviyo is only told about a grant once (until a push fails).
// ---------------------------------------------------------------------------

Deno.test("a failed push records nothing, so the next run sends the grant again", async () => {
  const w = world({
    consent: [rec("marketing_email", true, T1, T1, 7)],
    klaviyoStatus: 500,
  });
  assertEquals((await call({ mode: "minimal" })).status, 502);
  assertEquals(pushWrites.length, 0, "no marker after a failure");

  w.klaviyoStatus = 202;
  install(w);
  assertEquals((await call({ mode: "minimal" })).status, 200);
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
  assertEquals(pushWrites[0].last_pushed_consent_id, 7);
});

Deno.test("a newer grant after an older delivered one is sent", async () => {
  world({
    consent: [
      rec("marketing_email", true, T1, T1, 1),
      rec("marketing_email", false, T2, T2, 2),
      rec("marketing_email", true, T3, T3, 3),
    ],
    pushed: [{ kind: "marketing_email", last_pushed_consent_id: 1 }],
  });
  await call({ mode: "minimal" });
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
  assertEquals(pushWrites[0].last_pushed_consent_id, 3);
});

Deno.test("a marker hides only the grant it covers, and only for its own kind", async () => {
  const w = world({
    consent: [rec("marketing_email", true, T1, T1, 5)],
    pushed: [{ kind: "marketing_email", last_pushed_consent_id: 5 }],
  });
  await call({ mode: "minimal" });
  assertFalse(paths().includes("/profile-subscription-bulk-create-jobs/"));
  w.pushed = [{ kind: "marketing_sms", last_pushed_consent_id: 99 }];
  install(w); // a marker for ANOTHER kind says nothing about email
  await call({ mode: "minimal" });
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
});

Deno.test("if the marker cannot be read, no grant is sent and the app is told to retry", async () => {
  world({
    consent: [rec("marketing_email", true, T1)],
    pushReadStatus: 500,
  });
  const res = await call({ mode: "minimal" });
  assertEquals(res.status, 502);
  assertEquals(paths(), ["/profile-import/"]);
});

Deno.test("if the marker cannot be saved the run reports a failure (it will be retried)", async () => {
  world({
    consent: [rec("marketing_email", true, T1)],
    pushWriteStatus: 500,
  });
  const res = await call({ mode: "minimal" });
  assertEquals(res.status, 502);
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
});

Deno.test("withdrawals are re-sent every run, and the lead keeps the withdrawal's own time", async () => {
  const w = world({
    consent: [
      rec("marketing_email", true, T1, T1, 1),
      rec("marketing_email", false, T2, T3, 2),
    ],
    pushed: [{ kind: "marketing_email", last_pushed_consent_id: 1 }],
  });
  await call({ mode: "minimal" });
  install(w);
  await call({ mode: "minimal" });
  assertEquals(paths().at(-1), "/profile-subscription-bulk-delete-jobs/");
  assertEquals(leadUpdates.length, 1);
  assertEquals(
    (leadUpdates[0] as { unsubscribed_at: string }).unsubscribed_at,
    new Date(T3).toISOString(),
    "recorded_at, not the time of this run",
  );
});

// ---------------------------------------------------------------------------
// A guest sign-up that unsubscribed is not undone by an older grant.
// ---------------------------------------------------------------------------

Deno.test("a grant older than the address's guest unsubscribe is not sent", async () => {
  world({
    consent: [rec("marketing_email", true, T1, T1, 1)],
    lead: { unsubscribed_at: T2 },
  });
  const res = await call({ mode: "minimal" });
  assertEquals(res.status, 200);
  assertEquals(paths(), ["/profile-import/"]);
  assertEquals(pushWrites.length, 0);
});

Deno.test("a grant made after the guest unsubscribe is sent", async () => {
  world({
    consent: [rec("marketing_email", true, T3, T3, 1)],
    lead: { unsubscribed_at: T2 },
  });
  await call({ mode: "minimal" });
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
});

Deno.test("a guest row that never unsubscribed does not stop a grant", async () => {
  world({
    consent: [rec("marketing_email", true, T1, T1, 1)],
    lead: { unsubscribed_at: null },
  });
  await call({ mode: "minimal" });
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
});

Deno.test("if the guest row cannot be read, nothing is subscribed and the app retries", async () => {
  world({
    consent: [rec("marketing_email", true, T1, T1, 1)],
    leadReadStatus: 500,
  });
  const res = await call({ mode: "minimal" });
  assertEquals(res.status, 502);
  assertFalse(paths().includes("/profile-subscription-bulk-create-jobs/"));
});

Deno.test("text messages: each kind has its own marker, and a new number is not subscribed without a new grant", async () => {
  const w = world({
    consent: [rec("marketing_sms", true, T1, T1, 4)],
    authPhone: "+61412345678",
  });
  await call({ mode: "minimal" });
  assert(paths().includes("/profile-subscription-bulk-create-jobs/"));
  assertEquals(pushWrites[0].kind, "marketing_sms");
  assertEquals(pushWrites[0].last_pushed_consent_id, 4);

  w.authPhone = "+61499999999";
  install(w);
  await call({ mode: "minimal" });
  assertEquals(paths(), ["/profile-import/"]);
});
