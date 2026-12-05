// Mağaza bildirimleri: abonelik yenilendi / bitti / iptal / iade.
//   Apple: App Store Server Notifications V2 → POST ?src=apple  {signedPayload}
//   Google: Play RTDN (Pub/Sub push)        → POST ?src=google&key=<gizli>
// Bildirimin içeriğine güvenilmez: içinden yalnız kimlik alınır, güncel durum
// mağazaya yeniden sorulur (sahte bildirim yalnız gereksiz bir yenileme
// yaptırır). Her zaman 200 döner ki mağaza boşuna tekrar denemesin; hata
// loglanır.
//
// Gizli: IAP_NOTIFY_KEY (Google Pub/Sub adresindeki key).
// Yayın: supabase functions deploy iap-notify --project-ref qxdjebzszikeslobrozf --no-verify-jwt

import { decodeJwt } from "npm:jose@5";
import {
  appleSubscription, appleTransaction, googleSubscriptionRaw, googleSubState,
  markRefunded, saveSubscription, subscriptionOwner,
} from "../_shared/iap_store.ts";

const ok = () => new Response("ok");

async function apple(body: { signedPayload?: string }) {
  if (!body.signedPayload) return;
  // deno-lint-ignore no-explicit-any
  const n: any = decodeJwt(body.signedPayload);
  const type = String(n.notificationType ?? "");
  const signedTx = n.data?.signedTransactionInfo;
  if (!signedTx) return;
  // deno-lint-ignore no-explicit-any
  const hint: any = decodeJwt(signedTx);
  // Gerçek kayıt Apple'dan:
  const tx = await appleTransaction(String(hint.transactionId));

  if (tx.revocationDate) {
    await markRefunded("ios", "transaction_id", tx.transactionId);
  }
  // Abonelik işlemi (süresi olan); tek seferlik paketler yukarıda bitti.
  if (tx.expiresDate) {
    console.log("iap-notify apple", type);
    const uid = (await subscriptionOwner("ios", tx.originalTransactionId)) ??
      tx.appAccountToken?.toLowerCase() ?? null;
    if (!uid) return; // uygulama henüz doğrulamadı; iap-verify yazacak
    const s = await appleSubscription(tx.originalTransactionId);
    if (s) await saveSubscription("ios", tx.originalTransactionId, uid, s);
  }
}

async function google(body: { message?: { data?: string } }) {
  const data = body.message?.data;
  if (!data) return;
  // deno-lint-ignore no-explicit-any
  const m: any = JSON.parse(new TextDecoder().decode(
    Uint8Array.from(atob(data), (c) => c.charCodeAt(0)),
  ));
  if (m.voidedPurchaseNotification) {
    // İade/iptal edilen tek seferlik ürün ya da abonelik.
    const v = m.voidedPurchaseNotification;
    if (v.orderId) await markRefunded("android", "transaction_id", String(v.orderId));
    if (v.purchaseToken) {
      await markRefunded("android", "original_transaction_id", String(v.purchaseToken));
    }
  }
  const sub = m.subscriptionNotification;
  if (sub?.purchaseToken) {
    const token = String(sub.purchaseToken);
    const raw = await googleSubscriptionRaw(token);
    const uid = (await subscriptionOwner("android", token)) ??
      raw.externalAccountIdentifiers?.obfuscatedExternalAccountId ?? null;
    if (!uid) return;
    await saveSubscription("android", token, uid, googleSubState(raw));
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("method", { status: 405 });
  const url = new URL(req.url);
  const src = url.searchParams.get("src");
  try {
    const body = await req.json();
    if (src === "apple") {
      await apple(body);
    } else if (src === "google") {
      const key = Deno.env.get("IAP_NOTIFY_KEY");
      if (!key || url.searchParams.get("key") !== key) {
        return new Response("forbidden", { status: 403 });
      }
      await google(body);
    }
  } catch (e) {
    console.error("iap-notify", src, String((e as Error).message ?? e));
  }
  return ok();
});
