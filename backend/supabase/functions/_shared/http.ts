// Small helpers shared by the edge functions.

export function json(
  status: number,
  body: Record<string, unknown>,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      ...extraHeaders,
    },
  });
}

/** Reads a small JSON object body. Returns null if it is too big, not JSON, or not an object. */
export async function readJson(
  req: Request,
  maxBytes = 4096,
): Promise<Record<string, unknown> | null> {
  try {
    const text = await req.text();
    if (text.length > maxBytes) return null;
    const value = JSON.parse(text);
    return value !== null && typeof value === "object" && !Array.isArray(value)
      ? (value as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

export const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

/** A trimmed string of 1..max characters with no control characters, or undefined. */
export function cleanText(value: unknown, max: number): string | undefined {
  if (typeof value !== "string") return undefined;
  // deno-lint-ignore no-control-regex
  const t = value.replace(/[\u0000-\u001f\u007f]/g, " ").trim();
  if (t.length === 0) return undefined;
  return t.length > max ? t.slice(0, max).trim() : t;
}

/** E.164 only, e.g. +61412345678. */
export function cleanPhone(value: unknown): string | undefined {
  return typeof value === "string" && /^\+[1-9][0-9]{7,14}$/.test(value)
    ? value
    : undefined;
}

/** The account's phone number in E.164, only if Supabase Auth verified it. */
export function verifiedPhone(
  user: { phone?: string; phone_confirmed_at?: string },
): string | undefined {
  if (!user.phone_confirmed_at || !user.phone) return undefined;
  return cleanPhone(user.phone.startsWith("+") ? user.phone : `+${user.phone}`);
}
