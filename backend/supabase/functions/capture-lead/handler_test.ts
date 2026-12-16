// Run:  cd backend/supabase/functions/capture-lead && deno test --allow-env --allow-net=127.0.0.1 .
//
// Covers every branch that answers before the database is touched: origin,
// preflight, method, body, honeypot, email, consent and the unsubscribe token.
import { assertEquals } from "jsr:@std/assert@1.0.19";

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
Deno.env.set("ALLOWED_ORIGIN", "https://mygaragehero.com");
await import("./index.ts");

function post(body: unknown, headers: Record<string, string> = {}): Request {
  return new Request("https://example.test/capture-lead", {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

const good = {
  email: "tom@example.com",
  source: "shop",
  consent: true,
  consent_text_version: 1,
  website: "",
};

Deno.test("a browser from another origin is refused", async () => {
  const res = await handler(post(good, { Origin: "https://evil.example" }));
  assertEquals(res.status, 403);
  assertEquals(res.headers.get("Access-Control-Allow-Origin"), null);
});

Deno.test("preflight from the site origin is allowed, nothing else is", async () => {
  const ok = await handler(
    new Request("https://example.test/", {
      method: "OPTIONS",
      headers: { Origin: "https://mygaragehero.com" },
    }),
  );
  assertEquals(ok.status, 204);
  assertEquals(
    ok.headers.get("Access-Control-Allow-Origin"),
    "https://mygaragehero.com",
  );
  const no = await handler(
    new Request("https://example.test/", {
      method: "OPTIONS",
      headers: { Origin: "https://evil.example" },
    }),
  );
  assertEquals(no.status, 403);
});

Deno.test("only POST", async () => {
  const res = await handler(
    new Request("https://example.test/", { method: "GET" }),
  );
  assertEquals(res.status, 405);
});

Deno.test("junk bodies are rejected", async () => {
  for (const body of ["", "not json", "[1,2]", "x".repeat(5000)]) {
    assertEquals((await handler(post(body))).status, 400, body.slice(0, 10));
  }
});

Deno.test("a filled honeypot looks like success and does nothing", async () => {
  const res = await handler(post({ ...good, website: "http://spam.example" }));
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { ok: true });
});

Deno.test("bad emails are refused", async () => {
  for (const email of ["", "nope", "a@b", "a b@c.co", 42, null]) {
    const res = await handler(post({ ...good, email }));
    assertEquals(res.status, 400, String(email));
    assertEquals((await res.json()).error, "invalid_email");
  }
});

Deno.test("consent must be exactly true and carry a wording version", async () => {
  const cases = [
    { consent: false },
    { consent: "true" },
    { consent: undefined },
    { consent_text_version: undefined },
    { consent_text_version: 0 },
    { consent_text_version: 1.5 },
    { consent_text_version: "1" },
  ];
  for (const c of cases) {
    const res = await handler(post({ ...good, ...c }));
    assertEquals(res.status, 400, JSON.stringify(c));
    assertEquals((await res.json()).error, "consent_required");
  }
});

Deno.test("unsubscribe needs the token that was issued at sign-up", async () => {
  const res = await handler(
    post({
      action: "unsubscribe",
      email: "tom@example.com",
      token: "0".repeat(64),
    }),
  );
  assertEquals(res.status, 403);
  const missing = await handler(
    post({ action: "unsubscribe", email: "tom@example.com" }),
  );
  assertEquals(missing.status, 403);
});
