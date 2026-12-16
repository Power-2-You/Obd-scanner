// Run:  cd backend/supabase/functions/delete-account && deno test --allow-env --allow-net=127.0.0.1 .
//
// Drives the real handler with a stand-in for fetch that answers the Supabase
// and Klaviyo requests it makes: what is withdrawn at Klaviyo for which consent
// state, and that an account is never deleted while a withdrawal is unconfirmed.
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
// auth-js refuses to delete anything that is not a UUID.
const USER_ID = "6f1c1a52-4f0e-4b1e-9f43-0a1b2c3d4e5f";
Deno.env.set("SUPABASE_URL", SUPABASE);
Deno.env.set("SUPABASE_ANON_KEY", "anon-test");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-test");
Deno.env.set("KLAVIYO_PRIVATE_KEY", "pk_test_secret");
Deno.env.set("KLAVIYO_LIST_ID", "LIST");
await import("./index.ts");

interface World {
  consent: { kind: string; granted: boolean }[];
  /** The backed-up customer row (backup on), or null (backup off). */
  customer: { phone: string | null } | null;
  userStatus: number;
  /** Status for every Klaviyo path unless overridden below. */
  klaviyoStatus: number;
  /** Per-path override, e.g. only the deletion job fails. */
  klaviyoByPath: Record<string, number>;
  /** 0 = the request never gets an answer (timeout / network). */
  consentReadStatus: number;
  customerReadStatus: number;
  leadUpdateStatus: number;
  deleteUserStatus: number;
  /** false = the account's email address was never confirmed. */
  emailConfirmed?: boolean;
  /** The number Supabase Auth verified with a code, if any. */
  authPhone?: string | null;
}

// deno-lint-ignore no-explicit-any
const klaviyoCalls: { path: string; body: any }[] = [];
// deno-lint-ignore no-explicit-any
const leadUpdates: any[] = [];
const deletedUsers: string[] = [];
const logged: string[] = [];

function install(w: World) {
  klaviyoCalls.length = 0;
  leadUpdates.length = 0;
  deletedUsers.length = 0;
  logged.length = 0;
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
        const path = url.pathname.replace("/api", "");
        klaviyoCalls.push({ path, body: JSON.parse(await req.text()) });
        const status = w.klaviyoByPath[path] ?? w.klaviyoStatus;
        if (status === 0) throw new TypeError("network down pk_test_secret");
        return new Response("{}", { status });
      }
      if (url.pathname === "/auth/v1/user") {
        return w.userStatus === 200
          ? json({
            id: USER_ID,
            email: "Tom@Example.com",
            aud: "authenticated",
            ...(w.emailConfirmed === false
              ? {}
              : { email_confirmed_at: "2026-09-01T00:00:00Z" }),
            // Supabase Auth keeps the number without the "+".
            ...(w.authPhone
              ? {
                phone: w.authPhone.replace(/^\+/, ""),
                phone_confirmed_at: "2026-09-02T00:00:00Z",
              }
              : { phone: "" }),
          })
          : json({ message: "bad jwt" }, w.userStatus);
      }
      if (url.pathname === "/rest/v1/consent_log") {
        return w.consentReadStatus === 200
          ? json(w.consent)
          : json({ code: "XX000", message: "boom" }, w.consentReadStatus);
      }
      if (url.pathname === "/rest/v1/customers") {
        return w.customerReadStatus === 200
          ? json(w.customer ? [w.customer] : [])
          : json({ code: "XX000", message: "boom" }, w.customerReadStatus);
      }
      if (url.pathname === "/rest/v1/leads" && req.method === "PATCH") {
        leadUpdates.push(JSON.parse(await req.text()));
        return w.leadUpdateStatus === 204
          ? new Response(null, { status: 204 })
          : json({ code: "23502", message: "boom" }, w.leadUpdateStatus);
      }
      // auth-js 2.120+ looks the user up before deleting it.
      if (
        url.pathname === `/auth/v1/admin/users/${USER_ID}` &&
        req.method === "GET"
      ) {
        return json({ id: USER_ID, email: "tom@example.com" });
      }
      if (
        url.pathname.startsWith("/auth/v1/admin/users/") &&
        req.method === "DELETE"
      ) {
        if (w.deleteUserStatus !== 200) {
          return json({ message: "nope" }, w.deleteUserStatus);
        }
        deletedUsers.push(url.pathname.split("/").at(-1)!);
        return json({});
      }
      return json({ message: `unexpected ${req.method} ${url.pathname}` }, 500);
    }) as typeof fetch;
}

function world(over: Partial<World> = {}): World {
  const w: World = {
    consent: [],
    customer: null,
    userStatus: 200,
    klaviyoStatus: 202,
    klaviyoByPath: {},
    consentReadStatus: 200,
    customerReadStatus: 200,
    leadUpdateStatus: 204,
    deleteUserStatus: 200,
    ...over,
  };
  install(w);
  return w;
}

const consoleError = console.error;
console.error = (...args: unknown[]) => {
  logged.push(args.map(String).join(" "));
};
addEventListener("unload", () => {
  console.error = consoleError;
});

const EMAIL = "/profile-subscription-bulk-delete-jobs/";
const ERASE = "/data-privacy-deletion-jobs/";

function call(
  body: unknown = undefined,
  auth = "Bearer user-token",
  method = "POST",
): Promise<Response> | Response {
  return handler(
    new Request("https://example.test/delete-account", {
      method,
      headers: {
        ...(body === undefined ? {} : { "content-type": "application/json" }),
        ...(auth ? { Authorization: auth } : {}),
      },
      body: method === "POST" && body !== undefined
        ? (typeof body === "string" ? body : JSON.stringify(body))
        : undefined,
    }),
  );
}

const paths = () => klaviyoCalls.map((c) => c.path);
// deno-lint-ignore no-explicit-any
const attrsOf = (c: { body: any }) =>
  c.body.data.attributes.profiles?.data[0].attributes ??
    c.body.data.attributes.profile.data.attributes;

const yes = (kind: string) => ({ kind, granted: true });
const no = (kind: string) => ({ kind, granted: false });

Deno.test("only POST, and a signed-in caller", async () => {
  world();
  assertEquals((await call(undefined, "Bearer x", "GET")).status, 405);
  assertEquals((await call({}, "")).status, 401);
  world({ userStatus: 401 });
  assertEquals((await call({})).status, 401);
  assertEquals(klaviyoCalls.length, 0);
  assertEquals(deletedUsers, []);
});

Deno.test("no marketing history: the account is deleted and Klaviyo is not touched", async () => {
  world();
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { deleted: true });
  assertEquals(klaviyoCalls.length, 0);
  assertEquals(deletedUsers, [USER_ID]);
});

Deno.test("an unconfirmed address: consent is still withdrawn, but no profile is erased", async () => {
  // Withdrawing is always the safe side (an account may have been subscribed
  // while "Confirm email" was off). Erasing a Klaviyo profile is not: the
  // caller never proved the address is theirs, so that step is skipped.
  world({
    emailConfirmed: false,
    consent: [yes("marketing_email"), yes("marketing_sms")],
    authPhone: "+61400000001",
  });
  const res = await call();
  assertEquals(res.status, 200);
  assert(paths().includes("/profile-subscription-bulk-delete-jobs/"));
  assertFalse(paths().includes("/data-privacy-deletion-jobs/"));
  assertEquals(deletedUsers, [USER_ID]);
});

Deno.test("an empty, malformed or oversized body is just 'no phone'", async () => {
  for (const body of [undefined, "", "not json", "[1]", "x".repeat(5000)]) {
    world({ consent: [yes("marketing_email")] });
    const res = await call(body);
    assertEquals(res.status, 200, String(body).slice(0, 10));
    assertEquals(deletedUsers, [USER_ID]);
  }
});

Deno.test("email consent: unsubscribe, scrub the guest row, request profile erasure, then delete", async () => {
  world({ consent: [yes("marketing_email")] });
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { deleted: true });
  assertEquals(res.headers.get("content-type"), "application/json");
  assertEquals(paths(), [EMAIL, ERASE]);
  assertEquals(attrsOf(klaviyoCalls[0]), { email: "tom@example.com" });
  assertEquals(attrsOf(klaviyoCalls[1]), { email: "tom@example.com" });
  assertEquals(leadUpdates.length, 1);
  const lead = leadUpdates[0];
  assertEquals(lead.klaviyo_status, "unsubscribed");
  assertEquals(typeof lead.unsubscribed_at, "string");
  assertEquals(lead.first_name, null);
  assertEquals(lead.ip_hash, null);
  assertEquals(
    Object.keys(lead).sort(),
    ["first_name", "ip_hash", "klaviyo_status", "unsubscribed_at"],
    "nothing else on the row is changed",
  );
  assertEquals(deletedUsers, [USER_ID]);
});

Deno.test("a failed email unsubscribe stops everything: 502, nothing erased, account kept", async () => {
  for (const status of [0, 400, 429, 500, 503]) {
    world({ consent: [yes("marketing_email")], klaviyoStatus: status });
    const res = await call();
    assertEquals(res.status, 502, `klaviyo ${status}`);
    assertEquals(await res.json(), { error: "marketing_withdrawal_failed" });
    assertEquals(deletedUsers, [], "the account must survive");
    assertEquals(leadUpdates.length, 0);
    assertFalse(paths().includes(ERASE), "no erasure before an unsubscribe");
  }
});

Deno.test("after a failure the same request can simply be repeated", async () => {
  const w = world({ consent: [yes("marketing_email")], klaviyoStatus: 503 });
  assertEquals((await call()).status, 502);
  w.klaviyoStatus = 202;
  install(w);
  const again = await call();
  assertEquals(again.status, 200);
  assertEquals(deletedUsers, [USER_ID]);
});

Deno.test("text consent with a verified phone: unsubscribe by that number", async () => {
  world({
    consent: [yes("marketing_sms")],
    authPhone: "+61412345678",
  });
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals(paths(), ["/profile-subscription-bulk-delete-jobs/", ERASE]);
  assertEquals(attrsOf(klaviyoCalls[0]), { phone_number: "+61412345678" });
  assertEquals(leadUpdates.length, 0, "email was never agreed to");
});

Deno.test("backup off: the verified number is still withdrawn", async () => {
  world({
    consent: [yes("marketing_sms")],
    customer: null,
    authPhone: "+61412345678",
  });
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals(attrsOf(klaviyoCalls[0]), { phone_number: "+61412345678" });
});

Deno.test("an invalid body phone is ignored; with no number known the account is still deleted", async () => {
  for (const phone of ["0412345678", "+1", 42, null, "+61 412 345 678"]) {
    world({ consent: [yes("marketing_sms")], customer: null });
    const res = await call({ phone });
    assertEquals(res.status, 200, String(phone));
    // Only the profile erasure goes out: there is no number to withdraw.
    assertEquals(paths(), [ERASE]);
    assertEquals(deletedUsers, [USER_ID]);
  }
});

Deno.test("the verified phone is only used when this account agreed to texts", async () => {
  world({
    consent: [yes("marketing_email"), no("marketing_sms")],
    authPhone: "+61412345678",
  });
  await call({ phone: "+61412345678" });
  assertFalse(
    klaviyoCalls.some((c) => JSON.stringify(c.body).includes("61412345678")),
  );
});

Deno.test("a number nobody verified is never used to withdraw texts", async () => {
  // Otherwise anyone could make an account, agree to texts, type a
  // stranger's number and delete the account to opt that stranger out.
  world({
    consent: [yes("marketing_sms")],
    customer: { phone: "+61411111111" },
  });
  const res = await call({ phone: "+61422222222" });
  assertEquals(res.status, 200);
  assertEquals(paths(), [ERASE]);
  assertEquals(deletedUsers, [USER_ID]);
});

Deno.test("the verified number is withdrawn, whatever the body or the backup says", async () => {
  world({
    consent: [yes("marketing_sms")],
    customer: { phone: "+61411111111" },
    authPhone: "+61412345678",
  });
  const res = await call({ phone: "+61422222222" });
  assertEquals(res.status, 200);
  assertEquals(paths(), [EMAIL, ERASE]);
  assertEquals(attrsOf(klaviyoCalls[0]), { phone_number: "+61412345678" });
});

Deno.test("a failed text unsubscribe is also a 502 and keeps the account", async () => {
  world({
    consent: [yes("marketing_email"), yes("marketing_sms")],
    authPhone: "+61412345678",
    klaviyoStatus: 202,
  });
  // Both go to the same endpoint; fail only the second call.
  let n = 0;
  const inner = globalThis.fetch;
  globalThis.fetch = ((i: Request | URL | string, init?: RequestInit) => {
    const u = new URL(new Request(i, init).url);
    if (u.hostname === "a.klaviyo.com" && ++n === 2) {
      return Promise.resolve(new Response("{}", { status: 500 }));
    }
    return inner(i, init);
  }) as typeof fetch;
  const res = await call();
  assertEquals(res.status, 502);
  assertEquals(await res.json(), { error: "marketing_withdrawal_failed" });
  assertEquals(deletedUsers, []);
});

Deno.test("the profile erasure is best effort: its failure is logged without personal data and does not block", async () => {
  world({
    consent: [yes("marketing_email"), yes("marketing_sms")],
    authPhone: "+61412345678",
    klaviyoByPath: { [ERASE]: 500 },
  });
  const res = await call({ phone: "+61412345678" });
  assertEquals(res.status, 200);
  assertEquals(deletedUsers, [USER_ID]);
  assert(paths().includes(ERASE));
  const text = logged.join("\n");
  assert(text.includes("profile deletion was not accepted"));
  assertFalse(text.toLowerCase().includes("tom"));
  assertFalse(text.includes("example.com"));
  assertFalse(text.includes("61412"));
  assertFalse(text.includes("pk_test"));
});

Deno.test("a network error on the erasure request does not block either", async () => {
  world({
    consent: [yes("marketing_email")],
    klaviyoByPath: { [ERASE]: 0 },
  });
  assertEquals((await call()).status, 200);
  assertEquals(deletedUsers, [USER_ID]);
});

Deno.test("a failed withdrawal is logged by channel and status only", async () => {
  world({
    consent: [yes("marketing_email"), yes("marketing_sms")],
    authPhone: "+61412345678",
    klaviyoStatus: 429,
  });
  await call();
  const text = logged.join("\n");
  assert(text.includes("email 429"));
  assertFalse(text.toLowerCase().includes("tom"));
  assertFalse(text.includes("61412"));
  assertFalse(text.includes("pk_test"));
});

Deno.test("someone who only ever declined: no unsubscribe, but the profile Klaviyo may hold is erased", async () => {
  world({ consent: [no("marketing_email"), no("personalised_offers")] });
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals(paths(), [ERASE]);
  assertEquals(leadUpdates.length, 0);
});

Deno.test("never trusts a user id in the body", async () => {
  world({ consent: [yes("marketing_email")] });
  const res = await call({
    user_id: "someone-else",
    id: "someone-else",
    email: "victim@example.com",
    phone: "+61412345678",
  });
  assertEquals(res.status, 200);
  assertEquals(deletedUsers, [USER_ID]);
  assertEquals(attrsOf(klaviyoCalls[0]), { email: "tom@example.com" });
  assertFalse(JSON.stringify(klaviyoCalls).includes("victim"));
});

Deno.test("a database error before anything is sent leaves everything alone (500)", async () => {
  world({ consent: [yes("marketing_email")], consentReadStatus: 500 });
  const res = await call();
  assertEquals(res.status, 500);
  assertEquals(klaviyoCalls.length, 0);
  assertEquals(deletedUsers, []);
});

Deno.test("if the auth user cannot be deleted the answer is 500, and a retry is safe", async () => {
  const w = world({
    consent: [yes("marketing_email")],
    deleteUserStatus: 500,
  });
  const res = await call();
  assertEquals(res.status, 500);
  assertEquals(await res.text(), "Could not delete account");
  w.deleteUserStatus = 200;
  install(w);
  assertEquals((await call()).status, 200);
});

Deno.test("a lead row that cannot be updated is logged and does not block deletion", async () => {
  world({ consent: [yes("marketing_email")], leadUpdateStatus: 500 });
  const res = await call();
  assertEquals(res.status, 200);
  assertEquals(deletedUsers, [USER_ID]);
  assert(logged.join("\n").includes("could not scrub lead"));
});

Deno.test("no Klaviyo secrets: nothing to withdraw, the account is still deleted", async () => {
  world({ consent: [yes("marketing_email")] });
  Deno.env.delete("KLAVIYO_PRIVATE_KEY");
  try {
    const res = await call();
    assertEquals(res.status, 200);
    assertEquals(klaviyoCalls.length, 0);
    assertEquals(deletedUsers, [USER_ID]);
  } finally {
    Deno.env.set("KLAVIYO_PRIVATE_KEY", "pk_test_secret");
  }
});

Deno.test("answers never echo personal data and are not cached", async () => {
  world({ consent: [yes("marketing_email")] });
  const ok = await call({ phone: "+61412345678" });
  const text = JSON.stringify(await ok.json());
  assertFalse(text.includes("tom"));
  assertFalse(text.includes("61412"));
  assert(ok.headers.get("cache-control")?.includes("no-store"));

  world({ consent: [yes("marketing_email")], klaviyoStatus: 500 });
  const bad = await call();
  assertEquals(await bad.json(), { error: "marketing_withdrawal_failed" });
  assert(bad.headers.get("cache-control")?.includes("no-store"));
});
