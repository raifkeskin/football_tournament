import '../../basketball/screens/basket_rules_screen.dart';

import 'package:football_tournament/core/utils/season_label.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../match/insights/rating_settings_screen.dart';
import '../../match/insights/match_insights.dart';

import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../models/season.dart';
import '../services/interfaces/i_league_service.dart';
import '../../match/models/match.dart';
import '../../team/models/team.dart';
import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../referees/referee_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/resilient_stream.dart';
import '../../../core/utils/table_feed.dart';
import '../../../core/widgets/app_date_picker.dart';
import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/master_class_app_bar.dart';
import '../../../core/widgets/team_crest.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../team/screens/team_squad_screen.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_list_row.dart';
import '../widgets/league_owners_section.dart';
import '../../identity/identity_access.dart';
import '../../team/widgets/standings_rule_dialog.dart';
import '../../../core/services/standings_rules.dart';
import 'age_rules_dialog.dart';
import 'league_format_screen.dart';
import '../../match/utils/season_match_settings.dart';
import '../../../core/utils/reveal_search.dart';

import 'package:football_tournament/core/utils/db_error_text.dart';

import '../../billing/iap_gate.dart';
import '../../billing/season_fee_screen.dart';
import '../../../core/widgets/style_kit.dart';

// Fikstür / Ana Sayfa ile ortak renkler
const _bgDark = Color(0xFF0F172A);
const _sheetBg = Color(0xFF1E293B);
Color get _accent => kAdminAccent;
const _forest = Color(0xFF064E3B);

class SeasonManagementScreen extends StatelessWidget {
  const SeasonManagementScreen({
    super.key,
    required this.leagueId,
    required this.leagueName,
    required this.leagueLogoUrl,
  });

  final String leagueId;
  final String leagueName;
  final String leagueLogoUrl;

  SupabaseClient get _sb => Supabase.instance.client;

  Stream<List<Season>> _watchSeasons() {
    // Önce normal sorgu, canlı bağlantı arkadan (bkz. watchTableRows).
    return watchTableRows(
      _sb,
      table: 'seasons',
      column: 'league_id',
      value: leagueId,
      orderBy: 'start_date',
      ascending: false,
    ).map(
      (rows) => rows.cast<Map<String, dynamic>>().map(Season.fromJson).toList(),
    );
  }

  static String _tarihYaz(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  static String _dateOnly(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Sezon silinmez, gizlenir: hiçbir listede görünmez, verisi kalır
  /// (geri alma veritabanından; bkz. 20261018200000_soft_delete_and_overdue).
  Future<void> _deleteSeason(BuildContext sheetContext, Season season) async {
    final messenger = ScaffoldMessenger.of(sheetContext);
    final ok = await showAdminConfirmDialog(
      context: sheetContext,
      title: 'Sezon silinsin mi?',
      message:
          '${season.name} sezonu; grupları, maçları, kadroları ve '
          'istatistikleriyle birlikte uygulamadan kaldırılacak. '
          'Bu işlemi onaylıyor musunuz?',
      confirmLabel: 'SEZONU SİL',
    );
    if (!ok) return;
    try {
      await _sb.rpc('soft_delete_season', params: {'p_season_id': season.id});
      announceRowRemoved('seasons', season.id);
      if (sheetContext.mounted) Navigator.of(sheetContext).pop();
      messenger.showSnackBar(const SnackBar(content: Text('Sezon silindi.')));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
      );
    }
  }

  Future<void> _openSeasonSheet(BuildContext context, {Season? season}) async {
    final isEdit = season != null;
    final messenger = ScaffoldMessenger.of(context);
    final isAdmin = AppSession.of(context).value.isAdmin;
    // Hakem Bilgisi / Tüm Maçlar Aynı Sahada (kapalıyken yalnız admin).
    final bulkOn = isAdmin || AppSettings.bulkAssignEnabled.value;
    // Kimlik doğrulama gizliyken anahtar yalnız erişimi olana (ya da açık
    // kalmışsa) görünür.
    final showIdentity =
        IdentityAccess.visible(AppSession.of(context).value) ||
        (season?.requireVerifiedId ?? false);
    // Yaş ve kontenjan kuralları: admin ve kurucu başkan (kayıtlı sezonda).
    final canEditAgeRules =
        isEdit && AppSession.of(context).value.canManageLeague(season.leagueId);
    // Transfer tarihleri yalnızca admin'e ve turnuvada transfer açıksa.
    var showTransfer = false;
    if (isAdmin) {
      try {
        final row = await Supabase.instance.client
            .from('leagues')
            .select('transfer_enabled')
            .eq('id', leagueId)
            .maybeSingle();
        showTransfer = row?['transfer_enabled'] == true;
      } catch (_) {}
      if (!context.mounted) return;
    }
    final subtitleController = TextEditingController(
      text: (season?.subtitle ?? '').trim(),
    );
    final startDateController = TextEditingController(
      text: season?.startDate == null ? '' : _tarihYaz(season!.startDate!),
    );
    final endDateController = TextEditingController(
      text: season?.endDate == null ? '' : _tarihYaz(season!.endDate!),
    );
    final startingPlayerCountController = TextEditingController(
      text: (season?.startingPlayerCount ?? 11).toString(),
    );
    final subPlayerCountController = TextEditingController(
      text: (season?.subPlayerCount ?? 7).toString(),
    );
    // İl artık bölgede seçilir; eski sezonların şehir değeri korunur.
    final cityController = TextEditingController(
      text: (season?.city ?? '').trim(),
    );
    final countryController = TextEditingController(
      text: (season?.country ?? 'Türkiye').trim().isEmpty
          ? 'Türkiye'
          : (season?.country ?? 'Türkiye').trim(),
    );
    final transferStartController = TextEditingController(
      text: season?.transferStartDate == null
          ? ''
          : _tarihYaz(season!.transferStartDate!),
    );
    final transferEndController = TextEditingController(
      text: season?.transferEndDate == null
          ? ''
          : _tarihYaz(season!.transferEndDate!),
    );
    final teamsPerGroupController = TextEditingController(
      text: (season?.teamsPerGroup ?? 4).toString(),
    );
    final numberOfGroupsController = TextEditingController(
      text: (season?.numberOfGroups ?? 1).toString(),
    );
    final instagramController = TextEditingController(
      text: (season?.instagramUrl ?? '').trim(),
    );
    final youtubeController = TextEditingController(
      text: (season?.youtubeUrl ?? '').trim(),
    );
    final matchPeriodDurationController = TextEditingController(
      text: (season?.matchPeriodDuration ?? 25).toString(),
    );
    final numberOfPlayerChangesController = TextEditingController(
      text: (season?.numberOfPlayerChanges ?? 3).toString(),
    );

    DateTime? startDate = season?.startDate;
    DateTime? endDate = season?.endDate;
    DateTime? transferStartDate = season?.transferStartDate;
    DateTime? transferEndDate = season?.transferEndDate;
    var isActive = season?.isActive ?? true;
    var isDefault = season?.isDefault ?? false;
    var isDoubleRound = season?.isDoubleRound ?? false;
    var trackGoalMinutes = season?.trackGoalMinutes ?? true;
    var motmTracked = season?.motmTracked ?? true;
    var assistantReferees = season?.assistantReferees ?? true;
    var liveStreamEnabled = season?.liveStreamEnabled ?? true;
    var broadcasterEnabled = season?.broadcasterEnabled ?? true;
    var photographerEnabled = season?.photographerEnabled ?? true;
    var verifiedIdMode = season?.verifiedIdMode ?? 'any';
    var verifiedIdRoster = season?.verifiedIdRoster ?? 'off';
    var goalkeeperAddAnytime = season?.goalkeeperAddAnytime ?? false;
    var rollingSubs = season?.rollingSubs ?? false;
    var refereesTracked = season?.refereesTracked ?? true;
    final feeController = TextEditingController(
      text: season?.feePerMatch == null
          ? ''
          : season!.feePerMatch!.toStringAsFixed(0),
    );
    final oldPitchId = season?.singlePitchId;
    var samePitch = oldPitchId != null;
    String? pitchId = oldPitchId;
    // Saha adları (id → ad); form açılırken arkada okunur.
    final pitchNames = ValueNotifier<Map<String, String>>(const {});
    if (bulkOn) {
      _sb
          .from('pitches')
          .select('id, name')
          .order('name')
          .then((rows) {
            pitchNames.value = {
              for (final r in rows as List)
                '${(r as Map)['id']}': '${r['name'] ?? ''}',
            };
          })
          .catchError((_) {});
    }
    // Lig Formatı kaydedilince satırda onay (popup açıkken alt mesaj
    // görünmüyor).
    var formatSaved = false;
    // Form sekmeleri: Genel / Maç / Gruplar.
    // Basketbol turnuvası: futbola özgü alanlar gizli; maç kuralları
    // Basketbol Kuralları ekranında (basket_season_rules). Yeni sezonda
    // gizli alanlar basketbola uygun değerle kaydedilir.
    final basket = ActiveTournament.isBasketball(leagueId);
    if (basket && !isEdit) {
      startingPlayerCountController.text = '5';
      subPlayerCountController.text = '7';
      matchPeriodDurationController.text = '10';
      numberOfPlayerChangesController.text = '99';
      rollingSubs = true;
      trackGoalMinutes = false;
    }
    var tab = 0;
    var saving = false;

    Future<void> pickDate({
      required StateSetter setSheetState,
      required bool isStart,
    }) async {
      final now = DateTime.now();
      final initial = isStart
          ? (startDate ?? now)
          : (endDate ?? startDate ?? now);
      final picked = await showAppDatePicker(
        context: context,
        initialDate: initial,
        firstYear: now.year - 2,
        lastYear: now.year + 5,
      );
      if (picked == null) return;
      setSheetState(() {
        if (isStart) {
          startDate = picked;
          startDateController.text = _tarihYaz(picked);
        } else {
          endDate = picked;
          endDateController.text = _tarihYaz(picked);
        }
      });
    }

    Future<void> pickTransferDate({
      required StateSetter setSheetState,
      required bool isStart,
    }) async {
      final now = DateTime.now();
      final initial = isStart
          ? (transferStartDate ?? now)
          : (transferEndDate ?? transferStartDate ?? now);
      final picked = await showAppDatePicker(
        context: context,
        initialDate: initial,
        firstYear: now.year - 2,
        lastYear: now.year + 5,
      );
      if (picked == null) return;
      setSheetState(() {
        if (isStart) {
          transferStartDate = picked;
          transferStartController.text = _tarihYaz(picked);
        } else {
          transferEndDate = picked;
          transferEndController.text = _tarihYaz(picked);
        }
      });
    }

    Future<void> submit(
      BuildContext sheetContext,
      StateSetter setSheetState,
    ) async {
      final subtitle = subtitleController.text.trim();
      if (startDate == null || endDate == null) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Başlangıç ve bitiş tarihi zorunludur.'),
          ),
        );
        return;
      }
      // Ad standart: futbol sezonu + "Sezonu" (veritabanı da böyle yazar).
      final name = '${seasonSpan(sportSeasonYear(startDate!))} Sezonu';

      final built = Season(
        id: season?.id ?? '',
        leagueId: leagueId,
        name: name,
        subtitle: subtitle.isEmpty ? null : subtitle,
        startDate: startDate,
        endDate: endDate,
        startingPlayerCount:
            int.tryParse(startingPlayerCountController.text.trim()) ?? 11,
        subPlayerCount: int.tryParse(subPlayerCountController.text.trim()) ?? 7,
        city: cityController.text.trim().isEmpty
            ? null
            : cityController.text.trim(),
        country: countryController.text.trim().isEmpty
            ? 'Türkiye'
            : countryController.text.trim(),
        isActive: isActive,
        isDefault: isDefault,
        isDoubleRound: isDoubleRound,
        trackGoalMinutes: trackGoalMinutes,
        motmTracked: motmTracked,
        assistantReferees: assistantReferees,
        liveStreamEnabled: liveStreamEnabled,
        broadcasterEnabled: broadcasterEnabled,
        photographerEnabled: photographerEnabled,
        requireVerifiedId: verifiedIdMode != 'any',
        verifiedIdMode: verifiedIdMode,
        verifiedIdRoster: verifiedIdRoster,
        goalkeeperAddAnytime: goalkeeperAddAnytime,
        rollingSubs: rollingSubs,
        transferStartDate: transferStartDate,
        transferEndDate: transferEndDate,
        teamsPerGroup: int.tryParse(teamsPerGroupController.text.trim()) ?? 4,
        numberOfGroups: int.tryParse(numberOfGroupsController.text.trim()) ?? 1,
        instagramUrl: instagramController.text.trim().isEmpty
            ? null
            : instagramController.text.trim(),
        youtubeUrl: youtubeController.text.trim().isEmpty
            ? null
            : youtubeController.text.trim(),
        matchPeriodDuration:
            int.tryParse(matchPeriodDurationController.text.trim()) ?? 25,
        numberOfPlayerChanges:
            int.tryParse(numberOfPlayerChangesController.text.trim()) ?? 3,
      );

      if (bulkOn && samePitch && pitchId == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Ortak sahayı seçin.')),
        );
        return;
      }
      setSheetState(() => saving = true);
      try {
        final payload = Map<String, dynamic>.from(built.toJson());
        payload.remove('id');
        if (isAdmin) {
          // Yalnız admin (sunucu da yalnız admin değişikliğini kabul eder).
          payload['fee_per_match'] = int.tryParse(feeController.text.trim());
        }
        if (bulkOn) {
          payload['referees_tracked'] = refereesTracked;
          payload['single_pitch_id'] = samePitch ? pitchId : null;
        }
        payload['start_date'] = _dateOnly(startDate!);
        payload['end_date'] = _dateOnly(endDate!);

        String seasonId;
        if (isEdit) {
          await _sb.from('seasons').update(payload).eq('id', season.id);
          seasonId = season.id;
          StandingsRules.putDoubleRound(seasonId, isDoubleRound);
        } else {
          final res = await _sb
              .from('seasons')
              .insert(payload)
              .select('id')
              .single();
          seasonId = (res['id'] ?? '').toString().trim();
          StandingsRules.putDoubleRound(seasonId, isDoubleRound);
        }

        // Tek gruplu sezonda grup, turnuva adıyla otomatik oluşturulur
        // (grup eklemek yalnızca admin'de).
        if (isAdmin && built.numberOfGroups == 1 && seasonId.isNotEmpty) {
          final existing = await _sb
              .from('groups')
              .select('id')
              .eq('season_id', seasonId)
              .limit(1);
          if ((existing as List).isEmpty) {
            await _sb.from('groups').insert({
              'season_id': seasonId,
              'name': leagueName.trim().isEmpty ? name : leagueName.trim(),
            });
          }
        }

        SeasonMatchSettings.invalidate(seasonId);

        // Ortak saha yeni seçildi / değişti: sahası boş maçlara da yazılsın mı?
        var emptyPitch = 0;
        if (bulkOn && samePitch && pitchId != oldPitchId && isEdit) {
          try {
            final n = await _sb.rpc(
              'season_empty_pitch_count',
              params: {'p_season_id': seasonId},
            );
            emptyPitch = n is int ? n : 0;
          } catch (_) {}
        }

        // Başarılı kayıtta sheet kapanır; kapanmış sheet'e setState yapılmaz.
        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(isEdit ? 'Güncellendi.' : 'Sezon oluşturuldu.'),
          ),
        );
        if (emptyPitch > 0 && context.mounted) {
          final ok = await showAdminConfirmDialog(
            context: context,
            title: 'Ortak Saha',
            message:
                'Sahası boş $emptyPitch maça da '
                '${pitchNames.value[pitchId] ?? 'bu saha'} yazılsın mı?',
            confirmLabel: 'YAZ',
            cancelLabel: 'HAYIR',
            destructive: false,
            icon: Icons.stadium_outlined,
          );
          if (ok) {
            try {
              final n = await _sb.rpc(
                'season_apply_single_pitch',
                params: {'p_season_id': seasonId},
              );
              messenger.showSnackBar(
                SnackBar(content: Text('$n maça saha yazıldı.')),
              );
            } catch (e) {
              messenger.showSnackBar(
                SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
              );
            }
          }
        }
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
        );
        if (sheetContext.mounted) setSheetState(() => saving = false);
      }
    }

    Widget textRow(
      IconData icon,
      String label,
      TextEditingController controller, {
      String? hint,
      bool number = false,
      TextInputType? keyboardType,
    }) {
      return AdminFieldRow(
        icon: icon,
        label: label,
        child: TextField(
          controller: controller,
          enabled: !saving,
          keyboardType: number ? TextInputType.number : keyboardType,
          inputFormatters: number
              ? [FilteringTextInputFormatter.digitsOnly]
              : null,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          decoration: adminInlineInputDecoration(hint: hint),
        ),
      );
    }

    Widget dateRow(
      IconData icon,
      String label,
      TextEditingController controller,
      VoidCallback onTap,
    ) {
      return AdminSelectRow(
        icon: icon,
        label: label,
        value: controller.text,
        placeholder: 'Tarih seçin',
        onTap: saving ? null : onTap,
      );
    }

    Widget switchRow(
      IconData icon,
      String label,
      String hint,
      bool value,
      ValueChanged<bool> onChanged,
    ) {
      return AdminFieldRow(
        icon: icon,
        label: label,
        onTap: saving ? null : () => onChanged(!value),
        trailing: Switch(value: value, onChanged: saving ? null : onChanged),
        child: Text(
          hint,
          style: const TextStyle(color: kAdminMuted, fontSize: 13),
        ),
      );
    }

    await _showAdminSheet<void>(
      context: context,
      builder: (sheetContext, setSheetState) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              icon: Icons.calendar_month_outlined,
              title: isEdit ? 'Sezon Düzenle' : 'Sezon Ekle',
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AdminFormTabs(
                labels: const ['Genel', 'Maç', 'Gruplar', 'Medya'],
                selected: tab,
                onChanged: saving ? null : (i) => setSheetState(() => tab = i),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    if (tab == 0)
                      AdminFormSection(
                        title: 'Genel',
                        child: AdminFieldGroup(
                          children: [
                            // Sezon adı başlangıç yılından otomatik gelir.
                            textRow(
                              Icons.short_text_rounded,
                              'Kategori Adı',
                              subtitleController,
                              hint: 'Örn. +40 Yaş Kategorisi (isteğe bağlı)',
                            ),
                            textRow(
                              Icons.flag_outlined,
                              'Ülke',
                              countryController,
                              hint: 'Türkiye',
                            ),
                          ],
                        ),
                      ),
                    if (tab == 0)
                      AdminFormSection(
                        title: 'Tarihler',
                        child: AdminFieldGroup(
                          children: [
                            dateRow(
                              Icons.play_circle_outline_rounded,
                              'Sezon Başlangıcı',
                              startDateController,
                              () => pickDate(
                                setSheetState: setSheetState,
                                isStart: true,
                              ),
                            ),
                            dateRow(
                              Icons.flag_circle_outlined,
                              'Sezon Bitişi',
                              endDateController,
                              () => pickDate(
                                setSheetState: setSheetState,
                                isStart: false,
                              ),
                            ),
                            if (showTransfer) ...[
                              dateRow(
                                Icons.swap_horiz_rounded,
                                'Transfer Başlangıcı',
                                transferStartController,
                                () => pickTransferDate(
                                  setSheetState: setSheetState,
                                  isStart: true,
                                ),
                              ),
                              dateRow(
                                Icons.event_busy_outlined,
                                'Transfer Bitişi',
                                transferEndController,
                                () => pickTransferDate(
                                  setSheetState: setSheetState,
                                  isStart: false,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (tab == 0 && isAdmin)
                      AdminFormSection(
                        title: 'Sezon Ücreti',
                        child: AdminFieldGroup(
                          children: [
                            textRow(
                              Icons.payments_outlined,
                              'Maç Başı Ücret (TL)',
                              feeController,
                              hint: 'Boş = ücretsiz',
                              number: true,
                            ),
                          ],
                        ),
                      ),
                    if (tab == 1)
                      AdminFormSection(
                        title: 'Maç ve Kadro',
                        child: AdminFieldGroup(
                          children: [
                            if (basket)
                              AdminFieldRow(
                                icon: Icons.sports_basketball_outlined,
                                label: 'Basketbol Kuralları',
                                onTap: isEdit
                                    ? () => BasketRulesScreen.open(
                                        context,
                                        season.id,
                                      )
                                    : null,
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                  color: kAdminMuted,
                                ),
                                child: Text(
                                  isEdit
                                      ? 'Çeyrek, faul, puan ve eşitlik kuralı'
                                      : 'Sezon kaydedildikten sonra düzenlenir',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            if (!basket)
                              textRow(
                                Icons.groups_outlined,
                                'İlk 11 Oyuncu Sayısı',
                                startingPlayerCountController,
                                number: true,
                              ),
                            textRow(
                              Icons.event_seat_outlined,
                              'Yedek Oyuncu Sayısı',
                              subPlayerCountController,
                              number: true,
                            ),
                            if (!basket)
                              textRow(
                                Icons.timer_outlined,
                                'Devre Süresi (dk)',
                                matchPeriodDurationController,
                                number: true,
                              ),
                            if (!basket)
                              textRow(
                                Icons.swap_vert_rounded,
                                'Oyuncu Değişikliği Sınırı',
                                numberOfPlayerChangesController,
                                number: true,
                              ),
                            if (!basket)
                              switchRow(
                                Icons.sync_alt_rounded,
                                'Tekrar Oyuna Giriş',
                                rollingSubs
                                    ? 'Oyundan çıkan oyuncu yeniden girebilir '
                                          '(halısaha)'
                                    : 'Kapalı: çıkan oyuncu yedeklerde '
                                          'seçilemez',
                                rollingSubs,
                                (v) => setSheetState(() => rollingSubs = v),
                              ),
                            if (!basket)
                              switchRow(
                                Icons.more_time_rounded,
                                'Gol Dakikası',
                                trackGoalMinutes
                                    ? 'Gol ve kart dakikaları yazılır'
                                    : 'Dakika bilgisi tutulmaz...',
                                trackGoalMinutes,
                                (v) =>
                                    setSheetState(() => trackGoalMinutes = v),
                              ),
                            if (!basket)
                              switchRow(
                                Icons.star_outline_rounded,
                                'Maçın Adamı',
                                motmTracked
                                    ? 'Maçın adamı seçilir, istatistiklerde '
                                          'görünür'
                                    : 'Tutulmaz: istatistik ekranlarında '
                                          'gösterilmez',
                                motmTracked,
                                (v) => setSheetState(() => motmTracked = v),
                              ),
                            if (bulkOn &&
                                RefereeService.enabledFor(
                                  AppSession.of(context).value,
                                ))
                              switchRow(
                                Icons.sports_outlined,
                                'Hakem Bilgisi',
                                refereesTracked
                                    ? 'Maçlara hakem atanır, atanmayınca '
                                          'uyarı çıkar'
                                    : 'Hakem tutulmaz: uyarı ve Hakem Ata '
                                          'gizlenir',
                                refereesTracked,
                                (v) => setSheetState(() => refereesTracked = v),
                              ),
                            if (refereesTracked &&
                                RefereeService.enabledFor(
                                  AppSession.of(context).value,
                                ))
                              switchRow(
                                Icons.flag_outlined,
                                'Yan Hakem',
                                assistantReferees
                                    ? 'Orta hakem + 2 yardımcı hakem seçilir'
                                    : 'Tek hakem: yalnız orta hakem seçilir',
                                assistantReferees,
                                (v) =>
                                    setSheetState(() => assistantReferees = v),
                              ),
                            if (bulkOn)
                              switchRow(
                                Icons.stadium_outlined,
                                'Tüm Maçlar Aynı Sahada',
                                samePitch
                                    ? 'Saha her maça kendiliğinden yazılır'
                                    : 'Her maçın sahası ayrı seçilir',
                                samePitch,
                                (v) => setSheetState(() => samePitch = v),
                              ),
                            if (bulkOn && samePitch)
                              ValueListenableBuilder<Map<String, String>>(
                                valueListenable: pitchNames,
                                builder: (_, names, _) => AdminSelectRow(
                                  icon: Icons.place_outlined,
                                  label: 'Ortak Saha',
                                  value: pitchId == null
                                      ? ''
                                      : (names[pitchId] ?? ''),
                                  placeholder: 'Saha seçin',
                                  onTap: saving
                                      ? null
                                      : () async {
                                          final v =
                                              await showAdminOptionPicker<
                                                String
                                              >(
                                                context: context,
                                                title: 'Ortak Saha',
                                                items: names.keys.toList(),
                                                selected: pitchId,
                                                labelBuilder: (k) =>
                                                    names[k] ?? '',
                                              );
                                          if (v != null) {
                                            setSheetState(() => pitchId = v);
                                          }
                                        },
                                ),
                              ),
                            if (showIdentity)
                              AdminSelectRow(
                                icon: Icons.verified_outlined,
                                label: 'Kadroya Kimler Yazılabilir',
                                value: switch (verifiedIdMode) {
                                  'chip' => 'Yalnız Kimlik Çip Onaylı',
                                  'chip_ibraz' => 'Kimlik Çip + İbraz Onaylı',
                                  _ => 'Hepsi',
                                },
                                placeholder: 'Hepsi',
                                onTap: () async {
                                  final v = await showAdminOptionPicker<String>(
                                    context: context,
                                    title: 'Kadroya Kimler Yazılabilir',
                                    items: const ['chip', 'chip_ibraz', 'any'],
                                    selected: verifiedIdMode,
                                    labelBuilder: (k) => switch (k) {
                                      'chip' => 'Yalnız Kimlik Çip Onaylı',
                                      'chip_ibraz' =>
                                        'Kimlik Çip + İbraz Onaylı',
                                      _ => 'Hepsi (onaysız da yazılabilir)',
                                    },
                                  );
                                  if (v != null) {
                                    setSheetState(() => verifiedIdMode = v);
                                  }
                                },
                              ),
                            if (showIdentity && verifiedIdMode != 'any')
                              AdminSelectRow(
                                icon: Icons.how_to_reg_outlined,
                                label: 'Kadroya Eklemede Kimlik',
                                value: switch (verifiedIdRoster) {
                                  'warn' => 'Uyar',
                                  'block' => 'Onaysız eklenemez',
                                  _ => 'Kapalı',
                                },
                                placeholder: 'Kapalı',
                                onTap: () async {
                                  final v = await showAdminOptionPicker<String>(
                                    context: context,
                                    title: 'Kadroya Eklemede Kimlik',
                                    items: const ['off', 'warn', 'block'],
                                    selected: verifiedIdRoster,
                                    labelBuilder: (k) => switch (k) {
                                      'warn' =>
                                        'Uyar (onaysız oyuncu eklenebilir)',
                                      'block' =>
                                        'Onaysız oyuncu kadroya eklenemez',
                                      _ =>
                                        'Kapalı (kimlik yalnız esamede aranır)',
                                    },
                                  );
                                  if (v != null) {
                                    setSheetState(() => verifiedIdRoster = v);
                                  }
                                },
                              ),
                            switchRow(
                              Icons.sports_handball_rounded,
                              'Kaleci İstisnası',
                              goalkeeperAddAnytime
                                  ? 'Lig başladıktan sonra transfer dönemi '
                                        'dışında da kaleci eklenebilir'
                                  : 'Kapalı: kaleci de transfer dönemine bağlı',
                              goalkeeperAddAnytime,
                              (v) =>
                                  setSheetState(() => goalkeeperAddAnytime = v),
                            ),
                          ],
                        ),
                      ),
                    if (tab == 2)
                      AdminFormSection(
                        title: 'Gruplar',
                        child: AdminFieldGroup(
                          children: [
                            textRow(
                              Icons.shield_outlined,
                              'Toplam Takım Sayısı',
                              teamsPerGroupController,
                              number: true,
                            ),
                            textRow(
                              Icons.grid_view_rounded,
                              'Grup Sayısı',
                              numberOfGroupsController,
                              number: true,
                            ),
                            switchRow(
                              Icons.sync_alt_rounded,
                              'Rövanşlı',
                              isDoubleRound
                                  ? 'Her eşleşme iki maç (rövanşlı)'
                                  : 'Her eşleşme tek maç',
                              isDoubleRound,
                              (v) => setSheetState(() => isDoubleRound = v),
                            ),
                            // Puan durumu eşitlik kuralı: özel seçilmemişse
                            // Rövanşlı ayarından gelir. Yeni sezonda kayıttan
                            // sonra ayarlanır.
                            ValueListenableBuilder(
                              valueListenable: StandingsRules.map,
                              builder: (context, _, _) {
                                final sid = season?.id;
                                final custom =
                                    sid != null && StandingsRules.isCustom(sid);
                                final rule = custom
                                    ? StandingsRules.of(sid)
                                    : StandingsRules.defaultFor(isDoubleRound);
                                return AdminFieldRow(
                                  icon: Icons.sort_rounded,
                                  label: 'Puan Durumu Sıralaması',
                                  enabled: sid != null && !saving,
                                  onTap: sid == null
                                      ? null
                                      : () => showStandingsRuleDialog(
                                          context,
                                          seasonId: sid,
                                          doubleRound: isDoubleRound,
                                        ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.white38,
                                  ),
                                  child: Text(
                                    sid == null
                                        ? 'Sezon kaydedilince ayarlanır'
                                        : 'Eşitlikte: '
                                              '${StandingsRules.summary(rule)}'
                                              '${custom ? ' (özel)' : ''}',
                                    style: const TextStyle(
                                      color: kAdminMuted,
                                      fontSize: 13,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    if (tab == 3)
                      AdminFormSection(
                        title: 'Medya',
                        child: AdminFieldGroup(
                          children: [
                            switchRow(
                              Icons.live_tv_rounded,
                              'Canlı Yayın',
                              liveStreamEnabled
                                  ? 'Maçlar yayınlanır: yayın linki istenir'
                                  : 'Yayın yok: yayın linki, gol kesiti ve önemli anlar kapalı',
                              liveStreamEnabled,
                              (v) => setSheetState(() => liveStreamEnabled = v),
                            ),
                            switchRow(
                              Icons.mic_external_on_outlined,
                              'Yayıncı',
                              broadcasterEnabled
                                  ? 'Maçlara yayıncı atanır'
                                  : 'Yayıncı yok: panelde gösterilmez',
                              broadcasterEnabled,
                              (v) =>
                                  setSheetState(() => broadcasterEnabled = v),
                            ),
                            switchRow(
                              Icons.photo_camera_outlined,
                              'Fotoğrafçı',
                              photographerEnabled
                                  ? 'Maçlara fotoğrafçı atanır'
                                  : 'Fotoğrafçı yok: panelde gösterilmez',
                              photographerEnabled,
                              (v) =>
                                  setSheetState(() => photographerEnabled = v),
                            ),
                          ],
                        ),
                      ),
                    if (canEditAgeRules && tab == 2)
                      AdminFormSection(
                        title: 'Lig Formatı',
                        child: AdminFieldGroup(
                          children: [
                            AdminFieldRow(
                              icon: Icons.emoji_events_outlined,
                              label:
                                  'Play-off kupaları ve puan tablosu bölgeleri',
                              onTap: () async {
                                final ok = await openLeagueFormatScreen(
                                  context,
                                  season.id,
                                );
                                if (ok) {
                                  setSheetState(() => formatSaved = true);
                                }
                              },
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: kAdminMuted,
                              ),
                              child: Text(
                                formatSaved
                                    ? 'Kaydedildi ✓'
                                    : 'Formatı düzenle',
                                style: TextStyle(
                                  color: formatSaved
                                      ? kAdminAccent
                                      : Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (canEditAgeRules && tab == 1)
                      AdminFormSection(
                        title: 'Yaş ve Kontenjan',
                        child: AdminFieldGroup(
                          children: [
                            AdminFieldRow(
                              icon: Icons.rule_rounded,
                              label: 'Yaş sınırı (U19, 40+ …) ve kontenjanlar',
                              onTap: () =>
                                  showAgeRulesDialog(context, season.id),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: kAdminMuted,
                              ),
                              child: const Text(
                                'Kuralları düzenle',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (tab == 0)
                      AdminFormSection(
                        title: 'Durum',
                        child: AdminFieldGroup(
                          children: [
                            switchRow(
                              Icons.check_circle_outline_rounded,
                              'Aktif',
                              'Sezon uygulamada görünür',
                              isActive,
                              (v) => setSheetState(() => isActive = v),
                            ),
                            switchRow(
                              Icons.star_outline_rounded,
                              'Varsayılan',
                              'Turnuva açılınca bu sezon seçilir',
                              isDefault,
                              (v) => setSheetState(() => isDefault = v),
                            ),
                          ],
                        ),
                      ),
                    // Futbolcu puanlama (yeni özellik: admin ve kurucu başkan).
                    if (tab == 0 &&
                        isEdit &&
                        !basket &&
                        matchInsightsVisible(context))
                      AdminFormSection(
                        title: 'Futbolcu Puanlama',
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: const Icon(
                            Icons.star_half_rounded,
                            color: Colors.white70,
                          ),
                          title: const Text(
                            'Puanlama kuralları',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: const Text(
                            'Maç kadrosunda futbolcu puanı, kurallar ve '
                            'Olay ekle puanları',
                            style: TextStyle(color: Colors.white60),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white60,
                          ),
                          onTap: () => RatingSettingsScreen.open(
                            context,
                            season.id,
                            season.name,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SaveButton(
              label: isEdit ? 'GÜNCELLE' : 'KAYDET',
              saving: saving,
              onPressed: () => submit(sheetContext, setSheetState),
            ),
            // Sezon silme (gizleme) yalnız admin'de.
            if (isEdit && isAdmin)
              _DeleteButton(
                label: 'SEZONU SİL',
                onPressed: saving
                    ? null
                    : () => _deleteSeason(sheetContext, season),
              ),
          ],
        );
      },
    );

    _disposeControllersLater([
      feeController,
      subtitleController,
      startDateController,
      endDateController,
      startingPlayerCountController,
      subPlayerCountController,
      cityController,
      countryController,
      transferStartController,
      transferEndController,
      teamsPerGroupController,
      numberOfGroupsController,
      instagramController,
      youtubeController,
      matchPeriodDurationController,
      numberOfPlayerChangesController,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    // Kurucu/admin tüm sezonları yönetir; bölge sorumlusu yalnızca kendi
    // bölgesinin sezonunu görür, sezon ekleyip düzenleyemez.
    final session = AppSession.of(context).value;
    final full = session.canManageLeague(leagueId);
    // Sezon ekleme yalnızca admin'de.
    final canAdd = session.isAdmin;
    final regionSeasons = {for (final r in session.ownedRegions) r.seasonId};
    return _AdminPageScaffold(
      title: leagueName.trim().isEmpty ? 'Sezonlar' : leagueName,
      leagueId: leagueId,
      leagueName: leagueName,
      leagueLogoUrl: leagueLogoUrl,
      body: StreamBuilder<List<Season>>(
        stream: _watchSeasons(),
        builder: (_, snapshot) {
          if (snapshot.hasError) {
            return _EmptyText('Hata: ${snapshot.error}');
          }
          if (!snapshot.hasData) {
            return Center(child: CircularProgressIndicator(color: _accent));
          }
          final seasons = [
            for (final s in snapshot.data ?? const <Season>[])
              if (full || regionSeasons.contains(s.id)) s,
          ];
          if (seasons.isEmpty) {
            return const _EmptyText('Sezon bulunamadı.');
          }

          return ListView.builder(
            padding: const EdgeInsets.only(bottom: kAppListBottomPad),
            itemCount: seasons.length + (canAdd ? 1 : 0),
            itemBuilder: (_, index) {
              if (index == seasons.length) {
                return _listPad(
                  _AddButton(
                    label: 'Yeni Sezon Ekle',
                    onTap: () => _openSeasonSheet(context),
                  ),
                );
              }
              final s = seasons[index];
              return _SeasonCard(
                season: s,
                onEdit: full
                    ? () => _openSeasonSheet(context, season: s)
                    : null,
                onTap: (hasRegions) {
                  // Bölgeli sezon: önce Bölgeler; bölgesiz: doğrudan Gruplar.
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(
                        name: 'SeasonRegionsScreen',
                      ),
                      builder: (_) => hasRegions || !full
                          ? SeasonRegionsScreen(
                              leagueId: leagueId,
                              seasonId: s.id,
                              seasonName: s.name,
                            )
                          : SeasonGroupsScreen(
                              leagueId: leagueId,
                              seasonId: s.id,
                              seasonName: s.name,
                            ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

/// Takım seçicide gösterilen satır: tüm takımlar + bu sezondaki grup bilgisi.
class _TeamOption {
  const _TeamOption({
    required this.id,
    required this.name,
    required this.logoUrl,
    this.groupId,
    this.groupName,
  });

  final String id;
  final String name;
  final String logoUrl;
  final String? groupId;
  final String? groupName;
}

class SeasonGroupsScreen extends StatefulWidget {
  const SeasonGroupsScreen({
    super.key,
    required this.leagueId,
    required this.seasonId,
    required this.seasonName,
    this.regionId,
    this.regionName,
  });

  final String leagueId;
  final String seasonId;
  final String seasonName;

  /// Bölge modu: yalnızca bu bölgenin grupları ('' = bölgesiz gruplar).
  /// null: sezonun bölgesi yok, tüm gruplar.
  final String? regionId;
  final String? regionName;

  @override
  State<SeasonGroupsScreen> createState() => _SeasonGroupsScreenState();
}

class _SeasonGroupsScreenState extends State<SeasonGroupsScreen> {
  final ILeagueService _leagueService = ServiceLocator.leagueService;

  SupabaseClient get _sb => Supabase.instance.client;

  StreamSubscription<List<GroupModel>>? _groupsSub;
  List<GroupModel>? _groups;
  Object? _groupsError;
  Map<String, int> _teamCountByGroupId = const <String, int>{};
  _SeasonOverview? _overview;
  bool _busy = false;

  /// Sezonun bölgeleri (Turnuva > Sezon > Bölge > Grup).
  List<_Region> _regions = const <_Region>[];

  /// Sezon formundaki "Toplam Takım Sayısı" (0: sınır yok) ve sezonda bir
  /// gruba atanmış takımlar; takım seçicide x/8 sınırı için
  /// [_loadTeamOptions] doldurur.
  int _teamLimit = 0;
  Map<String, String> _assignedGroupByTeam = const <String, String>{};

  Future<void> _loadRegions() async {
    try {
      final rows = await _sb
          .from('season_regions')
          .select('id, name, city, sort_order')
          .eq('season_id', widget.seasonId)
          .order('sort_order', ascending: true)
          .order('name', ascending: true);
      if (!mounted) return;
      setState(() {
        _regions = [
          for (final r in rows)
            _Region(
              id: (r['id'] ?? '').toString(),
              name: (r['name'] ?? '').toString(),
            ),
        ];
      });
    } catch (e) {
      debugPrint('Bölgeler okunamadı: $e');
    }
  }

  String? _regionName(String? id) {
    for (final r in _regions) {
      if (r.id == id) return r.name;
    }
    return null;
  }

  /// Bölge seçimi (grup formunda). Döner: seçilen bölge id'si; '' = bölgesiz;
  /// null = vazgeçildi.
  Future<String?> _pickRegion(String? current) {
    return _showAdminSheet<String>(
      context: context,
      compact: true,
      builder: (sheetContext, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetHeader(icon: Icons.map_outlined, title: 'Bölge Seç'),
          for (final r in [
            ..._regions,
            const _Region(id: '', name: 'Bölgesiz'),
          ])
            ListTile(
              title: Text(r.name, style: const TextStyle(color: Colors.white)),
              trailing: (current ?? '') == r.id
                  ? Icon(Icons.check_rounded, color: _accent)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop(r.id),
            ),
        ],
      ),
    );
  }

  /// Bölge modunda grup ekranının sağ üstündeki "Sorumlular".
  Future<void> _openRegionOwners() async {
    final id = widget.regionId;
    if (id == null || id.isEmpty) return;
    await _showRegionOwnersSheet(
      context,
      _Region(id: id, name: widget.regionName ?? ''),
    );
  }

  /// Bölgesiz sezonda ilk bölgeyi ekler ve Bölgeler ekranına geçer.
  Future<void> _splitIntoRegions() async {
    final added = await _addRegion(
      context,
      seasonId: widget.seasonId,
      existing: _regions,
    );
    if (!added || !mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'SeasonRegionsScreen'),
        builder: (_) => SeasonRegionsScreen(
          leagueId: widget.leagueId,
          seasonId: widget.seasonId,
          seasonName: widget.seasonName,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Stream'ler build içinde değil burada bir kez dinlenir; aksi halde her
    // rebuild'de yeni realtime aboneliği açılıyordu.
    _groupsSub =
        resilientStream(
          () => _leagueService.watchGroups(widget.seasonId),
        ).listen(
          (groups) {
            if (!mounted) return;
            setState(() {
              _groups = groups;
              _groupsError = null;
            });
          },
          onError: (Object e) {
            if (!mounted) return;
            setState(() => _groupsError = e);
          },
        );
    _refreshTeamCounts();
    _loadRegions();
  }

  @override
  void dispose() {
    _groupsSub?.cancel();
    super.dispose();
  }

  /// Grup başına takım sayısını `season_teams` tablosundan doğrudan çeker.
  /// Realtime'a güvenilmez; her kayıttan sonra çağrılır.
  Future<void> _refreshTeamCounts() async {
    final sid = widget.seasonId.trim();
    if (sid.isEmpty) {
      return;
    }
    try {
      final rows = await _sb
          .from('season_teams')
          .select('group_id')
          .eq('season_id', sid);
      final counts = <String, int>{};
      for (final any in rows) {
        final gid = ((any as Map)['group_id'] ?? '').toString().trim();
        if (gid.isEmpty) continue;
        counts[gid] = (counts[gid] ?? 0) + 1;
      }
      if (!mounted) return;
      setState(() => _teamCountByGroupId = counts);
      // Kart özetleri (maçlar, lider, avatarlar); hata olursa kartlar sade kalır.
      _loadSeasonOverview(sid).then((o) {
        if (mounted) setState(() => _overview = o);
      }, onError: (_) {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Takım sayıları alınamadı: $e')));
    }
  }

  String _formatGroupName(String? input) {
    final raw = (input ?? '').trim();
    if (raw.isEmpty) return '';
    var cleaned = raw.replaceAll(
      RegExp(r'\bgrub(?:u)?\b|\bgrup(?:u)?\b', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return '';
    return '$cleaned Grubu';
  }

  /// Seçici için takımları getirir: admin tümünü; kurucu / bölge sorumlusu
  /// bu turnuvada yer almış ve henüz hiçbir sezona bağlanmamış takımları
  /// (başka turnuvaların takımları listelenmez; bkz. list_linkable_teams).
  Future<List<_TeamOption>?> _loadTeamOptions() async {
    setState(() => _busy = true);
    try {
      final teamsRes =
          await _sb.rpc(
                'list_linkable_teams',
                params: {'p_season_id': widget.seasonId.trim()},
              )
              as List;
      final linksRes = await _sb
          .from('season_teams')
          .select('team_id, group_id')
          .eq('season_id', widget.seasonId.trim());
      final seasonRow = await _sb
          .from('seasons')
          .select('teams_per_group')
          .eq('id', widget.seasonId.trim())
          .maybeSingle();
      _teamLimit =
          int.tryParse((seasonRow?['teams_per_group'] ?? '').toString()) ?? 0;

      final groupNameById = <String, String>{
        for (final g in _groups ?? const <GroupModel>[]) g.id: g.name,
      };
      final groupIdByTeam = <String, String>{};
      for (final any in linksRes) {
        final row = Map<String, dynamic>.from(any as Map);
        final tid = (row['team_id'] ?? '').toString().trim();
        final gid = (row['group_id'] ?? '').toString().trim();
        if (tid.isNotEmpty && gid.isNotEmpty) groupIdByTeam[tid] = gid;
      }
      _assignedGroupByTeam = groupIdByTeam;

      final options = <_TeamOption>[];
      for (final any in teamsRes) {
        final t = Team.fromMap(Map<String, dynamic>.from(any as Map));
        if (t.id.trim().isEmpty) continue;
        final gid = groupIdByTeam[t.id];
        options.add(
          _TeamOption(
            id: t.id,
            name: t.name.trim().isEmpty ? t.id : t.name.trim(),
            logoUrl: t.logoUrl,
            groupId: gid,
            groupName: gid == null ? null : groupNameById[gid],
          ),
        );
      }
      return options;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Takımlar yüklenemedi: $e')));
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Takımları bu sezonun ilgili grubuna bağlar / gruptan çıkarır.
  /// Gruptan çıkarılan takım sezondan da çıkar (season_teams satırı silinir);
  /// sezonda kadrosu ya da maçı olan takım çıkarılamaz, hiçbir değişiklik
  /// yapılmadan hata verilir. Hatalar yutulmaz; çağıran tarafa iletilir.
  /// `season_teams` tablosunda group_name kolonu yok; grup adı `groups`
  /// tablosundan group_id ile okunur.
  Future<void> _assignTeamsToGroup({
    required String groupId,
    required Set<String> add,
    required Set<String> remove,
  }) async {
    final sid = widget.seasonId.trim();
    if (remove.isNotEmpty) {
      final ids = remove.toList();
      final (rosterRows, homeRows, awayRows) = await (
        _sb
            .from('season_team_players')
            .select('team_id')
            .eq('season_id', sid)
            .inFilter('team_id', ids),
        _sb
            .from('matches')
            .select('home_team_id')
            .eq('season_id', sid)
            .isFilter('deleted_at', null)
            .inFilter('home_team_id', ids),
        _sb
            .from('matches')
            .select('away_team_id')
            .eq('season_id', sid)
            .isFilter('deleted_at', null)
            .inFilter('away_team_id', ids),
      ).wait;
      final blocked = <String>{
        for (final r in rosterRows) '${r['team_id']}',
        for (final r in homeRows) '${r['home_team_id']}',
        for (final r in awayRows) '${r['away_team_id']}',
      };
      if (blocked.isNotEmpty) {
        final names = await _sb
            .from('teams')
            .select('name')
            .inFilter('id', blocked.toList());
        throw Exception(
          'Bu sezonda kadrosu ya da maçı olan takım gruptan çıkarılamaz: '
          '${names.map((r) => r['name']).join(', ')}',
        );
      }
    }
    for (final teamId in add) {
      final updated = await _sb
          .from('season_teams')
          .update({'group_id': groupId})
          .eq('season_id', sid)
          .eq('team_id', teamId)
          .select('id');
      if (updated.isEmpty) {
        await _sb.from('season_teams').insert({
          'season_id': sid,
          'team_id': teamId,
          'group_id': groupId,
        });
      }
    }
    if (remove.isNotEmpty) {
      // Grupsuz satır bırakılmaz: takım sezonda kalmış sayılırdı.
      await _sb
          .from('season_teams')
          .delete()
          .eq('season_id', sid)
          .eq('group_id', groupId)
          .inFilter('team_id', remove.toList());
    }
  }

  Future<Set<String>?> _pickTeams({
    required List<_TeamOption> options,
    required Set<String> initial,
    String? currentGroupId,
  }) async {
    // Seçim ve arama durumu builder dışında tutulur; klavye açılınca sheet
    // yeniden build edildiğinde seçimler sıfırlanmaz.
    final working = <String>{...initial};
    final qController = TextEditingController();
    // Sezonun takım sınırı tüm gruplar için: başka gruplardaki takımlar da
    // sayılır (buraya seçilen başka grup takımı taşınır, iki kez sayılmaz).
    final limit = _teamLimit;
    final elsewhere = {
      for (final e in _assignedGroupByTeam.entries)
        if (e.value != currentGroupId && !initial.contains(e.key)) e.key,
    };
    int seasonCount() => elsewhere.difference(working).length + working.length;

    final picked = await _showAdminSheet<Set<String>>(
      context: context,
      builder: (sheetContext, setPickerState) {
        final q = _norm(qController.text);
        final filtered = options.where((t) {
          if (q.isEmpty) return true;
          return _norm(t.name).contains(q);
        }).toList();
        final count = seasonCount();
        final full = limit > 0 && count >= limit;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SheetHeader(
              icon: Icons.playlist_add_check_outlined,
              title: 'Takım Seç',
              subtitle: limit > 0
                  ? '$count/$limit takım seçildi'
                  : '${working.length} takım seçildi',
            ),
            if (full)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  'Sezonun takım sayısı doldu. Başka takım seçmek için '
                  'önce bir takımın işaretini kaldırın.',
                  style: TextStyle(color: _amber, fontSize: 12.5),
                ),
              ),
            TextField(
              controller: qController,
              decoration: const InputDecoration(
                labelText: 'Takım Ara',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setPickerState(() {}),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: filtered.isEmpty
                  ? _EmptyText(
                      options.isEmpty
                          ? 'Kayıtlı takım yok. Önce Takım Yönetimi’nden takım ekleyin.'
                          : 'Takım bulunamadı.',
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final t = filtered[index];
                        final inOtherGroup =
                            (t.groupId ?? '').isNotEmpty &&
                            t.groupId != currentGroupId;
                        final selected = working.contains(t.id);
                        // Sınır doluyken yalnızca seçili olanlar (işaret
                        // kaldırmak için) ve zaten sayılan başka grup
                        // takımları (taşıma sayıyı artırmaz) seçilebilir.
                        final enabled =
                            selected || !full || elsewhere.contains(t.id);
                        return CheckboxListTile(
                          value: selected,
                          activeColor: _accent,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          onChanged: !enabled
                              ? null
                              : (val) {
                                  setPickerState(() {
                                    if (val == true) {
                                      working.add(t.id);
                                    } else {
                                      working.remove(t.id);
                                    }
                                  });
                                },
                          title: Text(
                            t.name,
                            style: TextStyle(
                              color: enabled ? Colors.white : Colors.white38,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: inOtherGroup
                              ? Text(
                                  '${_formatGroupName(t.groupName).isEmpty ? 'Başka bir grupta' : _formatGroupName(t.groupName)} • seçilirse taşınır',
                                  style: const TextStyle(
                                    color: Color(0xFFF59E0B),
                                    fontSize: 12,
                                  ),
                                )
                              : null,
                          secondary: WebSafeImage(
                            url: t.logoUrl,
                            width: 32,
                            height: 32,
                            borderRadius: BorderRadius.circular(8),
                            fallbackIconSize: 16,
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 10),
            _SaveButton(
              label: 'SEÇİMİ ONAYLA',
              onPressed: () =>
                  Navigator.of(sheetContext).pop(<String>{...working}),
            ),
          ],
        );
      },
    );

    _disposeControllersLater([qController]);
    return picked;
  }

  Future<void> _openAddGroupSheet() async {
    final messenger = ScaffoldMessenger.of(context);
    final nameController = TextEditingController();
    final selectedTeamIds = <String>{};
    List<_TeamOption>? options;
    var saving = false;
    final regionId = (widget.regionId ?? '').isEmpty ? null : widget.regionId;

    Future<void> openTeamPicker(StateSetter setSheetState) async {
      options ??= await _loadTeamOptions();
      final opts = options;
      if (opts == null || !mounted) return;
      final picked = await _pickTeams(options: opts, initial: selectedTeamIds);
      if (picked == null) return;
      setSheetState(() {
        selectedTeamIds
          ..clear()
          ..addAll(picked);
      });
    }

    Future<void> submit(
      BuildContext sheetContext,
      StateSetter setSheetState,
    ) async {
      final name = nameController.text.trim();
      if (name.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Grup adı zorunludur.')),
        );
        return;
      }
      setSheetState(() => saving = true);
      try {
        final res = await _sb
            .from('groups')
            .insert({
              'season_id': widget.seasonId,
              'name': name,
              'region_id': regionId,
            })
            .select('id')
            .single();
        final groupId = (res['id'] ?? '').toString().trim();
        if (groupId.isEmpty) throw Exception('Grup oluşturulamadı.');

        await _assignTeamsToGroup(
          groupId: groupId,
          add: selectedTeamIds,
          remove: const <String>{},
        );

        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        messenger.showSnackBar(const SnackBar(content: Text('Grup eklendi.')));
        await _refreshTeamCounts();
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
        );
        if (sheetContext.mounted) setSheetState(() => saving = false);
      }
    }

    await _showAdminSheet<void>(
      context: context,
      compact: true,
      builder: (sheetContext, setSheetState) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetHeader(icon: Icons.groups_outlined, title: 'Grup Ekle'),
            AdminFormSection(
              title: 'Grup',
              child: AdminFieldGroup(
                children: [
                  _groupNameRow(nameController, enabled: !saving),
                  AdminSelectRow(
                    icon: Icons.playlist_add_check_outlined,
                    label: 'Takımlar',
                    value: selectedTeamIds.isEmpty
                        ? null
                        : '${selectedTeamIds.length} takım seçildi',
                    placeholder: 'Takım ekle / çıkar',
                    onTap: saving ? null : () => openTeamPicker(setSheetState),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            _SaveButton(
              label: 'KAYDET',
              saving: saving,
              onPressed: () => submit(sheetContext, setSheetState),
            ),
          ],
        );
      },
    );

    _disposeControllersLater([nameController]);
  }

  /// Grup adı satırı (en fazla 40 karakter).
  Widget _groupNameRow(TextEditingController c, {required bool enabled}) {
    return AdminFieldRow(
      icon: Icons.label_outline_rounded,
      label: 'Grup Adı',
      child: TextField(
        controller: c,
        enabled: enabled,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        decoration: adminInlineInputDecoration(
          hint: 'Örn. Avrupa Yakası',
        ).copyWith(counterText: ''),
      ),
    );
  }

  Future<void> _openEditGroupSheet(GroupModel g) async {
    final messenger = ScaffoldMessenger.of(context);
    // Grup adını yalnızca admin değiştirir.
    final isAdmin = AppSession.of(context).value.isAdmin;
    final controller = TextEditingController(text: g.name.trim());
    var saving = false;
    var regionId = g.regionId;

    Future<void> submit(
      BuildContext sheetContext,
      StateSetter setSheetState,
    ) async {
      final next = controller.text.trim();
      if (next.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Grup adı zorunludur.')),
        );
        return;
      }
      setSheetState(() => saving = true);
      try {
        // Grup adı yalnızca `groups` tablosunda tutulur; takımlar gruba
        // `season_teams.group_id` ile bağlı olduğundan ek güncelleme gerekmez.
        await _sb
            .from('groups')
            .update({if (isAdmin) 'name': next, 'region_id': regionId})
            .eq('id', g.id);

        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        messenger.showSnackBar(const SnackBar(content: Text('Güncellendi.')));
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
        );
        if (sheetContext.mounted) setSheetState(() => saving = false);
      }
    }

    await _showAdminSheet<void>(
      context: context,
      compact: true,
      builder: (sheetContext, setSheetState) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetHeader(
              icon: Icons.edit_outlined,
              title: 'Grup Düzenle',
            ),
            AdminFormSection(
              title: 'Grup',
              child: AdminFieldGroup(
                children: [
                  _groupNameRow(controller, enabled: !saving && isAdmin),
                  if (_regions.isNotEmpty &&
                      AppSession.of(
                        context,
                      ).value.canManageLeague(widget.leagueId))
                    AdminSelectRow(
                      icon: Icons.map_outlined,
                      label: 'Bölge',
                      value: _regionName(regionId),
                      placeholder: 'Bölgesiz',
                      onTap: saving
                          ? null
                          : () async {
                              final r = await _pickRegion(regionId);
                              if (r == null) return;
                              setSheetState(
                                () => regionId = r.isEmpty ? null : r,
                              );
                            },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            _SaveButton(
              label: 'KAYDET',
              saving: saving,
              onPressed: () => submit(sheetContext, setSheetState),
            ),
            _DeleteButton(
              label: 'GRUBU SİL',
              onPressed: saving ? null : () => _deleteGroup(sheetContext, g),
            ),
          ],
        );
      },
    );

    _disposeControllersLater([controller]);
  }

  /// Grup silinmez, gizlenir; grubun maçları da listelerden kalkar.
  /// Takımların satırları gizlenen gruba bağlı kalır (geri alınabilsin diye);
  /// yönetim listeleri gizlenen gruptaki kayıtları saymaz.
  Future<void> _deleteGroup(BuildContext sheetContext, GroupModel g) async {
    final messenger = ScaffoldMessenger.of(sheetContext);
    final name = _formatGroupName(g.name);
    final ok = await showAdminConfirmDialog(
      context: sheetContext,
      title: 'Grup silinsin mi?',
      message:
          '$name ve bu grubun maçları uygulamadan kaldırılacak. Takımlar '
          'sezonda kalır. Bu işlemi onaylıyor musunuz?',
      confirmLabel: 'GRUBU SİL',
    );
    if (!ok) return;
    try {
      await Supabase.instance.client.rpc(
        'soft_delete_group',
        params: {'p_group_id': g.id},
      );
      announceRowRemoved('groups', g.id);
      if (sheetContext.mounted) Navigator.of(sheetContext).pop();
      messenger.showSnackBar(const SnackBar(content: Text('Grup silindi.')));
      await _refreshTeamCounts();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
      );
    }
  }

  Future<void> _openTeamAssignSheet(GroupModel group) async {
    final messenger = ScaffoldMessenger.of(context);

    final options = await _loadTeamOptions();
    if (options == null || !mounted) return;

    final prev = <String>{
      for (final t in options)
        if (t.groupId == group.id) t.id,
    };
    final picked = await _pickTeams(
      options: options,
      initial: prev,
      currentGroupId: group.id,
    );
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _assignTeamsToGroup(
        groupId: group.id,
        add: picked.difference(prev),
        remove: prev.difference(picked),
      );
      messenger.showSnackBar(const SnackBar(content: Text('Kaydedildi.')));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _refreshTeamCounts();
  }

  Future<void> _openTeams({String? initialGroupName}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamListScreen'),
        builder: (_) => TeamListScreen(
          leagueId: widget.leagueId,
          seasonId: widget.seasonId,
          seasonName: widget.seasonName,
          initialGroupName: initialGroupName,
        ),
      ),
    );
    await _refreshTeamCounts();
  }

  Widget _buildBody() {
    if (_groupsError != null) {
      return _EmptyText('Hata: $_groupsError');
    }
    final loaded = _groups;
    if (loaded == null) {
      return Center(child: CircularProgressIndicator(color: _accent));
    }
    final regionIds = {for (final r in _regions) r.id};
    final rid = widget.regionId;
    final groups = [
      for (final g in loaded)
        if (rid == null ||
            (rid.isEmpty ? !regionIds.contains(g.regionId) : g.regionId == rid))
          g,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Expanded(child: _EmptyText('Grup bulunamadı.')),
            if (_canAddGroup) ...[
              _AddButton(
                label: 'Yeni Grup Ekle',
                onTap: _busy ? null : _openAddGroupSheet,
              ),
              const SizedBox(height: 14),
            ],
            if (rid == null) _SplitRegionsHint(onTap: _splitIntoRegions),
          ],
        ),
      );
    }

    final teamCountByGroupId = _teamCountByGroupId;
    Widget card(GroupModel g) => _GroupCard(
      name: g.name.trim().isEmpty ? g.id : g.name,
      teamCount: teamCountByGroupId[g.id] ?? 0,
      overview: _overview?.group(g.id),
      onEdit: _busy ? null : () => _openEditGroupSheet(g),
      onAssignTeams: _busy ? null : () => _openTeamAssignSheet(g),
      onTap: () => _openTeams(initialGroupName: _formatGroupName(g.name)),
    );
    return RefreshIndicator(
      color: _accent,
      onRefresh: _refreshTeamCounts,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: kAppListBottomPad),
        children: [
          for (final g in groups) card(g),
          if (_canAddGroup)
            _listPad(
              _AddButton(
                label: 'Yeni Grup Ekle',
                onTap: _busy ? null : _openAddGroupSheet,
              ),
            ),
          if (rid == null)
            _listPad(_SplitRegionsHint(onTap: _splitIntoRegions)),
        ],
      ),
    );
  }

  /// Grup ekleme yalnızca admin'de.
  bool get _canAddGroup => AppSession.of(context).value.isAdmin;

  @override
  Widget build(BuildContext context) {
    return _AdminPageScaffold(
      title: (widget.regionName ?? '').trim().isNotEmpty
          ? widget.regionName!
          : widget.seasonName.trim().isEmpty
          ? 'Gruplar'
          : widget.seasonName,
      leagueId: widget.leagueId,
      bandSubtitle: [
        widget.seasonName,
        widget.regionName ?? '',
      ].where((e) => e.trim().isNotEmpty).join(' · '),
      actions: [
        // Bantta (gezginin dışında): ipucu balonu yok.
        if ((widget.regionId ?? '').isNotEmpty &&
            AppSession.of(context).value.canManageLeague(widget.leagueId))
          IconButton(
            onPressed: _busy ? null : _openRegionOwners,
            icon: const BandIcon(
              Icons.manage_accounts_outlined,
              size: 24,
              semanticLabel: 'Bölge Sorumluları',
            ),
          ),
      ],
      body: Column(
        children: [
          if (_busy)
            LinearProgressIndicator(
              minHeight: 2,
              color: _accent,
              backgroundColor: Colors.transparent,
            ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }
}

class TeamListScreen extends StatefulWidget {
  const TeamListScreen({
    super.key,
    required this.leagueId,
    required this.seasonId,
    required this.seasonName,
    this.initialGroupName,
  });

  final String leagueId;
  final String seasonId;
  final String seasonName;
  final String? initialGroupName;

  @override
  State<TeamListScreen> createState() => _TeamListScreenState();
}

class _TeamListScreenState extends State<TeamListScreen> {
  final _queryController = TextEditingController();
  final _queryFocus = FocusNode();
  late Future<_SeasonOverview> _overview = _loadSeasonOverview(widget.seasonId);
  String _query = '';

  /// Arama alanı yalnızca sağ alttaki büyütece basınca açılır.
  bool _searchOpen = false;

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _queryController.clear();
        _query = '';
      }
    });
    if (_searchOpen) {
      revealSearchField(_queryFocus);
    } else {
      _queryFocus.unfocus();
    }
  }

  String _formatGroupName(String? input) {
    final raw = (input ?? '').trim();
    if (raw.isEmpty) return '';
    var cleaned = raw.replaceAll(
      RegExp(r'\bgrub(?:u)?\b|\bgrup(?:u)?\b', caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return '';
    return '$cleaned Grubu';
  }

  Future<void> _reload() async {
    final next = _loadSeasonOverview(widget.seasonId);
    setState(() => _overview = next);
    await next;
  }

  @override
  void dispose() {
    _queryController.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  Future<void> _openSquad(_TeamStanding t) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => StyleScope(
          child: TeamSquadScreen(
            teamId: t.id,
            tournamentId: widget.seasonId,
            teamName: t.name,
            teamLogoUrl: t.logoUrl,
          ),
        ),
      ),
    );
    // Kadro değişmiş olabilir.
    if (mounted) _reload();
  }

  /// Takım sorumlusu: bağlandıysa adı (yeşil onay), atanmış ama henüz kayıt
  /// olmamışsa "Kayıt bekleniyor", hiç yoksa "Takım sorumlusu yok".
  Widget _managerLine(_TeamStanding t) {
    final name = t.managerName;
    final (IconData icon, Color color) = t.managerLinked
        ? (Icons.verified_rounded, _accent)
        : name.isNotEmpty
        ? (Icons.hourglass_top_rounded, _amber)
        : (Icons.person_off_outlined, _muted);
    final label = name.isEmpty ? 'Takım sorumlusu yok' : name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: name.isEmpty ? _muted : Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (!t.managerLinked && name.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(left: 17, top: 1),
            child: Text(
              'Kayıt bekleniyor',
              style: TextStyle(
                color: _amber,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    );
  }

  Widget _teamRow(
    _TeamStanding t, {
    required bool first,
    required bool ranked,
  }) {
    return InkWell(
      onTap: () => _openSquad(t),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(
          horizontal: kAppListSidePad,
          vertical: 10,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: kAppListDivider)),
        ),
        child: Row(
          children: [
            if (ranked) ...[
              SizedBox(
                width: 22,
                child: Text(
                  '${t.rank}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            TeamCrest(name: t.name, logoUrl: t.logoUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  _managerLine(t),
                ],
              ),
            ),
            const SizedBox(width: 8),
            t.rosterCount == 0
                ? const _Pill('Kadro yok', _amber)
                : _Pill('${t.rosterCount} oyuncu', _accent),
          ],
        ),
      ),
    );
  }

  Widget _section(
    String title,
    List<_TeamStanding> teams, {
    required bool ranked,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kAppListSidePad,
              4,
              kAppListSidePad,
              6,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _trUpper(title),
                    style: TextStyle(
                      color: _accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                Text(
                  '${teams.length} takım',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
          SizedBox(
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (var i = 0; i < teams.length; i++)
                    _teamRow(teams[i], first: i == 0, ranked: ranked),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onlyGroup = (widget.initialGroupName ?? '').trim();
    return _AdminPageScaffold(
      title: widget.seasonName.trim().isEmpty ? 'Takımlar' : widget.seasonName,
      leagueId: widget.leagueId,
      bandSubtitle: [
        widget.seasonName,
        onlyGroup,
      ].where((e) => e.trim().isNotEmpty).join(' · '),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: _searchOpen ? 'Aramayı kapat' : 'Takım ara',
        backgroundColor: _accent,
        foregroundColor: kAdminOnAccent,
        onPressed: _toggleSearch,
        child: Icon(_searchOpen ? Icons.close_rounded : Icons.search_rounded),
      ),
      body: FutureBuilder<_SeasonOverview>(
        future: _overview,
        builder: (context, snap) {
          if (snap.hasError) {
            return _EmptyText('Takımlar yüklenemedi: ${snap.error}');
          }
          final o = snap.data;
          if (o == null) {
            return Center(child: CircularProgressIndicator(color: _accent));
          }
          final q = _norm(_query);
          bool match(_TeamStanding t) => q.isEmpty || _norm(t.name).contains(q);

          final sections = <Widget>[];
          var visibleCount = 0;
          var missing = 0;
          for (final g in o.groups) {
            if (onlyGroup.isNotEmpty && _formatGroupName(g.name) != onlyGroup) {
              continue;
            }
            final teams = g.teams.where(match).toList();
            if (teams.isEmpty) continue;
            visibleCount += teams.length;
            missing += teams.where((t) => t.rosterCount == 0).length;
            sections.add(_section(g.name, teams, ranked: true));
          }

          return RefreshIndicator(
            color: _accent,
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(top: 12, bottom: 96),
              children: [
                if (_searchOpen) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: kAppListSidePad,
                    ),
                    child: TextField(
                      controller: _queryController,
                      focusNode: _queryFocus,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Takım ara',
                        prefixIcon: const Icon(Icons.search, color: _muted),
                        filled: true,
                        fillColor: _sheetBg.withValues(alpha: 0.9),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: _accent),
                        ),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (missing > 0)
                  Container(
                    margin: const EdgeInsets.fromLTRB(
                      kAppListSidePad,
                      0,
                      kAppListSidePad,
                      12,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _amber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _amber.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: _amber,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '$missing takımın kadrosu henüz girilmedi.',
                            style: const TextStyle(
                              color: Color(0xFFFDE68A),
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (visibleCount == 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: _EmptyText('Takım bulunamadı.'),
                  )
                else
                  ...sections,
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ortak yardımcılar (Fikstür / Ana Sayfa görünümüyle uyumlu)
// ---------------------------------------------------------------------------

String _norm(String input) {
  return input.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase().trim();
}

/// Sheet kapanış animasyonu sürerken TextField'lar controller'ı kullanmaya
/// devam eder; hemen dispose etmek "used after being disposed" hatası verir.
void _disposeControllersLater(List<TextEditingController> controllers) {
  Future<void>.delayed(const Duration(milliseconds: 600), () {
    for (final c in controllers) {
      c.dispose();
    }
  });
}

/// Fikstür ekranındaki ortak popup tasarımı: ortada açılan, lacivert →
/// zümrüt yeşili gradient arka planlı dialog.
/// [compact] true ise içerik kadar yer kaplar; false ise liste/form içeren
/// popup'lar için sabit yükseklik verilir (içerikte Expanded kullanılabilir).
Future<T?> _showAdminSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext sheetContext, StateSetter setSheetState)
  builder,
  bool compact = false,
}) {
  return showDialog<T>(
    context: context,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) {
        // MediaQuery burada okunur: klavye açılınca yalnızca bu builder
        // yeniden çalışır, dışarıdaki durum korunur.
        final mq = MediaQuery.of(context);
        final available =
            mq.size.height - mq.viewInsets.bottom - mq.padding.vertical - 48;
        final content = builder(sheetContext, setSheetState);
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: AdminDialogCloseOverlay(
            onClose: () => Navigator.pop(sheetContext),
            child: Container(
              constraints: BoxConstraints(maxHeight: available),
              height: compact ? null : (available * 0.9).clamp(320.0, 720.0),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_sheetBg, _forest],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 15,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: compact ? SingleChildScrollView(child: content) : content,
            ),
          ),
        );
      },
    ),
  );
}

class _AdminPageScaffold extends StatefulWidget {
  const _AdminPageScaffold({
    required this.title,
    required this.body,
    this.actions,
    this.leagueId,
    this.bandSubtitle,
    this.leagueName,
    this.leagueLogoUrl,
    this.floatingActionButton,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  /// Verilirse başlık çubuğu yok: üst bantta solda geri, ortada turnuvanın
  /// logosu ve adı, altında küçük puntoyla [bandSubtitle]; [actions] bandın
  /// sağında.
  final String? leagueId;
  final String? bandSubtitle;

  /// Turnuvanın teması gelene kadar bantta gösterilecek ad / logo.
  final String? leagueName;
  final String? leagueLogoUrl;

  @override
  State<_AdminPageScaffold> createState() => _AdminPageScaffoldState();
}

class _AdminPageScaffoldState extends State<_AdminPageScaffold> {
  /// Turnuva teması önbelleği: sezon → grup → takımlar arasında bant
  /// beklemeden dolu gelir.
  static final _themes = <String, TournamentTheme>{};

  ModalRoute<dynamic>? _route;

  String get _leagueId => (widget.leagueId ?? '').trim();

  @override
  void initState() {
    super.initState();
    final id = _leagueId;
    if (id.isEmpty) return;
    if (!_themes.containsKey(id) && (widget.leagueName ?? '').isNotEmpty) {
      final seed = TournamentTheme.fromRow({
        'id': id,
        'name': widget.leagueName,
        'logo_url': widget.leagueLogoUrl,
      });
      if (seed != null) _themes[id] = seed;
    }
    _loadTheme(id);
  }

  Future<void> _loadTheme(String id) async {
    try {
      final row = await Supabase.instance.client
          .from('leagues')
          .select(
            'id, name, short_name, logo_url, theme_primary, theme_secondary',
          )
          .eq('id', id)
          .maybeSingle();
      final theme = row == null ? null : TournamentTheme.fromRow(row);
      if (theme == null || !mounted) return;
      _themes[id] = theme;
      _syncBand();
    } catch (e) {
      debugPrint('Turnuva teması okunamadı: $e');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _syncBand();
  }

  @override
  void didUpdateWidget(covariant _AdminPageScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBand();
  }

  @override
  void dispose() {
    if (_leagueId.isNotEmpty) LeagueSwitchScope.setPageBand(_route, null);
    super.dispose();
  }

  void _syncBand() {
    final theme = _themes[_leagueId];
    if (theme == null) return;
    final actions = widget.actions ?? const <Widget>[];
    LeagueSwitchScope.setPageBand(
      _route,
      PageBand(
        theme: theme,
        subtitle: widget.bandSubtitle,
        onBack: () => Navigator.of(context).maybePop(),
        trailing: actions.isEmpty
            ? null
            : Material(
                type: MaterialType.transparency,
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_leagueId.isNotEmpty) {
      return Scaffold(
        backgroundColor: _bgDark,
        floatingActionButton: widget.floatingActionButton,
        body: SafeArea(top: false, child: widget.body),
      );
    }
    return Scaffold(
      backgroundColor: _bgDark,
      extendBodyBehindAppBar: true,
      appBar: MasterClassAppBar(title: widget.title, actions: widget.actions),
      body: Stack(children: [SafeArea(child: widget.body)]),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.icon, required this.title, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: _accent, size: 22),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(color: Colors.white24, height: 1),
        ],
      ),
    );
  }
}

/// Kaydet düğmesinin altında, kırmızı yazılı silme düğmesi.
class _DeleteButton extends StatelessWidget {
  const _DeleteButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: kAdminDanger,
          padding: const EdgeInsets.symmetric(vertical: 12),
        ),
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
        label: Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.label,
    required this.onPressed,
    this.saving = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: saving ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: _accent,
        foregroundColor: kAdminOnAccent,
        disabledBackgroundColor: _accent.withValues(alpha: 0.5),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: saving
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
    );
  }
}

class _EmptyText extends StatelessWidget {
  const _EmptyText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white54),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Liste özetleri: sezon / grup / takım kartlarındaki sayılar ve puan durumu.
// Sezon başına tek seferde 4 sorgu; ekran açılınca ve yenilemede okunur.
// ---------------------------------------------------------------------------

class _TeamStanding {
  _TeamStanding({
    required this.id,
    required this.name,
    required this.logoUrl,
    required this.groupId,
  });

  final String id;
  final String name;
  final String logoUrl;
  final String? groupId;
  int played = 0;
  int points = 0;
  int goalsFor = 0;
  int goalsAgainst = 0;
  int rank = 0;
  int rosterCount = 0;

  /// Takım sorumlusunun adı (takım kartındaki) ve hesabının sezona bağlı
  /// olup olmadığı (bağlıysa maç günü esame girebilir).
  String managerName = '';
  bool managerLinked = false;

  int get goalDiff => goalsFor - goalsAgainst;
}

class _GroupOverview {
  _GroupOverview({required this.id, required this.name, this.regionId});

  final String id;
  final String name;
  final String? regionId;
  final List<_TeamStanding> teams = [];
  int matchesTotal = 0;
  int matchesPlayed = 0;

  _TeamStanding? get leader =>
      teams.isEmpty || teams.first.played == 0 ? null : teams.first;
}

class _SeasonOverview {
  const _SeasonOverview({
    required this.groups,
    required this.ungrouped,
    required this.matchesTotal,
    required this.matchesPlayed,
    this.regions = const <_Region>[],
  });

  const _SeasonOverview.empty()
    : groups = const <_GroupOverview>[],
      ungrouped = const <_TeamStanding>[],
      matchesTotal = 0,
      matchesPlayed = 0,
      regions = const <_Region>[];

  /// Sezonun bölgeleri (sıralı).
  final List<_Region> regions;

  /// Ada göre sıralı gruplar; takımlar puan durumuna göre sıralı.
  final List<_GroupOverview> groups;
  final List<_TeamStanding> ungrouped;
  final int matchesTotal;
  final int matchesPlayed;

  /// Gruba atanmış takımlar (gruptan çıkarılanlar sayılmaz).
  int get teamCount => groups.fold<int>(0, (n, g) => n + g.teams.length);

  _GroupOverview? group(String id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }
}

Future<_SeasonOverview> _loadSeasonOverview(String seasonId) async {
  final sid = seasonId.trim();
  final sb = Supabase.instance.client;
  final results = await Future.wait<List<dynamic>>([
    sb.from('groups').select('id, name, region_id').eq('season_id', sid),
    sb
        .from('season_teams')
        .select('team_id, group_id, teams(name, logo_url, manager_name)')
        .eq('season_id', sid),
    sb
        .from('matches')
        .select(
          'group_id, home_team_id, away_team_id, home_score, away_score, '
          'status, tiebreak',
        )
        .eq('season_id', sid)
        // Eleme (play-off) maçları puan tablosuna sayılmaz.
        .isFilter('tiebreak', null),
    sb
        .from('season_team_players')
        .select('team_id, is_active')
        .eq('season_id', sid),
    sb
        .from('season_regions')
        .select('id, name, is_active')
        .eq('season_id', sid)
        .order('sort_order', ascending: true)
        .order('name', ascending: true),
    sb.from('team_managers').select('team_id').eq('season_id', sid),
  ]);
  String s(dynamic v) => (v ?? '').toString().trim();

  final groupsById = <String, _GroupOverview>{};
  for (final any in results[0]) {
    final r = any as Map;
    final id = s(r['id']);
    if (id.isNotEmpty) {
      groupsById[id] = _GroupOverview(
        id: id,
        name: s(r['name']),
        regionId: s(r['region_id']).isEmpty ? null : s(r['region_id']),
      );
    }
  }

  final teamsById = <String, _TeamStanding>{};
  for (final any in results[1]) {
    final r = any as Map;
    final id = s(r['team_id']);
    if (id.isEmpty) continue;
    final t = r['teams'] is Map ? r['teams'] as Map : const {};
    final gid = s(r['group_id']);
    teamsById[id] = _TeamStanding(
      id: id,
      name: s(t['name']).isEmpty ? id : s(t['name']),
      logoUrl: s(t['logo_url']),
      groupId: gid.isEmpty || !groupsById.containsKey(gid) ? null : gid,
    )..managerName = s(t['manager_name']);
  }
  for (final any in results[5]) {
    teamsById[s((any as Map)['team_id'])]?.managerLinked = true;
  }

  var total = 0;
  var played = 0;
  for (final any in results[2]) {
    final r = any as Map;
    total++;
    final g = groupsById[s(r['group_id'])];
    if (g != null) g.matchesTotal++;
    if (s(r['status']) != 'finished') continue;
    played++;
    if (g != null) g.matchesPlayed++;
    final hs = (r['home_score'] as num?)?.toInt() ?? 0;
    final as = (r['away_score'] as num?)?.toInt() ?? 0;
    void apply(String teamId, int gf, int ga) {
      final t = teamsById[teamId];
      if (t == null) return;
      t.played++;
      t.goalsFor += gf;
      t.goalsAgainst += ga;
      t.points += gf > ga ? 3 : (gf == ga ? 1 : 0);
    }

    apply(s(r['home_team_id']), hs, as);
    apply(s(r['away_team_id']), as, hs);
  }

  for (final any in results[3]) {
    final r = any as Map;
    if (r['is_active'] == false) continue;
    teamsById[s(r['team_id'])]?.rosterCount++;
  }

  int byStanding(_TeamStanding a, _TeamStanding b) {
    final c = b.points.compareTo(a.points);
    if (c != 0) return c;
    final d = b.goalDiff.compareTo(a.goalDiff);
    if (d != 0) return d;
    final f = b.goalsFor.compareTo(a.goalsFor);
    if (f != 0) return f;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  final ungrouped = <_TeamStanding>[];
  for (final t in teamsById.values) {
    final g = t.groupId == null ? null : groupsById[t.groupId];
    (g?.teams ?? ungrouped).add(t);
  }
  for (final g in groupsById.values) {
    g.teams.sort(byStanding);
    for (var i = 0; i < g.teams.length; i++) {
      g.teams[i].rank = i + 1;
    }
  }
  ungrouped.sort(
    (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );

  final groups = groupsById.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return _SeasonOverview(
    groups: groups,
    ungrouped: ungrouped,
    matchesTotal: total,
    matchesPlayed: played,
    regions: [
      for (final any in results[4])
        _Region(
          id: s((any as Map)['id']),
          name: s(any['name']),
          active: any['is_active'] != false,
        ),
    ],
  );
}

const _amber = Color(0xFFFBBF24);
const _muted = Color(0xFF94A3B8);

/// Liste standardı: kart yok; kenardan kenara zemin + alt ince çizgi.
BoxDecoration _listCardDecoration({bool highlight = false}) => BoxDecoration(
  color: highlight ? _accent.withValues(alpha: 0.06) : null,
  border: const Border(bottom: BorderSide(color: kAppListDivider)),
);

/// Kenardan kenara listelerde düğme / ipucu gibi öğeler 16 içeriden.
Widget _listPad(Widget child) => Padding(
  padding: const EdgeInsets.fromLTRB(kAppListSidePad, 16, kAppListSidePad, 0),
  child: child,
);

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({required this.value, required this.label, this.suffix});

  final String value;
  final String label;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _bgDark.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
              children: [
                if (suffix != null)
                  TextSpan(
                    text: suffix,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: _muted, fontSize: 12)),
        ],
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    required this.value,
    required this.fraction,
  });

  final String label;
  final String value;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                color: Color(0xFFCBD5E1),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: fraction.clamp(0.0, 1.0),
            minHeight: 6,
            color: _accent,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
          ),
        ),
      ],
    );
  }
}

/// Sezon kartı: durum, ilerleme, grup / takım / maç sayıları.
class _SeasonCard extends StatefulWidget {
  const _SeasonCard({
    required this.season,
    required this.onTap,
    required this.onEdit,
  });

  final Season season;

  /// Sezonun bölgesi var mı bilgisiyle çağrılır.
  final void Function(bool hasRegions) onTap;

  /// null: düzenleme yetkisi yok (bölge sorumlusu).
  final VoidCallback? onEdit;

  @override
  State<_SeasonCard> createState() => _SeasonCardState();
}

class _SeasonCardState extends State<_SeasonCard> {
  late Future<_SeasonOverview> _overview = _loadSeasonOverview(
    widget.season.id,
  );

  @override
  void didUpdateWidget(covariant _SeasonCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.season.id != widget.season.id) {
      _overview = _loadSeasonOverview(widget.season.id);
    }
  }

  String _fmt(DateTime? d) {
    if (d == null) return '-';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.season;
    final now = DateTime.now();
    final start = s.startDate;
    final end = s.endDate;
    double? progress;
    if (start != null && end != null && end.isAfter(start)) {
      progress =
          now.difference(start).inMinutes / end.difference(start).inMinutes;
      progress = progress.clamp(0.0, 1.0);
    }
    final (statusText, statusColor) = !s.isActive
        ? ('Pasif', _muted)
        : (start != null && now.isBefore(start))
        ? ('Başlamadı', _amber)
        : (end != null && now.isAfter(end))
        ? ('Tamamlandı', _muted)
        : ('Devam ediyor', const Color(0xFF93C5FD));
    return Padding(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () async {
            final o = await _overview.catchError(
              (_) => const _SeasonOverview.empty(),
            );
            widget.onTap(o.regions.isNotEmpty);
          },
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.all(16),
            decoration: _listCardDecoration(highlight: s.isDefault),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.calendar_month_outlined,
                        color: _accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (s.isDefault) _Pill('Varsayılan', _accent),
                              _Pill(statusText, statusColor),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (widget.onEdit != null)
                      IconButton(
                        tooltip: 'Düzenle',
                        onPressed: widget.onEdit,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                        ),
                        icon: const Icon(
                          Icons.edit_outlined,
                          color: Colors.white70,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _ProgressRow(
                  label: '${_fmt(start)} – ${_fmt(end)}',
                  value: progress == null ? '' : '%${(progress * 100).round()}',
                  fraction: progress ?? 0,
                ),
                const SizedBox(height: 14),
                FutureBuilder<_SeasonOverview>(
                  future: _overview,
                  builder: (context, snap) {
                    final o = snap.data;
                    String v(int? n) => n == null ? '–' : '$n';
                    final stats = Row(
                      children: [
                        Expanded(
                          child: _StatBox(
                            value: v(o?.groups.length),
                            label: 'Grup',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatBox(
                            value: v(o?.teamCount),
                            label: 'Takım',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatBox(
                            value: v(o?.matchesPlayed),
                            suffix: o == null ? null : ' / ${o.matchesTotal}',
                            label: 'Maç oynandı',
                          ),
                        ),
                      ],
                    );
                    final regions = o?.regions ?? const <_Region>[];
                    if (regions.isEmpty) return stats;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final r in regions)
                              _Pill(r.name, const Color(0xFF93C5FD)),
                          ],
                        ),
                        const SizedBox(height: 10),
                        stats,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Bölgeleri, grupları ve takımları yönet',
                        style: TextStyle(
                          color: _accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: _accent),
                  ],
                ),
                if (widget.onEdit != null &&
                    s.feePerMatch != null &&
                    IapGate.tournamentOn(AppSession.of(context).value)) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () => SeasonFeeScreen.open(
                      context,
                      seasonId: s.id,
                      seasonName: s.name,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.payments_outlined,
                            color: _accent,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Sezon Ücreti',
                              style: TextStyle(
                                color: _accent,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: _accent),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bölge ekle: il listeden seçilir (İstanbul iki yakaya ayrılır).
/// Eklendiyse true.
Future<bool> _addRegion(
  BuildContext context, {
  required String seasonId,
  required List<_Region> existing,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final qController = TextEditingController();
  final taken = {for (final r in existing) r.name};
  final picked = await _showAdminSheet<String>(
    context: context,
    builder: (sheetContext, setPickerState) {
      final q = _norm(qController.text);
      final items = kRegionChoices
          .where((c) => !taken.contains(c))
          .where((c) => q.isEmpty || _norm(c).contains(q))
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetHeader(
            icon: Icons.add_location_alt_outlined,
            title: 'Bölge Ekle',
          ),
          TextField(
            controller: qController,
            decoration: const InputDecoration(
              labelText: 'İl Ara',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setPickerState(() {}),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? const _EmptyText('Sonuç bulunamadı.')
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final c = items[index];
                      return ListTile(
                        title: Text(
                          c,
                          style: const TextStyle(color: Colors.white),
                        ),
                        onTap: () => Navigator.of(sheetContext).pop(c),
                      );
                    },
                  ),
          ),
        ],
      );
    },
  );
  _disposeControllersLater([qController]);
  if (picked == null) return false;
  try {
    await Supabase.instance.client.from('season_regions').insert({
      'season_id': seasonId,
      'name': picked,
      'city': picked.split(' (').first,
      'sort_order': existing.length + 1,
    });
    messenger.showSnackBar(SnackBar(content: Text('$picked bölgesi eklendi.')));
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Hata: ${dbErrorText(e)}')));
    return false;
  }
}

/// Bölge sorumluları penceresi.
Future<void> _showRegionOwnersSheet(BuildContext context, _Region region) {
  return _showAdminSheet<void>(
    context: context,
    compact: true,
    builder: (sheetContext, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SheetHeader(icon: Icons.map_outlined, title: region.name),
        Flexible(
          child: SingleChildScrollView(
            child: LeagueOwnersSection.region(regionId: region.id),
          ),
        ),
      ],
    ),
  );
}

/// Bölgesiz sezonun grup ekranında "Bölgelere ayır" girişi.
class _SplitRegionsHint extends StatelessWidget {
  const _SplitRegionsHint({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Row(
          children: [
            Icon(Icons.add_location_alt_outlined, color: _accent),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bölgelere ayır',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Sezon farklı illerde oynanıyorsa (ör. İstanbul (Avrupa), '
                    'Ankara) bölge ekleyin; her bölgenin kendi sorumlusu olur.',
                    style: TextStyle(color: _muted, fontSize: 12, height: 1.3),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: _muted),
          ],
        ),
      ),
    );
  }
}

/// Sezonun bölgeleri: Turnuva > Sezon > Bölge > Grup. Bölgeye dokununca o
/// bölgenin grupları açılır.
class SeasonRegionsScreen extends StatefulWidget {
  const SeasonRegionsScreen({
    super.key,
    required this.leagueId,
    required this.seasonId,
    required this.seasonName,
  });

  final String leagueId;
  final String seasonId;
  final String seasonName;

  @override
  State<SeasonRegionsScreen> createState() => _SeasonRegionsScreenState();
}

class _SeasonRegionsScreenState extends State<SeasonRegionsScreen> {
  late Future<_SeasonOverview> _overview = _loadSeasonOverview(widget.seasonId);
  Map<String, List<String>> _ownerNames = const {};

  @override
  void initState() {
    super.initState();
    _loadOwners();
  }

  void _reload() {
    setState(() {
      _overview = _loadSeasonOverview(widget.seasonId);
    });
    _loadOwners();
  }

  Future<void> _loadOwners() async {
    final o = await _overview.catchError((_) => const _SeasonOverview.empty());
    final sb = Supabase.instance.client;
    final names = <String, List<String>>{};
    for (final r in o.regions) {
      try {
        final rows = await sb.rpc(
          'list_region_owners',
          params: {'p_region_id': r.id},
        );
        names[r.id] = [
          for (final x in rows as List) (x['full_name'] ?? '').toString(),
        ];
      } catch (_) {}
    }
    if (mounted) setState(() => _ownerNames = names);
  }

  Future<void> _add(List<_Region> existing) async {
    final added = await _addRegion(
      context,
      seasonId: widget.seasonId,
      existing: existing,
    );
    if (added && mounted) _reload();
  }

  Future<void> _openGroups({
    required String regionId,
    required String name,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'SeasonGroupsScreen'),
        builder: (_) => SeasonGroupsScreen(
          leagueId: widget.leagueId,
          seasonId: widget.seasonId,
          seasonName: widget.seasonName,
          regionId: regionId,
          regionName: name,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _delete(_Region r, int groupCount) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Bölgeyi Kaldır',
      message:
          '${r.name} kaldırılacak. Bölgedeki $groupCount grup ve maçları '
          'silinmez, "Bölgesiz gruplar"a geçer; bölge sorumlularının yetkisi '
          'kalkar.',
      confirmLabel: 'KALDIR',
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    try {
      await Supabase.instance.client
          .from('season_regions')
          .delete()
          .eq('id', r.id);
      _reload();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
      );
    }
  }

  /// Bölgeyi pasife alır / yeniden aktif eder.
  Future<void> _setActive(_Region r, bool active) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!active) {
      final ok = await showAdminConfirmDialog(
        context: context,
        title: 'Bölgeyi Pasife Al',
        message:
            '${r.name} pasife alınacak. Bölge, grupları, maçları, takımları, '
            'istatistikleri ve haberleri admin dışında hiçbir ekranda '
            'görünmez (turnuva sorumluları dahil). Veri silinmez; aktif edince geri gelir.',
        confirmLabel: 'PASİFE AL',
        icon: Icons.visibility_off_outlined,
      );
      if (!ok || !mounted) return;
    }
    try {
      await Supabase.instance.client
          .from('season_regions')
          .update({'is_active': active})
          .eq('id', r.id);
      _reload();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
      );
    }
  }

  /// Kurucu/admin mi? Değilse bölge sorumlusu: yalnızca kendi bölgeleri.
  bool get _full =>
      AppSession.of(context).value.canManageLeague(widget.leagueId);

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final full = _full;
    final mine = {
      for (final r in session.regionsInSeason(widget.seasonId)) r.id,
    };
    return FutureBuilder<_SeasonOverview>(
      future: _overview,
      builder: (context, snap) {
        final o = snap.data;
        final regions = [
          for (final r in o?.regions ?? const <_Region>[])
            if (full || mine.contains(r.id)) r,
        ];
        return _AdminPageScaffold(
          title: widget.seasonName.trim().isEmpty
              ? 'Bölgeler'
              : widget.seasonName,
          leagueId: widget.leagueId,
          bandSubtitle: widget.seasonName,
          body: snap.hasError
              ? _EmptyText('Hata: ${snap.error}')
              : o == null
              ? Center(child: CircularProgressIndicator(color: _accent))
              : RefreshIndicator(
                  color: _accent,
                  onRefresh: () async => _reload(),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: kAppListBottomPad),
                    children: [
                      for (final r in regions)
                        _regionCard(
                          o,
                          r,
                          o.groups.where((g) => g.regionId == r.id).toList(),
                        ),
                      if (full)
                        () {
                          final ids = {for (final r in regions) r.id};
                          final rest = o.groups
                              .where((g) => !ids.contains(g.regionId))
                              .toList();
                          if (rest.isEmpty) return const SizedBox.shrink();
                          return _regionCard(
                            o,
                            const _Region(id: '', name: 'Bölgesiz gruplar'),
                            rest,
                          );
                        }(),
                      if (full)
                        _listPad(
                          _AddButton(
                            label: 'Bölge Ekle',
                            onTap: () => _add(regions),
                          ),
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Widget _regionCard(
    _SeasonOverview o,
    _Region r,
    List<_GroupOverview> groups,
  ) {
    final teams = groups.fold<int>(0, (n, g) => n + g.teams.length);
    final total = groups.fold<int>(0, (n, g) => n + g.matchesTotal);
    final played = groups.fold<int>(0, (n, g) => n + g.matchesPlayed);
    final isReal = r.id.isNotEmpty;
    final full = _full;
    final owners = _ownerNames[r.id] ?? const <String>[];
    return Padding(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => _openGroups(regionId: r.id, name: r.name),
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.all(16),
            decoration: _listCardDecoration(highlight: false),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        isReal
                            ? Icons.map_outlined
                            : Icons.layers_clear_outlined,
                        color: _accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        r.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (!r.active)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _amber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Pasif',
                          style: TextStyle(
                            color: _amber,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    if (isReal && full)
                      PopupMenuButton<String>(
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          color: Colors.white70,
                        ),
                        color: _sheetBg,
                        onSelected: (v) async {
                          if (v == 'owners') {
                            await _showRegionOwnersSheet(context, r);
                            _loadOwners();
                          } else if (v == 'delete') {
                            await _delete(r, groups.length);
                          } else if (v == 'active') {
                            await _setActive(r, !r.active);
                          }
                        },
                        itemBuilder: (_) => [
                          // Pasif bölgeyi yalnız admin görür; aç/kapa da
                          // yalnız admin'de (sorumlu gizleyip kaybetmesin).
                          if (AppSession.of(context).value.isAdmin)
                            PopupMenuItem(
                              value: 'active',
                              child: Text(
                                r.active ? 'Pasife Al' : 'Aktif Et',
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          const PopupMenuItem(
                            value: 'owners',
                            child: Text(
                              'Bölge Sorumluları',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              'Bölgeyi Kaldır',
                              style: TextStyle(color: Color(0xFFF87171)),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _StatBox(value: '${groups.length}', label: 'Grup'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatBox(value: '$teams', label: 'Takım'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _StatBox(
                        value: '$played',
                        suffix: ' / $total',
                        label: 'Maç oynandı',
                      ),
                    ),
                  ],
                ),
                if (isReal) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: !full
                        ? null
                        : () async {
                            await _showRegionOwnersSheet(context, r);
                            _loadOwners();
                          },
                    child: Row(
                      children: [
                        Icon(
                          Icons.manage_accounts_outlined,
                          size: 18,
                          color: owners.isEmpty ? _amber : _muted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            owners.isEmpty
                                ? 'Bölge sorumlusu atanmadı · eklemek için dokunun'
                                : 'Sorumlu: ${owners.join(', ')}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: owners.isEmpty ? _amber : _muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sezon bölgesi (ör. İstanbul (Avrupa)).
class _Region {
  const _Region({required this.id, required this.name, this.active = true});

  final String id;
  final String name;

  /// Pasif bölge: kendisi, grupları, maçları, takımları ve haberleri admin
  /// dışında hiçbir ekranda görünmez (sunucu kuralı).
  final bool active;
}

/// Bölge seçenekleri: 81 il; İstanbul Avrupa ve Anadolu yakası olarak ikiye
/// ayrılır.
final List<String> kRegionChoices = [
  for (final c in AppConstants.turkeyCities)
    if (c == 'İstanbul') ...['İstanbul (Avrupa)', 'İstanbul (Anadolu)'] else c,
];

/// Grup kartı: takım avatarları, oynanan maç oranı ve lider.
class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.name,
    required this.teamCount,
    required this.overview,
    required this.onTap,
    required this.onEdit,
    required this.onAssignTeams,
  });

  final String name;
  final int teamCount;
  final _GroupOverview? overview;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onAssignTeams;

  @override
  Widget build(BuildContext context) {
    final o = overview;
    final teams = o?.teams ?? const <_TeamStanding>[];
    final leader = o?.leader;
    const shown = 5;

    return Padding(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.all(16),
            decoration: _listCardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$teamCount takım',
                            style: const TextStyle(color: _muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Düzenle',
                      onPressed: onEdit,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                      ),
                      icon: const Icon(
                        Icons.edit_outlined,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Takım Ekle/Çıkar',
                      onPressed: onAssignTeams,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                      ),
                      icon: Icon(Icons.group_add_outlined, color: _accent),
                    ),
                  ],
                ),
                if (teams.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      SizedBox(
                        height: 30,
                        width: 30 + 22.0 * (teams.take(shown).length - 1),
                        child: Stack(
                          children: [
                            for (var i = 0; i < teams.take(shown).length; i++)
                              Positioned(
                                left: 22.0 * i,
                                child: TeamCrest(
                                  name: teams[i].name,
                                  logoUrl: teams[i].logoUrl,
                                  size: 30,
                                  circle: true,
                                  ringColor: _sheetBg,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (teams.length > shown) ...[
                        const SizedBox(width: 8),
                        Text(
                          '+${teams.length - shown}',
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (o != null && o.matchesTotal > 0) ...[
                  const SizedBox(height: 14),
                  _ProgressRow(
                    label: 'Maçlar',
                    value: '${o.matchesPlayed} / ${o.matchesTotal} oynandı',
                    fraction: o.matchesPlayed / o.matchesTotal,
                  ),
                ],
                if (leader != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _bgDark.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.emoji_events_outlined,
                          color: _amber,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              text: 'Lider: ',
                              style: const TextStyle(
                                color: Color(0xFFCBD5E1),
                                fontSize: 13,
                              ),
                              children: [
                                TextSpan(
                                  text: leader.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${leader.points} P',
                          style: const TextStyle(
                            color: _amber,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Listenin sonundaki "ekle" butonu (Yeni Sezon / Grup / Bölge Ekle):
/// uygulamanın yeşil vurgu renginde dolu buton.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        backgroundColor: _accent,
        foregroundColor: kAdminOnAccent,
        disabledBackgroundColor: _accent.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: onTap,
      icon: const Icon(Icons.add_rounded),
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    );
  }
}

/// Türkçe büyük harf (Dart'ın toUpperCase'i i → I yapar, İ değil).
String _trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();
