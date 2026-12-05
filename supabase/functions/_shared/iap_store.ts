// Uygulama içi satın alma: Apple App Store Server API + Google Play
// Developer API istemcisi ve kayıt yazımı (iap-verify ve iap-notify ortak).
//
// Güven ilkesi: istemciden ya da bildirimden gelen yalnız KİMLİKTİR
// (transactionId / purchaseToken); işlemin gerçekliği, ürünü, iadesi ve
// süresi her seferinde mağazanın kendisine sorulur. Kayıtları yalnız service
// role yazar; aynı mağaza işlemi unique (platform, transaction_id) ile bir
// kez sayılır.
//
// Gizli ayarlar (mağaza hesapları açılınca girilir):
//   APPLE_IAP_ISSUER_ID, APPLE_IAP_KEY_ID, APPLE_IAP_PRIVATE_KEY (.p8 içeriği)
//   GOOGLE_PLAY_SA_JSON (servis hesabı JSON'u; Play Console'da "finansal
//   verileri görüntüleme, siparişleri ve abonelikleri yönetme" izni)

import { createClient, SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { importPKCS8, SignJWT, decodeJwt } from "npm:jose@5";

export const BUNDLE_ID = "com.ligmasasi.app";
export const PACKAGE_NAME = "com.ligmasasi.app";

export const admin: SupabaseClient = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// deno-lint-ignore no-explicit-any
type Json = any;

export type Product =
  | { kind: "tournament"; id: string; matches: number }
  | { kind: "part"; id: string; unit: number }
  | { kind: "premium"; id: string; period: string };

/** app_settings.iap_products içinden ürün (yoksa null). */
export async function findProduct(id: string): Promise<Product | null> {
  const { data } = await admin.from("app_settings").select("value")
    .eq("key", "iap_products").maybeSingle();
  const v = data?.value ?? {};
  // Turnuva ödeme parçası: parca_<tutar> (tournament_pricing: adım + üst sınır)
  const { data: pr } = await admin.from("app_settings").select("value")
    .eq("key", "tournament_pricing").maybeSingle();
  const cfg = pr?.value ?? {};
  const prefix = String(cfg.part_prefix ?? "parca_");
  if (id.startsWith(prefix)) {
    const unit = Number(id.slice(prefix.length));
    const step = Number(cfg.part_step ?? 100);
    const max = Number(cfg.part_max ?? 11000);
    if (Number.isInteger(unit) && unit > 0 && unit % step === 0 && unit <= max) {
      return { kind: "part", id, unit };
    }
    return null;
  }
  const t = (v.tournament ?? []).find((p: Json) => p.id === id);
  if (t && Number(t.matches) > 0) {
    return { kind: "tournament", id, matches: Number(t.matches) };
  }
  const p = (v.premium ?? []).find((p: Json) => p.id === id);
  if (p) return { kind: "premium", id, period: String(p.period ?? "") };
  return null;
}

export async function setting(key: string): Promise<Json> {
  const { data } = await admin.from("app_settings").select("value")
    .eq("key", key).maybeSingle();
  return data?.value;
}

// ─────────────────────────── Apple ───────────────────────────

const APPLE_PROD = "https://api.storekit.itunes.apple.com";
const APPLE_SANDBOX = "https://api.storekit-sandbox.itunes.apple.com";

let appleToken: { jwt: string; exp: number } | null = null;

async function appleJwt(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (appleToken && appleToken.exp - 60 > now) return appleToken.jwt;
  const keyId = Deno.env.get("APPLE_IAP_KEY_ID");
  const issuer = Deno.env.get("APPLE_IAP_ISSUER_ID");
  const pem = Deno.env.get("APPLE_IAP_PRIVATE_KEY");
  if (!keyId || !issuer || !pem) throw new Error("apple_not_configured");
  const key = await importPKCS8(pem.replace(/\\n/g, "\n"), "ES256");
  const exp = now + 30 * 60;
  const jwt = await new SignJWT({ bid: BUNDLE_ID })
    .setProtectedHeader({ alg: "ES256", kid: keyId, typ: "JWT" })
    .setIssuer(issuer).setIssuedAt(now).setExpirationTime(exp)
    .setAudience("appstoreconnect-v1").sign(key);
  appleToken = { jwt, exp };
  return jwt;
}

/** Üretimde yoksa sandbox'ta dener (TestFlight ve Apple incelemesi sandbox). */
async function appleGet(path: string): Promise<Json> {
  const jwt = await appleJwt();
  for (const base of [APPLE_PROD, APPLE_SANDBOX]) {
    const r = await fetch(base + path, { headers: { Authorization: `Bearer ${jwt}` } });
    if (r.status === 404) continue;
    if (!r.ok) throw new Error(`apple_${r.status}`);
    return await r.json();
  }
  throw new Error("apple_not_found");
}

/** Apple'ın imzalı yükü. Apple'dan TLS ile doğrudan alındığı için çözülür. */
const jws = (s: string): Json => decodeJwt(s);

export type AppleTx = {
  transactionId: string;
  originalTransactionId: string;
  bundleId: string;
  productId: string;
  purchaseDate?: number;
  expiresDate?: number;
  revocationDate?: number;
  price?: number; // milibirim
  currency?: string;
  environment?: string;
  appAccountToken?: string;
  quantity?: number;
};

export async function appleTransaction(id: string): Promise<AppleTx> {
  const j = await appleGet(`/inApps/v1/transactions/${encodeURIComponent(id)}`);
  const tx = jws(j.signedTransactionInfo) as AppleTx;
  if (tx.bundleId !== BUNDLE_ID) throw new Error("apple_bundle_mismatch");
  return tx;
}

export type SubState = {
  status: "active" | "grace" | "expired" | "revoked";
  expiresAt: string | null;
  autoRenew: boolean | null;
  productId: string;
  environment: string | null;
  lastTransactionId: string;
};

/** Aboneliğin güncel durumu (Apple status: 1 aktif, 2 bitti, 3 tahsilat
 *  denemesi, 4 ek süre, 5 iptal/iade). */
export async function appleSubscription(originalId: string): Promise<SubState | null> {
  const j = await appleGet(`/inApps/v1/subscriptions/${encodeURIComponent(originalId)}`);
  for (const g of j.data ?? []) {
    for (const lt of g.lastTransactions ?? []) {
      if (lt.originalTransactionId !== originalId) continue;
      const tx = jws(lt.signedTransactionInfo) as AppleTx;
      const ren = lt.signedRenewalInfo ? jws(lt.signedRenewalInfo) : {};
      const map: Record<number, SubState["status"]> = {
        1: "active", 2: "expired", 3: "expired", 4: "grace", 5: "revoked",
      };
      return {
        status: map[lt.status] ?? "expired",
        expiresAt: tx.expiresDate ? new Date(tx.expiresDate).toISOString() : null,
        autoRenew: ren.autoRenewStatus == null ? null : ren.autoRenewStatus === 1,
        productId: tx.productId,
        environment: tx.environment ?? null,
        lastTransactionId: tx.transactionId,
      };
    }
  }
  return null;
}

// ─────────────────────────── Google ───────────────────────────

const GP = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PACKAGE_NAME}`;
let googleToken: { token: string; exp: number } | null = null;

async function googleAccess(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (googleToken && googleToken.exp - 60 > now) return googleToken.token;
  const raw = Deno.env.get("GOOGLE_PLAY_SA_JSON");
  if (!raw) throw new Error("google_not_configured");
  const sa = JSON.parse(raw);
  const key = await importPKCS8(sa.private_key, "RS256");
  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/androidpublisher",
  }).setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email).setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now).setExpirationTime(now + 3600).sign(key);
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const j = await r.json();
  if (!r.ok) throw new Error(`google_token_${r.status}`);
  googleToken = { token: j.access_token, exp: now + Number(j.expires_in ?? 3600) };
  return googleToken.token;
}

async function google(path: string, method = "GET"): Promise<Json> {
  const r = await fetch(GP + path, {
    method,
    headers: { Authorization: `Bearer ${await googleAccess()}` },
  });
  if (!r.ok) throw new Error(`google_${r.status}`);
  const t = await r.text();
  return t ? JSON.parse(t) : {};
}

export const googleProduct = (productId: string, token: string) =>
  google(`/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(token)}`);

/** Tüketilebilir ürünü tüket (paket yeniden alınabilsin). */
export const googleConsume = (productId: string, token: string) =>
  google(`/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(token)}:consume`, "POST");

export const googleSubscriptionRaw = (token: string) =>
  google(`/purchases/subscriptionsv2/tokens/${encodeURIComponent(token)}`);

export const googleAckSubscription = (productId: string, token: string) =>
  google(`/purchases/subscriptions/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(token)}:acknowledge`, "POST");

export function googleSubState(s: Json): SubState {
  const li = (s.lineItems ?? [])[0] ?? {};
  const st = String(s.subscriptionState ?? "");
  const exp = li.expiryTime ? new Date(li.expiryTime) : null;
  let status: SubState["status"] = "expired";
  if (st === "SUBSCRIPTION_STATE_ACTIVE") status = "active";
  else if (st === "SUBSCRIPTION_STATE_IN_GRACE_PERIOD") status = "grace";
  // İptal edilen abonelik dönem sonuna kadar geçerli.
  else if (st === "SUBSCRIPTION_STATE_CANCELED" && exp && exp > new Date()) status = "active";
  return {
    status,
    expiresAt: exp ? exp.toISOString() : null,
    autoRenew: li.autoRenewingPlan ? !!li.autoRenewingPlan.autoRenewEnabled : null,
    productId: String(li.productId ?? ""),
    environment: s.testPurchase ? "Sandbox" : "Production",
    lastTransactionId: String(s.latestOrderId ?? ""),
  };
}

// ─────────────────────────── Kayıt ───────────────────────────

/** Abonelik satırını güncelle + dönemi iap_purchases'a (bir kez) yaz. */
export async function saveSubscription(
  platform: "ios" | "android",
  originalId: string,
  userId: string,
  s: SubState,
) {
  const { error } = await admin.from("premium_subscriptions").upsert({
    platform,
    original_transaction_id: originalId,
    user_id: userId,
    product_id: s.productId,
    status: s.status,
    expires_at: s.expiresAt,
    auto_renew: s.autoRenew,
    environment: s.environment,
    updated_at: new Date().toISOString(),
  });
  if (error) throw new Error(`db_${error.code}`);
  if (s.lastTransactionId) {
    await admin.from("iap_purchases").upsert({
      user_id: userId,
      platform,
      kind: "premium",
      product_id: s.productId,
      transaction_id: s.lastTransactionId,
      original_transaction_id: originalId,
      environment: s.environment,
      expires_at: s.expiresAt,
      refunded_at: s.status === "revoked" ? new Date().toISOString() : null,
    }, { onConflict: "platform,transaction_id", ignoreDuplicates: s.status !== "revoked" });
  }
}

/** Abonelik sahibini bul (önceki satır). */
export async function subscriptionOwner(platform: string, originalId: string): Promise<string | null> {
  const { data } = await admin.from("premium_subscriptions").select("user_id")
    .eq("platform", platform).eq("original_transaction_id", originalId).maybeSingle();
  return data?.user_id ?? null;
}

/** Turnuva paketinin iadesi: kaydı düş (sezon ücreti yeniden borçlanır). */
export async function markRefunded(platform: string, column: "transaction_id" | "original_transaction_id", id: string) {
  const { data } = await admin.from("iap_purchases")
    .update({ refunded_at: new Date().toISOString() })
    .eq("platform", platform).eq(column, id).is("refunded_at", null)
    .select("season_id");
  // İade: ödeme zorunlu sezonda karşılanmayan maçlar yeniden gizlenir.
  for (const r of data ?? []) {
    if (r.season_id) {
      try {
        await admin.rpc("iap_apply_season_payment", { p_season: r.season_id });
      } catch (_) { /* sonraki ödeme / maç eklemede yeniden hesaplanır */ }
    }
  }
}
