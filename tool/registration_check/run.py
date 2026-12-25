#!/usr/bin/env python3
"""Kayıt / şifre akışı kontrolü (canlı DB, hepsi ROLLBACK).

Giriş öncesi fonksiyonlar uygulamadaki gibi `anon` rolüyle çağrılır; test
profilleri, kodlar ve hesaplar aynı işlemde kurulup en sonda geri alınır.
SMS/Telegram istekleri de tabloya yazıldığı için geri alınır, gönderilmez.

Kullanım:  python3 tool/registration_check/run.py
DB adresi ~/.config/football_tournament/db.env (yazdırılmaz).
"""
import os
import subprocess
import sys

DB = open(os.path.expanduser("~/.config/football_tournament/db.env")).read().strip()


def tc(seed: int) -> str:
    d = [1 + seed % 9] + [int(c) for c in f"{(seed * 7919) % 10**8:08d}"]
    d.append((sum(d[0::2]) * 7 - sum(d[1::2])) % 10)
    d.append(sum(d) % 10)
    return "".join(map(str, d))


def ph(n: int) -> str:
    return f"59999900{n:02d}"


PW = "deneme1"
cases = []  # (label, expected, sql_as_anon, setup_sql, post_sql)


def case(label, expected, call, setup="", post=""):
    cases.append((label, expected, call, setup, post))


def otp(phone, code="123456", minutes=3, attempts=0):
    return (
        "insert into public.sms_otp_codes(phone_raw10,kind,code_hash,provider,"
        f"expires_at,attempts) values ('{phone}','register',extensions.crypt("
        f"'{code}',extensions.gen_salt('bf')),'test',now()+interval '{minutes} min',{attempts});"
    )


def player(name, surname, birth, phone=None, pid=None):
    cols = "name,surname,birth_date,phone" + (",id" if pid else "")
    phone_sql = f"'{phone}'" if phone else "null"
    vals = f"'{name}','{surname}','{birth}',{phone_sql}" + (
        f",'{pid}'" if pid else "")
    return f"insert into public.players({cols}) values ({vals});"


def rp(phone, first, last, birth, t, main="Forvet", sub="null", code="123456",
       pw=PW, h=180, w=80, chipless="false"):
    sub_sql = sub if sub == "null" else f"'{sub}'"
    return (f"public.register_player('{phone}','{code}','{pw}','{first}','{last}',"
            f"'{birth}','{t}','{main}',{sub_sql},'Sağ',{h},{w},{chipless})")


def acct_ok(phone, pid_sql=None, method=None):
    """Hesap açıldı mı, şifre doğru mu, profile bağlandı mı, onay kaydı var mı."""
    p = f"(select id from auth.users where email='{phone}@masterclass.com')"
    checks = [
        f"exists(select 1 from auth.users u where u.email='{phone}@masterclass.com' "
        f"and u.encrypted_password = extensions.crypt('{PW}', u.encrypted_password))",
        f"exists(select 1 from public.players where auth_uid={p} and phone='{phone}')",
        f"exists(select 1 from public.app_users where auth_uid={p}::text)",
    ]
    if pid_sql:
        checks.append(f"(select id from public.players where auth_uid={p}) = {pid_sql}")
    if method:
        checks.append(
            f"(select v.method from public.player_verifications v join public.players x "
            f"on x.id=v.player_id where x.auth_uid={p}) = '{method}'")
    return " and ".join(checks)


# ---------------- register_player ----------------
case("P01 yeni kişi, yeni numara", "ok", rp(ph(1), "Zzyeni", "Testoğlu", "1990-05-05", tc(1)),
     otp(ph(1)), acct_ok(ph(1), method="nfc"))
case("P02 çipsiz (MRZ) yeni kişi", "ok",
     rp(ph(2), "Zzcipsiz", "Testoğlu", "1990-05-06", tc(2), chipless="true"),
     otp(ph(2)), acct_ok(ph(2), method="ibraz"))
case("P03 kayıtlı onaysız profil (ad+tarih)", "ok",
     rp(ph(3), "Zzmevcut", "Testoğlu", "1988-03-03", tc(3)),
     player("Zzmevcut", "Testoğlu", "1988-03-03", pid="00000000-0000-4000-8000-000000000003") + otp(ph(3)),
     acct_ok(ph(3), "'00000000-0000-4000-8000-000000000003'::uuid", "nfc"))
case("P04 yalnız yılı bilinen profil (01.01)", "ok",
     rp(ph(4), "Zzyil", "Testoğlu", "1991-06-15", tc(4)),
     player("Zzyil", "Testoğlu", "1991-01-01", pid="00000000-0000-4000-8000-000000000004") + otp(ph(4)),
     acct_ok(ph(4), "'00000000-0000-4000-8000-000000000004'::uuid")
     + " and (select birth_date from public.players where id='00000000-0000-4000-8000-000000000004')='1991-06-15'")
case("P05 Türkçe harf farkı (Ozgur Celik)", "ok",
     rp(ph(5), "Özgürzz", "Çeliktest", "1987-02-02", tc(5)),
     player("Ozgurzz", "Celiktest", "1987-02-02", pid="00000000-0000-4000-8000-000000000005") + otp(ph(5)),
     acct_ok(ph(5), "'00000000-0000-4000-8000-000000000005'::uuid"))
case("P06 iki isimli (kimlikte Zzali Can)", "ok",
     rp(ph(6), "Zzali Can", "Testoğlu", "1986-04-04", tc(6)),
     player("Zzali", "Testoğlu", "1986-04-04", pid="00000000-0000-4000-8000-000000000006") + otp(ph(6)),
     acct_ok(ph(6), "'00000000-0000-4000-8000-000000000006'::uuid"))
case("P07 numarası profilde kayıtlı (onaysız)", "ok",
     rp(ph(7), "Zznumara", "Testoğlu", "1985-05-05", tc(7)),
     player("Zznumarabaska", "Testoğlu", "1985-05-05", ph(7), "00000000-0000-4000-8000-000000000007") + otp(ph(7)),
     acct_ok(ph(7), "'00000000-0000-4000-8000-000000000007'::uuid"))
case("P08 numara hesaplı başka profilde", "phone_taken",
     rp(ph(8), "Zzbaska", "Testoğlu", "1984-05-05", tc(8)),
     f"select public.set_phone_account_password('{ph(81)}','x1x1x1',false,'Zz Hesapli');"
     + player("Zzhesapli", "Testoğlu", "1970-01-02", ph(8), "00000000-0000-4000-8000-000000000008")
     + f"update public.players set auth_uid=(select id from auth.users where email='{ph(81)}@masterclass.com') where id='00000000-0000-4000-8000-000000000008';"
     + otp(ph(8)))
case("P09 numarada hesap zaten var", "has_account",
     rp(ph(9), "Zzvar", "Testoğlu", "1983-05-05", tc(9)),
     f"select public.set_phone_account_password('{ph(9)}','x1x1x1',false,'Zz Var');" + otp(ph(9)))
case("P10 TC onaylı profilde, hesap yok", "ok",
     rp(ph(10), "Zztconay", "Testoğlu", "1982-05-05", tc(10)),
     player("Zztconay", "Testoğlu", "1982-05-05", pid="00000000-0000-4000-8000-000000000010")
     + f"insert into public.player_verifications(player_id,tc_hash,method) values ('00000000-0000-4000-8000-000000000010',public._identity_hash('{tc(10)}'),'nfc');"
     + otp(ph(10)),
     acct_ok(ph(10), "'00000000-0000-4000-8000-000000000010'::uuid"))
case("P11 TC onaylı profilde, hesap var", "profile_has_account",
     rp(ph(11), "Zztchesap", "Testoğlu", "1981-05-05", tc(11)),
     f"select public.set_phone_account_password('{ph(82)}','x1x1x1',false,'Zz');"
     + player("Zztchesap", "Testoğlu", "1981-05-05", pid="00000000-0000-4000-8000-000000000011")
     + "update public.players set auth_uid=(select id from auth.users where email='" + ph(82)
     + "@masterclass.com') where id='00000000-0000-4000-8000-000000000011';"
     + f"insert into public.player_verifications(player_id,tc_hash,method) values ('00000000-0000-4000-8000-000000000011',public._identity_hash('{tc(11)}'),'nfc');"
     + otp(ph(11)))
case("P12 TC Lisans Yönetiminde girilmiş", "ok",
     rp(ph(12), "Zzpending", "Testoğlu", "1980-05-05", tc(12)),
     player("Zzpendingbaska", "Testoğlu", "1979-05-05", pid="00000000-0000-4000-8000-000000000012")
     + f"insert into public.player_tc_pending(player_id,tc_hash) values ('00000000-0000-4000-8000-000000000012',public._identity_hash('{tc(12)}'));"
     + otp(ph(12)),
     acct_ok(ph(12), "'00000000-0000-4000-8000-000000000012'::uuid")
     + " and not exists(select 1 from public.player_tc_pending where player_id='00000000-0000-4000-8000-000000000012')")
case("P13 iki aday profil", "ambiguous",
     rp(ph(13), "Zzikiz", "Testoğlu", "1992-03-03", tc(13)),
     player("Zzikiz", "Testoğlu", "1992-03-03") + player("Zzikiz", "Testoğlu", "1992-01-01") + otp(ph(13)))
case("P14 yanlış kod", "wrong_code", rp(ph(14), "Zzkod", "Testoğlu", "1990-01-02", tc(14), code="000000"), otp(ph(14)))
case("P15 5. yanlış deneme", "too_many_attempts",
     rp(ph(15), "Zzkod", "Testoğlu", "1990-01-03", tc(15), code="000000"), otp(ph(15), attempts=4))
case("P16 süresi dolmuş kod", "expired", rp(ph(16), "Zzkod", "Testoğlu", "1990-01-04", tc(16)), otp(ph(16), minutes=-1))
case("P17 hiç kod yok", "expired", rp(ph(17), "Zzkod", "Testoğlu", "1990-01-05", tc(17)))
case("P18 önceki kod da geçer", "ok", rp(ph(18), "Zzeski", "Testoğlu", "1990-01-06", tc(18)),
     otp(ph(18)) + otp(ph(18), code="654321"), acct_ok(ph(18)))
case("P19 zayıf şifre (rakamsız)", "weak_password",
     rp(ph(19), "Zzsifre", "Testoğlu", "1990-01-07", tc(19), pw="abcdefg"), otp(ph(19)))
case("P20 şifre 11 karakter", "weak_password",
     rp(ph(20), "Zzsifre", "Testoğlu", "1990-01-08", tc(20), pw="abcdefgh123"), otp(ph(20)))
case("P21 geçersiz TC", "invalid_tc", rp(ph(21), "Zztc", "Testoğlu", "1990-01-09", "12345678901"), otp(ph(21)))
case("P22 geçersiz mevki", "invalid_data", rp(ph(22), "Zzmevki", "Testoğlu", "1990-01-10", tc(22), main="Libero"), otp(ph(22)))
case("P23 boy 300", "invalid_data", rp(ph(23), "Zzboy", "Testoğlu", "1990-01-11", tc(23), h=300), otp(ph(23)))
case("P24 10 yaşından küçük", "invalid_data", rp(ph(24), "Zzcocuk", "Testoğlu", "2020-01-01", tc(24)), otp(ph(24)))
case("P25 kaleci, alt mevkisiz", "ok", rp(ph(25), "Zzkaleci", "Testoğlu", "1990-01-12", tc(25), main="Kaleci"), otp(ph(25)), acct_ok(ph(25)))
case("P26 numara +90 ile yazılmış", "ok", rp("+90 " + ph(26), "Zzformat", "Testoğlu", "1990-01-13", tc(26)), otp(ph(26)), acct_ok(ph(26)))
case("P27 küçük harf + fazla boşluk ad", "ok", rp(ph(27), "  zzkucuk ", " testoğlu ", "1990-01-14", tc(27)), otp(ph(27)), acct_ok(ph(27)))
case("P28 TC profili bulundu, numara başka profilde", "phone_taken",
     rp(ph(28), "Zztcnum", "Testoğlu", "1978-05-05", tc(28)),
     player("Zztcnum", "Testoğlu", "1978-05-05", pid="00000000-0000-4000-8000-000000000028")
     + f"insert into public.player_verifications(player_id,tc_hash,method) values ('00000000-0000-4000-8000-000000000028',public._identity_hash('{tc(28)}'),'nfc');"
     + player("Zzbaskasi", "Testoğlu", "1977-05-05", ph(28)) + otp(ph(28)))
SAME_ID = (player("Zzayniad", "Testoğlu", "1976-05-05", pid="00000000-0000-4000-8000-000000000029").rstrip(";") + " on conflict do nothing;"
           + f"insert into public.player_verifications(player_id,tc_hash,method) values ('00000000-0000-4000-8000-000000000029',public._identity_hash('{tc(90)}'),'nfc') on conflict do nothing;")
case("P29 aynı ad+tarih ONAYLI başka kişi (farklı TC)", "ambiguous",
     rp(ph(29), "Zzayniad", "Testoğlu", "1976-05-05", tc(29)),
     SAME_ID + otp(ph(29)),
     f"not exists(select 1 from auth.users where email='{ph(29)}@masterclass.com')"
     " and exists(select 1 from public.telegram_outbox where body->>'text' like '%Zzayniad%')")
case("P29b aynı durum, kimliksiz (elle) kayıt", "ambiguous",
     f"public.register_player_manual('{ph(32)}','123456','{PW}','Zzayniad','Testoğlu','1976-05-05','{tc(32)}','Forvet',null,'Sağ',180,80)",
     SAME_ID + "update public.app_settings set value='true'::jsonb where key='ibraz_enabled';" + otp(ph(32)),
     f"not exists(select 1 from auth.users where email='{ph(32)}@masterclass.com')")
case("P29c kimliksiz kayıt: kadroda TC girilmiş profil, ad ve tarih farklı", "ok",
     f"public.register_player_manual('{ph(33)}','123456','{PW}','Zzbekleyen','Testoğlu','1979-06-06','{tc(33)}','Forvet',null,'Sağ',180,80)",
     player("Zzkadrotc", "Kadrooğlu", "1979-01-01", pid="00000000-0000-4000-8000-000000000033")
     + f"insert into public.player_tc_pending(player_id,tc_hash) values ('00000000-0000-4000-8000-000000000033',public._identity_hash('{tc(33)}'));"
     + "update public.app_settings set value='true'::jsonb where key='ibraz_enabled';" + otp(ph(33)),
     acct_ok(ph(33), "'00000000-0000-4000-8000-000000000033'::uuid"))
case("P30 yıl profili + aynı tarihli onaylı profil", "ok",
     rp(ph(30), "Zzcakisma", "Testoğlu", "1975-07-07", tc(30)),
     player("Zzcakisma", "Testoğlu", "1975-01-01", pid="00000000-0000-4000-8000-000000000030")
     + player("Zzcakisma", "Testoğlu", "1975-07-07", pid="00000000-0000-4000-8000-000000000031")
     + f"insert into public.player_verifications(player_id,tc_hash,method) values ('00000000-0000-4000-8000-000000000031',public._identity_hash('{tc(91)}'),'nfc');"
     + otp(ph(30)), acct_ok(ph(30), "'00000000-0000-4000-8000-000000000030'::uuid"))
case("P31 bir takımın kadrosundaki profil", "ok",
     rp(ph(31), "Zzkadro", "Testoğlu", "1974-05-05", tc(31)),
     player("Zzkadro", "Testoğlu", "1974-05-05", pid="00000000-0000-4000-8000-000000000032")
     + "insert into public.season_team_players(season_id,team_id,player_id) select season_id, team_id, "
       "'00000000-0000-4000-8000-000000000032' from public.season_team_players limit 1;"
     + otp(ph(31)), acct_ok(ph(31), "'00000000-0000-4000-8000-000000000032'::uuid"))

# ---------------- diğer giriş öncesi fonksiyonlar ----------------
case("O01 kod kontrol: doğru", "ok", f"public.register_otp_check('{ph(40)}','123456')", otp(ph(40)))
case("O02 kod kontrol: yanlış", "wrong_code", f"public.register_otp_check('{ph(41)}','111111')", otp(ph(41)))
case("O03 kod kontrol: süresi dolmuş", "expired", f"public.register_otp_check('{ph(42)}','123456')", otp(ph(42), minutes=-1))
case("O04 kod gönder: kayıt", "sent", f"public.register_otp_send('{ph(43)}','player','Zz Test')")
case("O05 kod gönder: hesap var", "has_account", f"public.register_otp_send('{ph(44)}','player','Zz Test')",
     f"select public.set_phone_account_password('{ph(44)}','x1x1x1',false,'Zz');")
case("O06 kod gönder: geçersiz numara", "invalid_phone", "public.register_otp_send('123','player','Zz')")
case("O07 ön kontrol: yeni kişi", "ok", f"public.register_player_precheck('Zzon','Testoğlu','1990-02-02','{tc(50)}')")
case("O08 ön kontrol: geçersiz TC", "invalid_tc", "public.register_player_precheck('Zzon','Testoğlu','1990-02-02','11111111111')")
case("O09 ön kontrol: TC hesaplı profilde", "profile_has_account",
     f"public.register_player_precheck('Zztchesap','Testoğlu','1981-05-05','{tc(51)}')",
     f"select public.set_phone_account_password('{ph(83)}','x1x1x1',false,'Zz');"
     + player("Zzprehesap", "Testoğlu", "1969-05-05", pid="00000000-0000-4000-8000-000000000051")
     + f"update public.players set auth_uid=(select id from auth.users where email='{ph(83)}@masterclass.com') where id='00000000-0000-4000-8000-000000000051';"
     + f"insert into public.player_verifications(player_id,tc_hash,method) values ('00000000-0000-4000-8000-000000000051',public._identity_hash('{tc(51)}'),'nfc');")
case("O18 ön kontrol: aynı ad+tarih onaylı başka kişi", "ambiguous",
     f"public.register_player_precheck('Zzayniad','Testoğlu','1976-05-05','{tc(55)}')", SAME_ID)
case("O10 taraftar kodu gönder", "sent", f"public.fan_register_otp_send('{ph(45)}','Zz Taraftar')")
case("O11 taraftar kaydı", "ok",
     f"public.register_fan('{ph(46)}','123456','{PW}','Zztaraftar','Testoğlu',null,null,'2026-11-v1',true)",
     otp(ph(46)),
     acct_ok(ph(46)).split(" and exists(select 1 from public.players")[0]
     + f" and exists(select 1 from public.fan_members where phone_raw10='{ph(46)}')"
     + f" and (select role from public.app_users where phone='{ph(46)}')='fan'")
case("O12 taraftar: sözleşme onaysız", "terms_required",
     f"public.register_fan('{ph(47)}','123456','{PW}','Zz','Testoğlu',null,null,'2026-11-v1',false)", otp(ph(47)))
case("O13 organizatör kaydı", "ok",
     f"public.register_organizer('{ph(48)}','123456','{PW}','Zzorg','Testoğlu')", otp(ph(48)),
     f"exists(select 1 from auth.users where email='{ph(48)}@masterclass.com')")
case("O14 şifremi unuttum: kod gönder", "sent_reset", f"public.sms_otp_send('{ph(49)}',true)",
     f"select public.set_phone_account_password('{ph(49)}','x1x1x1',false,'Zz');")
case("O15 şifremi unuttum: yeni şifre", "ok", f"public.sms_otp_verify('{ph(52)}','123456','{PW}')",
     f"select public.set_phone_account_password('{ph(52)}','x1x1x1',false,'Zz');" + otp(ph(52)),
     f"exists(select 1 from auth.users u where u.email='{ph(52)}@masterclass.com' "
     f"and u.encrypted_password = extensions.crypt('{PW}', u.encrypted_password))")
case("O16 elle kayıt (ibraz kapalı)", "disabled",
     f"public.register_player_manual('{ph(53)}','123456','{PW}','Zzelle','Testoğlu','1990-03-03','{tc(53)}','Forvet',null,'Sağ',180,80)",
     "update public.app_settings set value='false'::jsonb where key='ibraz_enabled';" + otp(ph(53)))
case("O17 elle kayıt (ibraz açık olsaydı)", "ok",
     f"public.register_player_manual('{ph(54)}','123456','{PW}','Zzelle','Testoğlu','1990-03-04','{tc(54)}','Forvet',null,'Sağ',180,80)",
     "update public.app_settings set value='true'::jsonb where key='ibraz_enabled';" + otp(ph(54)),
     acct_ok(ph(54)) + f" and exists(select 1 from public.identity_pending ip join public.players x on x.id=ip.player_id where x.phone='{ph(54)}')")

# ---------------- betik ----------------
# --with göç.sql: göçü önce aynı işlemde uygular (canlıya yazmadan dener).
WITH = sys.argv[sys.argv.index("--with") + 1] if "--with" in sys.argv else None
lines = ["\\set ON_ERROR_ROLLBACK on", "\\pset tuples_only on", "\\pset format unaligned",
         "begin;"] + ([f"\\i {WITH}"] if WITH else []) + [
         f"delete from public.sms_otp_codes where phone_raw10 like '59999900%';"]
for label, exp, call, setup, post in cases:
    lines.append(f"\\echo @@CASE {label}")
    if setup:
        lines.append(setup)
    lines.append("set local role anon;")
    lines.append(f"select '@@GOT ' || coalesce(({call})::text, '<null>');")
    lines.append("reset role;")
    if post:
        lines.append(f"select '@@POST ' || ({post})::text;")
lines.append("rollback;")
sql = "\n".join(lines) + "\n"

res = subprocess.run(["psql", DB, "-X", "-q"], input=sql, capture_output=True, text=True)
out = (res.stdout + "\n" + res.stderr)

# psql stderr ayrı akar; sıra için stdout'taki etiketleri ve stderr'i birlikte çözeriz.
cur = None
got, post_ok, errs = {}, {}, {}
for line in res.stdout.splitlines():
    if line.startswith("@@CASE "):
        cur = line[7:]
    elif line.startswith("@@GOT "):
        got[cur] = line[6:]
    elif line.startswith("@@POST "):
        post_ok[cur] = line[7:]
# Hatalar: psql'i bir de stderr'i stdout'a katarak çalıştırmak yerine, eksik GOT = hata.
err_lines = [l for l in res.stderr.splitlines() if "ERROR" in l]

fail = 0
for label, exp, call, setup, post in cases:
    g = got.get(label)
    p = post_ok.get(label)
    ok = g == exp and (not post or p == "true")
    mark = "✅" if ok else "❌"
    detail = f"beklenen {exp}, gelen {g}"
    if post:
        detail += f", sonrası {'tamam' if p == 'true' else p}"
    print(f"{mark} {label}: {detail}")
    fail += not ok
if err_lines:
    print("\nSQL hataları:")
    for l in err_lines:
        print("  " + l)
print(f"\n{len(cases) - fail}/{len(cases)} başarılı (hepsi geri alındı)")
sys.exit(1 if fail else 0)
