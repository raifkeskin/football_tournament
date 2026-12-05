// Satın alma doğrulama: uygulama mağazadan ödeme aldıktan sonra çağırır.
// Girdi (POST, kullanıcı JWT'si):
//   { platform: "ios"|"android", productId, seasonId?, requestId?,
//     transactionId? (iOS), purchaseToken? (Android) }
// İşlem mağazaya sorulur; turnuva paketi sezona maç kredisi olarak, premium
// abonelik premium_subscriptions'a yazılır. Aynı işlem ikinci kez sayılmaz
// (aynı cevap döner). Uygulama işlemi ancak ok:true gelince "bitirir".
//
// Kapı: iap_tournament_enabled / iap_premium_enabled açık, ya da kullanıcı
// iap_preview_users listesinde, ya da admin.
// Yayın: supabase functions deploy iap-verify --project-ref qxdjebzszikeslobrozf

import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  admin, appleSubscription, appleTransaction, findProduct, googleAckSubscription,
  googleConsume, googleProduct, googleSubscriptionRaw, googleSubState,
  saveSubscription, setting,
} from "../_shared/iap_store.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ ok: false, error: "method" }, 405);

  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } },
  );
  const { data: u } = await userClient.auth.getUser();
  const uid = u?.user?.id;
  if (!uid) return json({ ok: false, error: "auth" }, 401);

  // deno-lint-ignore no-explicit-any
  let body: any;
  try {
    body = await req.json();
  } catch {
    return json({ ok: false, error: "body" }, 400);
  }
  const platform = body.platform;
  const productId = String(body.productId ?? "");
  if (platform !== "ios" && platform !== "android") {
    return json({ ok: false, error: "platform" }, 400);
  }

  const product = await findProduct(productId);
  if (!product) return json({ ok: false, error: "product" }, 400);

  // Kapı
  const gateKey = product.kind === "premium" ? "iap_premium_enabled" : "iap_tournament_enabled";
  const [gate, preview, isAdminRes] = await Promise.all([
    setting(gateKey),
    setting("iap_preview_users"),
    userClient.rpc("is_admin"),
  ]);
  const allowed = gate === true || (Array.isArray(preview) && preview.includes(uid)) ||
    isAdminRes.data === true;
  if (!allowed) return json({ ok: false, error: "closed" }, 403);

  try {
    if (product.kind === "part") {
      // Turnuva ödemesi (parça × adet): talebe ya da sezona işlenir.
      const requestId = body.requestId ? String(body.requestId) : "";
      const seasonId = body.seasonId ? String(body.seasonId) : "";
      if (!requestId && !seasonId) return json({ ok: false, error: "target" }, 400);
      if (requestId) {
        const { data: rq } = await admin.from("tournament_requests")
          .select("user_id").eq("id", requestId).maybeSingle();
        if (!rq || rq.user_id !== uid) return json({ ok: false, error: "not_owner" }, 403);
      } else {
        const { data: owns } = await userClient.rpc("owns_season", { p_season_id: seasonId });
        if (owns !== true) return json({ ok: false, error: "not_owner" }, 403);
      }
      let row: Record<string, unknown>;
      let qty = 1;
      if (platform === "ios") {
        const tx = await appleTransaction(String(body.transactionId ?? ""));
        if (tx.productId !== productId) return json({ ok: false, error: "product_mismatch" }, 400);
        if (tx.revocationDate) return json({ ok: false, error: "refunded" }, 409);
        if (tx.appAccountToken && tx.appAccountToken.toLowerCase() !== uid) {
          return json({ ok: false, error: "other_user" }, 403);
        }
        qty = Math.max(1, Number(tx.quantity ?? 1));
        row = {
          transaction_id: tx.transactionId,
          original_transaction_id: tx.originalTransactionId,
          price_micros: tx.price != null ? tx.price * 1000 : null,
          currency: tx.currency ?? null,
          environment: tx.environment ?? null,
          purchased_at: tx.purchaseDate ? new Date(tx.purchaseDate).toISOString() : null,
          raw: tx,
        };
      } else {
        const token = String(body.purchaseToken ?? "");
        const p = await googleProduct(productId, token);
        if (p.purchaseState !== 0) return json({ ok: false, error: "not_purchased" }, 409);
        if (p.obfuscatedExternalAccountId && p.obfuscatedExternalAccountId !== uid) {
          return json({ ok: false, error: "other_user" }, 403);
        }
        qty = Math.max(1, Number(p.quantity ?? 1));
        row = {
          transaction_id: String(p.orderId ?? token),
          original_transaction_id: token,
          environment: p.purchaseType === 0 ? "Sandbox" : "Production",
          purchased_at: p.purchaseTimeMillis
            ? new Date(Number(p.purchaseTimeMillis)).toISOString() : null,
          raw: p,
        };
      }
      const { data: existing } = await admin.from("iap_purchases")
        .select("request_id, season_id").eq("platform", platform)
        .eq("transaction_id", row.transaction_id as string).maybeSingle();
      if (!existing) {
        const { error } = await admin.from("iap_purchases").insert({
          ...row,
          user_id: uid,
          platform,
          kind: "tournament",
          product_id: productId,
          request_id: requestId || null,
          season_id: requestId ? null : seasonId,
          quantity: qty,
          amount_try: product.unit * qty,
        });
        if (error && error.code !== "23505") throw new Error(`db_${error.code}`);
      }
      if (platform === "android") {
        try {
          await googleConsume(productId, String(body.purchaseToken));
        } catch (_) { /* zaten tüketilmiş olabilir */ }
      }
      const rid = (existing?.request_id as string | null) ?? (requestId || null);
      const sid = (existing?.season_id as string | null) ?? (seasonId || null);
      if (rid) {
        const { data: res, error } = await admin.rpc("iap_apply_request_payment", { p_request: rid });
        if (error) throw new Error(`apply_${error.code}`);
        return json({ ok: true, kind: "part", quantity: qty, amount: product.unit * qty, result: res });
      }
      const { error } = await admin.rpc("iap_apply_season_payment", { p_season: sid });
      if (error) throw new Error(`apply_${error.code}`);
      const { data: billing } = await userClient.rpc("season_billing", { p_season: sid });
      return json({ ok: true, kind: "part", quantity: qty, amount: product.unit * qty, billing });
    }

    if (product.kind === "tournament") {
      const seasonId = String(body.seasonId ?? "");
      if (!seasonId) return json({ ok: false, error: "season" }, 400);
      const { data: owns } = await userClient.rpc("owns_season", { p_season_id: seasonId });
      if (owns !== true) return json({ ok: false, error: "not_owner" }, 403);

      let row: Record<string, unknown>;
      if (platform === "ios") {
        const tx = await appleTransaction(String(body.transactionId ?? ""));
        if (tx.productId !== productId) return json({ ok: false, error: "product_mismatch" }, 400);
        if (tx.revocationDate) return json({ ok: false, error: "refunded" }, 409);
        if (tx.appAccountToken && tx.appAccountToken.toLowerCase() !== uid) {
          return json({ ok: false, error: "other_user" }, 403);
        }
        row = {
          transaction_id: tx.transactionId,
          original_transaction_id: tx.originalTransactionId,
          price_micros: tx.price != null ? tx.price * 1000 : null,
          currency: tx.currency ?? null,
          environment: tx.environment ?? null,
          purchased_at: tx.purchaseDate ? new Date(tx.purchaseDate).toISOString() : null,
          raw: tx,
        };
      } else {
        const token = String(body.purchaseToken ?? "");
        const p = await googleProduct(productId, token);
        if (p.purchaseState !== 0) return json({ ok: false, error: "not_purchased" }, 409);
        if (p.obfuscatedExternalAccountId && p.obfuscatedExternalAccountId !== uid) {
          return json({ ok: false, error: "other_user" }, 403);
        }
        row = {
          transaction_id: String(p.orderId ?? token),
          original_transaction_id: token,
          environment: p.purchaseType === 0 ? "Sandbox" : "Production",
          purchased_at: p.purchaseTimeMillis
            ? new Date(Number(p.purchaseTimeMillis)).toISOString() : null,
          raw: p,
        };
      }

      // Bir kez say: varsa mevcut kayıt geçerli (başka sezona taşınmaz).
      const { data: existing } = await admin.from("iap_purchases")
        .select("season_id").eq("platform", platform)
        .eq("transaction_id", row.transaction_id as string).maybeSingle();
      if (!existing) {
        const { error } = await admin.from("iap_purchases").insert({
          ...row,
          user_id: uid,
          platform,
          kind: "tournament",
          product_id: productId,
          season_id: seasonId,
          matches: product.matches,
        });
        if (error && error.code !== "23505") throw new Error(`db_${error.code}`);
      }
      if (platform === "android") {
        // Kayıttan sonra tüket: paket tekrar alınabilir. Hata kaydı bozmaz.
        try {
          await googleConsume(productId, String(body.purchaseToken));
        } catch (_) { /* zaten tüketilmiş olabilir */ }
      }
      const { data: billing } = await userClient.rpc("season_billing", {
        p_season: existing?.season_id ?? seasonId,
      });
      return json({ ok: true, kind: "tournament", billing });
    }

    // Premium abonelik
    if (platform === "ios") {
      const tx = await appleTransaction(String(body.transactionId ?? ""));
      if (tx.appAccountToken && tx.appAccountToken.toLowerCase() !== uid) {
        return json({ ok: false, error: "other_user" }, 403);
      }
      const s = await appleSubscription(tx.originalTransactionId);
      if (!s) return json({ ok: false, error: "no_subscription" }, 409);
      await saveSubscription("ios", tx.originalTransactionId, uid, s);
      return json({ ok: true, kind: "premium", status: s.status, expiresAt: s.expiresAt });
    }
    const token = String(body.purchaseToken ?? "");
    const raw = await googleSubscriptionRaw(token);
    const ext = raw.externalAccountIdentifiers?.obfuscatedExternalAccountId;
    if (ext && ext !== uid) return json({ ok: false, error: "other_user" }, 403);
    const s = googleSubState(raw);
    await saveSubscription("android", token, uid, s);
    if (raw.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING" && s.productId) {
      try {
        await googleAckSubscription(s.productId, token);
      } catch (_) { /* sonraki doğrulamada tekrar denenir */ }
    }
    return json({ ok: true, kind: "premium", status: s.status, expiresAt: s.expiresAt });
  } catch (e) {
    const msg = String((e as Error).message ?? e);
    console.error("iap-verify", msg);
    // Mağaza ayarı yoksa / geçici hata: uygulama işlemi bitirmez, sonra yeniler.
    return json({ ok: false, error: msg }, 502);
  }
});
