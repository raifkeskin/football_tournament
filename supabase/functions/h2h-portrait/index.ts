// Dev Randevu afişi (Kapışma): kişinin fotoğrafından kafa kafaya yan profil
// görseli. Kişi başına, yön başına BİR KEZ üretilir; sonraki afişler hep
// kayıttan (player_h2h_portraits) çizilir, maç başına üretim yok.
//  * facing = right: sağa bakan (afişte ev sahibi), left: sola bakan
//    (deplasman; aynalanmış poz kalıbıyla, logo/arma ters dönmesin diye
//    ayrı üretilir), front: önden dekupe (yapay zekâ yok, telefonda yapılır).
//
// action = "make":   yetki + kişi kontrolü (h2h_make_check, kullanıcının
//   JWT'siyle). Hazır görsel varsa (yenileme istenmediyse) onu döndürür;
//   yoksa Gemini görsel modeliyle üretir (kişinin fotoğrafı + poz kalıbı;
//   kişinin forması korunur), media/h2h/<oyuncu>/ altına yazar, kaydeder;
//   maliyet ai_usage_log'a (purpose 'h2h'). front için yok.
// action = "cutout": telefonda arka planı silinmiş PNG'yi ve hizayı kaydeder
//   (arka plan silme cihazda: Android ML Kit, iOS Vision).
//
// Ayarlar (app_private_settings):
//  * ai_h2h_enabled: 'false' ise üretim kapalı (afiş fotoğrafla çizilir).
//  * ai_model_id_h2h: model (boşsa gemini-nano-banana-2.1).
//  * ai_h2h_monthly_usd: bu işin aylık sınırı (varsayılan 2 $); ortak aylık
//    bütçe ai_clip_monthly_usd de aşılmaz.
// Admin dışı kişi başına en çok 2 üretim (ilk + bir yenileme).
// Uygulama metinlerinde "yapay zekâ" geçmez.

import { createClient } from "jsr:@supabase/supabase-js@2";
import { refreshUsdTry } from "../_shared/ai_settings.ts";

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(SUPABASE_URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

const DEFAULT_MODEL = "gemini-nano-banana-2.1";
const FALLBACK_MODEL = "gemini-3.1-flash-image";
const REF_URL = {
  right: `${SUPABASE_URL}/storage/v1/object/public/media/posters/h2h-ref/kalip-v1.jpg`,
  left: `${SUPABASE_URL}/storage/v1/object/public/media/posters/h2h-ref/kalip-v1-m.jpg`,
};
const MAX_REDO = 2;
const WORST_COST = 0.06;
const MAX_PNG_BASE64 = 9_000_000;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

/** $ / 1M token: girdi, görsel çıktı, metin (düşünme) çıktısı. */
function priceOf(model: string): [number, number, number] {
  if (model.includes("pro")) return [2.0, 120.0, 12.0];
  if (model.includes("nano-banana-2.1")) return [1.5, 30.0, 3.0];
  if (model.includes("2.5-flash-image")) return [0.3, 30.0, 2.5];
  return [0.5, 60.0, 3.0];
}

function promptFor(facing: "right" | "left"): string {
  const r = facing === "right";
  return `Two images are given.
Image 1 is a photo of a real person: the SUBJECT.
Image 2 is a POSE AND FRAMING REFERENCE showing two men face to face.

Create one new photorealistic image that contains ONLY the subject from image 1, placed exactly where the ${r ? "LEFT" : "RIGHT"} man stands in image 2, with the same pose, the same head size and the same framing: a strict side profile facing ${r ? "RIGHT" : "LEFT"}, leaning slightly forward, chin slightly down, an intense competitive stare straight ahead to the ${r ? "right" : "left"}.
Keep the subject's identity exactly: the same face, face shape, nose, hairline, hairstyle, hair colour, facial hair, glasses if any, skin tone and age as in image 1. Do not beautify or make younger.
Head size and position must match the ${r ? "left" : "right"} man in image 2: the top of the hair at about 20% of the image height, the chin at about 50% of the image height, the front of the face at about ${r ? 47 : 53}% of the image width.
The ${r ? "right" : "left"} half of the image is empty background. There is nobody else in the image.
Clothing: the subject wears the SAME football jersey as in image 1: the same colours, stripes and pattern, collar, sleeves, crest, logos and sponsor marks, seen from the side. Do not replace it with a plain top.
Background: a flat, even, plain mid-grey studio backdrop, no gradient, no objects, no stadium, no lights, no smoke.
Lighting: soft studio light with a subtle neutral white rim light along the face profile.
No added text, no watermark.`;
}

async function settings(): Promise<Record<string, string>> {
  const { data } = await admin.from("app_private_settings")
    .select("key, value")
    .in("key", ["ai_h2h_enabled", "ai_model_id_h2h", "ai_h2h_monthly_usd", "ai_clip_monthly_usd"]);
  const out: Record<string, string> = {};
  // deno-lint-ignore no-explicit-any
  for (const r of (data ?? []) as any[]) out[r.key] = String(r.value ?? "").trim();
  return out;
}

async function spentThisMonth(purpose?: string): Promise<number> {
  const now = new Date();
  const monthStart = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
  let q = admin.from("ai_usage_log").select("cost_usd").gte("created_at", monthStart.toISOString());
  if (purpose) q = q.eq("purpose", purpose);
  const { data } = await q;
  return (data ?? []).reduce((a, r) => a + Number(r.cost_usd ?? 0), 0);
}

/** Uygulamanın hdUrl'ü: ".sd." → ".hd.jpg" (büyük kopya varsa). */
function hdUrl(url: string): string {
  const q = url.indexOf("?");
  const path = q < 0 ? url : url.substring(0, q);
  const i = path.lastIndexOf(".sd.");
  if (i < 0) return url;
  return `${path.substring(0, i)}.hd.jpg${q < 0 ? "" : url.substring(q)}`;
}

async function fetchImage(url: string): Promise<{ b64: string; mime: string } | null> {
  try {
    const res = await fetch(url, { signal: AbortSignal.timeout(15000) });
    if (!res.ok) return null;
    const mime = (res.headers.get("content-type") ?? "image/jpeg").split(";")[0].trim();
    if (!mime.startsWith("image/")) return null;
    const buf = new Uint8Array(await res.arrayBuffer());
    if (buf.length < 200 || buf.length > 12_000_000) return null;
    return { b64: toBase64(buf), mime };
  } catch {
    return null;
  }
}

function toBase64(buf: Uint8Array): string {
  let s = "";
  const chunk = 0x8000;
  for (let i = 0; i < buf.length; i += chunk) {
    s += String.fromCharCode(...buf.subarray(i, i + chunk));
  }
  return btoa(s);
}

function fromBase64(b64: string): Uint8Array {
  const s = atob(b64);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}

/** Depodaki media/ dosya yolu (bizim genel adresimizse). */
function storagePath(url: string | null | undefined): string | null {
  const marker = "/storage/v1/object/public/media/";
  const u = String(url ?? "");
  const i = u.indexOf(marker);
  if (i < 0) return null;
  const p = u.substring(i + marker.length).split("?")[0];
  return p.startsWith("h2h/") ? p : null;
}

function publicUrl(path: string): string {
  return admin.storage.from("media").getPublicUrl(path).data.publicUrl;
}

type GenResult =
  | { ok: true; bytes: Uint8Array; mime: string; model: string; cost: number; usage: Record<string, number> }
  | { ok: false; status: number; error: string; model: string; cost: number; usage: Record<string, number> };

async function generate(
  model: string,
  photo: { b64: string; mime: string },
  ref: { b64: string; mime: string },
  facing: "right" | "left",
): Promise<GenResult & { notFound?: boolean }> {
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI_API_KEY },
      signal: AbortSignal.timeout(120000),
      body: JSON.stringify({
        contents: [{
          parts: [
            { text: "Image 1 (SUBJECT):" },
            { inline_data: { mime_type: photo.mime, data: photo.b64 } },
            { text: "Image 2 (POSE AND FRAMING REFERENCE):" },
            { inline_data: { mime_type: ref.mime, data: ref.b64 } },
            { text: promptFor(facing) },
          ],
        }],
        generationConfig: {
          responseModalities: ["IMAGE"],
          imageConfig: { aspectRatio: "9:16" },
        },
      }),
    },
  );
  // deno-lint-ignore no-explicit-any
  const out: any = await res.json().catch(() => ({}));
  const meta = out?.usageMetadata ?? {};
  const inTokens = Number(meta.promptTokenCount ?? 0);
  const candTokens = Number(meta.candidatesTokenCount ?? 0);
  const thoughts = Number(meta.thoughtsTokenCount ?? 0);
  // deno-lint-ignore no-explicit-any
  const imageTokens = ((meta.candidatesTokensDetails ?? []) as any[])
    .filter((d) => d?.modality === "IMAGE")
    .reduce((a, d) => a + Number(d?.tokenCount ?? 0), 0);
  const textOut = Math.max(0, candTokens - imageTokens) + thoughts;
  const [pIn, pImg, pText] = priceOf(model);
  const cost = (inTokens * pIn + imageTokens * pImg + textOut * pText) / 1e6;
  const usage = { inTokens, outTokens: candTokens + thoughts };
  if (!res.ok) {
    const msg = String(out?.error?.message ?? `HTTP ${res.status}`);
    return {
      ok: false,
      status: 502,
      error: msg,
      model,
      cost,
      usage,
      notFound: res.status === 404 || /not found|not supported/i.test(msg),
    };
  }
  // deno-lint-ignore no-explicit-any
  const parts: any[] = out?.candidates?.[0]?.content?.parts ?? [];
  const img = parts.map((p) => p?.inlineData ?? p?.inline_data).find((d) => d?.data);
  if (!img) {
    const reason = String(out?.candidates?.[0]?.finishReason ?? out?.promptFeedback?.blockReason ?? "");
    return {
      ok: false,
      status: 422,
      error: /SAFETY|PROHIBITED|BLOCK/i.test(reason)
        ? "Bu fotoğrafla görsel hazırlanamadı; başka bir fotoğraf deneyin."
        : "Görsel hazırlanamadı; biraz sonra tekrar deneyin.",
      model,
      cost,
      usage,
    };
  }
  return {
    ok: true,
    bytes: fromBase64(String(img.data)),
    mime: String(img.mimeType ?? img.mime_type ?? "image/png"),
    model,
    cost,
    usage,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST bekleniyor" }, 405);

  const auth = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
  });
  const { data: userData } = await userClient.auth.getUser();
  const user = userData?.user;
  if (!user) return json({ error: "Giriş gerekli." }, 401);

  // deno-lint-ignore no-explicit-any
  const body: any = await req.json().catch(() => ({}));
  const action = String(body?.action ?? "make");
  const matchId = String(body?.match_id ?? "").trim();
  const playerId = String(body?.player_id ?? "").trim();
  const facing = String(body?.facing ?? "right");
  if (!matchId || !playerId) return json({ error: "match_id ve player_id gerekli." }, 400);
  if (facing !== "right" && facing !== "left" && facing !== "front") {
    return json({ error: "Geçersiz yön." }, 400);
  }

  const { data: check, error: checkErr } = await userClient.rpc("h2h_make_check", {
    p_match_id: matchId,
    p_player_id: playerId,
    p_facing: facing,
  });
  if (checkErr || !check) {
    const denied = checkErr?.code === "42501";
    return json({ error: checkErr?.message ?? "Kontrol yapılamadı." }, denied ? 403 : 400);
  }

  // ------------------------------------------------------------ cutout
  if (action === "cutout") {
    if (facing !== "front" && !check.raw_url) {
      return json({ error: "Önce görsel hazırlanmalı." }, 409);
    }
    const b64 = String(body?.png_base64 ?? "");
    if (!b64 || b64.length > MAX_PNG_BASE64) return json({ error: "Görsel çok büyük." }, 413);
    let png: Uint8Array;
    try {
      png = fromBase64(b64);
    } catch {
      return json({ error: "Görsel okunamadı." }, 400);
    }
    const sig = [0x89, 0x50, 0x4e, 0x47];
    if (png.length < 100 || sig.some((v, i) => png[i] !== v)) {
      return json({ error: "Görsel PNG değil." }, 400);
    }
    const a = body?.anchor ?? {};
    const num = (v: unknown) => {
      const n = Number(v);
      return Number.isFinite(n) && n >= 0 && n <= 2 ? Number(n.toFixed(4)) : null;
    };
    const ar = Number(a.ar);
    const anchor = {
      top: num(a.top),
      front: num(a.front),
      len: num(a.len),
      ar: Number.isFinite(ar) && ar > 0.1 && ar < 4 ? Number(ar.toFixed(4)) : null,
    };
    if (
      anchor.top === null || anchor.front === null || anchor.len === null ||
      anchor.len <= 0 || anchor.ar === null
    ) {
      return json({ error: "Hiza bilgisi geçersiz." }, 400);
    }
    const path = `h2h/${playerId}/${facing}_${Date.now()}.png`;
    const up = await admin.storage.from("media").upload(path, png, {
      contentType: "image/png",
      cacheControl: "31536000",
      upsert: false,
    });
    if (up.error) return json({ error: `Kaydedilemedi: ${up.error.message}` }, 500);
    const cutoutUrl = publicUrl(path);
    const now = new Date().toISOString();
    const { error: updErr } = facing === "front"
      // Önden dekupe: kişinin o anki fotoğrafından, ücretsiz (yapay zekâ yok).
      ? await admin.from("player_h2h_portraits").upsert({
        player_id: playerId,
        facing,
        source_url: String(check.photo_url ?? ""),
        raw_url: null,
        cutout_url: cutoutUrl,
        anchor,
        created_by: user.id,
        updated_at: now,
      })
      : await admin.from("player_h2h_portraits")
        .update({ cutout_url: cutoutUrl, anchor, updated_at: now })
        .eq("player_id", playerId).eq("facing", facing);
    if (updErr) return json({ error: `Kaydedilemedi: ${updErr.message}` }, 500);
    const old = storagePath(check.cutout_url);
    if (old && old !== path) await admin.storage.from("media").remove([old]).catch(() => {});
    return json({
      cutout_url: cutoutUrl,
      anchor,
      can_redo: check.is_admin === true || Number(check.attempts ?? 0) < MAX_REDO,
    });
  }

  if (action !== "make" || facing === "front") {
    return json({ error: "Geçersiz işlem." }, 400);
  }

  // ------------------------------------------------------------ make
  const redo = body?.redo === true;
  if (check.raw_url && !redo) {
    return json({ raw_url: check.raw_url, cutout_url: check.cutout_url ?? null, cached: true });
  }
  const isAdmin = check.is_admin === true;
  if (!isAdmin && Number(check.attempts ?? 0) >= MAX_REDO) {
    return json({ error: "Bu kişi için yenileme hakkı doldu." }, 429);
  }

  if (!GEMINI_API_KEY) return json({ error: "Görsel hazırlama ayarlı değil." }, 500);
  const conf = await settings();
  if (conf.ai_h2h_enabled === "false") {
    return json({ error: "Kafa kafaya görsel şu an hazırlanamıyor." }, 403);
  }
  // Pasif turnuvada üretim yok.
  const { data: season } = await admin.from("seasons")
    .select("leagues(status, is_active)").eq("id", check.season_id).maybeSingle();
  // deno-lint-ignore no-explicit-any
  const league: any = (season as any)?.leagues;
  if (league?.status === "passive" || league?.is_active === false) {
    return json({ error: "Pasif turnuvada görsel hazırlanmaz." }, 403);
  }
  // Paket / sezon ayarı / biten sezon / sezonun aylık sınırı.
  const { data: gate } = await admin.rpc("season_ai_check", {
    p_season_id: check.season_id,
    p_feature: "h2h",
    p_cost: WORST_COST,
  });
  if (gate && gate.ok === false) {
    return json({ error: String(gate.message ?? "Bu turnuvada kapalı.") }, 403);
  }
  const monthlyH2h = Number(conf.ai_h2h_monthly_usd) > 0 ? Number(conf.ai_h2h_monthly_usd) : 2;
  const monthlyAll = Number(conf.ai_clip_monthly_usd) > 0 ? Number(conf.ai_clip_monthly_usd) : 5;
  const [spentH2h, spentAll] = await Promise.all([spentThisMonth("h2h"), spentThisMonth()]);
  if (spentH2h + WORST_COST > monthlyH2h || spentAll + WORST_COST > monthlyAll) {
    return json({ error: "Bu ayın görsel hakkı doldu; afiş fotoğrafla hazırlanır." }, 429);
  }

  const photoUrl = String(check.photo_url ?? "");
  const [photo, ref] = await Promise.all([
    fetchImage(hdUrl(photoUrl)).then((r) => r ?? fetchImage(photoUrl)),
    fetchImage(REF_URL[facing]),
  ]);
  if (!photo) return json({ error: "Kişinin fotoğrafı açılamadı." }, 502);
  if (!ref) return json({ error: "Poz kalıbı açılamadı." }, 502);

  await refreshUsdTry(admin);
  let model = conf.ai_model_id_h2h || DEFAULT_MODEL;
  let gen = await generate(model, photo, ref, facing);
  if (!gen.ok && gen.notFound && model !== FALLBACK_MODEL) {
    model = FALLBACK_MODEL;
    gen = await generate(model, photo, ref, facing);
  }
  await admin.from("ai_usage_log").insert({
    match_id: matchId,
    team_id: check.team_id,
    model: gen.model,
    purpose: "h2h",
    text_tokens: gen.usage.inTokens,
    output_tokens: gen.usage.outTokens,
    cost_usd: Number(gen.cost.toFixed(5)),
  });
  if (!gen.ok) {
    console.error("h2h üretim hatası", gen.model, gen.error);
    return json({
      error: gen.status === 422 ? gen.error : "Görsel hazırlanamadı; biraz sonra tekrar deneyin.",
    }, gen.status);
  }

  const ext = gen.mime.includes("png") ? "png" : "jpg";
  const path = `h2h/${playerId}/${facing}_${Date.now()}_raw.${ext}`;
  const up = await admin.storage.from("media").upload(path, gen.bytes, {
    contentType: gen.mime,
    cacheControl: "31536000",
    upsert: false,
  });
  if (up.error) return json({ error: `Kaydedilemedi: ${up.error.message}` }, 500);
  const rawUrl = publicUrl(path);
  const { error: upsertErr } = await admin.from("player_h2h_portraits").upsert({
    player_id: playerId,
    facing,
    source_url: photoUrl,
    raw_url: rawUrl,
    cutout_url: null,
    anchor: null,
    attempts: Number(check.attempts ?? 0) + 1,
    created_by: user.id,
    updated_at: new Date().toISOString(),
  });
  if (upsertErr) return json({ error: `Kaydedilemedi: ${upsertErr.message}` }, 500);
  // Yenilemede eski dosyalar silinir.
  const old = [storagePath(check.raw_url), storagePath(check.cutout_url)]
    .filter((p): p is string => !!p && p !== path);
  if (old.length) await admin.storage.from("media").remove(old).catch(() => {});
  return json({ raw_url: rawUrl, cutout_url: null, cached: false });
});
