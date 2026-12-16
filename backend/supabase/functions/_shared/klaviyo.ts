// Klaviyo client shared by sync-customer, capture-lead and delete-account.
//
// * The private API key and list id come from the function environment
//   (KLAVIYO_PRIVATE_KEY, KLAVIYO_LIST_ID). They are never hard-coded and never
//   logged.
// * The API revision is pinned. Bump it deliberately, after reading Klaviyo's
//   changelog, not by accident.
// * Responses are never read or logged: they can echo the profile.
// * Every call has a timeout and reports only { ok, status }. `ok` is true for
//   2xx only: a non-2xx answer (429, 5xx, 4xx) and a timeout / network error
//   (status 0) are BOTH { ok: false }. Callers must check it; nothing throws.

export const KLAVIYO_REVISION = "2025-10-15";
export const CUSTOM_SOURCE = "Garage Hero IQ app";

const BASE = "https://a.klaviyo.com/api";
const TIMEOUT_MS = 10_000;

export interface KlaviyoConfig {
  apiKey: string;
  listId: string;
}

export interface KlaviyoResult {
  ok: boolean;
  /** HTTP status, or 0 when the request never got an answer. */
  status: number;
}

export function klaviyoConfig(): KlaviyoConfig | null {
  const apiKey = Deno.env.get("KLAVIYO_PRIVATE_KEY");
  const listId = Deno.env.get("KLAVIYO_LIST_ID");
  return apiKey && listId ? { apiKey, listId } : null;
}

async function post(
  cfg: KlaviyoConfig,
  path: string,
  body: unknown,
): Promise<KlaviyoResult> {
  try {
    const res = await fetch(`${BASE}${path}`, {
      method: "POST",
      headers: {
        Authorization: `Klaviyo-API-Key ${cfg.apiKey}`,
        revision: KLAVIYO_REVISION,
        accept: "application/vnd.api+json",
        "content-type": "application/vnd.api+json",
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    await res.body?.cancel();
    return { ok: res.ok, status: res.status };
  } catch {
    return { ok: false, status: 0 };
  }
}

function listRelationship(cfg: KlaviyoConfig) {
  return { list: { data: { type: "list", id: cfg.listId } } };
}

export interface ProfileInput {
  email: string;
  firstName?: string;
  /** E.164. Only pass it when text messages were agreed to. */
  phone?: string;
  properties: Record<string, unknown>;
}

/** Creates or updates the profile (POST /api/profile-import/). Idempotent. */
export function importProfile(
  cfg: KlaviyoConfig,
  p: ProfileInput,
): Promise<KlaviyoResult> {
  return post(cfg, "/profile-import/", {
    data: {
      type: "profile",
      attributes: {
        email: p.email,
        ...(p.firstName ? { first_name: p.firstName } : {}),
        ...(p.phone ? { phone_number: p.phone } : {}),
        properties: p.properties,
      },
    },
  });
}

/**
 * Subscribes to email marketing on the list. consented_at is deliberately NOT
 * sent: Klaviyo only accepts it for historical imports, which skip double
 * opt-in. The moment of consent is kept in consent_log / leads and written to
 * the profile as a property instead.
 */
export function subscribeEmail(
  cfg: KlaviyoConfig,
  email: string,
): Promise<KlaviyoResult> {
  return post(cfg, "/profile-subscription-bulk-create-jobs/", {
    data: {
      type: "profile-subscription-bulk-create-job",
      attributes: {
        custom_source: CUSTOM_SOURCE,
        profiles: {
          data: [{
            type: "profile",
            attributes: {
              email,
              subscriptions: {
                email: { marketing: { consent: "SUBSCRIBED" } },
              },
            },
          }],
        },
      },
      relationships: listRelationship(cfg),
    },
  });
}

/** Subscribes the phone number to SMS marketing. */
export function subscribeSms(
  cfg: KlaviyoConfig,
  email: string,
  phone: string,
): Promise<KlaviyoResult> {
  return post(cfg, "/profile-subscription-bulk-create-jobs/", {
    data: {
      type: "profile-subscription-bulk-create-job",
      attributes: {
        custom_source: CUSTOM_SOURCE,
        profiles: {
          data: [{
            type: "profile",
            attributes: {
              email,
              phone_number: phone,
              subscriptions: {
                sms: { marketing: { consent: "SUBSCRIBED" } },
              },
            },
          }],
        },
      },
      relationships: listRelationship(cfg),
    },
  });
}

function unsubscribe(
  cfg: KlaviyoConfig,
  identity: { email: string } | { phone_number: string },
): Promise<KlaviyoResult> {
  return post(cfg, "/profile-subscription-bulk-delete-jobs/", {
    data: {
      type: "profile-subscription-bulk-delete-job",
      attributes: {
        profiles: { data: [{ type: "profile", attributes: identity }] },
      },
      relationships: listRelationship(cfg),
    },
  });
}

/** Withdraws email marketing consent. */
export function unsubscribeEmail(
  cfg: KlaviyoConfig,
  email: string,
): Promise<KlaviyoResult> {
  return unsubscribe(cfg, { email });
}

/** Withdraws SMS marketing consent. */
export function unsubscribeSms(
  cfg: KlaviyoConfig,
  phone: string,
): Promise<KlaviyoResult> {
  return unsubscribe(cfg, { phone_number: phone });
}

/**
 * Takes the profile with this email off the app's list (Klaviyo "Remove
 * profiles from list"). Unlike [unsubscribeEmail] this does NOT change the
 * profile's email consent, so mail the person agreed to elsewhere (for example
 * at the web store) is unaffected. Used where the caller has not proved they
 * own the address. { ok: true } when the address has no profile at all.
 */
export async function removeFromList(
  cfg: KlaviyoConfig,
  email: string,
): Promise<KlaviyoResult> {
  const headers = {
    Authorization: `Klaviyo-API-Key ${cfg.apiKey}`,
    revision: KLAVIYO_REVISION,
    accept: "application/vnd.api+json",
  };
  try {
    const filter = encodeURIComponent(`equals(email,${JSON.stringify(email)})`);
    const found = await fetch(
      `${BASE}/profiles/?filter=${filter}`,
      { headers, signal: AbortSignal.timeout(TIMEOUT_MS) },
    );
    if (!found.ok) {
      await found.body?.cancel();
      return { ok: false, status: found.status };
    }
    // Only the ids are read; nothing from the response is logged.
    const ids = ((await found.json())?.data ?? [])
      .map((p: { id?: unknown }) => p?.id)
      .filter((id: unknown): id is string => typeof id === "string");
    if (ids.length === 0) return { ok: true, status: found.status };
    const res = await fetch(
      `${BASE}/lists/${encodeURIComponent(cfg.listId)}/relationships/profiles/`,
      {
        method: "DELETE",
        headers: { ...headers, "content-type": "application/vnd.api+json" },
        body: JSON.stringify({
          data: ids.map((id: string) => ({ type: "profile", id })),
        }),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      },
    );
    await res.body?.cancel();
    return { ok: res.ok, status: res.status };
  } catch {
    return { ok: false, status: 0 };
  }
}

/**
 * Asks Klaviyo to erase the profile with this email (Klaviyo's "Request
 * profile deletion", POST /api/data-privacy-deletion-jobs/). Klaviyo accepts
 * exactly ONE identifier per request. It runs asynchronously, so { ok: true }
 * means "accepted", not "already gone". Needs the data-privacy:write scope on
 * the private key. Klaviyo decides what it must keep (for example a suppression
 * record); see its help-centre page on GDPR/CCPA deletion requests.
 */
export function requestProfileDeletion(
  cfg: KlaviyoConfig,
  email: string,
): Promise<KlaviyoResult> {
  return post(cfg, "/data-privacy-deletion-jobs/", {
    data: {
      type: "data-privacy-deletion-job",
      attributes: {
        profile: { data: { type: "profile", attributes: { email } } },
      },
    },
  });
}
