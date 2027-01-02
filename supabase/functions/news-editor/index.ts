// Spor editörü haberi: maç öncesi / maç sonrası otomatik haberin metnini
// Gemini yazar. Veritabanındaki news_editor_notify tetikleyicisi çağırır
// (x-push-secret başlığı zorunlu). Yapay Zekâ Yönetimi'nden
// ai_news_pre_mode / ai_news_post_mode = off | flash | pro.
//  * Flash her zaman uzun düşünür (thinkingLevel high); Pro varsayılanla.
//  * Yazılan her isim / skor / dakika, verilen veriyle karşılaştırılır;
//    uyuşmazsa bir kez daha denenir, yine olmazsa haber değişmez.
//  * Elle düzenlenmiş manşet / metin ve aynı veriyle yeniden üretim korunur.
//  * Deneme: {match_id, kind: "pre"|"post", model, dry_run: true} metni yazmadan döndürür.
//  * Günün maçları (day_preview, 2+ maç): tek paragraf toplu ön haber; üç
//    editör üslubu tarihe göre sırayla döner. Deneme: {news_id, dry_run: true}.
// deno-lint-ignore-file no-explicit-any

import { createClient } from "jsr:@supabase/supabase-js@2.118.0";
import { refreshUsdTry, seasonAiEnabled } from "../_shared/ai_settings.ts";

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const SECRET = Deno.env.get("PUSH_SECRET") ?? "";
const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

const MODELS: Record<string, string> = {
  flash: "gemini-flash-latest",
  pro: "gemini-pro-latest",
};
const PRICE: Record<string, [number, number]> = { flash: [0.5, 3.0], pro: [2.0, 12.0] };
const DAYS = ["Pazar", "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi"];
const MONTHS = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"];

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// --- Yardımcılar -----------------------------------------------------------

async function fetchAll(build: () => any): Promise<any[]> {
  const out: any[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await build().range(from, from + 999);
    if (error) throw new Error(error.message);
    out.push(...(data ?? []));
    if ((data ?? []).length < 1000) break;
  }
  return out;
}

function dateText(d: string | null, t: string | null): string {
  if (!d) return "";
  const dt = new Date(d + "T12:00:00");
  return `${dt.getDate()} ${MONTHS[dt.getMonth()]} ${dt.getFullYear()} ${DAYS[dt.getDay()]}` +
    (t ? ` ${String(t).slice(0, 5)}` : "");
}

const when = (m: any) => `${m.match_date ?? ""} ${m.match_time ?? "00:00"}`;

type Row = { n: string; o: number; w: number; d: number; l: number; g: number; b: number; p: number };

function buildTable(matches: any[], names: Map<string, string>): (Row & { sira: number; id: string })[] {
  const T = new Map<string, Row>();
  for (const m of matches) {
    for (const [tid, f, a] of [
      [m.home_team_id, m.home_score, m.away_score],
      [m.away_team_id, m.away_score, m.home_score],
    ] as [string, number, number][]) {
      const r = T.get(tid) ?? { n: names.get(tid) ?? "", o: 0, w: 0, d: 0, l: 0, g: 0, b: 0, p: 0 };
      r.o++; r.g += f; r.b += a;
      if (f > a) { r.w++; r.p += 3; } else if (f === a) { r.d++; r.p++; } else r.l++;
      T.set(tid, r);
    }
  }
  return [...T.entries()]
    .sort((x, y) => y[1].p - x[1].p || (y[1].g - y[1].b) - (x[1].g - x[1].b) || y[1].g - x[1].g)
    .map(([id, r], i) => ({ id, sira: i + 1, ...r }));
}

function rowText(r: (Row & { sira: number }) | undefined) {
  if (!r) return null;
  return {
    sira: r.sira, oynanan: r.o, galibiyet: r.w, beraberlik: r.d, maglubiyet: r.l,
    atilan: r.g, yenilen: r.b, averaj: r.g - r.b, puan: r.p,
  };
}

/** Takımın son maçları (yeniden eskiye) ve güncel seri. */
function formOf(tid: string, finished: any[], names: Map<string, string>, limit = 5) {
  const list = finished
    .filter((m) => m.home_team_id === tid || m.away_team_id === tid)
    .sort((a, b) => when(b).localeCompare(when(a)))
    .slice(0, limit);
  const res = list.map((m) => {
    const home = m.home_team_id === tid;
    const f = home ? m.home_score : m.away_score;
    const a = home ? m.away_score : m.home_score;
    return {
      hafta: m.week,
      rakip: names.get(home ? m.away_team_id : m.home_team_id) ?? "",
      skor: `${f}-${a}`,
      sonuc: f > a ? "G" : f === a ? "B" : "M",
    };
  });
  let seri = "";
  if (res.length) {
    const first = res[0].sonuc;
    let n = 0;
    for (const r of res) { if (r.sonuc === first) n++; else break; }
    if (first === "G") seri = `${n} maçtır kazanıyor`;
    else if (first === "M") seri = `${n} maçtır kaybediyor`;
    else seri = `${n} maçtır beraberlik`;
    let unb = 0;
    for (const r of res) { if (r.sonuc !== "M") unb++; else break; }
    if (first !== "M" && unb > n) seri += `, ${unb} maçtır yenilmiyor`;
    let win = 0;
    for (const r of res) { if (r.sonuc !== "G") win++; else break; }
    if (first !== "G" && win > n) seri += `, ${win} maçtır kazanamıyor`;
  }
  return { son_maclar: res, seri };
}

// --- Veri paketi -----------------------------------------------------------

// Onaylı önemli anlar (özete girenler): yalnız tür, dakika, oyuncu ve takım.
// Anın açıklama yazısı otomatik taramadan gelir ve hatalı olabilir: editöre
// gönderilmez. Kurtarışta oyuncu kaleci; şutu çeken ayrı alan (shooter_id).
const MOMENT_TR: Record<string, string> = {
  save: "kurtarış",
  post: "direkten dönen şut",
  miss: "kıl payı auta giden şut",
  red: "kırmızı kart",
  penalty: "kaçan penaltı",
};
async function keyMomentsOf(matchId: string, homeId: string, homeName: string, awayName: string) {
  const { data: ks } = await admin.from("key_moments").select("*")
    .eq("match_id", matchId).eq("status", "approved").order("minute");
  const list = (ks ?? []).filter((k: any) => MOMENT_TR[k.moment_type] && k.moment_type !== "red");
  if (!list.length) return [];
  const { data: rs } = await admin.from("match_rosters").select("player_id, team_id, pos_x, is_starting")
    .eq("match_id", matchId);
  const team = new Map<string, string>();
  const keeper = new Set<string>();
  for (const r of rs ?? []) {
    team.set(r.player_id, r.team_id);
    if (r.is_starting && Number(r.pos_x) === 0) keeper.add(r.player_id);
  }
  const ids = [...new Set(list.flatMap((k: any) => [k.player_id, k.shooter_id]).filter(Boolean))];
  const nm = new Map<string, string>();
  if (ids.length) {
    const { data: ps } = await admin.from("players").select("id, name, surname").in("id", ids);
    for (const p of ps ?? []) nm.set(p.id, `${p.name ?? ""} ${p.surname ?? ""}`.trim());
  }
  const tName = (tid?: string | null) => (!tid ? null : tid === homeId ? homeName : awayName);
  return list.map((k: any) => {
    const dakika = k.minute == null ? null : `${k.minute}${k.added_minute ? `+${k.added_minute}` : ""}`;
    const pTeam = tName(team.get(k.player_id) ?? k.team_id);
    const o: Record<string, unknown> = { tur: MOMENT_TR[k.moment_type], dakika };
    if (k.moment_type === "save") {
      // Oyuncu kaleci değilse (esamede kalede başlamadı) şutu çeken odur.
      const isKeeper = !k.player_id || keeper.has(k.player_id) || !!k.shooter_id;
      if (k.player_id && isKeeper) o.kaleci = { oyuncu: nm.get(k.player_id) ?? "", takim: pTeam };
      else if (!k.player_id && k.team_id) o.kurtaran_takim = tName(k.team_id);
      const sid = k.shooter_id ?? (!isKeeper ? k.player_id : null);
      if (sid) o.sutu_ceken = { oyuncu: nm.get(sid) ?? "", takim: tName(team.get(sid) ?? null) };
    } else if (k.player_id) {
      o.oyuncu = nm.get(k.player_id) ?? "";
      o.takim = pTeam;
    } else if (k.team_id) {
      o.takim = tName(k.team_id);
    }
    return o;
  });
}

async function buildPack(matchId: string, kind: "pre" | "post") {
  const { data: m, error } = await admin.from("matches").select(
    "id, season_id, group_id, week, match_date, match_time, status, home_score, away_score, home_pens, away_pens, referee_name, home_team_id, away_team_id, tiebreak, cup_name, cup_round, playoff_bracket_id, playoff_tie_code, playoff_leg, pitches(name), seasons(name, match_period_duration, leagues(name, status, is_active))",
  ).eq("id", matchId).maybeSingle();
  if (error || !m) throw new Error("Maç bulunamadı.");
  const league = (m as any).seasons?.leagues;
  if (league?.status === "passive" || league?.is_active === false) return null;
  const dur = Number((m as any).seasons?.match_period_duration) || 30;

  const all = await fetchAll(() => {
    let q = admin.from("matches").select(
      "id, week, match_date, match_time, status, home_score, away_score, home_team_id, away_team_id, group_id, tiebreak, playoff_bracket_id, pitches(name)",
    ).eq("season_id", m.season_id).is("deleted_at", null).order("id");
    if (m.group_id) q = q.eq("group_id", m.group_id);
    return q;
  });
  const teamIds = [...new Set(all.flatMap((x) => [x.home_team_id, x.away_team_id]))];
  const { data: teams } = await admin.from("teams").select("id, name").in("id", teamIds);
  const names = new Map<string, string>((teams ?? []).map((t: any) => [t.id, t.name]));

  const isFin = (x: any) => x.status === "finished" && x.home_score != null && x.away_score != null;
  // Puan durumu yalnız lig maçlarından: eleme (Play-Off) ve eşitlik (tiebreak)
  // maçları puan tablosuna sayılmaz (uygulamadaki Puan Durumu ile aynı).
  const inLeague = (x: any) => !x.tiebreak && !x.playoff_bracket_id;
  // Eleme maçı: hafta / puan / sıralama yarışı yerine tur, kupa ve eşleşme.
  const ko = !!(m.playoff_bracket_id || ((m as any).cup_round && m.tiebreak));
  // Kronolojik sıra: ertelenmiş maç haftasından sonra oynanınca puan durumu,
  // seri ve gol sayıları maçın OYNANDIĞI ana göre hesaplanır (hafta numarasına
  // göre değil). Tarihi olmayan maçta hafta sırasına düşülür.
  const playedBefore = (x: any) =>
    x.match_date && m.match_date ? when(x) < when(m) : (x.week ?? 0) < (m.week ?? 0);
  const before = all.filter((x) => isFin(x) && x.id !== m.id && playedBefore(x));
  const upto = kind === "post"
    ? all.filter((x) => isFin(x) && (x.id === m.id || playedBefore(x)))
    : before;
  const dayNo = (d: any) => (d ? Math.floor(Date.parse(String(d).slice(0, 10)) / 86400000) : NaN);
  const weekMates = all.filter((x) => x.id !== m.id && x.week === m.week && x.match_date);
  const lateDays = weekMates.length && m.match_date
    ? Math.min(...weekMates.map((x) => dayNo(m.match_date) - dayNo(x.match_date)))
    : 0;
  const makeUp = !ko && lateDays >= 4;

  // Olaylar
  const finIds = all.filter(isFin).map((x) => x.id);
  const events = finIds.length
    ? await fetchAll(() =>
      admin.from("match_events").select(
        "id, match_id, team_id, player_id, assist_player_id, event_type, minute, added_minute, is_own_goal, is_penalty",
      ).in("match_id", finIds).in("event_type", ["goal", "yellow_card", "red_card", "man_of_the_match"]).order("id")
    )
    : [];
  const pids = [...new Set(events.flatMap((e) => [e.player_id, e.assist_player_id]).filter(Boolean))];
  const pname = new Map<string, string>();
  for (let i = 0; i < pids.length; i += 150) {
    const { data: ps } = await admin.from("players").select("id, name, surname").in("id", pids.slice(i, i + 150));
    for (const p of ps ?? []) pname.set(p.id, `${p.name ?? ""} ${p.surname ?? ""}`.trim());
  }
  const goalsOf = (e: any) => e.event_type === "goal";
  const beforeIds = new Set(before.map((x) => x.id));
  const uptoIds = new Set([...beforeIds, m.id]);

  function tally(ids: Set<string>, field: "player_id" | "assist_player_id") {
    const c = new Map<string, number>();
    for (const e of events) {
      if (!goalsOf(e) || (field === "player_id" && e.is_own_goal)) continue;
      const pid = e[field];
      if (!pid || !ids.has(e.match_id)) continue;
      c.set(pid, (c.get(pid) ?? 0) + 1);
    }
    return c;
  }
  const goalsBefore = tally(beforeIds, "player_id");
  const goalsAfter = tally(uptoIds, "player_id");
  const assistsAfter = tally(uptoIds, "assist_player_id");
  const topScorers = (c: Map<string, number>) =>
    [...c.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5).map(([id, n]) => ({ oyuncu: pname.get(id) ?? "", gol: n }));

  const tableBefore = buildTable(before.filter(inLeague), names);
  const tableAfter = buildTable(upto.filter(inLeague), names);
  const hId = m.home_team_id, aId = m.away_team_id;
  const hn = names.get(hId) ?? "", an = names.get(aId) ?? "";

  const pack: any = {
    turnuva: league?.name ?? "",
    sezon: (m as any).seasons?.name ?? "",
    mac: {
      hafta: m.week,
      toplam_hafta: Math.max(...all.map((x) => x.week ?? 0)),
      tarih: dateText(m.match_date, m.match_time),
      saha: (m as any).pitches?.name ?? null,
      hakem: m.referee_name ?? null,
      // Maçlar tek sahada oynanır: ev sahibi / deplasman ayrımı yok. Sıra
      // yalnız skor yazımı içindir (skor: ilk takım - ikinci takım).
      takimlar: [hn, an],
      devre_suresi_dk: dur,
      ...(makeUp
        ? {
          ertelenmis_mac: `Bu maç ${m.week}. haftanın ertelenmiş maçıdır; haftanın diğer maçlarından ${lateDays} gün sonra oynandı. ` +
            "Puan durumu, seri ve gol sayıları maçın oynandığı güne göredir; haftanın diğer sonuçlarıyla aynı gün oynanmış gibi yazma.",
        }
        : {}),
    },
    takim_1: {
      ad: hn, puan_durumu_maci_oncesi: rowText(tableBefore.find((r) => r.id === hId)),
      ...formOf(hId, before, names),
    },
    takim_2: {
      ad: an, puan_durumu_maci_oncesi: rowText(tableBefore.find((r) => r.id === aId)),
      ...formOf(aId, before, names),
    },
    puan_durumu_ilk3_maci_oncesi: tableBefore.slice(0, 3).map((r) => ({ sira: r.sira, takim: r.n, puan: r.p, oynanan: r.o })),
    takim_sayisi: teamIds.length,
    gol_krallari_maci_oncesi: topScorers(goalsBefore),
  };

  // Aynı iki takımın geçmiş karşılaşmaları (tüm sezonlar)
  const { data: h2h } = await admin.from("matches").select(
    "match_date, home_team_id, away_team_id, home_score, away_score, status",
  ).eq("status", "finished").is("deleted_at", null).neq("id", m.id)
    .or(`and(home_team_id.eq.${hId},away_team_id.eq.${aId}),and(home_team_id.eq.${aId},away_team_id.eq.${hId})`)
    .order("match_date", { ascending: false }).limit(5);
  pack.onceki_karsilasmalar = (h2h ?? []).map((x: any) => ({
    tarih: x.match_date,
    sonuc: `${names.get(x.home_team_id) ?? (x.home_team_id === hId ? hn : an)} ${x.home_score}-${x.away_score} ${names.get(x.away_team_id) ?? (x.away_team_id === hId ? hn : an)}`,
  }));

  let koInfo: any = null;
  if (ko) {
    koInfo = await knockoutInfo(m, names, all, isFin, inLeague);
    pack.eleme = koInfo.pack;
    delete pack.mac.hafta;
    delete pack.mac.toplam_hafta;
    delete pack.takim_1.puan_durumu_maci_oncesi;
    delete pack.takim_2.puan_durumu_maci_oncesi;
    delete pack.puan_durumu_ilk3_maci_oncesi;
  }

  if (kind === "pre") {
    const { data: w } = await admin.from("match_weather").select(
      "temp, feels_like, humidity, wind_kmh, pop, rain_mm, description",
    ).eq("match_id", m.id).maybeSingle();
    if (w) {
      pack.hava = {
        sicaklik_c: w.temp != null ? Math.round(Number(w.temp)) : null,
        hissedilen_c: w.feels_like != null ? Math.round(Number(w.feels_like)) : null,
        nem_yuzde: w.humidity ?? null,
        ruzgar_kmh: w.wind_kmh != null ? Math.round(Number(w.wind_kmh)) : null,
        yagis_ihtimali_yuzde: w.pop != null ? Math.round(Number(w.pop) * (Number(w.pop) <= 1 ? 100 : 1)) : null,
        yagis_mm: w.rain_mm ?? null,
        durum: w.description ?? null,
      };
    }
    return { pack, season: m.season_id, matchRow: m, names, closing: null as string | null, tableBefore, all };
  }

  // Maç sonrası: olaylar ve sonuç
  const evs = events.filter((e) => e.match_id === m.id);
  const label = (e: any) => (e.added_minute ? `${e.minute}+${e.added_minute}` : `${e.minute}`);
  const ord = (e: any) => (e.minute ?? 0) * 100 + (e.added_minute ?? 0);
  const goals = evs.filter(goalsOf).sort((a, b) => ord(a) - ord(b));
  let hs = 0, as = 0;
  const flow: any[] = [];
  const scoreAt: string[] = ["0-0"];
  let leadChanges = 0, lastLeader = 0, trailedHome = false, trailedAway = false;
  for (const g of goals) {
    const forHome = g.is_own_goal ? g.team_id !== hId : g.team_id === hId;
    if (forHome) hs++; else as++;
    const leader = hs > as ? 1 : hs < as ? -1 : 0;
    if (leader !== 0 && lastLeader !== 0 && leader !== lastLeader) leadChanges++;
    if (leader !== 0) lastLeader = leader;
    if (hs < as) trailedHome = true;
    if (as < hs) trailedAway = true;
    scoreAt.push(`${hs}-${as}`);
    flow.push({
      dakika: label(g),
      devre: g.minute <= dur ? 1 : 2,
      golu_atan_takim: forHome ? hn : an,
      oyuncu: pname.get(g.player_id) ?? "",
      asist: pname.get(g.assist_player_id) ?? null,
      tur: g.is_own_goal ? "kendi kalesine" : g.is_penalty ? "penaltı" : "normal",
      skor_sonrasi: `${hs}-${as}`,
    });
  }
  const fh = goals.filter((g) => g.minute <= dur);
  const fhH = fh.filter((g) => (g.is_own_goal ? g.team_id !== hId : g.team_id === hId)).length;
  const comeback = (trailedHome && hs >= as) ? hn : (trailedAway && as >= hs) ? an : null;

  pack.sonuc = {
    skor: `${m.home_score}-${m.away_score}`,
    devre_arasi_skor: `${fhH}-${fh.length - fhH}`,
    ilk_yari_gol: fh.length,
    ikinci_yari_gol: goals.length - fh.length,
    skor_akisi: flow,
    liderlik_degisimi: leadChanges,
    geriden_gelip_beraberlik_veya_galibiyet_alan_takim: comeback,
    kartlar: evs.filter((e) => e.event_type !== "goal" && e.event_type !== "man_of_the_match").sort((a, b) => ord(a) - ord(b)).map((e) => ({
      dakika: label(e),
      kart: e.event_type === "red_card" ? "kırmızı" : "sarı",
      takim: e.team_id === hId ? hn : an,
      oyuncu: pname.get(e.player_id) ?? "",
    })),
    macin_oyuncusu: (() => {
      const e = evs.find((x) => x.event_type === "man_of_the_match");
      return e ? { oyuncu: pname.get(e.player_id) ?? "", takim: e.team_id === hId ? hn : an } : null;
    })(),
  };
  pack.sonuc.onemli_anlar = await keyMomentsOf(m.id, hId, hn, an);
  if (!pack.sonuc.onemli_anlar.length) delete pack.sonuc.onemli_anlar;
  const scorerIds = [...new Set(goals.filter((g) => !g.is_own_goal).map((g) => g.player_id))];
  pack.golcu_ve_asistcilerin_sezon_toplamlari = [
    ...scorerIds.map((id) => ({
      oyuncu: pname.get(id) ?? "", bu_maca_kadar_sezon_golu: goalsBefore.get(id) ?? 0,
      mac_sonrasi_sezon_golu: goalsAfter.get(id) ?? 0, sezon_asisti: assistsAfter.get(id) ?? 0,
    })),
  ];
  pack.takim_1.seri_maci_sonrasi = formOf(hId, upto, names).seri;
  pack.takim_2.seri_maci_sonrasi = formOf(aId, upto, names).seri;
  pack.takim_1.puan_durumu_maci_sonrasi = rowText(tableAfter.find((r) => r.id === hId));
  pack.takim_2.puan_durumu_maci_sonrasi = rowText(tableAfter.find((r) => r.id === aId));
  pack.puan_durumu_ilk3_maci_sonrasi = tableAfter.slice(0, 3).map((r) => ({ sira: r.sira, takim: r.n, puan: r.p, oynanan: r.o }));
  pack.gol_krallari_maci_sonrasi = topScorers(goalsAfter);
  const resText = (x: any) => `${names.get(x.home_team_id)} ${x.home_score}-${x.away_score} ${names.get(x.away_team_id)}`;
  if (makeUp) {
    // Ertelenmiş maç: haftanın eski sonuçları değil, aynı günlerde oynanan maçlar.
    pack.ayni_gunlerde_oynanan_diger_maclar = all
      .filter((x) => isFin(x) && x.id !== m.id && x.match_date && Math.abs(dayNo(x.match_date) - dayNo(m.match_date)) <= 1)
      .map(resText);
  } else {
    pack.haftanin_diger_sonuclari = all
      .filter((x) => isFin(x) && x.week === m.week && x.id !== m.id)
      .map(resText);
  }

  if (ko) {
    pack.eleme.sonuc = knockoutResult(m, hn, an, koInfo, goals, dur);
    for (const t of [pack.takim_1, pack.takim_2]) delete t.puan_durumu_maci_sonrasi;
    delete pack.puan_durumu_ilk3_maci_sonrasi;
    delete pack.haftanin_diger_sonuclari;
    delete pack.ayni_gunlerde_oynanan_diger_maclar;
    return {
      pack, season: m.season_id, matchRow: m, names,
      closing: knockoutClosing(m, pack.eleme, evs), tableBefore, all,
    };
  }

  // Sonraki maçlar
  const todayStr = new Date().toISOString().slice(0, 10);
  const next = (tid: string) => {
    const x = all
      .filter((y) => !isFin(y) && y.id !== m.id && (y.match_date && m.match_date ? when(y) > when(m) : y.week > m.week) && (y.home_team_id === tid || y.away_team_id === tid) && y.match_date && y.match_date >= todayStr)
      .sort((a, b) => when(a).localeCompare(when(b)))[0];
    if (!x) return null;
    const opp = x.home_team_id === tid ? x.away_team_id : x.home_team_id;
    return {
      hafta: x.week,
      tarih: dateText(x.match_date, x.match_time),
      saha: x.pitches?.name ?? null,
      rakip: names.get(opp) ?? "",
      rakibin_durumu: rowText(tableAfter.find((r) => r.id === opp)),
    };
  };
  pack.takim_1.sonraki_mac = next(hId);
  pack.takim_2.sonraki_mac = next(aId);
  return { pack, season: m.season_id, matchRow: m, names, closing: closingLine(m, hn, an, evs, all), tableBefore, all };
}

// --- Eleme (Play-Off) maçı ----------------------------------------------------
// Lig aşaması bitti: haberde hafta, puan, puan farkı ve sıralama yarışı yerine
// kupa / tur, eşitlikte ne olacağı, iki takımın ligi hangi sırada bitirdiği ve
// kazananı bir sonraki turda kimin beklediği anlatılır.

const TIEBREAK_TEXT: Record<string, string> = {
  et_pens: "Normal süre berabere biterse uzatma oynanır; uzatmada da eşitlik bozulmazsa penaltı atışlarına geçilir.",
  pens: "Normal süre berabere biterse doğrudan penaltı atışlarına geçilir.",
};

async function knockoutInfo(m: any, names: Map<string, string>, all: any[], isFin: (x: any) => boolean, inLeague: (x: any) => boolean) {
  const cupName = String(m.cup_name ?? "").trim();
  let round = String(m.cup_round ?? "").trim();
  let legs = 1;
  let tiebreak: string | null = m.tiebreak ?? null;
  let next: any = null;
  let isFinal = false;
  let ranking: string[] = [];
  let bracketName = "";
  if (m.playoff_bracket_id) {
    const { data: b } = await admin.from("playoff_brackets").select("name, definition, ranking")
      .eq("id", m.playoff_bracket_id).maybeSingle();
    const def = (b as any)?.definition ?? {};
    bracketName = String((b as any)?.name ?? "");
    ranking = Array.isArray((b as any)?.ranking) ? (b as any).ranking : [];
    const stages: any[] = def.stages ?? [];
    const ties: any[] = def.ties ?? [];
    const tie = ties.find((t) => t.code === m.playoff_tie_code);
    const stage = tie ? stages.find((x) => Number(x.no) === Number(tie.stage)) : null;
    if (stage) {
      round = round || String(stage.name ?? "");
      legs = Number(stage.legs) === 2 ? 2 : 1;
      tiebreak = stage.tiebreak ?? tiebreak;
    }
    const nt = ties.find((t) =>
      (t.h?.t === "win" && t.h.tie === m.playoff_tie_code) || (t.a?.t === "win" && t.a.tie === m.playoff_tie_code)
    );
    if (!nt) {
      isFinal = !!tie;
    } else {
      const other = nt.h?.t === "win" && nt.h.tie === m.playoff_tie_code ? nt.a : nt.h;
      const nStage = stages.find((x) => Number(x.no) === Number(nt.stage));
      let rakip: string | null = null;
      if (other?.t === "seed" && ranking[Number(other.seed) - 1]) {
        const id = ranking[Number(other.seed) - 1];
        rakip = `${names.get(id) ?? ""} (ligi ${other.seed}. sırada bitirdi)`;
      } else if (other?.t === "win") {
        // Diğer eşleşmenin maçı: kazanan belliyse o takım, değilse iki aday.
        const { data: om } = await admin.from("matches")
          .select("home_team_id, away_team_id, status, home_score, away_score, home_pens, away_pens, playoff_leg")
          .eq("playoff_bracket_id", m.playoff_bracket_id).eq("playoff_tie_code", other.tie).is("deleted_at", null);
        const { data: nm } = await admin.from("matches").select("home_team_id, away_team_id")
          .eq("playoff_bracket_id", m.playoff_bracket_id).eq("playoff_tie_code", nt.code).is("deleted_at", null).limit(1);
        const known = [(nm ?? [])[0]?.home_team_id, (nm ?? [])[0]?.away_team_id]
          .filter((x) => x && x !== m.home_team_id && x !== m.away_team_id);
        if (known.length === 1) {
          rakip = names.get(known[0]) ?? null;
        } else if ((om ?? []).length) {
          const x = (om ?? [])[0];
          rakip = `${names.get(x.home_team_id) ?? ""} - ${names.get(x.away_team_id) ?? ""} eşleşmesinin kazananı`;
        }
      }
      next = {
        tur: String(nStage?.name ?? ""),
        kazananin_rakibi: rakip ?? "kura ya da diğer eşleşmeyle belli olacak",
      };
    }
  }
  // Ligi bitirdiği sıra: önce ağacın dondurulmuş sıralaması, yoksa lig maçları.
  const table = buildTable(all.filter((x) => isFin(x) && inLeague(x)), names);
  const rankOf = (tid: string) => {
    const i = ranking.indexOf(tid);
    if (i >= 0) return i + 1;
    return table.find((r) => r.id === tid)?.sira ?? null;
  };
  const lig = (tid: string) => {
    const r = rankOf(tid);
    return r ? `ligi ${r}. sırada bitirdi` : null;
  };
  const kupa = cupName || bracketName;
  const pack: any = {
    aciklama: "Lig aşaması tamamlandı; bu bir eleme (Play-Off) maçıdır. Kaybeden turnuvaya veda eder, puan yoktur.",
    kupa: kupa || null,
    tur: round || null,
    bicim: legs === 2
      ? (Number(m.playoff_leg) === 2 ? "İki maçlı eşleşmenin rövanş maçı; tur toplam skora göre belirlenir." : "İki maçlı eşleşmenin ilk maçı; tur rövanştan sonra toplam skorla belirlenir.")
      : "Tek maç; kazanan tur atlar, kaybeden elenir.",
    esitlikte: legs === 2 && Number(m.playoff_leg) !== 2 ? null : (TIEBREAK_TEXT[String(tiebreak)] ?? null),
    takim_1_lig_sonu: lig(m.home_team_id),
    takim_2_lig_sonu: lig(m.away_team_id),
    ...(isFinal ? { final: "Bu maç final; kazanan kupanın şampiyonu olur." } : {}),
    ...(next ? { sonraki_tur: next } : {}),
  };
  return { pack, legs, isFinal };
}

function knockoutResult(m: any, hn: string, an: string, ko: any, goals: any[], dur: number) {
  const hs = Number(m.home_score ?? 0), as = Number(m.away_score ?? 0);
  const pens = m.home_pens != null && m.away_pens != null ? `${m.home_pens}-${m.away_pens}` : null;
  const extra = goals.some((g) => Number(g.minute) > dur * 2) || pens != null;
  const out: any = {
    normal_sure_ve_uzatma_skoru: `${hs}-${as}`,
    uzatma_oynandi: extra && (ko.pack.esitlikte ?? "").includes("uzatma") ? true : undefined,
    penaltilar: pens,
  };
  let h = hs, a = as;
  if (ko.legs === 2) {
    if (Number(m.playoff_leg) !== 2) {
      out.durum = "İlk maç oynandı; tur rövanş maçından sonra belli olacak.";
      return out;
    }
    h += Number(m.playoff_carry_h ?? 0);
    a += Number(m.playoff_carry_a ?? 0);
    out.toplam_skor = `${h}-${a}`;
  }
  let diff = h - a;
  if (diff === 0 && pens) diff = Number(m.home_pens) - Number(m.away_pens);
  if (diff !== 0) {
    const [w, l] = diff > 0 ? [hn, an] : [an, hn];
    out.tur_atlayan = ko.isFinal ? null : w;
    out.elenen = ko.isFinal ? null : l;
    if (ko.isFinal) {
      out.sampiyon = w;
      out.final_kaybeden = l;
    }
    out.penaltilarla = h === a && !!pens;
  }
  return out;
}

const KO_LINES: ((w: string, l: string) => string)[] = [
  (w, l) => `Tur atlayan ${w} takımını kutluyor, turnuvaya veda eden ${l} takımını da gösterdiği mücadeleden dolayı tebrik ediyoruz.`,
  (w, l) => `Bir üst tura adını yazdıran ${w} takımını tebrik ediyoruz; ${l} takımı da son düdüğe kadar mücadele etti.`,
  (w, l) => `Eşleşmenin kazananı ${w} takımını kutluyor, ${l} takımına da sezon boyunca verdiği emek için teşekkür ediyoruz.`,
];
const KO_PEN_LINES: ((w: string, l: string) => string)[] = [
  (w, l) => `Penaltılarla tur atlayan ${w} takımını kutluyor, eşleşmeyi son atışa kadar götüren ${l} takımını da tebrik ediyoruz.`,
  (w, l) => `Kazananı penaltıların belirlediği maçta tur atlayan ${w} takımını tebrik ediyor, ${l} takımını da mücadelesinden dolayı kutluyoruz.`,
];

function knockoutClosing(m: any, eleme: any, _evs: any[]): string | null {
  const r = eleme?.sonuc;
  if (!r) return null;
  if (r.durum) return "İlk maçta sahada emek veren iki takımı da tebrik ediyoruz; söz artık rövanşta.";
  if (r.sampiyon) {
    return `Kupayı kaldıran ${r.sampiyon} takımını şampiyonluğundan dolayı kutluyor, finalde büyük mücadele veren ${r.final_kaybeden} takımını da tebrik ediyoruz.`;
  }
  if (!r.tur_atlayan || !r.elenen) return null;
  const pool = r.penaltilarla ? KO_PEN_LINES : KO_LINES;
  const idx = Math.abs([...String(m.id)].reduce((a, c) => a + c.charCodeAt(0), 0)) % pool.length;
  return pool[idx](r.tur_atlayan, r.elenen);
}

// --- Günün maçları (toplu ön haber) ------------------------------------------

/** Üç editör üslubu; maç gününün tarihine göre sırayla döner. */
const DAY_STYLES = [
  "Sade bülten: ölçülü, bilgi veren, kısa cümleli gazete bülteni dili.",
  "Heyecanlı spor sayfası: canlı, temposu yüksek spor sayfası dili (abartı ve uydurma olmadan).",
  "İstatistik ağırlıklı: sayılarla konuşan, sıralama, puan, averaj ve seri vurgulu analiz dili.",
];

function dayStyle(date: string): number {
  const t = Date.parse(date + "T12:00:00Z");
  return Number.isFinite(t) ? Math.floor(t / 86400000) % DAY_STYLES.length : 0;
}

async function buildDayPack(news: any) {
  const d = news.auto_data ?? {};
  const ids: string[] = (d.matches ?? []).map((x: any) => x.match_id).filter(Boolean);
  if (ids.length < 2) return null;
  const built = [];
  for (const id of ids) {
    const b = await buildPack(id, "pre");
    if (!b) return null;
    built.push(b);
  }
  const b0 = built[0];
  const week = Number(d.week ?? b0.matchRow.week);
  const date = String(d.date ?? b0.matchRow.match_date ?? "");
  const all: any[] = b0.all;
  const names: Map<string, string> = b0.names;
  const today = new Set(ids);

  // Grup başına puan durumu (maçlar farklı gruplardaysa her biri ayrı).
  const tables = new Map<string, any>();
  for (const b of built) {
    const g = b.matchRow.group_id ?? "-";
    if (tables.has(g)) continue;
    tables.set(g, b.tableBefore.map((r: any) => ({
      sira: r.sira, takim: r.n, oynanan: r.o, puan: r.p, averaj: r.g - r.b,
    })));
  }

  // Cezalı oyuncular (bugün oynayan takımlarda, süren onaylı ceza).
  const teamIds = [...new Set(built.flatMap((b) => [b.matchRow.home_team_id, b.matchRow.away_team_id]))];
  const cezalilar: any[] = [];
  const { data: pens } = await admin.from("player_penalties")
    .select("player_id, remaining_matches, players(name, surname)")
    .eq("season_id", b0.season).eq("status", "approved").eq("is_active", true);
  if ((pens ?? []).length) {
    const { data: stp } = await admin.from("season_team_players")
      .select("player_id, team_id").eq("season_id", b0.season)
      .in("player_id", (pens ?? []).map((x: any) => x.player_id));
    const teamOf = new Map((stp ?? []).map((x: any) => [x.player_id, x.team_id]));
    for (const x of pens ?? []) {
      const tid = teamOf.get(x.player_id);
      if (!tid || !teamIds.includes(tid)) continue;
      const pl = (x as any).players;
      cezalilar.push({
        oyuncu: `${pl?.name ?? ""} ${pl?.surname ?? ""}`.trim(),
        takim: names.get(tid) ?? "",
        kalan_ceza_maci: x.remaining_matches ?? null,
      });
    }
  }

  const style = dayStyle(date);
  const pack: any = {
    turnuva: b0.pack.turnuva,
    sezon: b0.pack.sezon,
    gun: dateText(date, null),
    hafta: week,
    toplam_hafta: b0.pack.mac.toplam_hafta,
    mac_sayisi: built.length,
    maclar: built.map((b) => ({
      saat: b.matchRow.match_time ? String(b.matchRow.match_time).slice(0, 5) : null,
      saha: b.pack.mac.saha,
      takim_1: {
        ad: b.pack.takim_1.ad,
        puan_durumu: b.pack.takim_1.puan_durumu_maci_oncesi,
        seri: b.pack.takim_1.seri,
        son_maclar: b.pack.takim_1.son_maclar.slice(0, 3),
      },
      takim_2: {
        ad: b.pack.takim_2.ad,
        puan_durumu: b.pack.takim_2.puan_durumu_maci_oncesi,
        seri: b.pack.takim_2.seri,
        son_maclar: b.pack.takim_2.son_maclar.slice(0, 3),
      },
      onceki_karsilasmalar: b.pack.onceki_karsilasmalar.slice(0, 3),
      ...(b.pack.eleme ? { eleme: b.pack.eleme } : {}),
    })),
    puan_durumu: tables.size === 1 ? [...tables.values()][0] : [...tables.values()],
    gol_krallari: b0.pack.gol_krallari_maci_oncesi,
    bu_hafta_ertelenen_maclar: all
      .filter((x) => x.week === week && x.status === "postponed")
      .map((x) => `${names.get(x.home_team_id) ?? ""} - ${names.get(x.away_team_id) ?? ""}`),
    bu_haftanin_baska_gunlerdeki_maclari: all
      .filter((x) => x.week === week && !today.has(x.id) && x.status !== "postponed" && x.status !== "cancelled" && x.match_date && x.match_date !== date)
      .map((x) => ({
        tarih: dateText(x.match_date, x.match_time),
        mac: `${names.get(x.home_team_id) ?? ""} - ${names.get(x.away_team_id) ?? ""}`,
      })),
    cezalilar,
  };
  if (built.every((b) => b.pack.eleme)) {
    pack.eleme_gunu = true;
    delete pack.hafta;
    delete pack.toplam_hafta;
    delete pack.puan_durumu;
    delete pack.bu_hafta_ertelenen_maclar;
    delete pack.bu_haftanin_baska_gunlerdeki_maclari;
  }
  return { pack, style, season: b0.season, matchId: ids[0], rows: built.map((b) => b.matchRow) };
}

// --- Kapanış cümlesi ---------------------------------------------------------
// Maç sonrası haberinin son cümlesi: kazanan kutlanır, kaybeden mücadelesi
// için tebrik edilir; beraberlikte iki takım birlikte. Aynı haftanın
// haberlerinde farklı kalıp seçilir. Kırmızı kart ya da 3+ sarı gören takım
// için "centilmence / sporun ruhuna yakışır" denmez.

type Closing = { fair: "none" | "loser" | "both"; text: (a: string, b: string) => string };

const WIN_LINES: Closing[] = [
  { fair: "none", text: (w, l) => `Sahadan galibiyetle ayrılan ${w} takımını kutluyor, son düdüğe kadar mücadele eden ${l} takımını da tebrik ediyoruz.` },
  { fair: "none", text: (w, l) => `Üç puanı hanesine yazdıran ${w} takımını tebrik ediyoruz; ${l} takımı da gösterdiği mücadeleyle alkışı fazlasıyla hak etti.` },
  { fair: "none", text: (w, l) => `Galibiyetin sahibi ${w} takımını kutluyoruz; maç boyunca pes etmeden oynayan ${l} takımı da takdiri hak eden bir mücadele ortaya koydu.` },
  { fair: "none", text: (w, l) => `Maçı kazanan ${w} takımına tebriklerimizi iletiyor, sahada büyük emek veren ${l} takımını da mücadelesinden dolayı kutluyoruz.` },
  { fair: "loser", text: (w, l) => `Günün kazananı ${w} takımı oldu; ${l} takımı da centilmence mücadelesiyle sporun güzelliğini gösterdi.` },
];

const DRAW_LINES: Closing[] = [
  { fair: "none", text: () => `Puanların paylaşıldığı maçta iki takımı da gösterdikleri mücadeleden dolayı tebrik ediyoruz.` },
  { fair: "both", text: (a, b) => `Kazananı çıkmayan bu karşılaşmada ${a} ve ${b} takımlarını centilmence mücadelelerinden dolayı kutluyoruz.` },
  { fair: "none", text: (a, b) => `Son düdüğe kadar süren mücadelede iki takım da alkışı hak etti; ${a} ve ${b} takımlarına tebrikler.` },
  { fair: "none", text: () => `Beraberlikle biten maçta sahada emeğini ortaya koyan iki takımı da yürekten kutluyoruz.` },
  { fair: "both", text: () => `İki takımın da sporun ruhuna yakışır mücadelesi, bu beraberliği değerli kıldı.` },
];

function closingLine(m: any, hn: string, an: string, evs: any[], all: any[]): string | null {
  if (m.home_score == null || m.away_score == null || !hn || !an) return null;
  const cards = (tid: string) => {
    const mine = evs.filter((e) => e.team_id === tid);
    return {
      red: mine.filter((e) => e.event_type === "red_card").length,
      yellow: mine.filter((e) => e.event_type === "yellow_card").length,
    };
  };
  const fairOf = (tid: string) => {
    const c = cards(tid);
    return c.red === 0 && c.yellow < 3;
  };
  let diff = m.home_score - m.away_score;
  if (diff === 0 && m.home_pens != null && m.away_pens != null) diff = m.home_pens - m.away_pens;
  const draw = diff === 0;
  const [a, b, aId, bId] = draw || diff > 0
    ? [hn, an, m.home_team_id, m.away_team_id]
    : [an, hn, m.away_team_id, m.home_team_id];
  const ok = (c: Closing) =>
    c.fair === "none" ||
    (c.fair === "loser" && fairOf(bId)) ||
    (c.fair === "both" && fairOf(aId) && fairOf(bId));
  const pool = (draw ? DRAW_LINES : WIN_LINES).filter(ok);
  // Haftanın maçları sırayla farklı kalıp alır; hafta değişince kayar.
  const week = all
    .filter((x) => x.week === m.week)
    .sort((x, y) => `${x.match_date ?? ""} ${x.match_time ?? ""} ${x.id}`.localeCompare(`${y.match_date ?? ""} ${y.match_time ?? ""} ${y.id}`));
  const pos = Math.max(0, week.findIndex((x) => x.id === m.id));
  const idx = ((m.week ?? 0) + pos) % pool.length;
  return pool[idx].text(a, b);
}

// --- Gemini ----------------------------------------------------------------

const SYSTEM = `Sen Türkiye spor basınında deneyimli bir yayın editörüsün. Amatör bir turnuva için haber yazıyorsun. Sana JSON olarak maç verisi verilecek.
Kurallar:
- Yalnızca verilen veriyi kullan. Verilmeyen isim, sayı, dakika, pozisyon, oyun anlatımı UYDURMA. "Baskı kurdu", "direkten döndü", "tribünler" gibi veride olmayan şeyleri yazma.
- Turnuva adını verildiği gibi yaz, çevirme. Takım ve oyuncu adlarını verildiği gibi (ad soyad) yaz. Skor yazımı 2-1 biçiminde.
- Üslup: akıcı, canlı, futbol terimlerine uygun spor basını dili (ilk yarı, ikinci yarı, uzatma dakikaları, averaj, hat-trick, asist, skor yarışı, geriye düşüp dönmek, liderlik...). Klişe ve abartıdan kaçın; sıralama, seri, sezon golü, önceki karşılaşma gibi veriden çıkan yorumları kat. Asist veren oyuncuları adıyla an.
- 70+3 gibi gösterimler uzatma dakikalarıdır. 'devre_suresi_dk' bir devrenin süresidir.
- MANŞET (spor gazetesi manşeti): en çok 30 karakter, 2-5 kelime, her kelimenin ilk harfi büyük (ör. "Lider Sahaya Çıkıyor"). Manşette turnuva adı, takım adı, stat adı ve hafta numarası YAZMA (bunlar haber kartında zaten görünüyor). Oyuncu anılacaksa yalnız ADI yazılır, soyadı yazılmaz (ör. "Osman Yıldızlaştı Fark Geldi", "Ali'nin Hat-trick'i Zirveye Taşıdı"). Maç sonrası manşeti maçın sonucunu ve karakterini klasik spor gazetesi diliyle anlatır (nasıl kazandı, nasıl berabere kaldı). İstatistik ayrıntısını manşete taşıma: toplam gol sayısı ("Altı Gollü", "On Gollü", "Yarım Düzine Gol"), gol yememek, averaj gibi bilgiler metinde anlatılır. Skorla çelişen ifade kullanma (çok gol atan takım için "kalesini kapattı" gibi). Yarım kalmış gibi görünmesin; tam ve vurucu bir ifade olsun. Örnek maç öncesi: "Zirvede Dev Randevu", "İlk Galibiyet İçin Sahadalar", "Puanlar İçin Kıyasıya Mücadele". Örnek maç sonrası: "Lider Rahat Kazandı", "Lider Farka Koştu", "Müthiş Geri Dönüş", "Geriden Gelip Kazandılar", "Son Dakikada Güldü", "Puanı Son Anda Kurtardı", "Kıran Kırana Maç", "Galibiyet Serisi Sürüyor". Spot ve paragraflarda adlar her zamanki gibi tam yazılır.
- 'bu_haftanin_diger_mansetleri' aynı haftanın başka maçları için yazılmış manşetlerdir. Bu manşetleri ve onlara benzeyen ifadeleri (aynı ana kelime ya da aynı kalıp) KULLANMA; haftanın her manşeti farklı olsun.
- Spot turnuva adıyla ya da "N. haftasında" kalıbıyla başlamaz; doğrudan haberin özüyle başlar.
- Maç sonrası haberinin ilk cümlesi stat adı ve ilk golün dakikasıyla açılmaz; sonuçla ve anlamıyla (kim kazandı, puan tablosuna etkisi) açılır. Stat adını metinde en çok bir kez yaz. Golleri tek tek dakika sırasıyla saymak yerine maçın akışını anlat; belirleyici goller dakikası ve atanıyla anılır.
- ÖZET ('ozet'): haberin sosyal medyada (Instagram hikâyesi, WhatsApp) tek başına okunacak kısa hâli. 3-4 cümle, toplam 250-420 karakter. Maç sonrası: sonuç, maçın nasıl geçtiği (öne çıkan oyuncu, belirleyici an), puan tablosuna etkisi. Maç öncesi: iki takımın durumu, maçın önemi, gün ve saat. Gol dakikalarını sıralama; turnuva adıyla başlama; tebrik ya da temenni cümlesi yazma.
- Takım renkleri, lakap, kadro, taraftar, tarihçe gibi veride olmayan hiçbir bilgiyi ekleme (örneğin takım adından renk çıkarma).
- Yapay zekâdan söz etme.
- Maçlar tek sahada oynanır; "ev sahibi", "deplasman", "konuk", "evinde", "kendi sahasında", "dış saha" gibi ev/deplasman ifadeleri KULLANMA. Yalnız takım adlarını yaz. 'takimlar' sırası yalnız skor yazımı içindir (skor: ilk takım - ikinci takım).
- Maç sonrası haberinde tebrik, kutlama ya da kapanış/temenni cümlesi yazma; o cümle ayrıca eklenir.
- 'sonuc.onemli_anlar' varsa maçın gol dışı önemli anlarıdır (kurtarış, direk, kıl payı, kaçan penaltı). Maçın akışını anlatırken en belirleyici bir-iki tanesini dakikası ve adıyla an (ör. "65. dakikada Ali Kurt'un şutunda kaleci Ercan Coşkun gole izin vermedi"). Yalnız verilen tür, dakika, oyuncu ve takımı kullan; şutun nasıl çekildiği, topun nereye gittiği, kurtarışın biçimi gibi ayrıntı UYDURMA. Kurtarışta 'kaleci' kurtaran, 'sutu_ceken' şutu atan oyuncudur; biri yoksa onu anma.
- Maç sonrası haberinde son paragrafa iki takımın sonraki maçını (tarih, rakip, rakibin durumu) kısaca ekle; veri yoksa ekleme.
- Maç öncesi haberde 'hava' verisi varsa sıcaklık, rüzgâr ve yağış ihtimalini maçın oynanacağı koşullar olarak bir cümleyle an; yoksa hava durumundan söz etme.
- Maç öncesi haberde sonuç tahmini yapma; iki takımın durumunu, formunu, önceki karşılaşmalarını, gol yarışını ve maçın yerini/zamanını anlat.
- Pakette 'eleme' varsa bu bir ELEME (Play-Off) maçıdır ve lig aşaması bitmiştir:
  * Hafta, puan, puan farkı, averaj yarışı, "üç puan", "puanları paylaştı", "zirve/sıralama yarışı", "haftaya … sırada giriyor", "sezonun son virajı" gibi lig ifadeleri KULLANMA.
  * Kupa adını ve tur adını ('kupa', 'tur') yaz; maçın biçimini ('bicim') ve eşitlikte ne olacağını ('esitlikte') an.
  * Takımların lig sırasını yalnız 'takim_N_lig_sonu' biçiminde, geçmiş bilgi olarak yaz ("ligi dördüncü sırada bitiren …").
  * 'sonraki_tur' varsa kazananı bir sonraki turda kimin beklediğini yaz; 'final' varsa kazananın şampiyon olacağını yaz.
  * Maç sonrasında 'sonuc' içindeki 'tur_atlayan' ve 'elenen' (finalde 'sampiyon') takımları açıkça yaz; 'penaltilar' varsa penaltı skorunu ver, 'toplam_skor' varsa toplam skoru yaz. 'durum' varsa tur henüz belli değildir.
  * Lig maçlarındaki form ve önceki karşılaşmalar kullanılabilir ama maçın kendisi eleme maçı olarak anlatılır.
Çıktı JSON: {"manset": string, "spot": string (1-2 cümle), "ozet": string (3-4 cümle), "paragraflar": string[] (3-5 paragraf, toplam 140-220 kelime)}`;

const SCHEMA = {
  type: "OBJECT",
  properties: {
    manset: { type: "STRING" },
    spot: { type: "STRING" },
    paragraflar: { type: "ARRAY", items: { type: "STRING" } },
  },
  required: ["manset", "spot", "paragraflar"],
};

const SCHEMA_MATCH = {
  type: "OBJECT",
  properties: {
    manset: { type: "STRING" },
    spot: { type: "STRING" },
    ozet: { type: "STRING" },
    paragraflar: { type: "ARRAY", items: { type: "STRING" } },
  },
  required: ["manset", "spot", "ozet", "paragraflar"],
};

const SYSTEM_DAY = `Sen Türkiye spor basınında deneyimli bir yayın editörüsün. Amatör bir turnuvanın MAÇ GÜNÜ için TOPLU ÖN HABER yazıyorsun (maçlar henüz oynanmadı). Sana JSON olarak günün maçları ve turnuva verisi verilecek.
Kurallar:
- Tek paragraf, 3-5 cümle. Sırasıyla: 1) günün çerçevesi (kaç maç, kaçıncı hafta, saha), 2) puan tablosuna etkisi (üst sıralar, kazanırsa kimin nereye çıkabileceği; yalnız verilen puan ve maç sayılarıyla hesapla), 3) günün en dikkat çeken maçı ve nedeni, 4) gol krallığı notu, 5) kapanışta maç saatleri.
- Yalnızca verilen veriyi kullan; isim, sayı, mevki, oyun anlatımı UYDURMA. Oyuncunun mevkisini (forvet, kaleci vb.) yazma.
- Bir oyuncunun bugün sahada olacağını ya da oynamayacağını SÖYLEME (kadro belli değil). Gol krallığını yalnız sezon bilgisi olarak yaz (ör. "X'in golcüsü Y 5 golle krallık yarışında ikinci sırada"); uygun cümle kurulamıyorsa gol krallığına değinme. İstisna: 'cezalilar' listesindeki oyuncunun cezalı olduğu yazılabilir; liste boşsa cezadan söz etme.
- 'bu_hafta_ertelenen_maclar' içindeki takımlar bu hafta oynamıyor; bunu 'maç eksiği' gibi yorumlama. Maç eksiğini yalnız 'oynanan' sayılarından çıkar. 'bu_haftanin_baska_gunlerdeki_maclari' varsa o takımların başka gün oynayacağı söylenebilir.
- Turnuva, takım ve oyuncu adlarını verildiği gibi yaz. Skor 2-1 biçiminde. Sonuç ya da skor tahmini yapma.
- Maçlar tek sahada oynanır; "ev sahibi", "deplasman", "konuk", "evinde", "kendi sahasında", "dış saha" KULLANMA.
- Tebrik, iyi şanslar ya da temenni cümlesi yazma. Yapay zekâdan söz etme. Takım rengi, lakap, taraftar gibi veride olmayan bilgi ekleme.
- Bir maçta 'eleme' varsa o maç ELEME (Play-Off) maçıdır: o maç için hafta, puan ve sıralama yarışı yazma; kupa ve tur adını, tek maç/eşitlikte ne olacağını ve kazananı bekleyen rakibi yaz. 'eleme_gunu' true ise günün bütün maçları eleme maçıdır; puan tablosundan hiç söz etme.
- MANŞET (spor gazetesi manşeti): en çok 30 karakter, 2-5 kelime, her kelimenin ilk harfi büyük. Günün programına uygun GENEL bir ifade olsun; turnuva adı, takım adı, stat adı ve oyuncu adı YAZMA. Örnek: "Pazar Akşamı Futbol Şöleni", "Zirve Yarışı Kızışıyor", "Haftanın Kritik Gecesi", "7. Haftada Perde Açılıyor". 'bu_haftanin_diger_mansetleri' listesindeki manşetleri ve onlara benzeyen ifadeleri (aynı ana kelime ya da aynı kalıp) KULLANMA. Spot 1 cümle.
Çıktı JSON: {"manset": string, "spot": string, "paragraflar": [string] (tek eleman)}`;

async function gemini(model: "flash" | "pro", kind: "pre" | "post" | "day", pack: any, style = 0) {
  const gen: any = {
    temperature: 0.7,
    responseMimeType: "application/json",
    responseSchema: kind === "day" ? SCHEMA : SCHEMA_MATCH,
  };
  if (model === "flash") gen.thinkingConfig = { thinkingLevel: "high" };
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${MODELS[model]}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI_API_KEY },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: kind === "day" ? SYSTEM_DAY : SYSTEM }] },
        contents: [{
          role: "user",
          parts: [{
            text: (kind === "day"
              ? `GÜNÜN MAÇLARI TOPLU ÖN HABERİNİ yaz. Üslup: ${DAY_STYLES[style]}\n`
              : kind === "pre" ? "MAÇ ÖNCESİ HABERİ yaz (maç henüz oynanmadı; sonuç bilinmiyor).\n" : "MAÇ SONRASI HABERİ yaz.\n") +
              JSON.stringify(pack),
          }],
        }],
        generationConfig: gen,
      }),
    },
  );
  if (!res.ok) throw new Error(`Gemini ${res.status}: ${(await res.text()).slice(0, 300)}`);
  const j = await res.json();
  const text = (j.candidates?.[0]?.content?.parts ?? []).map((p: any) => p.text ?? "").join("");
  const u = j.usageMetadata ?? {};
  const [pi, po] = PRICE[model];
  const inTok = Number(u.promptTokenCount ?? 0);
  const outTok = Number(u.candidatesTokenCount ?? 0) + Number(u.thoughtsTokenCount ?? 0);
  return {
    out: JSON.parse(text) as { manset: string; spot: string; ozet?: string; paragraflar: string[] },
    inTok, outTok, cost: (inTok * pi + outTok * po) / 1e6,
  };
}

/** Metindeki skor ve dakikalar veri paketinde yoksa hata metni döner. */
function check(out: { manset: string; spot: string; ozet?: string; paragraflar: string[] }, pack: any): string | null {
  const text = [out.manset, out.spot, out.ozet ?? "", ...out.paragraflar].join(" ");
  if (!out.manset?.trim() || !out.paragraflar?.length) return "boş metin";
  const raw = JSON.stringify(pack).replace(/–/g, "-");
  const scores = new Set<string>();
  for (const s of raw.matchAll(/(\d{1,2})-(\d{1,2})/g)) { scores.add(`${s[1]}-${s[2]}`); scores.add(`${s[2]}-${s[1]}`); }
  for (const s of text.replace(/–/g, "-").matchAll(/(?<![\d.])(\d{1,2})-(\d{1,2})(?![\d])/g)) {
    if (!scores.has(`${s[1]}-${s[2]}`)) return `pakette olmayan skor: ${s[0]}`;
  }
  const mins = new Set<string>();
  for (const d of raw.matchAll(/"dakika":"(\d{1,3})(?:\+(\d{1,2}))?"/g)) { mins.add(d[1]); if (d[2]) mins.add(`${d[1]}+${d[2]}`); }
  // Dakika: "7. dakikada", "53'te", "70+4'te". Saat (20:30'da), skor (3-3'e)
  // ve devre süresi (35'er dakika) dakika sayılmaz.
  const half = Number(pack?.mac?.devre_suresi_dk) || 0;
  for (const d of text.matchAll(/(?<![\d:\-+])(\d{1,3})(\+\d{1,2})?(?:['’](?:d[ea]|t[ea])\b|\.\s*dakika)/g)) {
    const full = d[1] + (d[2] ?? "");
    if (!mins.has(full) && !mins.has(d[1]) && Number(d[1]) !== half && Number(d[1]) !== half * 2) {
      return `pakette olmayan dakika: ${d[0]}`;
    }
  }
  return null;
}

// --- İstek -----------------------------------------------------------------

/** Aynı sezon ve haftada aynı türden (maç sonu / maç önü + günün maçları)
 * diğer haberlerin manşetleri. */
async function weekHeadlines(
  season: string | null | undefined,
  week: number | null | undefined,
  kind: "pre" | "post" | "day",
  selfId: string | null,
): Promise<string[]> {
  if (!season || week == null) return [];
  const kinds = kind === "post" ? ["match_result"] : ["match_preview", "day_preview"];
  let q = admin.from("news").select("headline").eq("season_id", season).eq("week", week)
    .in("auto_kind", kinds).not("headline", "is", null);
  if (selfId) q = q.neq("id", selfId);
  const { data } = await q;
  return [...new Set((data ?? []).map((r: any) => String(r.headline ?? "").trim()).filter(Boolean))];
}

async function approvalOn(): Promise<boolean> {
  const { data: ap } = await admin.from("app_settings").select("value").eq("key", "news_approval_enabled").maybeSingle();
  return ap?.value === true;
}

// Editör yazamadıysa bekleyen kısa haber hemen serbest kalır
// (release_ai_held_news 5 dakika içinde onaya düşürür).
async function release(news: any, res: Response): Promise<Response> {
  if (news?.ai_hold_until) {
    await admin.from("news").update({ ai_hold_until: new Date().toISOString() }).eq("id", news.id);
  }
  return res;
}

Deno.serve(async (req) => {
  if (!SECRET || req.headers.get("x-push-secret") !== SECRET) return json({ error: "yetkisiz" }, 401);
  if (!GEMINI_API_KEY) return json({ error: "GEMINI_API_KEY ayarlı değil." }, 500);
  let heldId: string | null = null;
  try {
    const body = await req.json();
    const dry = body.dry_run === true;
    // Ücretsiz deneme: yalnız veri paketi (Gemini çağrılmaz, hiçbir şey yazılmaz).
    if (body.pack_only === true && body.match_id) {
      const k = body.kind === "pre" ? "pre" : "post";
      const b = await buildPack(String(body.match_id), k);
      return json({ pack: b?.pack ?? null, closing: b?.closing ?? null });
    }
    let news: any = null;
    let matchId: string = body.match_id ?? "";
    let kind: "pre" | "post" | "day" = body.kind === "pre" ? "pre" : "post";
    let model: "flash" | "pro" = body.model === "pro" ? "pro" : "flash";

    if (body.news_id) {
      const { data } = await admin.from("news").select(
        "id, auto_kind, match_id, auto_data, headline, article, deck, editor_meta, ai_hold_until",
      ).eq("id", body.news_id).maybeSingle();
      news = data;
      if (news?.auto_kind === "day_preview") kind = "day";
      else if (!news?.match_id) return json({ skipped: "haber yok" });
      if (news.ai_hold_until && !dry) heldId = news.id;
      if (kind !== "day") {
        matchId = news.match_id;
        kind = news.auto_kind === "match_preview" ? "pre" : "post";
      }
    }
    if (!dry) {
      if (!news) return json({ error: "news_id gerekli" }, 400);
      const { data: s } = await admin.from("app_private_settings").select("value")
        .eq("key", kind === "post" ? "ai_news_post_mode" : "ai_news_pre_mode").maybeSingle();
      const mode = String(s?.value ?? "off");
      if (mode !== "flash" && mode !== "pro") return await release(news, json({ skipped: "kapalı" }));
      model = mode;
    }

    let style = 0;
    let built: any;
    if (kind === "day") {
      const day = await buildDayPack(news);
      if (!day) return json({ skipped: "günün maçları yok" });
      style = day.style;
      matchId = day.matchId;
      built = { pack: day.pack, closing: null, rows: day.rows, season: day.season };
    } else {
      built = await buildPack(matchId, kind);
    }
    if (!built) return dry ? json({ skipped: "pasif turnuva" }) : await release(news, json({ skipped: "pasif turnuva" }));
    // Maç önü / maç günü haberi bir kez yazılır: maç (günün ilk maçı)
    // başladıktan sonra puan durumu değişse de yeniden yazılmaz.
    if (!dry && kind !== "post" && news.editor_meta?.headline) {
      const rows: any[] = kind === "day" ? (built.rows ?? []) : [built.matchRow];
      if (rows.some((r) => ["live", "halftime", "finished"].includes(String(r?.status)))) {
        return json({ skipped: "maç başladı" });
      }
    }
    // Paket / sezon ayarı: maç haberleri bu turnuvada kapalıysa kurallarla
    // yazılmış haber kalır.
    if (!dry && matchId) {
      const { data: mm } = await admin.from("matches").select("season_id").eq("id", matchId).maybeSingle();
      if (mm?.season_id && !(await seasonAiEnabled(admin, mm.season_id, "news"))) {
        return await release(news, json({ skipped: "paket" }));
      }
    }
    // Hava durumu sık güncellenir; yeniden yazım tetiklemesin diye özetten çıkar.
    const { hava: _hava, ...stable } = built.pack;
    const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify(stable) + model))
      .then((b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("").slice(0, 24));

    if (!dry) {
      const meta = news.editor_meta ?? null;
      if (meta?.hash === hash) return json({ skipped: "aynı veri" });
      const hasText = (news.headline ?? "") !== "" || (news.article ?? "") !== "";
      if (hasText && (!meta || meta.headline !== news.headline || meta.article !== news.article)) {
        return await release(news, json({ skipped: "elle düzenlenmiş" }));
      }
    }

    // Aynı haftanın diğer manşetleri: editör benzerini kullanmaz. Özete
    // (hash) girmez; başka haberin manşeti değişince bu haber yeniden yazılmaz.
    const others = await weekHeadlines(
      built.season,
      kind === "day" ? built.rows?.[0]?.week : built.matchRow?.week,
      kind,
      news?.id ?? null,
    );
    const pack = others.length ? { ...built.pack, bu_haftanin_diger_mansetleri: others } : built.pack;
    const norm = (t: string) => t.toLocaleLowerCase("tr").replace(/[^\p{L}\p{N}]+/gu, " ").trim();
    const dup = (o: { manset: string }) => others.some((h) => norm(h) === norm(o.manset ?? ""));

    await refreshUsdTry(admin);
    let attempt = await gemini(model, kind, pack, style);
    let err = check(attempt.out, pack);
    let cost = attempt.cost, inTok = attempt.inTok, outTok = attempt.outTok;
    if (err || dup(attempt.out)) {
      const again = await gemini(model, kind, pack, style);
      cost += again.cost; inTok += again.inTok; outTok += again.outTok;
      const err2 = check(again.out, pack);
      // Yalnız manşet tekrarı yüzünden denendiyse ve ikinci yazım hatalıysa
      // ilk yazım kalır.
      if (err || !err2) {
        attempt = again;
        err = err2;
      }
    }
    if (!dry) {
      await admin.from("ai_usage_log").insert({
        match_id: matchId, model: MODELS[model], purpose: kind === "day" ? "news_day" : kind === "pre" ? "news_pre" : "news_post",
        text_tokens: inTok, output_tokens: outTok, cost_usd: Number(cost.toFixed(5)),
      });
    }
    const o = attempt.out;
    const headline = o.manset.trim().slice(0, 140);
    const deck = o.spot.trim().slice(0, 600);
    const paras = o.paragraflar.map((p) => p.trim()).filter(Boolean);
    if (kind === "post" && built.closing && paras.length) {
      paras[paras.length - 1] = `${paras[paras.length - 1]} ${built.closing}`;
    }
    const article = paras.join("\n\n").slice(0, 4000);
    // Paylaşım küpürü özeti (günün maçlarında metin zaten tek paragraf).
    const ozet = (o.ozet ?? "").trim();
    const summary = kind !== "day" && ozet.length >= 40 && ozet.length <= 900 ? ozet : null;
    if (dry) return json({ headline, deck, summary, article, check: err, others, cost, inTok, outTok, model, style, pack: body.include_pack ? pack : undefined });
    if (err) {
      await admin.from("news").update({ editor_meta: { hash, error: err, at: new Date().toISOString() } }).eq("id", news.id);
      console.error("news-editor doğrulama", err);
      return await release(news, json({ skipped: "doğrulama", err }));
    }
    const upd: any = {
      headline, deck, article, summary,
      editor_meta: { hash, kind, model, headline, article, deck, at: new Date().toISOString() },
    };
    // Maç sonrası: kısa skor haberi yayınlanmadan bu metni bekler
    // (ai_hold_until). Metin gelince haber bir kez onaya düşer; onaylanmazsa
    // 1 saat sonra kendiliğinden yayınlanır (haber onayı kapalıysa hemen).
    // Zaten yayındaki haberin metni onaysız güncellenir (ikinci onay yok).
    if (kind === "post" && news.ai_hold_until) {
      upd.ai_hold_until = null;
      if (await approvalOn()) {
        upd.is_published = false;
        upd.pending_until = new Date(Date.now() + 60 * 60 * 1000).toISOString();
      } else {
        upd.is_published = true;
      }
    }
    await admin.from("news").update(upd).eq("id", news.id);
    return json({ ok: true, cost });
  } catch (e) {
    console.error("news-editor", (e as Error).message);
    if (heldId) await admin.from("news").update({ ai_hold_until: new Date().toISOString() }).eq("id", heldId);
    return json({ error: (e as Error).message }, 500);
  }
});
