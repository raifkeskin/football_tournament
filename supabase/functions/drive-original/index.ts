// Not 26: Drive'dan alınan maç fotoğrafının orijinali (yüksek çözünürlük).
//
// Uygulama fotoğrafın kaydını (match_media.id) gönderir. Fotoğraf Drive'dan
// geldiyse (drive_file_id) o tek dosya "bağlantıya sahip herkes görüntüler"
// yapılır (ilk istekte bir kez; drive_shared_at) ve Drive indirme adresi
// döner. İndirme trafiği Google'dan gider; uygulamada 1600 px kopya kalır.
// Dosya Drive'dan silinmişse { gone: true }.
//
// JWT doğrulaması açık (uygulama anahtarı yeterli). Gizli ayar:
// GOOGLE_DRIVE_SA_JSON (drive-sync ile aynı servis hesabı).

import { createClient } from "jsr:@supabase/supabase-js@2";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function b64url(data: ArrayBuffer | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/// Servis hesabıyla salt okunur Drive erişim belirteci.
async function accessToken(): Promise<string> {
  const sa = JSON.parse(Deno.env.get("GOOGLE_DRIVE_SA_JSON") ?? "{}");
  if (!sa.client_email || !sa.private_key) throw new Error("GOOGLE_DRIVE_SA_JSON eksik.");
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email,
    // Klasör açmak için tam yetki; hesap yalnız paylaşılan klasörü görür.
    scope: "https://www.googleapis.com/auth/drive",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = String(sa.private_key).replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claim}`));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${header}.${claim}.${b64url(sig)}`,
    }),
  });
  const body = await res.json();
  if (!res.ok || !body.access_token) throw new Error(`Drive belirteci alınamadı: ${JSON.stringify(body)}`);
  return body.access_token;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  let mediaId = "";
  try {
    mediaId = String((await req.json())?.media_id ?? "");
  } catch (_) {
    return json({ error: "bad_request" }, 400);
  }
  if (!/^[0-9a-f-]{36}$/i.test(mediaId)) return json({ error: "bad_request" }, 400);
  const { data: m } = await admin
    .from("match_media")
    .select("id, drive_file_id, drive_shared_at")
    .eq("id", mediaId)
    .maybeSingle();
  const fileId = m?.drive_file_id as string | undefined;
  if (!fileId) return json({ error: "no_original" }, 404);
  const url = `https://drive.google.com/uc?export=download&id=${fileId}`;
  if (m?.drive_shared_at) return json({ url });
  try {
    const token = await accessToken();
    const res = await fetch(
      `https://www.googleapis.com/drive/v3/files/${fileId}/permissions?supportsAllDrives=true`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ role: "reader", type: "anyone", allowFileDiscovery: false }),
      },
    );
    if (res.status === 404) {
      // Drive'dan silinmiş: düğme bir daha çıkmasın.
      await admin.from("match_media").update({ drive_file_id: null }).eq("id", mediaId);
      return json({ gone: true }, 410);
    }
    if (!res.ok) return json({ error: "drive", detail: (await res.text()).slice(0, 300) }, 502);
    await admin
      .from("match_media")
      .update({ drive_shared_at: new Date().toISOString() })
      .eq("id", mediaId);
    return json({ url });
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});
