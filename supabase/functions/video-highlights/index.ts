// YZ ile maç videosundaki golleri bulur (Gemini, YouTube linkini doğrudan
// izler; video indirilmez). Bulunan kesitler match_highlights tablosuna
// "onay bekliyor" olarak yazılır.
//
// Maliyeti düşük tutmak için:
//  1. Videoda maçın ve 2. yarının başladığı an sorumludan alınır (isteğe
//     bağlı); verilmezse YZ düşük kare hızıyla kendisi bulur.
//  2. Başlangıç biliniyorsa her gol dakikasının yalnızca ±2 dk'sı taranır;
//     bilinmiyorsa ±10 dk. Maç detayında gol yoksa tüm video taranır.
//  3. Pencereler videonun büyük kısmını kaplıyorsa tek seferde tüm video
//     taranır (tavan).
//  4. Her çağrının token'ı ve maliyeti ai_usage_log'a yazılır. Tahmini
//     maliyet maç başı veya aylık sınırı (app_private_settings) aşıyorsa
//     Gemini'ye hiç gidilmez.
//
// İstek: POST { match_id, kickoff_sec?, second_half_sec?, replace? } —
// kullanıcının oturum belirteciyle; yalnızca owns_match() true olanlar (admin,
// kurucu başkan, bölge sorumlusu) çalıştırabilir. Kesiti olan maçta yeniden
// tarama replace: true ister (tüm eski kesitler silinir); maç başı tarama
// sayısı ai_clip_scan_limit ile sınırlı (admin hariç). İş arka planda sürer;
// durum match_highlight_jobs tablosundan izlenir.
//
// Gizli değerler (supabase secrets): GEMINI_API_KEY; isteğe bağlı
// GEMINI_MODEL (varsayılan gemini-flash-latest), GEMINI_THINKING (düşünme
// seviyesi: low | medium | high, varsayılan medium) ve 1M token başına USD
// fiyatlar GEMINI_PRICE_INPUT (görüntü+metin, 0.5), GEMINI_PRICE_AUDIO (1.0),
// GEMINI_PRICE_OUTPUT (3.0).

import { createClient } from "npm:@supabase/supabase-js@2";
import { aiModel, refreshUsdTry, seasonAiEnabled } from "../_shared/ai_settings.ts";

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const DEFAULT_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-flash-latest";
// Her istekte Yapay Zekâ Yönetimi'ndeki seçimle (flash / pro) güncellenir.
let GEMINI_MODEL = DEFAULT_MODEL;
const GEMINI_THINKING = Deno.env.get("GEMINI_THINKING") ?? "medium";
const FLASH_INPUT = Number(Deno.env.get("GEMINI_PRICE_INPUT") ?? "0.5");
const FLASH_AUDIO = Number(Deno.env.get("GEMINI_PRICE_AUDIO") ?? "1.0");
const FLASH_OUTPUT = Number(Deno.env.get("GEMINI_PRICE_OUTPUT") ?? "3.0");
// Pro (1M token başına $): giriş 2, çıkış 12; ses girişi de 2.
const isPro = () => GEMINI_MODEL.includes("pro");
const priceInput = () => (isPro() ? 2.0 : FLASH_INPUT);
const priceAudio = () => (isPro() ? 2.0 : FLASH_AUDIO);
const priceOutput = () => (isPro() ? 12.0 : FLASH_OUTPUT);
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const YOUTUBE_API_KEY = Deno.env.get("YOUTUBE_API_KEY") ?? "";

/** YouTube canlı yayını bitti mi? (videos.list, 1 kota birimi)
 *  "live" / "upcoming": sürüyor ya da başlamadı; "ended": bitti ya da canlı
 *  yayın değil; "unknown": API yanıt vermedi (analiz denenir). */
async function youtubeLiveState(videoId: string): Promise<string> {
  if (!YOUTUBE_API_KEY) return "unknown";
  try {
    const res = await fetch(
      "https://www.googleapis.com/youtube/v3/videos?part=snippet,liveStreamingDetails" +
        `&id=${encodeURIComponent(videoId)}&key=${YOUTUBE_API_KEY}`,
    );
    if (!res.ok) return "unknown";
    const j = await res.json();
    const item = j?.items?.[0];
    if (!item) return "unknown";
    const lbc = String(item.snippet?.liveBroadcastContent ?? "none");
    if (lbc === "live" || lbc === "upcoming") return lbc;
    const details = item.liveStreamingDetails;
    if (details && details.actualStartTime && !details.actualEndTime) return "live";
    return "ended";
  } catch (_) {
    return "unknown";
  }
}

/** Canlı yayının gerçek başlama saati (ms) ve video süresi (sn); YouTube
 *  vermezse null. */
async function youtubeTiming(
  videoId: string,
): Promise<{ startMs: number | null; durationSec: number | null }> {
  const none = { startMs: null, durationSec: null };
  if (!YOUTUBE_API_KEY) return none;
  try {
    const res = await fetch(
      "https://www.googleapis.com/youtube/v3/videos?part=liveStreamingDetails,contentDetails" +
        `&id=${encodeURIComponent(videoId)}&key=${YOUTUBE_API_KEY}`,
    );
    if (!res.ok) return none;
    const item = (await res.json())?.items?.[0];
    const t = item?.liveStreamingDetails?.actualStartTime;
    const ms = t ? Date.parse(t) : NaN;
    // ISO 8601 süre: PT1H32M10S
    const d = /PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?/.exec(item?.contentDetails?.duration ?? "");
    const dur = d ? (+(d[1] ?? 0)) * 3600 + (+(d[2] ?? 0)) * 60 + (+(d[3] ?? 0)) : 0;
    return {
      startMs: Number.isFinite(ms) ? ms : null,
      durationSec: dur > 0 ? dur : null,
    };
  } catch (_) {
    return none;
  }
}

const admin = createClient(SUPABASE_URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

// Düşük çözünürlükte saniye başına yaklaşık token (Gemini belgeleri).
const VIDEO_TOKENS_PER_FRAME = 66;
const AUDIO_TOKENS_PER_SEC = 32;
// Çağrı başına tahmini çıktı (+ düşünme) token'ı.
const OUTPUT_TOKENS_GUESS = 4000;

// Gol penceresi: başlangıç biliniyorsa ±2 dk, bilinmiyorsa ±10 dk.
const NARROW = 120;
const WIDE = 600;
// Devre arası belirsizliği (başlangıç bilinmiyorsa 2. yarı penceresine eklenir).
const HALFTIME_SLACK = 900;
// Başlangıç tespitinde kare hızı (5 sn'de bir kare).
const DETECT_FPS = 0.2;
// Bulunamayan gol için ikinci tarama: ±5 dk.
const RETRY_WINDOW = 300;
// Kurallar bilgisayardaki hızlı yolla (tools/goal_clips/fast_scan.py) aynı:
// aynı takımın 90 sn içindeki ikinci "golü" tekrar sayılır; sıraya göre arama
// önceki golün tekrarlarını atlar (45 sn) ve en çok 20 dk'lık parça tarar.
const REPLAY_GAP = 90;
const GAP_AFTER = 45;
const GAP_MAX = 1200;
const RANK: Record<string, number> = { high: 0, medium: 1, low: 2 };
// Skor tabelası okumada kare hızı (2 sn'de bir kare, 90 sn'lik aralık).
const CLOCK_FPS = 0.5;
// Tüm video taramasında kare hızı (varsayılan 2 sn'de bir kare; görüntü
// maliyeti yarıya iner, ses aynı kalır).
const CLIP_SEC = 20;
const FULL_FPS = Number(Deno.env.get("GEMINI_FULL_FPS") ?? "0.5");

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

/** Denemenin sonucu silinmeyen günlüğe (highlight_attempt_log); otomatik
 *  taramanın neden tutmadığını sonradan görmek için. Hata işi bozmaz. */
async function logAttempt(
  matchId: string,
  auto: boolean,
  stage: string,
  status: number | null,
  error: string | null,
) {
  try {
    await admin.from("highlight_attempt_log").insert({
      match_id: matchId,
      auto,
      stage,
      status,
      error: error?.slice(0, 1000) ?? null,
    });
  } catch (_) {
    // günlük yazılamazsa geç
  }
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

/** YouTube linkinden 11 karakterlik video kimliği. */
function youtubeId(url: string): string | null {
  const u = url.trim();
  if (/^[\w-]{11}$/.test(u)) return u;
  try {
    const p = new URL(u.includes("://") ? u : `https://${u}`);
    const host = p.hostname.toLowerCase();
    let id: string | null = null;
    if (host.endsWith("youtu.be")) id = p.pathname.split("/")[1] ?? null;
    else if (host.includes("youtube.com") || host.includes("youtube-nocookie.com")) {
      id = p.searchParams.get("v");
      const seg = p.pathname.split("/").filter(Boolean);
      if (!id && seg.length >= 2 && ["embed", "shorts", "live", "v"].includes(seg[0])) {
        id = seg[1];
      }
    }
    return id && /^[\w-]{11}$/.test(id) ? id : null;
  } catch {
    return null;
  }
}

/** "1:02:03", "02:03", "123" → saniye. */
function toSec(v: unknown): number | null {
  if (typeof v === "number" && Number.isFinite(v)) return Math.round(v);
  if (typeof v !== "string" || !v.trim()) return null;
  const parts = v.trim().split(":").map((x) => Number(x));
  if (parts.some((x) => !Number.isFinite(x))) return null;
  return Math.round(parts.reduce((acc, x) => acc * 60 + x, 0));
}

function fmt(sec: number): string {
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  return [h, m, s].map((x) => String(x).padStart(2, "0")).join(":");
}

type GoalEvent = {
  no: number;
  id: string;
  playerId: string | null;
  /** Dakika tutulmayan sezonda (halısaha) null. */
  minute: number | null;
  /** Uzatma dakikası (30+2' → minute 30, added 2). */
  added: number | null;
  teamId: string | null;
  teamName: string;
  player: string;
  ownGoal: boolean;
  penalty: boolean;
};

type Window = { start: number; end: number; goals: GoalEvent[] };

/** Esamedeki (yoksa kadrodaki) oyuncu. */
type RosterPlayer = { id: string; teamId: string; name: string; jersey: number | null };

type FoundGoal = {
  olay_no?: number | null;
  atan_oyuncu?: string | null;
  forma_no?: number | null;
  atan_takim?: string | null;
  mac_dakikasi?: string | number | null;
  gol_ani?: string | null;
  baslangic?: string | null;
  bitis?: string | null;
  aciklama?: string | null;
  guven?: string | null;
  tekrar?: boolean | null;
};

// --- Maliyet -----------------------------------------------------------------

/** Bir çağrının tahmini maliyeti (USD). */
function estimateCost(seconds: number, fps = 1): number {
  const video = seconds * fps * VIDEO_TOKENS_PER_FRAME;
  const audio = seconds * AUDIO_TOKENS_PER_SEC;
  return (video * priceInput() + audio * priceAudio() + OUTPUT_TOKENS_GUESS * priceOutput()) / 1e6;
}

type Usage = {
  text: number;
  video: number;
  audio: number;
  output: number;
  cost: number;
};

function usageOf(meta: Record<string, unknown> | undefined): Usage {
  const details = (meta?.promptTokensDetails ?? []) as { modality?: string; tokenCount?: number }[];
  const by = (m: string) =>
    details.filter((d) => d.modality === m).reduce((a, d) => a + (d.tokenCount ?? 0), 0);
  // Ayrıntı gelmezse (bazı modeller) toplam istem sayısı videoya yazılır.
  const prompt = Number(meta?.promptTokenCount ?? 0);
  const text = details.length ? by("TEXT") + by("IMAGE") : 0;
  const video = details.length ? by("VIDEO") : prompt;
  const audio = by("AUDIO");
  const output = Number(meta?.candidatesTokenCount ?? 0) + Number(meta?.thoughtsTokenCount ?? 0);
  const cost = ((text + video) * priceInput() + audio * priceAudio() + output * priceOutput()) / 1e6;
  return { text, video, audio, output, cost };
}

/** Bir analiz işinin harcamasını izler; sınırı aşacak çağrıyı engeller. */
class Budget {
  spent = 0;
  constructor(private matchId: string, private limit: number) {}

  ensure(estimate: number) {
    if (this.spent + estimate > this.limit) {
      throw new Error(
        `Maliyet sınırı: bu maç için ${this.limit.toFixed(2)} $ sınırına ulaşılacaktı, analiz durduruldu.`,
      );
    }
  }

  async record(purpose: string, u: Usage) {
    this.spent += u.cost;
    await admin.from("ai_usage_log").insert({
      match_id: this.matchId,
      model: GEMINI_MODEL,
      purpose,
      text_tokens: u.text,
      video_tokens: u.video,
      audio_tokens: u.audio,
      output_tokens: u.output,
      cost_usd: Number(u.cost.toFixed(5)),
    });
    await admin.from("match_highlight_jobs")
      .update({ cost_usd: Number(this.spent.toFixed(5)) })
      .eq("match_id", this.matchId);
  }
}

async function readLimits() {
  const { data } = await admin.from("app_private_settings")
    .select("key, value")
    .in("key", ["ai_clip_max_usd_per_match", "ai_clip_monthly_usd"]);
  const get = (k: string, d: number) => {
    const v = Number((data ?? []).find((r) => r.key === k)?.value);
    return Number.isFinite(v) && v > 0 ? v : d;
  };
  return {
    perMatch: get("ai_clip_max_usd_per_match", 0.5),
    monthly: get("ai_clip_monthly_usd", 5),
  };
}

/** Kurucu başkan / bölge sorumlusu bir maçı en fazla kaç kez taratabilir. */
async function readScanLimit(): Promise<number> {
  const { data } = await admin.from("app_private_settings")
    .select("value").eq("key", "ai_clip_scan_limit").maybeSingle();
  const v = Number(data?.value);
  return Number.isFinite(v) && v > 0 ? v : 3;
}

async function spentThisMonth(): Promise<number> {
  const now = new Date();
  const monthStart = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
  const { data } = await admin.from("ai_usage_log")
    .select("cost_usd").gte("created_at", monthStart.toISOString());
  return (data ?? []).reduce((a, r) => a + Number(r.cost_usd ?? 0), 0);
}

// --- Gemini ------------------------------------------------------------------

async function askGemini(opts: {
  videoId: string;
  prompt: string;
  schema: Record<string, unknown>;
  start?: number;
  end?: number;
  fps?: number;
}): Promise<{ data: Record<string, unknown>; usage: Usage }> {
  const videoPart: Record<string, unknown> = {
    fileData: { fileUri: `https://www.youtube.com/watch?v=${opts.videoId}` },
  };
  const meta: Record<string, unknown> = {};
  if (opts.start != null) meta.startOffset = `${opts.start}s`;
  if (opts.end != null) meta.endOffset = `${opts.end}s`;
  if (opts.fps != null) meta.fps = opts.fps;
  if (Object.keys(meta).length) videoPart.videoMetadata = meta;

  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI_API_KEY },
      body: JSON.stringify({
        contents: [{ role: "user", parts: [videoPart, { text: opts.prompt }] }],
        generationConfig: {
          temperature: 0.2,
          mediaResolution: "MEDIA_RESOLUTION_LOW",
          responseMimeType: "application/json",
          responseSchema: opts.schema,
          thinkingConfig: { thinkingLevel: GEMINI_THINKING },
        },
      }),
    },
  );
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const msg = body?.error?.message ?? `HTTP ${res.status}`;
    throw new Error(`Gemini: ${msg}`);
  }
  // Model videoyu hiç almadıysa (yalnız metinle) yanıtı uydurur: 25.10.2026'da
  // gemini-3-flash-preview YouTube linkini sessizce atlayıp gol anlarını
  // dakikalardan tahmin etti. Kısa bir aralık bile binlerce birim tutar.
  const promptTokens = Number(body?.usageMetadata?.promptTokenCount ?? 0);
  const seconds = opts.end != null ? opts.end - (opts.start ?? 0) : 60;
  if (promptTokens < Math.min(1500, seconds * 20)) {
    console.warn("video not seen", GEMINI_MODEL, promptTokens, JSON.stringify(body?.usageMetadata));
    throw new Error(`Gemini: video okunmadı (${GEMINI_MODEL}, ${promptTokens} birim)`);
  }
  const text: string = body?.candidates?.[0]?.content?.parts
    ?.map((p: { text?: string }) => p.text ?? "")
    .join("") ?? "";
  return { data: JSON.parse(text || "{}"), usage: usageOf(body?.usageMetadata) };
}

// --- Başlangıç tespiti ---------------------------------------------------------

const KICKOFF_SCHEMA = {
  type: "OBJECT",
  properties: {
    an: { type: "STRING", nullable: true },
    guven: { type: "STRING", enum: ["yuksek", "orta", "dusuk"] },
  },
  required: ["guven"],
};

async function detectStart(
  budget: Budget,
  videoId: string,
  which: "kickoff" | "second_half",
  start: number,
  end: number,
): Promise<number | null> {
  budget.ensure(estimateCost(end - start, DETECT_FPS));
  const what = which === "kickoff"
    ? "maçın BAŞLAMA VURUŞUNUN (ilk yarı) yapıldığı anı"
    : "devre arasından sonra İKİNCİ YARININ başlama vuruşunun yapıldığı anı";
  const prompt = [
    "Bu bir amatör futbol maçının videosudur.",
    `Sana videonun ${fmt(start)} – ${fmt(end)} aralığı verildi.`,
    `Bu aralıkta ${what} bul: oyuncular sahaya dizilmiş, top orta noktada,`,
    "hakem düdüğüyle oyun başlıyor. Spiker veya skor tabelası varsa onları da kullan.",
    "Zamanı VİDEONUN EN BAŞINDAN İTİBAREN (mutlak) SS:DD:ss olarak 'an' alanına yaz.",
    "Bulamazsan 'an' boş, guven 'dusuk' olsun. Uydurma.",
  ].join("\n");
  const { data, usage } = await askGemini({
    videoId,
    prompt,
    schema: KICKOFF_SCHEMA,
    start,
    end,
    fps: DETECT_FPS,
  });
  await budget.record(which, usage);
  if (data.guven === "dusuk") return null;
  let sec = toSec(data.an);
  if (sec == null) return null;
  if (sec < start) sec += start; // aralığa göre verdiyse mutlağa çevir
  return sec >= start - 30 && sec <= end + 30 ? sec : null;
}

const CLOCK_SCHEMA = {
  type: "OBJECT",
  properties: {
    durum: { type: "STRING", enum: ["isliyor", "durmus", "yok"] },
    video_ani: { type: "STRING", nullable: true },
    tabela_suresi: { type: "STRING", nullable: true },
  },
  required: ["durum"],
};

type ClockRead =
  | { state: "running"; videoSec: number; clockSec: number }
  | { state: "stopped" | "none" };

/** Skor tabelasındaki maç sayacını okur (kısa aralık, ucuz):
 *  running: sayaç işliyor (videodaki an + tabeladaki süre),
 *  stopped: tabela var ama sayaç 00:00 / "–" (maç başlamamış),
 *  none: tabela yok ya da okunamıyor (hata da none sayılır). */
async function readClock(
  budget: Budget,
  videoId: string,
  start: number,
  end: number,
): Promise<ClockRead> {
  budget.ensure(estimateCost(end - start, CLOCK_FPS));
  const prompt = [
    "Bu bir amatör futbol maçı yayınıdır.",
    `Sana videonun ${fmt(start)} – ${fmt(end)} aralığı verildi.`,
    "Ekranda skor tabelası ve üzerinde MAÇ SÜRESİ sayacı var mı bak.",
    "durum: sayaç işliyorsa 'isliyor'; tabela var ama sayaç 00:00, boş ya da",
    "'-' ise (maç başlamamış) 'durmus'; tabela/sayaç yoksa ya da okunamıyorsa 'yok'.",
    "durum 'isliyor' ise sayacın net okunduğu tek bir an seç:",
    "video_ani: o anın VİDEONUN EN BAŞINDAN İTİBAREN zamanı (SS:DD:ss),",
    "tabela_suresi: o anda tabelada yazan maç süresi (DD:ss). Uydurma.",
  ].join("\n");
  try {
    const { data, usage } = await askGemini({
      videoId,
      prompt,
      schema: CLOCK_SCHEMA,
      start,
      end,
      fps: CLOCK_FPS,
    });
    await budget.record("clock", usage);
    if (data.durum === "durmus") return { state: "stopped" };
    if (data.durum !== "isliyor") return { state: "none" };
    let v = toSec(data.video_ani);
    const c = toSec(data.tabela_suresi);
    if (v == null || c == null) return { state: "none" };
    if (v < start) v += start;
    if (v < start - 30 || v > end + 30) return { state: "none" };
    return { state: "running", videoSec: v, clockSec: c };
  } catch (e) {
    console.warn("readClock", (e as Error).message);
    if ((e as Error).message.startsWith("Gemini:")) throw e; // erişim/kota
    return { state: "none" };
  }
}

/** Devre başlangıçlarını videoda bulur:
 *  1. yarı: ilk 60 sn'de skor tabelası okunur.
 *   - sayaç işliyor: yayın geç açılmış, başlangıç = an − süre (negatif
 *     olabilir); düdük aranmaz.
 *   - sayaç 00:00 / "–" ya da tabela yok: ilk düdük aranır.
 *   - o da yoksa uygulamadaki düdük saati − YouTube yayın başlangıcı
 *     (yalnız düdüklere maç sırasında basıldıysa).
 *  2. yarı: tahmini başlangıcın birkaç dakika sonrası tabeladan; okunamazsa
 *  2. yarı düdüğü aranır. */
async function resolveStarts(
  budget: Budget,
  o: {
    videoId: string;
    period: number;
    needSecond: boolean;
    kickoffAt: string | null;
    secondHalfAt: string | null;
    yt: { startMs: number | null; durationSec: number | null };
  },
): Promise<{ kickoff: number | null; secondHalf: number | null; source: string }> {
  const periodSec = o.period * 60;
  const sources: string[] = [];

  // Uygulama saatinden tahmin (ücretsiz, son çare).
  const k = o.kickoffAt ? Date.parse(o.kickoffAt) : NaN;
  const h = o.secondHalfAt ? Date.parse(o.secondHalfAt) : NaN;
  const liveEntered = Number.isFinite(k) &&
    (!Number.isFinite(h) || h - k >= (periodSec - 300) * 1000);
  const fromApp = (iso: string | null) => {
    if (!liveEntered || o.yt.startMs == null || !iso) return null;
    const ms = Date.parse(iso);
    if (!Number.isFinite(ms)) return null;
    const sec = Math.round((ms - o.yt.startMs) / 1000);
    const maxSec = o.yt.durationSec != null ? o.yt.durationSec - 600 : 4 * 3600;
    return sec > -3600 && sec < maxSec ? sec : null;
  };

  // 1. yarı
  let kickoff: number | null = null;
  const c1 = await readClock(budget, o.videoId, 0, 60);
  if (c1.state === "running" && c1.clockSec <= periodSec + 900) {
    kickoff = c1.videoSec - c1.clockSec;
    sources.push(c1.clockSec > 5 ? "tabela(geç yayın)" : "tabela");
  } else {
    kickoff = await detectStart(budget, o.videoId, "kickoff", 0, 1200);
    if (kickoff != null) sources.push("düdük");
    else {
      kickoff = fromApp(o.kickoffAt);
      if (kickoff != null) sources.push("saat");
    }
  }

  // 2. yarı
  let secondHalf: number | null = null;
  if (o.needSecond && kickoff != null) {
    const guess = fromApp(o.secondHalfAt) ?? kickoff + periodSec + 600;
    const probe = Math.max(0, guess + 180);
    const c2 = await readClock(budget, o.videoId, probe, probe + 60);
    if (c2.state === "running") {
      // Sayaç 2. yarıda devam ediyorsa (35:00) ya da sıfırlandıysa (05:00).
      const intoHalf = c2.clockSec >= periodSec - 60
        ? c2.clockSec - periodSec
        : c2.clockSec;
      const cand = c2.videoSec - intoHalf;
      if (cand > kickoff + periodSec - 120) {
        secondHalf = cand;
        sources.push("tabela(2)");
      }
    }
    if (secondHalf == null) {
      const from = kickoff + periodSec;
      secondHalf = await detectStart(budget, o.videoId, "second_half", from, from + 1500);
      if (secondHalf != null) sources.push("düdük(2)");
      else {
        secondHalf = fromApp(o.secondHalfAt);
        if (secondHalf != null) sources.push("saat(2)");
      }
    }
  }
  return { kickoff, secondHalf, source: sources.join("+") };
}

/** Golün videodaki tahmini anı (sn); başlangıç bilinmiyorsa null. */
function goalVideoSec(
  g: GoalEvent,
  period: number,
  kickoff: number | null,
  secondHalf: number | null,
): number | null {
  if (g.minute == null || kickoff == null) return null;
  const extra = (g.added ?? 0) * 60;
  if (g.minute > period) {
    return secondHalf == null ? null : secondHalf + (g.minute - period) * 60 + extra;
  }
  return kickoff + g.minute * 60 + extra;
}

// --- Gol taraması -------------------------------------------------------------

const GOALS_SCHEMA = {
  type: "OBJECT",
  properties: {
    goller: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          olay_no: { type: "INTEGER", nullable: true },
          atan_takim: { type: "STRING", nullable: true },
          mac_dakikasi: { type: "STRING", nullable: true },
          gol_ani: { type: "STRING" },
          baslangic: { type: "STRING", nullable: true },
          bitis: { type: "STRING", nullable: true },
          aciklama: { type: "STRING", nullable: true },
          atan_oyuncu: { type: "STRING", nullable: true },
          forma_no: { type: "INTEGER", nullable: true },
          guven: { type: "STRING", enum: ["yuksek", "orta", "dusuk"] },
          tekrar: { type: "BOOLEAN", nullable: true },
        },
        required: ["gol_ani", "guven"],
      },
    },
    // Yalnız tüm video taramasında: maç dakikasını hesaplamak için.
    mac_baslangic: { type: "STRING", nullable: true },
    ikinci_yari_baslangic: { type: "STRING", nullable: true },
  },
  required: ["goller"],
};

/** Türkçe harfleri sadeleştirip küçültür (ad eşleştirme için). */
function norm(s: string) {
  return s.toLocaleLowerCase("tr")
    .replace(/ı/g, "i").replace(/ş/g, "s").replace(/ğ/g, "g")
    .replace(/ü/g, "u").replace(/ö/g, "o").replace(/ç/g, "c")
    .replace(/[^a-z0-9 ]/g, " ").replace(/\s+/g, " ").trim();
}

/**
 * YZ'nin verdiği ad / forma numarasını esameyle eşleştirir. Önce takım +
 * forma no, sonra ad: tam ad, soyad ya da (tek eşleşmeyse) ad.
 */
function matchPlayer(
  roster: RosterPlayer[],
  teamId: string | null,
  name: string | null | undefined,
  jersey: number | null | undefined,
): string | null {
  const pool = teamId ? roster.filter((p) => p.teamId === teamId) : roster;
  if (jersey != null && teamId) {
    const byNo = pool.filter((p) => p.jersey === jersey);
    if (byNo.length === 1) return byNo[0].id;
  }
  const n = norm(name ?? "");
  if (!n) return null;
  const words = n.split(" ");
  const full = pool.filter((p) => norm(p.name) === n);
  if (full.length === 1) return full[0].id;
  const last = words[words.length - 1];
  const bySurname = pool.filter((p) => {
    const w = norm(p.name).split(" ");
    return w[w.length - 1] === last;
  });
  if (bySurname.length === 1) return bySurname[0].id;
  if (words.length === 1) {
    const byFirst = pool.filter((p) => norm(p.name).split(" ")[0] === words[0]);
    if (byFirst.length === 1) return byFirst[0].id;
  }
  return null;
}

function goalsPrompt(
  home: string,
  away: string,
  window: Window | null,
  goals: GoalEvent[],
  roster: { home: RosterPlayer[]; away: RosterPlayer[] },
) {
  const lines = [
    "Bu bir amatör futbol maçının videosudur. Görevin maçtaki GOLLERİ bulmak.",
    "",
    `Ev sahibi: ${home}`,
    `Deplasman: ${away}`,
    "",
    "GOLÜ NASIL TESPİT EDECEKSİN",
    "1. Ekranda skor tabelası varsa, skorun değiştiği an bir goldür; golün",
    "   atıldığı asıl ana geri git (tabela genelde birkaç saniye sonra güncellenir).",
    "2. Golü görüntüden doğrula: topun ağlara gitmesi, sevinç, oyunun orta",
    "   sahadan yeniden başlaması. Spiker varsa anlatımı da kullan.",
    "3. Görmediğin bir golü uydurma; emin değilsen guven 'dusuk' olsun.",
    "",
    "TEKRARLAR GOL DEĞİLDİR",
    "Yayında goller çoğu zaman yeniden gösterilir: ağır çekim, farklı açı, tekrar",
    "geçiş grafiği ya da spikerin 'tekrar', 'bir daha izleyelim', 'tekrarda görüyoruz'",
    "demesi. Her golü yalnız bir kez, canlı (ilk) anıyla yaz; tekrarını ayrı gol",
    "olarak yazma. Gerçek golden sonra oyun orta sahadan yeniden başlar; başlamıyorsa",
    "o an büyük ihtimalle tekrardır. Tekrar olabilecek bir anı yazarsan tekrar: true",
    "ve guven 'dusuk' olsun.",
    "",
  ];
  if (window) {
    lines.push(
      `Sana videonun yalnızca ${fmt(window.start)} – ${fmt(window.end)} aralığı verildi.`,
      "TÜM ZAMANLARI VİDEONUN EN BAŞINDAN İTİBAREN (mutlak) yaz, bu aralığın",
      "başından itibaren değil.",
      "",
    );
  } else {
    lines.push(
      "Tüm videoyu tara; zamanları videonun başından itibaren yaz.",
      "Ayrıca maçın başlama vuruşunun (mac_baslangic) ve 2. yarının başlama",
      "vuruşunun (ikinci_yari_baslangic) videodaki anını yaz (SS:DD:ss).",
      "",
    );
  }
  const list = (ps: RosterPlayer[]) =>
    ps.map((p) => (p.jersey != null ? `${p.jersey} ${p.name}` : p.name)).join(", ");
  if (roster.home.length || roster.away.length) {
    lines.push(
      "Kadrolar (forma no + ad):",
      `- ${home}: ${list(roster.home) || "-"}`,
      `- ${away}: ${list(roster.away) || "-"}`,
      "",
    );
  }
  if (goals.length) {
    lines.push(
      window
        ? "Maç raporuna göre bu aralıkta şu goller var (dakika maç dakikasıdır, video zamanı değil):"
        : goals.some((g) => g.minute == null)
        ? "Maç raporundaki goller (dakika tutulmadı; giriliş sırasıyla):"
        : "Maç raporundaki goller (dakika maç dakikasıdır, video zamanı değil):",
    );
    for (const g of goals) {
      const extra = g.ownGoal ? " (kendi kalesine)" : g.penalty ? " (penaltı)" : "";
      lines.push(
        `- olay_no ${g.no}: ${g.minute != null ? `${g.minute}${g.added ? `+${g.added}` : ""}' ` : ""}${g.teamName}${g.player ? ` – ${g.player}` : ""}${extra}`,
      );
    }
    lines.push(
      "Bu golleri videoda bul ve her biri için olay_no'yu yaz. Eşleştirmeyi",
      "zamana ve takıma göre yap: spikerin söylediği oyuncu rapordakinden",
      "farklı olsa da o gol aynı goldür, olay_no'yu yine yaz (raporu esas al).",
      "Raporda olmayan bir gol görürsen olay_no'yu boş bırakarak ekle.",
      "",
    );
  }
  lines.push(
    "Her gol için:",
    "- gol_ani: topun çizgiyi geçtiği an (SS:DD:ss)",
    "- baslangic: golle sonuçlanan atağın başı (~10 sn önce)",
    "- bitis: sevinç başladıktan ~5 sn sonra",
    "- atan_takim: golü atan takımın adı (yukarıdaki adlardan biri)",
    "- mac_dakikasi: tabelada okunuyorsa maç süresi, yoksa boş",
    "- aciklama: kısa Türkçe açıklama; olay_no verdiysen oyuncu adı yazma",
    "  (golü atan maç raporundan gösterilir)",
    "- atan_oyuncu: golü atanın adı, yalnızca spiker söylüyorsa ya da",
    "  formasından kesin okunuyorsa (kadrodaki yazılışla); yoksa boş",
    "- forma_no: golü atanın forma numarası, kesin okunuyorsa; yoksa boş",
    "- guven: yuksek | orta | dusuk",
    "- tekrar: bu an bir tekrar görüntüsüyse true",
  );
  return lines.join("\n");
}

/** Gol dakikalarından taranacak video aralıkları (çakışanlar birleşir). */
function buildWindows(
  goals: GoalEvent[],
  period: number,
  kickoff: number | null,
  secondHalf: number | null,
  narrow = NARROW,
): Window[] {
  const raw: Window[] = goals.map((g) => {
    const minute = g.minute ?? 0;
    // Uzatma (30+2'): devre içinde süreye eklenir, devre değişmez.
    const extra = (g.added ?? 0) * 60;
    const firstHalf = minute <= period;
    let center: number;
    let before = narrow;
    let after = narrow;
    if (!firstHalf && secondHalf != null) {
      center = secondHalf + (minute - period) * 60 + extra;
    } else {
      center = (kickoff ?? 0) + minute * 60 + extra;
      if (kickoff == null || !firstHalf) {
        // Başlangıç bilinmiyor: geniş pencere; 2. yarıda devre arası da eklenir.
        before = WIDE;
        after = firstHalf ? WIDE : WIDE + HALFTIME_SLACK;
      }
    }
    return { start: Math.max(0, center - before), end: center + after, goals: [g] };
  });
  raw.sort((a, b) => a.start - b.start);
  const merged: Window[] = [];
  for (const w of raw) {
    const last = merged[merged.length - 1];
    if (last && w.start <= last.end) {
      last.end = Math.max(last.end, w.end);
      last.goals.push(...w.goals);
    } else {
      merged.push({ ...w, goals: [...w.goals] });
    }
  }
  return merged;
}

const CONFIDENCE: Record<string, string> = { yuksek: "high", orta: "medium", dusuk: "low" };

/** Kesit satırı (yazılmadan önce `_goal` gol anı, `_held` onay bekler). */
type ClipRow = Record<string, unknown> & { _goal: number; _held?: boolean };

/** Sıraya göre arama: ±5 dk'da bulunamayan gol, önceki ve sonraki bulunan
 * golün arasında aranır (maç detayına dakika yanlış girilmiş olabilir). */
function gapWindows(
  missing: GoalEvent[],
  rows: ClipRow[],
  goals: GoalEvent[],
  centre: (g: GoalEvent) => number | null,
  duration: number | null,
): Window[] {
  const noOf = new Map(goals.map((g) => [g.id, g.no]));
  const at = rows
    .filter((r) => !r._held && noOf.has(r.match_event_id as string))
    .map((r) => [noOf.get(r.match_event_id as string)!, r._goal] as const);
  const ws = new Map<string, Window>();
  for (const g of missing) {
    const before = at.filter(([n]) => n < g.no).map(([, t]) => t);
    const after = at.filter(([n]) => n > g.no).map(([, t]) => t);
    let start = before.length ? Math.max(...before) + GAP_AFTER : 0;
    let end = after.length ? Math.min(...after) - 5 : (duration ?? start + GAP_MAX);
    if (end - start > GAP_MAX) {
      const c = centre(g) ?? start + GAP_MAX / 2;
      start = Math.max(start, Math.min(c - GAP_MAX / 2, end - GAP_MAX));
      end = start + GAP_MAX;
    }
    start = Math.round(start);
    end = Math.round(end);
    if (end - start < 30) continue;
    const key = `${start}-${end}`;
    if (!ws.has(key)) ws.set(key, { start, end, goals: [] });
    ws.get(key)!.goals.push(g);
  }
  return [...ws.values()].sort((a, b) => a.start - b.start);
}

/** Aynı takımın REPLAY_GAP içindeki ikinci kesiti tekrar sayılır: onay
 * bekler. Gol bağlantısı varsa önceki (canlı) kesite geçer ya da serbest kalır. */
function holdReplays(rows: ClipRow[], used: Set<string>) {
  rows.sort((a, b) => a._goal - b._goal);
  rows.forEach((r, i) => {
    if (r._held || !r.team_id) return;
    const prev = rows.slice(0, i).reverse().find((p) =>
      !p._held && p.team_id === r.team_id && r._goal - p._goal < REPLAY_GAP
    );
    if (!prev) return;
    r._held = true;
    if (r.match_event_id) {
      if (prev.match_event_id == null) {
        for (const k of ["match_event_id", "player_id", "minute", "added_minute"]) prev[k] = r[k];
      } else {
        used.delete(r.match_event_id as string);
      }
      r.match_event_id = null;
      r.player_id = null;
    }
  });
}

/** Her takımın kesiti attığı gol sayısını geçmez: önce gole bağlı olanlar,
 * sonra güveni yüksek olanlar tutulur; fazlası onay bekler. */
function capByTeam(rows: ClipRow[], goals: GoalEvent[], sideOf: (g: GoalEvent) => string | null) {
  const count = new Map<string | null, number>();
  for (const g of goals) count.set(sideOf(g), (count.get(sideOf(g)) ?? 0) + 1);
  const teams = new Set(rows.map((r) => r.team_id as string | null).filter((t) => t));
  for (const team of teams) {
    const live = rows
      .filter((r) => r.team_id === team && !r._held)
      .sort((a, b) =>
        Number(a.match_event_id == null) - Number(b.match_event_id == null) ||
        (RANK[a.confidence as string] ?? 3) - (RANK[b.confidence as string] ?? 3) ||
        a._goal - b._goal
      );
    for (const r of live.slice(count.get(team) ?? 0)) r._held = true;
  }
  let kept = rows.filter((r) => r.team_id && !r._held).length;
  for (const r of rows) {
    if (r.team_id || r._held) continue;
    if (kept >= goals.length) r._held = true;
    else kept++;
  }
}

type RunOpts = {
  matchId: string;
  videoId: string;
  home: { id: string; name: string };
  away: { id: string; name: string };
  goals: GoalEvent[];
  period: number;
  kickoff: number | null;
  secondHalf: number | null;
  /** Uygulamada başlama / 2. yarı düdüğüne basılan an (ISO). */
  kickoffAt: string | null;
  secondHalfAt: string | null;
  limit: number;
  roster: RosterPlayer[];
  /** Sezon tercihi: kesitler doğrudan yayına girer. */
  autoPublish: boolean;
  auto: boolean;
  /** Onaylı yeniden tarama: başarılı bitince maçın tüm eski kesitleri silinir. */
  replace: boolean;
};

/** Tüm gollerin dakikası girilmiş mi? (pencereli tarama yapılabilir) */
function isTimed(goals: GoalEvent[]) {
  return goals.length > 0 && goals.every((g) => g.minute != null);
}

/** Videonun yaklaşık süresi (sn): başlangıç + iki devre + devre arası. */
function approxVideoLength(period: number, kickoff: number | null) {
  return (kickoff ?? 0) + (2 * period) * 60 + HALFTIME_SLACK;
}

async function run(opts: RunOpts) {
  const { matchId, videoId, home, away, goals, period } = opts;
  // Tüm gollerin dakikası varsa pencereli tarama; yoksa (halısaha) tüm video.
  const timed = isTimed(goals);
  const budget = new Budget(matchId, opts.limit);
  let { kickoff, secondHalf } = opts;
  try {
    // 1) Başlangıçlar elle verilmediyse sistem bulur (bkz. resolveStarts).
    const yt = await youtubeTiming(videoId);
    if (timed) {
      const needSecond = goals.some((g) => (g.minute ?? 0) > period);
      if (kickoff == null || (needSecond && secondHalf == null)) {
        const r = await resolveStarts(budget, {
          videoId,
          period,
          needSecond: needSecond && secondHalf == null,
          kickoffAt: opts.kickoffAt,
          secondHalfAt: opts.secondHalfAt,
          yt,
        });
        kickoff ??= r.kickoff;
        secondHalf ??= r.secondHalf;
        console.log("starts", matchId, r.source, kickoff, secondHalf);
      }
      await admin.from("match_highlight_jobs")
        .update({ kickoff_sec: kickoff, second_half_sec: secondHalf })
        .eq("match_id", matchId);
    }

    // Yayında olmayan goller (yayın açılmadan önce ya da video bittikten
    // sonra) taranmaz; hata sayılmaz, kesitleri olmaz.
    const inVideo = (g: GoalEvent) => {
      const t = goalVideoSec(g, period, kickoff, secondHalf);
      if (t == null) return true; // başlangıç bilinmiyor: taranır
      return t >= 15 && (yt.durationSec == null || t <= yt.durationSec - 5);
    };
    const covered = timed ? goals.filter(inVideo) : goals;
    if (timed && covered.length < goals.length) {
      console.log("outside stream", matchId, goals.length - covered.length);
    }

    // 2) Taranacak aralıklar; 3) tavan: büyük kısmı kaplıyorsa tüm video.
    let windows: (Window | null)[] = timed
      ? (covered.length ? buildWindows(covered, period, kickoff, secondHalf) : [])
      : [null];
    const coveredSec = windows.reduce((a, w) => a + (w ? w.end - w.start : 0), 0);
    const total = yt.durationSec ?? approxVideoLength(period, kickoff);
    if (timed && coveredSec > total * 0.7) windows = [null];

    const plannedCost = windows.reduce(
      (a, w) => a + (w ? estimateCost(w.end - w.start) : estimateCost(total, FULL_FPS)),
      0,
    );
    budget.ensure(plannedCost);

    const scanWindows = (ws: (Window | null)[]) => Promise.all(
      ws.map(async (w) => {
        const { data, usage } = await askGemini({
          videoId,
          prompt: goalsPrompt(home.name, away.name, w, w ? w.goals : goals, {
            home: opts.roster.filter((p) => p.teamId === home.id),
            away: opts.roster.filter((p) => p.teamId === away.id),
          }),
          schema: GOALS_SCHEMA,
          start: w?.start,
          end: w?.end,
          fps: w ? undefined : FULL_FPS,
        });
        await budget.record(w ? "goals" : "full", usage);
        const found = Array.isArray(data.goller) ? (data.goller as FoundGoal[]) : [];
        // Tüm video taramasında başlangıçlar bu yanıttan gelir.
        if (!w) {
          kickoff ??= toSec(data.mac_baslangic as string | null);
          secondHalf ??= toSec(data.ikinci_yari_baslangic as string | null);
        }
        return { w, found };
      }),
    );

    const results = await scanWindows(windows);

    const rows: ClipRow[] = [];
    const usedEvents = new Set<string>();
    const seenSec: number[] = [];
    const sideOf = (g: GoalEvent) =>
      g.ownGoal ? (g.teamId === home.id ? away.id : home.id) : g.teamId;
    const collect = (res: { w: Window | null; found: FoundGoal[] }[]) => {
    for (const { w, found } of res) {
      // Zamana göre: canlı gol tekrarından önce gelir, gol bağlantısını o alır.
      const ordered = [...found].sort((a, b) => (toSec(a.gol_ani) ?? 0) - (toSec(b.gol_ani) ?? 0));
      for (const f of ordered) {
        let goalSec = toSec(f.gol_ani);
        if (goalSec == null || f.tekrar === true) continue;
        // Model zamanı aralığın başından verdiyse mutlağa çevir.
        if (w && goalSec < w.start) goalSec += w.start;
        if (w && (goalSec < w.start - 30 || goalSec > w.end + 30)) continue;
        // Aynı gol iki pencereden gelmesin.
        if (seenSec.some((s) => Math.abs(s - goalSec!) < 20)) continue;
        seenSec.push(goalSec);

        let start = toSec(f.baslangic);
        let end = toSec(f.bitis);
        if (w && start != null && start < w.start) start += w.start;
        if (w && end != null && end < w.start) end += w.start;
        if (start == null || start > goalSec - 3 || start < goalSec - 30) start = goalSec - 12;
        // Bir gol kesiti 20 sn: golden 12 sn önce başlar, 8 sn sonra biter.
        start = Math.max(0, Math.max(start, goalSec - 12));
        end = start + CLIP_SEC;

        const teamName = (f.atan_takim ?? "").toLocaleLowerCase("tr");
        const foundTeam = teamName && home.name.toLocaleLowerCase("tr").includes(teamName)
          ? home.id
          : teamName && away.name.toLocaleLowerCase("tr").includes(teamName)
          ? away.id
          : null;
        let ev = f.olay_no != null
          ? goals.find((g) => g.no === f.olay_no && !usedEvents.has(g.id))
          : undefined;
        // Diğer takımın golüne bağlanmaz (kendi kalesine gol hariç).
        if (ev && foundTeam && !ev.ownGoal && sideOf(ev) !== foundTeam) ev = undefined;
        // YZ olay_no vermediyse (ör. spiker başka oyuncu adı söyledi) bu
        // aralıktaki kullanılmamış gol olayı eşleşir: önce aynı takım, tek
        // adaysa takım bilinmese de. Dakika ve oyuncu maç raporundan gelir.
        if (!ev && w) {
          const free = w.goals.filter((g) => !usedEvents.has(g.id));
          const same = foundTeam ? free.filter((g) => sideOf(g) === foundTeam) : [];
          ev = same[0] ?? (free.length === 1 && !foundTeam ? free[0] : undefined);
        }
        if (ev) usedEvents.add(ev.id);

        const teamId = ev ? sideOf(ev) : foundTeam;

        // Dakika: maç detayından; yoksa tabeladan; o da yoksa videodaki
        // başlangıç anlarından hesaplanır.
        let minuteRaw = ev?.minute ?? parseInt(String(f.mac_dakikasi ?? ""), 10);
        if (!Number.isFinite(minuteRaw) && kickoff != null && goalSec >= kickoff) {
          minuteRaw = secondHalf != null && goalSec >= secondHalf
            ? period + Math.floor((goalSec - secondHalf) / 60) + 1
            : Math.floor((goalSec - kickoff) / 60) + 1;
        }
        const playerId = ev?.playerId ??
          matchPlayer(opts.roster, teamId, f.atan_oyuncu, f.forma_no);
        rows.push({
          match_id: matchId,
          kind: "goal",
          match_event_id: ev?.id ?? null,
          team_id: teamId,
          player_id: playerId,
          minute: Number.isFinite(minuteRaw) ? minuteRaw : null,
          added_minute: ev?.added ?? null,
          video_id: videoId,
          start_sec: start,
          end_sec: end,
          description: (f.aciklama ?? "").trim() || null,
          confidence: CONFIDENCE[f.guven ?? ""] ?? null,
          status: opts.autoPublish ? "approved" : "pending",
          source: "ai",
          _goal: goalSec,
        });
      }
    }
    };
    collect(results);
    holdReplays(rows, usedEvents);

    // Görüntüsü bulunamayan goller: aralık bir kez genişletilip yeniden
    // taranır (bütçe yetmezse atlanır). Hâlâ yoksa hata verilmez; o gol
    // "yayında görüntü yok" sayılır, diğer kesitler yayınlanır.
    let missing = timed ? covered.filter((g) => !usedEvents.has(g.id)) : [];
    if (missing.length && windows.length && windows[0] != null) {
      const retry = buildWindows(missing, period, kickoff, secondHalf, RETRY_WINDOW);
      try {
        budget.ensure(retry.reduce((t, w) => t + estimateCost(w.end - w.start), 0));
        collect(await scanWindows(retry));
        holdReplays(rows, usedEvents);
      } catch (e) {
        console.warn("retry skipped", matchId, (e as Error).message);
      }
      missing = covered.filter((g) => !usedEvents.has(g.id));
    }
    // Dakika yanlış girilmiş olabilir: önceki ve sonraki bulunan golün arası.
    if (missing.length && windows.length && windows[0] != null) {
      const gaps = gapWindows(
        missing,
        rows,
        goals,
        (g) => goalVideoSec(g, period, kickoff, secondHalf),
        yt.durationSec ?? approxVideoLength(period, kickoff),
      );
      if (gaps.length) {
        try {
          budget.ensure(gaps.reduce((t, w) => t + estimateCost(w.end - w.start), 0));
          collect(await scanWindows(gaps));
          holdReplays(rows, usedEvents);
        } catch (e) {
          console.warn("gap search skipped", matchId, (e as Error).message);
        }
        missing = covered.filter((g) => !usedEvents.has(g.id));
      }
    }
    // Takım bazında sayı; tekrar şüphelileri ve fazlası düşük güvenle onay bekler.
    capByTeam(rows, goals, sideOf);
    let held = 0;
    for (const r of rows) {
      if (r._held) {
        r.confidence = "low";
        r.status = "pending";
        held++;
      }
      delete r._held;
      delete (r as Record<string, unknown>)._goal;
    }
    // Yayının kapsadığı gollerin yarısından azı bulunduysa yetkiliye haber.
    const foundGoals = covered.length - missing.length;
    const needsReview = timed && covered.length > 0 && foundGoals * 2 < covered.length;

    // Onaylı yeniden taramada maçın tüm eski kesitleri silinir (iş hata
    // verirse buraya gelinmez, eskiler kalır). Otomatik çalıştırmada yalnız
    // sorumlunun dokunmadığı YZ kesitleri silinir.
    const stale = admin.from("match_highlights").delete().eq("match_id", matchId);
    await (opts.replace ? stale : stale.eq("source", "ai").is("reviewed_by", null));
    if (rows.length) {
      const { error } = await admin.from("match_highlights").insert(rows);
      if (error) throw new Error(error.message);
    }
    await admin.from("match_highlight_jobs").update({
      status: "done",
      kickoff_sec: kickoff,
      second_half_sec: secondHalf,
      mode: windows.length && windows[0] == null ? "full" : "events",
      found: rows.length,
      missing: missing.length,
      needs_review: needsReview,
      cost_usd: Number(budget.spent.toFixed(5)),
      finished_at: new Date().toISOString(),
    }).eq("match_id", matchId);
    await logAttempt(
      matchId,
      opts.auto,
      "done",
      200,
      `${rows.length} kesit (${held} onay bekliyor), ${missing.length} eksik`,
    );
    if (needsReview) {
      await admin.rpc("highlights_review_notify", {
        p_match_id: matchId,
        p_text: `${covered.length} golden ${foundGoals} tanesi yayında bulundu; kesitleri kontrol edin.`,
      });
    }
  } catch (e) {
    console.error("video-highlights", matchId, (e as Error).message);
    await logAttempt(matchId, opts.auto, "run", null, (e as Error).message);
    await admin.from("match_highlight_jobs").update({
      status: "error",
      error: (e as Error).message.slice(0, 500),
      cost_usd: Number(budget.spent.toFixed(5)),
      finished_at: new Date().toISOString(),
    }).eq("match_id", matchId);
  }
}

/** Yalnız gizli anahtarla: her model için generateContent ve Interactions
 *  API'ye 30 sn'lik kısa bir YouTube aralığı sorar; durum ve istem birimi döner. */
async function probeModels(videoId: string, models: unknown) {
  const list = Array.isArray(models) && models.length
    ? models.map(String)
    : ["gemini-3-flash-preview", "gemini-3.5-flash", "gemini-3.8-flash", "gemini-flash-latest"];
  const url = `https://www.youtube.com/watch?v=${videoId}`;
  const q = "Bu videonun 10:00-10:30 aralığında ekrandaki skor tabelasında ne yazıyor? Tek cümle.";
  const out: Record<string, unknown>[] = [];
  for (const model of list) {
    for (const api of ["generateContent", "interactions"]) {
      try {
        const res = api === "generateContent"
          ? await fetch(
            `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
            {
              method: "POST",
              headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI_API_KEY },
              body: JSON.stringify({
                contents: [{
                  role: "user",
                  parts: [
                    { fileData: { fileUri: url }, videoMetadata: { startOffset: "600s", endOffset: "630s" } },
                    { text: q },
                  ],
                }],
                generationConfig: { mediaResolution: "MEDIA_RESOLUTION_LOW" },
              }),
            },
          )
          : await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              "x-goog-api-key": GEMINI_API_KEY,
              "Api-Revision": "2026-05-20",
            },
            body: JSON.stringify({
              model,
              input: [{ type: "text", text: q }, { type: "video", uri: url }],
            }),
          });
        const b = await res.json().catch(() => ({}));
        out.push({
          model,
          api,
          status: res.status,
          error: b?.error?.message ?? null,
          usage: b?.usageMetadata ?? b?.usage ?? null,
          text: String(
            b?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text ?? "").join("") ??
              JSON.stringify(b?.outputs ?? b?.output ?? "").slice(0, 400),
          ).slice(0, 300),
        });
      } catch (e) {
        out.push({ model, api, error: (e as Error).message });
      }
    }
  }
  return { videoId, results: out };
}

// Otomatik çağrının her yanıtı (bekleme dahil), elle çağrının hataları
// günlüğe yazılır.
Deno.serve(async (req) => {
  if (req.method !== "POST") return handle(req);
  const copy = req.clone();
  const res = await handle(req);
  const auto = !!req.headers.get("x-sync-secret");
  if (auto || res.status >= 400) {
    const body = await copy.json().catch(() => ({}));
    const matchId = String(body?.match_id ?? "").trim();
    if (matchId && !body?.probe) {
      const out = await res.clone().json().catch(() => ({}));
      const msg = out?.error ?? (out?.waiting ? `yayın: ${out.waiting}` : null);
      const stage = out?.ok ? "start" : out?.waiting ? "waiting" : "start-fail";
      await logAttempt(matchId, auto, stage, res.status, msg);
    }
  }
  return res;
});

async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST bekleniyor" }, 405);
  if (!GEMINI_API_KEY) return json({ error: "GEMINI_API_KEY ayarlı değil." }, 500);

  const auth = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
  });
  const body = await req.json().catch(() => ({}));
  const matchId = String(body?.match_id ?? "").trim();
  if (!matchId) return json({ error: "match_id eksik." }, 400);
  const kickoff = toSec(body?.kickoff_sec);
  const secondHalf = toSec(body?.second_half_sec);

  // Maç bitince veritabanı (highlights_auto_tick) gizli anahtarla çağırır.
  const syncGiven = req.headers.get("x-sync-secret") ?? "";
  let auto = false;
  if (syncGiven) {
    const { data: row } = await admin.from("app_private_settings")
      .select("value").eq("key", "highlights_sync_secret").maybeSingle();
    if (!row?.value || row.value !== syncGiven) {
      return json({ error: "Geçersiz anahtar." }, 401);
    }
    auto = true;
    // Model denemesi: hangi model/API YouTube videosunu gerçekten okuyor?
    if (body?.probe) return json(await probeModels(String(body.video_id ?? ""), body.models));
  }
  let userId: string | null = null;
  if (!auto) {
    const { data: userData } = await userClient.auth.getUser();
    if (!userData?.user) return json({ error: "Giriş gerekli." }, 401);
    userId = userData.user.id;
    const { data: allowed } = await userClient.rpc("owns_match", { p_match_id: matchId });
    if (allowed !== true) return json({ error: "Bu maç için yetkiniz yok." }, 403);
  }

  // Aynı maçta süren bir iş varsa (10 dk'dan yeni) yenisi başlatılmaz.
  const { data: job } = await admin.from("match_highlight_jobs")
    .select("status, started_at, scan_count").eq("match_id", matchId).maybeSingle();
  if (
    job?.status === "running" &&
    Date.now() - new Date(job.started_at).getTime() < 10 * 60 * 1000
  ) {
    return json({ error: "Bu maç için analiz zaten sürüyor." }, 409);
  }
  const scanCount = Number(job?.scan_count ?? 0);

  // Maç başı tarama sınırı (admin hariç). Otomatik denemeler hakka sayılmaz.
  if (!auto) {
    const { data: isAdmin } = await userClient.rpc("is_admin");
    if (isAdmin !== true) {
      const scanLimit = await readScanLimit();
      if (scanCount >= scanLimit) {
        return json({
          error: `Bu maç için tarama hakkı doldu (${scanCount}/${scanLimit}).`,
        }, 429);
      }
    }
  }

  // Yeniden taramada mevcut kesitlerin (elle düzeltilenler dahil) tamamı
  // silinir; bu yüzden uygulamada onaylanmış olmalı (replace: true). Onay
  // penceresi olmayan eski sürümler buradan geçemez.
  const replace = !auto && body?.replace === true;
  if (!auto && !replace) {
    const { count } = await admin.from("match_highlights")
      .select("id", { count: "exact", head: true }).eq("match_id", matchId);
    if ((count ?? 0) > 0) {
      return json({
        error: "Yeniden taramada mevcut kesitler silinir. Uygulamayı " +
          "güncelleyip tekrar deneyin.",
      }, 409);
    }
  }

  const { data: m } = await admin.from("matches")
    .select("id, season_id, home_team_id, away_team_id, kickoff_at, second_half_at")
    .eq("id", matchId).maybeSingle();
  if (!m) return json({ error: "Maç bulunamadı." }, 404);
  if (!(await seasonAiEnabled(admin, m.season_id, "clips"))) {
    return json({ error: "Bu sezonda gol videosu yakalama kapalı." }, 403);
  }
  const { data: pub } = await admin.from("seasons")
    .select("ai_clips_auto_publish").eq("id", m.season_id).maybeSingle();
  const autoPublish = pub?.ai_clips_auto_publish !== false;
  GEMINI_MODEL = await aiModel(admin, "clips", DEFAULT_MODEL);
  await refreshUsdTry(admin);

  const { data: links } = await admin.from("match_media")
    .select("url, created_at").eq("match_id", matchId).eq("media_type", "Maç Yayın Linki")
    .order("created_at", { ascending: false });
  const videoId = (links ?? []).map((l) => youtubeId(l.url ?? "")).find((x) => x) ?? null;
  if (!videoId) return json({ error: "Maçın YouTube yayın linki yok." }, 400);

  // Elle başlatmada da yayın sürüyorsa analiz başlamaz (video henüz tamam
  // değil, deneme boşa gider).
  if (!auto && (await youtubeLiveState(videoId)) === "live") {
    return json({
      error: "YouTube yayını hâlâ sürüyor. Yayın kapandıktan sonra tekrar deneyin.",
    }, 409);
  }

  // Otomatik: YouTube yayını hâlâ sürüyorsa beklenir; veritabanı dakikada bir
  // yeniden sorar. Bittiyse deneme sayılır ve analiz başlar.
  if (auto) {
    const state = await youtubeLiveState(videoId);
    if (state === "live" || state === "upcoming") {
      return json({ waiting: state }, 202);
    }
    const { data: att } = await admin.from("highlights_auto_attempts")
      .select("tries").eq("match_id", matchId).maybeSingle();
    await admin.from("highlights_auto_attempts").upsert({
      match_id: matchId,
      tries: (att?.tries ?? 0) + 1,
      called_at: new Date().toISOString(),
    });
  }

  const [{ data: teams }, { data: season }, { data: events, error: eventsError }] = await Promise.all([
    admin.from("teams").select("id, name").in("id", [m.home_team_id, m.away_team_id]),
    admin.from("seasons").select("match_period_duration").eq("id", m.season_id).maybeSingle(),
    admin.from("match_events")
      // match_events'te oyuncu adı sütunu yok; ad players'tan gelir. (Eski
      // sorgu olmayan sütunu istediği için hata dönüyor, maç dakikasız
      // sayılıp otomatik taranmıyordu.)
      .select("id, minute, added_minute, team_id, player_id, is_own_goal, is_penalty, " +
        "player:players!match_events_player_id_fkey(name, surname)")
      .eq("match_id", matchId).eq("event_type", "goal")
      .order("minute").order("added_minute", { nullsFirst: true }).order("created_at"),
  ]);
  // Goller okunamazsa maç dakikasız sanılıp tüm video taranmasın.
  if (eventsError) {
    return json({ error: `Goller okunamadı: ${eventsError.message}` }, 500);
  }
  const nameOf = (id: string) => (teams ?? []).find((t) => t.id === id)?.name ?? "";
  const home = { id: m.home_team_id, name: nameOf(m.home_team_id) || "Ev sahibi" };
  const away = { id: m.away_team_id, name: nameOf(m.away_team_id) || "Deplasman" };
  const period = Number(season?.match_period_duration) > 0
    ? Number(season!.match_period_duration)
    : 45;

  const goals: GoalEvent[] = (events ?? []).map((e, i) => ({
    no: i + 1,
    id: e.id,
    playerId: e.player_id ?? null,
    minute: e.minute == null ? null : Number(e.minute) || 0,
    added: Number((e as any).added_minute) > 0 ? Number((e as any).added_minute) : null,
    teamId: e.team_id,
    teamName: e.team_id === home.id ? home.name : e.team_id === away.id ? away.name : "",
    player: `${(e as any).player?.name ?? ""} ${(e as any).player?.surname ?? ""}`.trim(),
    ownGoal: !!e.is_own_goal,
    penalty: !!e.is_penalty,
  }));

  // Esame (yoksa sezon kadrosu): YZ'ye ad listesi + eşleştirme için.
  const rosterRows = (await admin.from("match_rosters")
    .select("player_id, team_id, jersey_number, players(name, surname)")
    .eq("match_id", matchId)).data ?? [];
  const squadRows = rosterRows.length ? [] : (await admin.from("season_team_players")
    .select("player_id, team_id, jersey_number, players(name, surname)")
    .eq("season_id", m.season_id)
    .in("team_id", [m.home_team_id, m.away_team_id])).data ?? [];
  // deno-lint-ignore no-explicit-any
  const roster: RosterPlayer[] = [...rosterRows, ...squadRows].map((r: any) => ({
    id: r.player_id,
    teamId: r.team_id,
    name: `${r.players?.name ?? ""} ${r.players?.surname ?? ""}`.trim(),
    jersey: r.jersey_number ?? null,
  })).filter((p) => p.id && p.name);

  // Sınırlar: en kötü durum tahmini (başlangıç bulunamazsa geniş pencereler
  // ya da tüm video) maç başı veya aylık sınırı aşıyorsa Gemini'ye gidilmez.
  const timed = isTimed(goals);
  // Dakikasız maçta tüm video taranır (pahalı): yalnız admin başlatabilir.
  if (!timed) {
    if (auto) return json({ error: "Dakikasız maç otomatik taranmaz." }, 400);
    const { data: isAdmin } = await userClient.rpc("is_admin");
    if (isAdmin !== true) {
      return json({ error: "Dakikası girilmemiş maçta YZ analizini yalnız admin başlatabilir." }, 403);
    }
  }
  const limits = await readLimits();
  const total = approxVideoLength(period, kickoff);
  const detectCost = timed
    ? (kickoff == null ? estimateCost(1200, DETECT_FPS) : 0) +
      (secondHalf == null ? estimateCost(1500, DETECT_FPS) : 0)
    : 0;
  const worstWindows = timed ? buildWindows(goals, period, kickoff, secondHalf) : [];
  const worstScan = timed
    ? Math.min(
      worstWindows.reduce((a, w) => a + estimateCost(w.end - w.start), 0),
      estimateCost(total),
    )
    : estimateCost(total, FULL_FPS);
  const worst = detectCost + worstScan;
  if (worst > limits.perMatch) {
    return json({
      error: `Tahmini maliyet (${worst.toFixed(2)} $) maç başı sınırı ` +
        `(${limits.perMatch.toFixed(2)} $) aşıyor. Videoda maçın ve 2. yarının ` +
        "başladığı anı girerek taranan süreyi kısaltın.",
    }, 400);
  }
  const spent = await spentThisMonth();
  if (spent + worst > limits.monthly) {
    return json({
      error: `Aylık YZ bütçesi doldu (${spent.toFixed(2)} / ${limits.monthly.toFixed(2)} $).`,
    }, 400);
  }

  await admin.from("match_highlight_jobs").upsert({
    match_id: matchId,
    status: "running",
    video_id: videoId,
    mode: timed ? "events" : "full",
    model: GEMINI_MODEL,
    found: null,
    error: null,
    cost_usd: 0,
    kickoff_sec: kickoff,
    second_half_sec: secondHalf,
    requested_by: userId,
    started_at: new Date().toISOString(),
    finished_at: null,
    scan_count: auto ? scanCount : scanCount + 1,
  });

  // Analiz birkaç dakika sürebilir; yanıt hemen döner, iş arka planda sürer.
  const task = run({
    matchId,
    videoId,
    home,
    away,
    goals,
    period,
    kickoff,
    secondHalf,
    kickoffAt: m.kickoff_at ?? null,
    secondHalfAt: m.second_half_at ?? null,
    limit: limits.perMatch,
    roster,
    autoPublish,
    auto,
    replace,
  });
  // deno-lint-ignore no-explicit-any
  const rt = (globalThis as any).EdgeRuntime;
  if (rt?.waitUntil) rt.waitUntil(task);
  else await task;

  return json({ ok: true, mode: timed ? "events" : "full", goals: goals.length }, 202);
}
