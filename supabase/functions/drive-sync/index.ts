// Drive'dan maç fotoğrafı alma (cron drive_sync_tick, 15 dk).
//
// app_private_settings.drive_root_folder_id klasörü (servis hesabıyla
// paylaşılmış) en çok 4 kat aşağı taranır. Adında maç kodu (#LM + maç
// kimliğinin ilk 6 hanesi) geçen klasördeki (ve alt klasörlerindeki)
// fotoğraflar 1600 piksel JPEG olarak media/matches/drive/ altına kopyalanır
// ve maça "Önemli An" (ekranda "Maçtan Fotoğraflar") olarak eklenir.
// drive_media_seen: alınan dosya bir daha alınmaz, uygulamada silinen geri
// gelmez.
//
// Önce izlenen sezonların klasör ağacı fikstürle eşitlenir (syncFolders):
// <kök> / <Turnuva Yıl [Alt Başlık]> / <N. Hafta> / <Ev - Dep | #LM…> /
// <Takım> Takım Fotosu (her iki takım için; drive_folders). İzlenen sezonlar:
// drive_folder_seasons + drive_folder_leagues ({lig: kendi kök klasörü|null},
// ligin aktif sezonları otomatik). drive_folder_from_week ({sezon: N}):
// o sezonda yalnız N. hafta ve sonrası açılır (2026-12-26 Bosphorus 12. hafta
// fotoğrafçıyla başladı). Değişen ya da silinen maçın klasörü boşsa
// silinip güncel haliyle yeniden açılır. Takım klasöründeki fotoğraf o
// takımın "Takım Fotosu" olur, maç klasöründeki diğerleri "Önemli An".
//
// Gizli ayar: GOOGLE_DRIVE_SA_JSON (servis hesabı anahtarı).
// JWT doğrulaması kapalı yayınlanır (`--no-verify-jwt`); çağrı
// `x-sync-secret` = app_private_settings.drive_sync_secret ile yetkilenir.

import { createClient } from "jsr:@supabase/supabase-js@2";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const DRIVE = "https://www.googleapis.com/drive/v3/files";
const FOLDER = "application/vnd.google-apps.folder";
const MAX_DEPTH = 4;
/// Bir çalıştırmada en çok bu kadar fotoğraf (süre sınırı); kalanı sonraki tura.
const MAX_FILES = 30;
const MEDIA_TYPE = "Önemli An";

type DriveFile = {
  id: string;
  name: string;
  mimeType: string;
  thumbnailLink?: string;
  size?: string;
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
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

async function children(token: string, parent: string): Promise<DriveFile[]> {
  const out: DriveFile[] = [];
  let page = "";
  do {
    const u = new URL(DRIVE);
    u.searchParams.set("q", `'${parent}' in parents and trashed = false`);
    u.searchParams.set("fields", "nextPageToken, files(id, name, mimeType, thumbnailLink, size)");
    u.searchParams.set("pageSize", "1000");
    u.searchParams.set("supportsAllDrives", "true");
    u.searchParams.set("includeItemsFromAllDrives", "true");
    if (page) u.searchParams.set("pageToken", page);
    const res = await driveFetch(u, { headers: { Authorization: `Bearer ${token}` } });
    const body = await res.json();
    if (!res.ok) throw new Error(`Drive listesi okunamadı: ${JSON.stringify(body)}`);
    out.push(...(body.files ?? []));
    page = body.nextPageToken ?? "";
  } while (page);
  return out;
}

async function createFolder(token: string, parent: string, name: string): Promise<string> {
  const res = await fetch(`${DRIVE}?supportsAllDrives=true&fields=id`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ name, mimeType: FOLDER, parents: [parent] }),
  });
  const body = await res.json();
  if (!res.ok || !body.id) throw new Error(`Klasör açılamadı (${name}): ${JSON.stringify(body)}`);
  return body.id;
}

const clean = (s: string) => s.replace(/[\/]/g, "-").replace(/\s+/g, " ").trim();

/// Drive'da silinmiş (elle) klasör işareti: yeniden açılmaz.
const GONE = "(silinmiş)";

type FolderRow = { key: string; folder_id: string; name: string | null; parent_id: string | null };

/// Drive'ın geçici 5xx / 429 hatalarında kısa beklemeyle en çok 3 deneme.
async function driveFetch(url: string | URL, init: RequestInit): Promise<Response> {
  let res = await fetch(url, init);
  for (let i = 1; i < 3 && (res.status >= 500 || res.status === 429); i++) {
    await res.body?.cancel();
    await new Promise((r) => setTimeout(r, 800 * i));
    res = await fetch(url, init);
  }
  return res;
}

async function driveMeta(token: string, id: string): Promise<{ name: string; parent: string } | null> {
  const res = await driveFetch(`${DRIVE}/${id}?fields=name,parents,trashed&supportsAllDrives=true`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (res.status === 404) return null;
  const body = await res.json();
  if (!res.ok) throw new Error(`Klasör okunamadı (${id}): ${JSON.stringify(body)}`);
  if (body.trashed) return null;
  return { name: String(body.name ?? ""), parent: String(body.parents?.[0] ?? "") };
}

async function deleteFolder(token: string, id: string): Promise<void> {
  const res = await driveFetch(`${DRIVE}/${id}?supportsAllDrives=true`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!res.ok && res.status !== 404) {
    throw new Error(`Klasör silinemedi (${id}): ${res.status} ${await res.text()}`);
  }
}

async function renameFolder(token: string, id: string, name: string): Promise<void> {
  const res = await fetch(`${DRIVE}/${id}?supportsAllDrives=true&fields=id`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ name }),
  });
  if (!res.ok) throw new Error(`Klasör adı değişmedi (${id}): ${res.status} ${await res.text()}`);
}

/// Klasörün (alt klasörler dahil) içinde dosya var mı; boş alt klasörler sayılmaz.
async function hasFiles(token: string, id: string, depth = 0): Promise<boolean> {
  const items = await children(token, id);
  if (items.some((f) => f.mimeType !== FOLDER)) return true;
  if (depth >= 3) return items.length > 0;
  for (const f of items) {
    if (await hasFiles(token, f.id, depth + 1)) return true;
  }
  return false;
}

type SyncReport = { created: number; removed: number; renamed: number; kept: string[] };

/// İzlenen sezonların klasör ağacını fikstürle eşitler:
/// <kök> / <Turnuva Yıl [Alt Başlık]> / <N. Hafta> / <Ev - Dep | #LM…> / <Takım> Takım Fotosu.
/// Eksikler açılır. Maçın takımı ya da haftası değiştiyse veya maç silindiyse
/// klasörü BOŞSA silinir ve güncel haliyle yeniden açılır; içinde dosya varsa
/// dokunulmaz. Maçı kalmayan boş hafta klasörü silinir.
async function syncFolders(
  token: string,
  tracked: Map<string, string>,
  fromWeek: Record<string, number> = {},
): Promise<SyncReport> {
  const rep: SyncReport = { created: 0, removed: 0, renamed: 0, kept: [] };
  if (!tracked.size) return rep;
  const { data: known } = await admin.from("drive_folders").select("key, folder_id, name, parent_id");
  const rows = new Map((known ?? []).map((r) => [r.key as string, r as FolderRow]));

  async function save(row: FolderRow) {
    const { error } = await admin.from("drive_folders").upsert(row);
    if (error) throw error;
    rows.set(row.key, row);
  }
  async function forget(keys: string[]) {
    if (!keys.length) return;
    const { error } = await admin.from("drive_folders").delete().in("key", keys);
    if (error) throw error;
    for (const k of keys) rows.delete(k);
  }
  /// Eski kayıtlarda ad / üst klasör yok: bir kez Drive'dan okunur.
  async function backfill(row: FolderRow): Promise<FolderRow> {
    if (row.name != null) return row;
    const meta = await driveMeta(token, row.folder_id);
    const next = { ...row, name: meta?.name ?? GONE, parent_id: meta?.parent ?? "" };
    await save(next);
    return next;
  }
  /// Sezon / hafta klasörü: yoksa açılır, adı değiştiyse yeniden adlandırılır.
  async function ensure(key: string, parent: string, name: string, rename = false): Promise<string> {
    let row = rows.get(key);
    if (row) {
      row = await backfill(row);
      if (rename && row.name !== GONE && row.name !== name) {
        await renameFolder(token, row.folder_id, name);
        await save({ ...row, name });
        rep.renamed++;
      }
      return row.folder_id;
    }
    const id = await createFolder(token, parent, name);
    await save({ key, folder_id: id, name, parent_id: parent });
    rep.created++;
    return id;
  }
  const teamKeysOf = (matchId: string) => [...rows.keys()].filter((k) => k.startsWith(`team:${matchId}:`));
  /// Maç klasörünü (ve takım alt klasörlerini) boşsa siler; silindiyse true.
  async function dropIfEmpty(row: FolderRow, label: string): Promise<boolean> {
    if (await hasFiles(token, row.folder_id)) {
      rep.kept.push(label);
      return false;
    }
    await deleteFolder(token, row.folder_id);
    await forget([row.key, ...teamKeysOf(row.key.slice("match:".length))]);
    rep.removed++;
    return true;
  }

  for (const [seasonId, root] of tracked) {
    const { data: season } = await admin
      .from("seasons")
      .select("id, season_year, subtitle, leagues(name)")
      .eq("id", seasonId)
      .maybeSingle();
    if (!season) continue;
    // deno-lint-ignore no-explicit-any
    const league = clean(String((season as any).leagues?.name ?? "Turnuva"));
    const seasonName = clean(
      [league, season.season_year, season.subtitle].filter((x) => x != null && String(x).trim()).join(" "),
    );
    const seasonDir = await ensure(`season:${seasonId}`, root, seasonName, true);
    const { data: matches } = await admin
      .from("matches")
      .select("id, week, home_team_id, away_team_id")
      .eq("season_id", seasonId)
      .is("deleted_at", null)
      .order("week")
      .order("match_date");
    const min = Number(fromWeek[seasonId]);
    const list = (matches ?? []).filter((m) => !(min > 0) || (m.week != null && m.week >= min));
    const teamIds = [...new Set(list.flatMap((m) => [m.home_team_id, m.away_team_id]).filter(Boolean))];
    const { data: teams } = teamIds.length
      ? await admin.from("teams").select("id, name").in("id", teamIds)
      : { data: [] as { id: string; name: string }[] };
    const teamName = new Map((teams ?? []).map((t) => [t.id, clean(String(t.name ?? ""))]));
    const weeks = new Set<number>();

    for (const m of list) {
      if (m.week != null) weeks.add(m.week);
      const parent = m.week == null
        ? seasonDir
        : await ensure(`week:${seasonId}:${m.week}`, seasonDir, `${m.week}. Hafta`);
      const code = m.id.replace(/-/g, "").slice(0, 6).toUpperCase();
      const name = `${teamName.get(m.home_team_id) ?? "Ev Sahibi"} - ${
        teamName.get(m.away_team_id) ?? "Deplasman"
      } | #LM${code}`;
      const sides = [m.home_team_id, m.away_team_id].filter(Boolean) as string[];
      const key = `match:${m.id}`;
      let row = rows.get(key);
      if (row) {
        row = await backfill(row);
        if (row.name === GONE) continue;
        const stale = teamKeysOf(m.id).some((k) => !sides.includes(k.split(":")[2]));
        const changed = row.name !== name || row.parent_id !== parent || stale;
        if (changed && !(await dropIfEmpty(row, name))) continue;
      }
      const dir = await ensure(key, parent, name);
      for (const t of sides) {
        await ensure(`team:${m.id}:${t}`, dir, `${teamName.get(t) ?? "Takım"} Takım Fotosu`);
      }
    }

    // Maçı kalmayan hafta klasörü: tamamen boşsa silinir.
    for (const key of [...rows.keys()].filter((k) => k.startsWith(`week:${seasonId}:`))) {
      const n = Number(key.split(":")[2]);
      if (weeks.has(n)) continue;
      const row = rows.get(key)!;
      if ((await children(token, row.folder_id)).length) continue;
      await deleteFolder(token, row.folder_id);
      await forget([key]);
      rep.removed++;
    }
  }

  // Silinen maçların klasörleri: boşsa silinir.
  const matchKeys = [...rows.keys()].filter((k) => k.startsWith("match:"));
  const alive = new Set<string>();
  for (let i = 0; i < matchKeys.length; i += 100) {
    const ids = matchKeys.slice(i, i + 100).map((k) => k.slice("match:".length));
    const { data } = await admin.from("matches").select("id").in("id", ids).is("deleted_at", null);
    for (const r of data ?? []) alive.add(r.id as string);
  }
  for (const key of matchKeys) {
    if (alive.has(key.slice("match:".length))) continue;
    let row = rows.get(key)!;
    row = await backfill(row);
    if (row.name === GONE) continue;
    await dropIfEmpty(row, `${row.name} (silinen maç)`);
  }
  return rep;
}

function codeOf(name: string): string | undefined {
  return name.match(/#LM([0-9a-f]{6})\b/i)?.[1]?.toLowerCase();
}

const fold = (s: string) =>
  s.toLocaleLowerCase("tr").replace(/ı/g, "i").normalize("NFD").replace(/[\u0300-\u036f]/g, "")
    .replace(/\s+/g, " ").trim();

type Found = { file: DriveFile; teamId?: string };

/// Klasörün (ve alt klasörlerinin) fotoğrafları. Takım klasörü (açtığımız
/// ya da adı "<Takım> Takım Fotosu" olan) altındakiler o takıma bağlanır.
async function imagesUnder(
  token: string,
  folderId: string,
  teamOf: (folder: DriveFile) => string | undefined,
  depth = 0,
  teamId?: string,
): Promise<Found[]> {
  const items = await children(token, folderId);
  const found: Found[] = items
    .filter((f) => f.mimeType.startsWith("image/"))
    .map((file) => ({ file, teamId }));
  if (depth < 2) {
    for (const f of items.filter((f) => f.mimeType === FOLDER)) {
      found.push(...await imagesUnder(token, f.id, teamOf, depth + 1, teamId ?? teamOf(f)));
    }
  }
  return found;
}

/// 1600 piksel JPEG: Drive'ın küçük resmi (dönüş düzeltilmiş); yoksa orijinal.
async function photoBytes(token: string, f: DriveFile): Promise<{ bytes: Uint8Array; type: string }> {
  const auth = { Authorization: `Bearer ${token}` };
  if (f.thumbnailLink) {
    const url = f.thumbnailLink.replace(/=s\d+(-[a-z0-9-]+)?$/i, "=s1600");
    const res = await fetch(url, { headers: auth });
    const type = res.headers.get("content-type") ?? "";
    if (res.ok && type.startsWith("image/")) {
      return { bytes: new Uint8Array(await res.arrayBuffer()), type };
    }
  }
  if (Number(f.size ?? 0) > 8 * 1024 * 1024) throw new Error("Dosya çok büyük ve küçük resmi yok.");
  const res = await fetch(`${DRIVE}/${f.id}?alt=media&supportsAllDrives=true`, { headers: auth });
  if (!res.ok) throw new Error(`İndirilemedi (${res.status}).`);
  return { bytes: new Uint8Array(await res.arrayBuffer()), type: f.mimeType };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST bekleniyor." }, 405);
  const { data: settings } = await admin
    .from("app_private_settings")
    .select("key, value")
    .in("key", [
      "drive_sync_secret",
      "drive_root_folder_id",
      "drive_folder_seasons",
      "drive_folder_leagues",
      "drive_folder_from_week",
    ]);
  const s = Object.fromEntries((settings ?? []).map((r) => [r.key, r.value]));
  const given = req.headers.get("x-sync-secret") ?? "";
  if (!s.drive_sync_secret || given !== s.drive_sync_secret) return json({ error: "Yetkisiz." }, 401);
  if (!s.drive_root_folder_id) return json({ error: "Kök klasör yok." }, 400);

  const report = {
    created: 0,
    removed: 0,
    renamed: 0,
    kept: [] as string[],
    folders: 0,
    added: 0,
    skipped: [] as string[],
    errors: [] as string[],
  };
  const root = s.drive_root_folder_id as string;
  const roots = new Set<string>([root]);
  try {
    const token = await accessToken();
    try {
      // İzlenen sezon → kök klasör: drive_folder_seasons (genel kök) +
      // drive_folder_leagues'teki liglerin silinmemiş aktif sezonları.
      const tracked = new Map<string, string>();
      const seasons = JSON.parse(s.drive_folder_seasons ?? "[]");
      for (const id of Array.isArray(seasons) ? seasons : []) tracked.set(String(id), root);
      const leagues = JSON.parse(s.drive_folder_leagues ?? "{}") as Record<string, string | null>;
      const leagueIds = Object.keys(leagues ?? {});
      if (leagueIds.length) {
        const { data: rows } = await admin
          .from("seasons")
          .select("id, league_id")
          .in("league_id", leagueIds)
          .eq("is_active", true)
          .is("deleted_at", null);
        for (const r of rows ?? []) {
          const own = leagues[r.league_id as string];
          if (own) roots.add(own);
          tracked.set(r.id as string, own || root);
        }
      }
      const fromWeek = JSON.parse(s.drive_folder_from_week ?? "{}") as Record<string, number>;
      const sync = await syncFolders(token, tracked, fromWeek ?? {});
      Object.assign(report, sync);
    } catch (e) {
      report.errors.push(e instanceof Error ? e.message : String(e));
    }

    // Kodlu maç klasörlerini bul (genel kök + turnuvaların kendi kökleri).
    const matchFolders: { id: string; name: string; code: string }[] = [];
    let level = [...roots];
    for (let depth = 0; depth < MAX_DEPTH && level.length; depth++) {
      const next: string[] = [];
      for (const parent of level) {
        for (const f of await children(token, parent)) {
          if (f.mimeType !== FOLDER) continue;
          const code = codeOf(f.name);
          if (code) matchFolders.push({ id: f.id, name: f.name, code });
          else next.push(f.id);
        }
      }
      level = next;
    }
    report.folders = matchFolders.length;

    const { data: teamKeys } = await admin.from("drive_folders").select("key, folder_id").like("key", "team:%");
    const teamFolders = new Map((teamKeys ?? []).map((r) => [r.key as string, r.folder_id as string]));

    let budget = MAX_FILES;
    for (const folder of matchFolders) {
      if (budget <= 0) break;
      const { data: matchId } = await admin.rpc("drive_match_by_code", { p_code: folder.code });
      if (!matchId) {
        report.skipped.push(`${folder.name}: maç bulunamadı`);
        continue;
      }
      const { data: match } = await admin
        .from("matches")
        .select("home_team_id, away_team_id")
        .eq("id", matchId)
        .single();
      const sides = [match?.home_team_id, match?.away_team_id].filter(Boolean) as string[];
      const { data: teamRows } = await admin.from("teams").select("id, name").in("id", sides);
      const teamFolder = new Map(
        sides.map((t) => [teamFolders.get(`team:${matchId}:${t}`), t] as const).filter(([f]) => f),
      );
      const teamOf = (f: DriveFile) => {
        const known = teamFolder.get(f.id);
        if (known) return known;
        const n = fold(f.name);
        if (!n.includes("takim foto")) return undefined;
        return (teamRows ?? []).find((t) => n.startsWith(fold(String(t.name ?? ""))))?.id;
      };
      const found = await imagesUnder(token, folder.id, teamOf);
      if (!found.length) continue;
      const { data: seenRows } = await admin
        .from("drive_media_seen")
        .select("file_id")
        .in("file_id", found.map((x) => x.file.id));
      const seen = new Set((seenRows ?? []).map((r) => r.file_id));
      for (const { file: f, teamId } of found) {
        if (budget <= 0) break;
        if (seen.has(f.id)) continue;
        budget--;
        // Önce sahiplen: aynı anda iki çalıştırma aynı dosyayı almasın.
        const { error: claimErr } = await admin
          .from("drive_media_seen")
          .insert({ file_id: f.id, match_id: matchId, folder_name: folder.name });
        if (claimErr) continue;
        try {
          const { bytes, type } = await photoBytes(token, f);
          const ext = type.includes("png") ? "png" : type.includes("webp") ? "webp" : "jpg";
          const path = `matches/drive/${matchId}/${f.id}.${ext}`;
          const up = await admin.storage.from("media").upload(path, bytes, {
            contentType: type,
            cacheControl: "31536000",
            upsert: true,
          });
          if (up.error) throw up.error;
          const url = admin.storage.from("media").getPublicUrl(path).data.publicUrl;
          const { data: media, error } = await admin
            .from("match_media")
            .insert({
              match_id: matchId,
              media_type: teamId ? "Takım Fotosu" : MEDIA_TYPE,
              team_id: teamId ?? null,
              url,
              // Not 26: orijinali indirmek için Drive dosyası.
              drive_file_id: f.id,
            })
            .select("id")
            .single();
          if (error) {
            await admin.storage.from("media").remove([path]);
            throw error;
          }
          await admin.from("drive_media_seen").update({ media_id: media.id }).eq("file_id", f.id);
          report.added++;
        } catch (e) {
          // Sahiplenme geri alınır, sonraki turda yeniden denenir.
          await admin.from("drive_media_seen").delete().eq("file_id", f.id);
          report.errors.push(`${folder.name}/${f.name}: ${e instanceof Error ? e.message : JSON.stringify(e)}`);
        }
      }
    }
  } catch (e) {
    report.errors.push(e instanceof Error ? e.message : String(e));
  }
  if (report.created || report.removed || report.renamed || report.added || report.errors.length) {
    console.log(JSON.stringify(report));
  }
  return json(report);
});
