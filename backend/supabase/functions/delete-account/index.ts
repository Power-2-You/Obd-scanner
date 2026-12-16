// Deletes the calling user's account and (via ON DELETE CASCADE) every vehicle
// and report backed up under it. Required for App Store account deletion.
//
// Deploy:  supabase functions deploy delete-account          (JWT required)
// The service-role key is provided to the function by Supabase and is never
// shipped in the app.
//
// REQUEST   POST, header  Authorization: Bearer <the signed-in user's token>
//           Optional JSON body  { "phone": "+61412345678" }  (E.164)
//             The phone is the number the app knows the person agreed to texts
//             on. It is used ONLY to withdraw SMS marketing consent, and only
//             when this account ever agreed to texts. It matters for people who
//             have account backup off: the server never stored their number.
//             Anything that is not a valid E.164 number is ignored, and so is
//             any other field. WHO is deleted always comes from the token,
//             never from the body.
//
// RESPONSES 200 {"deleted":true}   the account is gone.
//           401 "Unauthorized"     no or invalid token.   (405 for non-POST)
//           502 {"error":"marketing_withdrawal_failed"}
//                                  Klaviyo did not confirm the unsubscribe
//                                  (timeout, 429, 5xx ...). NOTHING WAS
//                                  DELETED. Safe to retry at once; the app
//                                  should say "couldn't finish, try again".
//           500 "Could not delete account"
//                                  a database / auth error. Safe to retry.
//
// ORDER (each step only runs if the one before it worked)
//   1. Read what this account agreed to (consent_log) and its stored phone.
//   2. Withdraw marketing consent at Klaviyo: email if it ever agreed to email,
//      each known phone if it ever agreed to texts. EVERY call is checked. If any
//      of them fails the function stops with 502, so the person is never left
//      subscribed with no record left to retry from (consent_log is deleted with
//      the account). Nothing personal is logged, only which channel and the
//      HTTP status.
//      A project with no Klaviyo secrets set has nothing to withdraw (sync-customer
//      cannot have subscribed anyone either), so this step is skipped there. If
//      the account agreed to texts but no phone is known, there is nothing that
//      could be withdrawn by number; step 4 still removes the profile.
//   3. Guest sign-up row (leads) for the same address, if email was withdrawn:
//      keep only "this address unsubscribed" (email, klaviyo_status,
//      unsubscribed_at) and null first_name and ip_hash. A failure here is
//      logged (code only) and does NOT block deletion.
//   4. Ask Klaviyo to erase the profile for the email (data-privacy deletion
//      job), when this account ever made a consent choice (that is when
//      sync-customer will have created one). BEST EFFORT: if it fails it is
//      logged without personal data and deletion carries on. It is asynchronous
//      and also erases whatever else Klaviyo holds for that email, for example
//      data from a Shopify integration.
//   5. Delete the auth user (cascades to everything under it).
//   Step 4 is skipped for an account whose email was never confirmed.
import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import {
  klaviyoConfig,
  requestProfileDeletion,
  unsubscribeEmail,
  unsubscribeSms,
} from "../_shared/klaviyo.ts";
import { cleanPhone, json, readJson } from "../_shared/http.ts";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  const authorization = req.headers.get("Authorization") ?? "";
  if (!authorization.toLowerCase().startsWith("bearer ")) {
    return new Response("Unauthorized", { status: 401 });
  }

  const url = Deno.env.get("SUPABASE_URL")!;
  // Identify the caller from THEIR token – never trust a user id in the body.
  const asUser = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authorization } },
  });
  const { data, error } = await asUser.auth.getUser();
  if (error || !data.user) {
    return new Response("Unauthorized", { status: 401 });
  }
  const userId = data.user.id;
  const address = data.user.email?.trim().toLowerCase();

  // Optional body. Missing, empty, malformed or oversized is simply "no phone".
  const body = await readJson(req);
  const bodyPhone = cleanPhone(body?.phone);

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const cannotDelete = () =>
    new Response("Could not delete account", { status: 500 });

  // 1. What did this account agree to?
  const consent = await admin.from("consent_log").select("kind, granted")
    .eq("user_id", userId);
  if (consent.error) {
    console.error("delete-account: could not read consent", consent.error.code);
    return cannotDelete();
  }
  const records = (consent.data ?? []) as { kind: string; granted: boolean }[];
  // Anyone who EVER said yes is withdrawn: repeating a withdrawal is harmless.
  const agreed = new Set(records.filter((r) => r.granted).map((r) => r.kind));
  const withdrawEmail = address !== undefined && agreed.has("marketing_email");

  const phones = new Set<string>();
  if (agreed.has("marketing_sms")) {
    const stored = await admin.from("customers").select("phone")
      .eq("user_id", userId).maybeSingle();
    if (stored.error) {
      console.error("delete-account: could not read phone", stored.error.code);
      return cannotDelete();
    }
    for (
      const p of [
        cleanPhone((stored.data as { phone?: unknown } | null)?.phone),
        bodyPhone,
      ]
    ) {
      if (p) phones.add(p);
    }
    if (phones.size === 0) {
      console.error("delete-account: text consent but no phone number known");
    }
  }

  const cfg = klaviyoConfig();
  // Withdrawing consent is always the safe side, so steps 2 and 3 run for
  // every account. Erasing the Klaviyo profile (step 4) also wipes data that
  // other sources (e.g. the web store) hold for that address, so it only
  // runs for an address the caller has proved is theirs.
  const addressConfirmed = Boolean(data.user.email_confirmed_at);
  if (cfg) {
    // 2. Withdraw, checking every answer.
    const failed: string[] = [];
    if (withdrawEmail) {
      const r = await unsubscribeEmail(cfg, address);
      if (!r.ok) failed.push(`email ${r.status}`);
    }
    for (const phone of phones) {
      const r = await unsubscribeSms(cfg, phone);
      if (!r.ok) failed.push(`sms ${r.status}`);
    }
    if (failed.length > 0) {
      console.error(
        "delete-account: marketing withdrawal failed:",
        failed.join(", "),
      );
      return json(502, { error: "marketing_withdrawal_failed" });
    }

    // 3. Guest sign-up for the same address: keep only the unsubscribe.
    if (withdrawEmail) {
      const lead = await admin.from("leads")
        .update({
          klaviyo_status: "unsubscribed",
          unsubscribed_at: new Date().toISOString(),
          first_name: null,
          ip_hash: null,
        })
        .eq("email", address);
      if (lead.error) {
        console.error("delete-account: could not scrub lead", lead.error.code);
      }
    }

    // 4. Erase the Klaviyo profile. Best effort; never blocks.
    if (address && addressConfirmed && records.length > 0) {
      const erased = await requestProfileDeletion(cfg, address);
      if (!erased.ok) {
        console.error(
          "delete-account: Klaviyo profile deletion was not accepted:",
          erased.status,
        );
      }
    }
  }

  // 5. The account itself.
  const { error: deleteError } = await admin.auth.admin.deleteUser(userId);
  if (deleteError) {
    console.error("deleteUser failed", deleteError.message);
    return cannotDelete();
  }

  return json(200, { deleted: true });
});
