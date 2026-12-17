// Turnuvanın fotoğraf klasörü (Drive): Medya Künyesi ekranından okunur ve
// değiştirilir. Kayıt app_private_settings.drive_folder_leagues
// ({lig_id: kök klasör | null}) içinde; drive-sync bu turnuvanın aktif
// sezonları için hafta / maç klasörlerini oraya açar.
//
// İstek: { league_id, action: "get" | "set" | "shared" | "remove", link? }
//   get    : durum + servis hesabının e-postası
//   set    : klasör bağlantısı; servis hesabının klasörde Düzenleyen olduğu
//            denetlenir, sonra kaydedilir
//   shared : ortak LigMasasi klasörü (yalnız admin)
//   remove : klasör açma kapatılır
// Kök değişince turnuvanın eski klasör kayıtları unutulur
// (drive_forget_league); eski Drive'daki klasörlere dokunulmaz.
//
// JWT doğrulaması açık; yetki: admin ya da turnuvanın kurucu başkanı
// (owns_league). Gizli ayar: GOOGLE_DRIVE_SA_JSON.

import { createClient } from "jsr:@supabase/supabase-js@2";

const URL_ = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(URL_, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const DRIVE = "https://www.googleapis.com/drive/v3/files";
const FOLDER = "application/vnd.google-apps.folder";
const KEY = "drive_folder_leagues";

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

function serviceAccount(): { client_email?: string; private_key?: string } {
  return JSON.parse(Deno.env.get("GOOGLE_DRIVE_SA_JSON") ?? "{}");
}

async function accessToken(): Promise<string> {
  const sa = serviceAccount();
  if (!sa.client_email || !sa.private_key) throw new Error("GOOGLE_DRIVE_SA_JSON eksik.");
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email,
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
  if (!res.ok || !body.access_token) throw new Error("Drive belirteci alınamadı.");
  return body.access_token;
}

/// Bağlantıdan klasör kimliği: .../folders/<id>, ?id=<id> ya da çıplak kimlik.
function folderIdOf(link: string): string | null {
  const s = link.trim();
  const m = s.match(/\/folders\/([A-Za-z0-9_-]{10,})/) ?? s.match(/[?&]id=([A-Za-z0-9_-]{10,})/);
  if (m) return m[1];
  return /^[A-Za-z0-9_-]{10,}$/.test(s) ? s : null;
}

type Meta = { ok: true; name: string } | { ok: false; reason: string };

async function folderMeta(token: string, id: string): Promise<Meta> {
  const res = await fetch(
    `${DRIVE}/${id}?fields=name,mimeType,trashed,capabilities(canAddChildren)&supportsAllDrives=true`,
    { headers: { Authorization: `Bearer ${token}` } },
  );
  if (res.status === 404 || res.status === 403) return { ok: false, reason: "no_access" };
  const b = await res.json();
  if (!res.ok) return { ok: false, reason: "drive_error" };
  if (b.trashed) return { ok: false, reason: "trashed" };
  if (b.mimeType !== FOLDER) return { ok: false, reason: "not_folder" };
  if (!b.capabilities?.canAddChildren) return { ok: false, reason: "no_edit" };
  return { ok: true, name: String(b.name ?? "") };
}

async function readMap(): Promise<Record<string, string | null>> {
  const { data } = await admin.from("app_private_settings").select("value").eq("key", KEY).maybeSingle();
  try {
    const v = JSON.parse(data?.value ?? "{}");
    return v && typeof v === "object" && !Array.isArray(v) ? v : {};
  } catch (_) {
    return {};
  }
}

async function writeMap(map: Record<string, string | null>) {
  const { error } = await admin
    .from("app_private_settings")
    .upsert({ key: KEY, value: JSON.stringify(map), updated_at: new Date().toISOString() });
  if (error) throw error;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "bad_request" }, 405);
  let body: { league_id?: string; action?: string; link?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: "bad_request" }, 400);
  }
  const leagueId = String(body.league_id ?? "");
  const action = String(body.action ?? "get");
  if (!/^[0-9a-f-]{36}$/i.test(leagueId)) return json({ error: "bad_request" }, 400);

  // Yetki: çağıranın kendi oturumuyla.
  const user = createClient(URL_, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const [{ data: owns }, { data: isAdmin }] = await Promise.all([
    user.rpc("owns_league", { p_league_id: leagueId }),
    user.rpc("is_admin"),
  ]);
  if (owns !== true) return json({ error: "forbidden" }, 403);

  try {
    const map = await readMap();
    const has = Object.prototype.hasOwnProperty.call(map, leagueId);
    const before = has ? map[leagueId] : undefined;
    const saEmail = serviceAccount().client_email ?? "";

    if (action === "set") {
      const id = folderIdOf(String(body.link ?? ""));
      if (!id) return json({ error: "bad_link" }, 400);
      const token = await accessToken();
      const meta = await folderMeta(token, id);
      if (!meta.ok) return json({ error: meta.reason, sa_email: saEmail }, 400);
      map[leagueId] = id;
      await writeMap(map);
      if (before !== id) await admin.rpc("drive_forget_league", { p_league: leagueId });
      return json({ mode: "own", folder_id: id, folder_name: meta.name, sa_email: saEmail });
    }
    if (action === "shared") {
      if (isAdmin !== true) return json({ error: "forbidden" }, 403);
      map[leagueId] = null;
      await writeMap(map);
      if (before !== null) await admin.rpc("drive_forget_league", { p_league: leagueId });
      return json({ mode: "shared", sa_email: saEmail });
    }
    if (action === "remove") {
      delete map[leagueId];
      await writeMap(map);
      return json({ mode: "off", sa_email: saEmail });
    }

    // get
    if (!has) return json({ mode: "off", sa_email: saEmail });
    if (before == null) return json({ mode: "shared", sa_email: saEmail });
    const token = await accessToken();
    const meta = await folderMeta(token, before);
    return json({
      mode: "own",
      folder_id: before,
      folder_name: meta.ok ? meta.name : null,
      problem: meta.ok ? null : meta.reason,
      sa_email: saEmail,
    });
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : String(e) }, 500);
  }
});
