// Run:  cd backend/supabase/functions && deno test --allow-env _shared
import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1.0.19";
import {
  importProfile,
  KLAVIYO_REVISION,
  removeFromList,
  requestProfileDeletion,
  subscribeEmail,
  subscribeSms,
  unsubscribeEmail,
  unsubscribeSms,
} from "./klaviyo.ts";

const cfg = { apiKey: "pk_test_secret", listId: "LIST123" };

interface Call {
  url: string;
  headers: Record<string, string>;
  // deno-lint-ignore no-explicit-any
  body: any;
}

async function capture(
  run: () => Promise<unknown>,
  status = 202,
): Promise<Call> {
  const original = globalThis.fetch;
  let call: Call | undefined;
  globalThis.fetch = ((input: Request | URL | string, init?: RequestInit) => {
    call = {
      url: String(input),
      headers: Object.fromEntries(new Headers(init?.headers).entries()),
      body: JSON.parse(String(init?.body)),
    };
    return Promise.resolve(new Response("{}", { status }));
  }) as typeof fetch;
  try {
    await run();
  } finally {
    globalThis.fetch = original;
  }
  assert(call, "no request was made");
  return call;
}

Deno.test("every call pins the API revision and authenticates with the private key", async () => {
  const call = await capture(() => subscribeEmail(cfg, "a@b.co"));
  assertEquals(call.headers["revision"], KLAVIYO_REVISION);
  assertEquals(call.headers["authorization"], "Klaviyo-API-Key pk_test_secret");
  assertEquals(
    call.url,
    "https://a.klaviyo.com/api/profile-subscription-bulk-create-jobs/",
  );
});

Deno.test("profile import carries the properties and only the phone it is given", async () => {
  const withPhone = await capture(
    () =>
      importProfile(cfg, {
        email: "a@b.co",
        firstName: "Tom",
        phone: "+61412345678",
        properties: { state: "QLD" },
      }),
    200,
  );
  assertEquals(withPhone.url, "https://a.klaviyo.com/api/profile-import/");
  assertEquals(withPhone.body.data.attributes.phone_number, "+61412345678");
  assertEquals(withPhone.body.data.attributes.properties, { state: "QLD" });
  const without = await capture(
    () => importProfile(cfg, { email: "a@b.co", properties: {} }),
    200,
  );
  assertFalse("phone_number" in without.body.data.attributes);
  assertFalse("first_name" in without.body.data.attributes);
});

Deno.test("email subscribe: marketing consent on the list, tagged with the source, never a historical import", async () => {
  const call = await capture(() => subscribeEmail(cfg, "a@b.co"));
  const attrs = call.body.data.attributes;
  assertEquals(attrs.custom_source, "Garage Hero IQ app");
  assertEquals(
    attrs.profiles.data[0].attributes.subscriptions.email.marketing.consent,
    "SUBSCRIBED",
  );
  // consented_at / historical_import would skip double opt-in.
  assertFalse(JSON.stringify(call.body).includes("consented_at"));
  assertFalse(JSON.stringify(call.body).includes("historical_import"));
  assertEquals(call.body.data.relationships.list.data, {
    type: "list",
    id: "LIST123",
  });
});

Deno.test("sms subscribe needs the phone and subscribes the sms channel", async () => {
  const call = await capture(() => subscribeSms(cfg, "a@b.co", "+61412345678"));
  const p = call.body.data.attributes.profiles.data[0].attributes;
  assertEquals(p.phone_number, "+61412345678");
  assertEquals(p.subscriptions.sms.marketing.consent, "SUBSCRIBED");
  assertFalse("email" in (p.subscriptions ?? {}));
});

Deno.test("unsubscribe identifies the channel by the identifier it is given", async () => {
  const email = await capture(() => unsubscribeEmail(cfg, "a@b.co"));
  assertEquals(
    email.url,
    "https://a.klaviyo.com/api/profile-subscription-bulk-delete-jobs/",
  );
  assertEquals(email.body.data.attributes.profiles.data[0].attributes, {
    email: "a@b.co",
  });
  const sms = await capture(() => unsubscribeSms(cfg, "+61412345678"));
  assertEquals(sms.body.data.attributes.profiles.data[0].attributes, {
    phone_number: "+61412345678",
  });
});

Deno.test("a failure is reported as a status, never thrown, and the key is not in it", async () => {
  const original = globalThis.fetch;
  globalThis.fetch =
    (() => Promise.reject(new Error("boom pk_test_secret"))) as typeof fetch;
  try {
    const r = await subscribeEmail(cfg, "a@b.co");
    assertEquals(r, { ok: false, status: 0 });
  } finally {
    globalThis.fetch = original;
  }
  const bad = await capture(() => subscribeEmail(cfg, "a@b.co"), 429);
  assert(bad);
});

Deno.test("non-2xx answers and network errors are both { ok: false }, for withdrawals too", async () => {
  const original = globalThis.fetch;
  try {
    for (const status of [400, 401, 429, 500, 503]) {
      globalThis.fetch = (() =>
        Promise.resolve(new Response("{}", { status }))) as typeof fetch;
      assertEquals(await unsubscribeEmail(cfg, "a@b.co"), {
        ok: false,
        status,
      });
      assertEquals(await unsubscribeSms(cfg, "+61412345678"), {
        ok: false,
        status,
      });
      assertEquals(await requestProfileDeletion(cfg, "a@b.co"), {
        ok: false,
        status,
      });
    }
    globalThis.fetch = (() =>
      Promise.reject(
        new DOMException("timed out", "TimeoutError"),
      )) as typeof fetch;
    assertEquals(await unsubscribeEmail(cfg, "a@b.co"), {
      ok: false,
      status: 0,
    });
    globalThis.fetch = (() =>
      Promise.resolve(new Response("{}", { status: 202 }))) as typeof fetch;
    assertEquals(await unsubscribeEmail(cfg, "a@b.co"), {
      ok: true,
      status: 202,
    });
  } finally {
    globalThis.fetch = original;
  }
});

Deno.test("profile deletion request: one identifier (the email), pinned revision, data-privacy job", async () => {
  const call = await capture(() => requestProfileDeletion(cfg, "a@b.co"));
  assertEquals(call.headers["revision"], KLAVIYO_REVISION);
  assertEquals(
    call.url,
    "https://a.klaviyo.com/api/data-privacy-deletion-jobs/",
  );
  assertEquals(call.body, {
    data: {
      type: "data-privacy-deletion-job",
      attributes: {
        profile: { data: { type: "profile", attributes: { email: "a@b.co" } } },
      },
    },
  });
});

Deno.test("removeFromList: an address with no profile needs no removal", async () => {
  const original = globalThis.fetch;
  const methods: string[] = [];
  globalThis.fetch = ((input: Request | URL | string, init?: RequestInit) => {
    methods.push(`${init?.method ?? "GET"} ${new URL(String(input)).pathname}`);
    return Promise.resolve(new Response('{"data":[]}', { status: 200 }));
  }) as typeof fetch;
  try {
    const r = await removeFromList(cfg, "nobody@example.com");
    assert(r.ok);
    assertEquals(methods, ["GET /api/profiles/"]);
  } finally {
    globalThis.fetch = original;
  }
});

Deno.test("removeFromList: a failed lookup or a network error is a failure, never a silent success", async () => {
  const original = globalThis.fetch;
  try {
    globalThis.fetch = (() =>
      Promise.resolve(new Response("{}", { status: 429 }))) as typeof fetch;
    assertEquals(await removeFromList(cfg, "a@example.com"), {
      ok: false,
      status: 429,
    });
    globalThis.fetch = (() =>
      Promise.reject(new TypeError("down"))) as typeof fetch;
    assertEquals(await removeFromList(cfg, "a@example.com"), {
      ok: false,
      status: 0,
    });
  } finally {
    globalThis.fetch = original;
  }
});
