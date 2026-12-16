// Run:  cd backend/supabase/functions/capture-lead && deno test --allow-env --allow-net=127.0.0.1 .
//
// The per-address cooldown: one address can make this function call Klaviyo at
// most once per 24 hours. Drives the real handler with a stand-in for fetch that
// answers the Supabase (PostgREST) and Klaviyo requests it makes.
import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1.0.19";

let handler!: (req: Request) => Response | Promise<Response>;
Object.defineProperty(Deno, "serve", {
  configurable: true,
  value: (h: typeof handler) => {
    handler = h;
    return {};
  },
});

Deno.env.set("IP_HASH_SALT", "test-salt");
Deno.env.set("SUPABASE_URL", "http://127.0.0.1:1");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-role-test");
Deno.env.set("KLAVIYO_PRIVATE_KEY", "pk_test");
Deno.env.set("KLAVIYO_LIST_ID", "LIST");
Deno.env.delete("ALLOWED_ORIGIN");
await import("./index.ts");

interface World {
  /** The existing row for tom@example.com, or null for a new address. */
  existing: { id: number; klaviyo_status: string } | null;
  /** Is the 24-hour slot taken? (What the atomic claim answers.) */
  coolingDown: boolean;
  /** Recent sign-ups from this address, for the per-IP limit. */
  recentFromIp: number;
  klaviyoStatus: number;
}

interface Write {
  method: string;
  search: string;
  // deno-lint-ignore no-explicit-any
  body: any;
}

const klaviyoPaths: string[] = [];
const klaviyoRequests: {
  method: string;
  path: string;
  search: string;
  body: string | null;
}[] = [];
const writes: Write[] = [];

function install(w: World) {
  klaviyoPaths.length = 0;
  klaviyoRequests.length = 0;
  writes.length = 0;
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
        klaviyoPaths.push(`${req.method} ${path}`);
        klaviyoRequests.push({
          method: req.method,
          path,
          search: decodeURIComponent(url.search),
          body: req.method === "GET" ? null : await req.text(),
        });
        if (req.method === "GET" && path === "/profiles/") {
          return json({ data: [{ type: "profile", id: "PROFILE1" }] });
        }
        return new Response("{}", { status: w.klaviyoStatus });
      }
      if (url.pathname !== "/rest/v1/leads") {
        return json(
          { message: `unexpected ${req.method} ${url.pathname}` },
          500,
        );
      }
      if (req.method === "HEAD") {
        return new Response(null, {
          status: 200,
          headers: { "content-range": `*/${w.recentFromIp}` },
        });
      }
      if (req.method === "GET") return json(w.existing ? [w.existing] : []);
      const text = await req.text();
      writes.push({
        method: req.method,
        search: decodeURIComponent(url.search),
        body: text ? JSON.parse(text) : null,
      });
      if (
        req.method === "PATCH" && url.search.includes("last_klaviyo_attempt_at")
      ) {
        // The atomic claim: it returns the row only when the slot was free.
        return json(w.coolingDown ? [] : [{ id: w.existing?.id }]);
      }
      return req.method === "POST"
        ? new Response(null, { status: 201 })
        : new Response(null, { status: 204 });
    }) as typeof fetch;
}

function world(over: Partial<World> = {}): World {
  const w: World = {
    existing: null,
    coolingDown: false,
    recentFromIp: 0,
    klaviyoStatus: 202,
    ...over,
  };
  install(w);
  return w;
}

const good = {
  email: "Tom@Example.com",
  first_name: "Tom",
  source: "shop",
  consent: true,
  consent_text_version: 1,
  website: "",
};

function post(body: unknown = good): Promise<Response> | Response {
  return handler(
    new Request("https://example.test/capture-lead", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
    }),
  );
}

Deno.test("a new address is saved with the attempt time, sent to Klaviyo once, and marked subscribed", async () => {
  world();
  const res = await post();
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, true);
  assertEquals(body.status, "subscribed");
  assertEquals(typeof body.token, "string");
  assertEquals(klaviyoPaths, [
    "POST /profile-import/",
    "POST /profile-subscription-bulk-create-jobs/",
  ]);
  const insert = writes.find((x) => x.method === "POST")!;
  assertEquals(insert.body.email, "tom@example.com");
  assertEquals(typeof insert.body.last_klaviyo_attempt_at, "string");
  assertEquals(writes.at(-1)!.body, { klaviyo_status: "subscribed" });
});

Deno.test("an address inside its cooldown gets the same answer and never reaches Klaviyo", async () => {
  world();
  const fresh = await (await post()).json();

  world({
    existing: { id: 9, klaviyo_status: "unsubscribed" },
    coolingDown: true,
  });
  const res = await post();
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(Object.keys(body).sort(), Object.keys(fresh).sort());
  assertEquals(body, fresh, "indistinguishable from a first sign-up");
  assertEquals(klaviyoPaths, []);
  // Only "last seen" moves: the consent record and status are untouched.
  const patches = writes.filter((x) => x.method === "PATCH");
  const lastBody = patches.at(-1)!.body;
  assertEquals(Object.keys(lastBody).sort(), ["ip_hash", "last_seen_at"]);
});

Deno.test("the cooldown is claimed atomically for a 24 hour window", async () => {
  world({ existing: { id: 9, klaviyo_status: "unsubscribed" } });
  const before = Date.now();
  await post();
  const claim = writes.find((x) => x.method === "PATCH")!;
  assert(claim.search.includes("or=(last_klaviyo_attempt_at.is.null,"));
  const cutoff =
    /last_klaviyo_attempt_at\.lt\.([^)]+)\)/.exec(claim.search)![1];
  const age = before - Date.parse(cutoff);
  assert(
    Math.abs(age - 24 * 60 * 60 * 1000) < 60_000,
    `cutoff should be 24h ago, was ${age}ms`,
  );
  assertEquals(claim.body.klaviyo_status, "pending");
  assertEquals(claim.body.unsubscribed_at, null);
  assertEquals(typeof claim.body.last_klaviyo_attempt_at, "string");
  assertEquals(klaviyoPaths.length, 2, "outside the cooldown it goes through");
});

Deno.test("an address that is already subscribed is not sent again", async () => {
  world({ existing: { id: 3, klaviyo_status: "subscribed" } });
  const res = await post();
  assertEquals(await res.json(), { ok: true, status: "already_subscribed" });
  assertEquals(klaviyoPaths, []);
});

Deno.test("when Klaviyo fails the cooldown is cleared so the person can try again", async () => {
  world({ klaviyoStatus: 500 });
  const res = await post();
  assertEquals(res.status, 502);
  assertEquals((await res.json()).error, "upstream");
  assertEquals(writes.at(-1)!.body, {
    klaviyo_status: "failed",
    last_klaviyo_attempt_at: null,
  });
});

Deno.test("the cooldown response carries no hint that the address was known", async () => {
  world({
    existing: { id: 9, klaviyo_status: "unsubscribed" },
    coolingDown: true,
  });
  const text = JSON.stringify(await (await post()).json());
  assertFalse(text.includes("cooldown"));
  assertFalse(text.includes("rate"));
  assertFalse(text.includes("tom@"));
});

Deno.test("the per-IP limit still applies first", async () => {
  world({ recentFromIp: 5 });
  const res = await post();
  assertEquals(res.status, 429);
  assertEquals(klaviyoPaths, []);
});

Deno.test("a guest unsubscribe only takes the address off the app's list, never its consent everywhere", async () => {
  // The token proves only that the caller submitted the address, not that they
  // own it. So it may undo what this sign-up did (list membership) but must
  // never withdraw the profile's email consent, which would also stop mail the
  // person agreed to elsewhere (for example at the web store).
  world();
  const { token } = await (await post()).json();
  world({ existing: { id: 1, klaviyo_status: "subscribed" } });
  const res = await post({
    action: "unsubscribe",
    email: "tom@example.com",
    token,
  });
  assertEquals(res.status, 200);
  assertFalse(
    klaviyoPaths.some((p) => p.includes("profile-subscription-bulk-delete")),
    klaviyoPaths.join(", "),
  );
  const lookup = klaviyoRequests.find((r) => r.method === "GET")!;
  assertEquals(lookup.path, "/profiles/");
  assertEquals(lookup.search, '?filter=equals(email,"tom@example.com")');
  const removal = klaviyoRequests.find((r) => r.method === "DELETE")!;
  assertEquals(removal.path, "/lists/LIST/relationships/profiles/");
  assertEquals(JSON.parse(removal.body!), {
    data: [{ type: "profile", id: "PROFILE1" }],
  });
});
