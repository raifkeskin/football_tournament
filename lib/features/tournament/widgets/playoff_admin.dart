import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_style.dart';
import '../../../core/utils/db_error_text.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/style_kit.dart';
import '../../team/models/team.dart';
import '../screens/playoff_wizard_screen.dart';
import 'server_bracket_view.dart';

/// Play-Off ağacı yetkili araçları (yalnız web): kurulum, yayın, kura,
/// eşleşme düzeltmeleri. Bütün kurallar sunucuda; burada yalnız istek.
class PlayoffAdmin {
  PlayoffAdmin({
    required this.context,
    required this.leagueId,
    required this.seasonId,
    required this.groupId,
    required this.groupName,
    required this.teams,
    required this.matches,
    required this.refresh,
    required this.select,
  });

  final BuildContext context;
  final String leagueId;
  final String seasonId;
  final String groupId;
  final String groupName;
  final List<Team> teams;
  final List<Map<String, dynamic>> matches;

  /// Görünen ağacı yeniden okur.
  final VoidCallback refresh;

  /// Yeni / düzenlenen ağacı seçer.
  final void Function(String id) select;

  static const _muted = Color(0xFF94A3B8);
  static Color get _accent => kAdminAccent;

  SupabaseClient get _db => Supabase.instance.client;

  Future<bool> _run(Future<dynamic> Function() call, [String? done]) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call();
      refresh();
      if (done != null) {
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(dbErrorText(e))));
      return false;
    }
  }

  Future<void> _wizard({String? editId}) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => StyleScope(
          child: PlayoffWizardScreen(
            leagueId: leagueId,
            seasonId: seasonId,
            groupId: groupId,
            groupName: groupName,
            teams: teams,
            seasonMatches: matches,
            editId: editId,
          ),
        ),
      ),
    );
    if (id != null) {
      select(id);
      refresh();
    }
  }

  Future<bool> _confirm(String title, String body, String ok) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(ok),
            ),
          ],
        ),
      ) ==
      true;

  /// Ağacın üstündeki araç çubuğu.
  Widget toolbar(PlayoffBracketRef? b) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: () => _wizard(),
          icon: const Icon(Icons.account_tree_outlined, size: 18),
          label: const Text('Yeni Play-Off'),
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: const Color(0xFF04120C),
          ),
        ),
        if (b != null && b.isDraft) ...[
          OutlinedButton(
            onPressed: () => _wizard(editId: b.id),
            child: const Text('Düzenle'),
          ),
          OutlinedButton(
            onPressed: () async {
              if (await _confirm(
                'Yayınla',
                '"${b.name}" herkese görünecek ve tarafları belli maçlar '
                    'fikstüre eklenecek.',
                'Yayınla',
              )) {
                await _run(
                  () => _db.rpc('playoff_publish', params: {'p_id': b.id}),
                  'Play-Off ağacı yayınlandı.',
                );
              }
            },
            child: const Text('Yayınla'),
          ),
        ],
        if (b != null && !b.isDraft)
          OutlinedButton.icon(
            onPressed: () async {
              final on = !b.third;
              if (await _confirm(
                on ? '3.lük Maçı Ekle' : '3.lük Maçını Kaldır',
                on
                    ? 'Yarı finalde elenen iki takım 3.lük maçı oynar; maç '
                          'taraflar belli olunca fikstüre eklenir.'
                    : '3.lük maçı ağaçtan ve fikstürden kaldırılır. Maç '
                          'başladıysa kaldırılamaz.',
                on ? 'Ekle' : 'Kaldır',
              )) {
                await _run(
                  () => _db.rpc(
                    'playoff_set_third',
                    params: {'p_id': b.id, 'p_on': on},
                  ),
                  on ? '3.lük maçı eklendi.' : '3.lük maçı kaldırıldı.',
                );
              }
            },
            icon: Icon(
              b.third
                  ? Icons.check_box_outlined
                  : Icons.check_box_outline_blank,
              size: 18,
            ),
            label: const Text('3.lük Maçı'),
          ),
        if (b != null)
          OutlinedButton(
            onPressed: () async {
              if (await _confirm(
                'Ağacı Sil',
                '"${b.name}" ve başlamamış maçları silinecek. Maçı başlamış '
                    'ağaç silinemez.',
                'Sil',
              )) {
                await _run(
                  () => _db.rpc('playoff_delete', params: {'p_id': b.id}),
                  'Play-Off ağacı silindi.',
                );
              }
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFF87171),
            ),
            child: const Text('Sil'),
          ),
        if (b != null)
          const Text(
            'Eşleşmeye dokunun: takım seçme, rövanş, ev sahibi, hükmen.',
            style: TextStyle(color: _muted, fontSize: 12),
          ),
      ],
    ),
  );

  String bannerAction(Map<String, dynamic> banner) =>
      banner['type'] == 'draw' ? 'Kurayı Çek' : '';

  Map<String, dynamic>? _pool(Map<String, dynamic> view, String? code) {
    for (final p in (view['pools'] as List? ?? const [])) {
      if (p is Map && p['code'] == code) return Map<String, dynamic>.from(p);
    }
    return null;
  }

  /// Kura uyarısı: uygulamada çek ya da salondaki sonucu gir.
  Future<void> onBanner(
    String bracketId,
    Map<String, dynamic> banner,
    Map<String, dynamic> view,
  ) async {
    final pool = _pool(view, banner['pool']?.toString());
    if (pool == null) return;
    final manual = pool['kind'] == 'manual';
    final choice = manual
        ? 'enter'
        : await showDialog<String>(
            context: context,
            builder: (c) => SimpleDialog(
              title: Text((banner['text'] ?? 'Kura').toString()),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, 'random'),
                  child: const ListTile(
                    leading: Icon(Icons.casino_outlined),
                    title: Text('Uygulamada Çek'),
                    subtitle: Text('Takımlar rastgele yerleşir.'),
                  ),
                ),
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, 'enter'),
                  child: const ListTile(
                    leading: Icon(Icons.edit_note),
                    title: Text('Sonucu Gir'),
                    subtitle: Text('Salonda çekilen kurayı yerleştirin.'),
                  ),
                ),
              ],
            ),
          );
    if (choice == 'random') {
      await _run(
        () => _db.rpc(
          'playoff_draw',
          params: {'p_id': bracketId, 'p_pool': pool['code']},
        ),
        'Kura çekildi.',
      );
    } else if (choice == 'enter') {
      final order = await _enterDraw(pool);
      if (order != null) {
        await _run(
          () => _db.rpc(
            'playoff_draw',
            params: {
              'p_id': bracketId,
              'p_pool': pool['code'],
              'p_order': order,
            },
          ),
          'Kura sonucu kaydedildi.',
        );
      }
    }
  }

  /// Her konuma bir takım: dönen dizi konum sırasıyla üye sırası.
  Future<List<int>?> _enterDraw(Map<String, dynamic> pool) async {
    final members = [
      for (final m in (pool['members'] as List? ?? const []))
        if (m is Map) Map<String, dynamic>.from(m),
    ];
    final slots = [
      for (final s in (pool['slots'] as List? ?? const []))
        if (s is Map) Map<String, dynamic>.from(s),
    ];
    final pick = List<int?>.filled(slots.length, null);
    String label(Map<String, dynamic> m) =>
        [m['name'] ?? '?', m['label']].whereType<String>().join(' · ');
    return showDialog<List<int>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Kura Sonucunu Gir'),
          content: SizedBox(
            width: 460,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (var i = 0; i < slots.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 130,
                          child: Text(
                            '${slots[i]['tie']} · ${slots[i]['label'] ?? ''}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Expanded(
                          child: DropdownButton<int>(
                            isExpanded: true,
                            value: pick[i],
                            hint: const Text('Takım seçin'),
                            items: [
                              for (final m in members)
                                if (!pick.contains(m['idx']) ||
                                    pick[i] == m['idx'])
                                  DropdownMenuItem(
                                    value: (m['idx'] as num).toInt(),
                                    child: Text(label(m)),
                                  ),
                            ],
                            onChanged: (v) => set(() => pick[i] = v),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: pick.contains(null)
                  ? null
                  : () => Navigator.pop(c, [for (final p in pick) p!]),
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );
  }

  /// Eşleşmeye dokununca yetkili işlemleri.
  Future<void> onNode(
    String bracketId,
    Map<String, dynamic> node,
    Map<String, dynamic> view,
    ServerBracketViewState? viewer,
  ) async {
    final code = node['id'].toString();
    final legs = (node['leg_count'] as num?)?.toInt() ?? 1;
    final hasMatch = (node['legs'] as List? ?? const []).isNotEmpty;
    final sides = [
      for (final s in (node['sides'] as List? ?? const []))
        if (s is Map) Map<String, dynamic>.from(s),
    ];
    String sideName(int i) => i < sides.length
        ? (sides[i]['name'] ?? sides[i]['hint'] ?? '?').toString()
        : '?';
    final drawnPools = [
      for (final p in (view['pools'] as List? ?? const []))
        if (p is Map &&
            p['drawn'] == true &&
            p['method'] != null &&
            (p['slots'] as List? ?? const []).any(
              (s) => s is Map && s['tie'] == code,
            ))
          p['code'].toString(),
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppStyle.c(0xFF0F172A),
      builder: (c) {
        Widget item(String v, IconData icon, String text, {String? sub}) =>
            ListTile(
              leading: Icon(icon, color: _muted),
              title: Text(text, style: const TextStyle(color: Colors.white)),
              subtitle: sub == null
                  ? null
                  : Text(sub, style: const TextStyle(color: _muted)),
              onTap: () => Navigator.pop(c, v),
            );
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  '$code · ${sideName(0)} – ${sideName(1)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (hasMatch)
                item(
                  'open',
                  Icons.sports_soccer,
                  'Maça Git',
                  sub: 'Tarih, saha ve sonuç maç ekranından.',
                ),
              item('pick_h', Icons.swap_horiz, 'Takım Seç: ${sideName(0)}'),
              item('pick_a', Icons.swap_horiz, 'Takım Seç: ${sideName(1)}'),
              item(
                'legs',
                Icons.repeat,
                legs == 2 ? 'Tek Maç Yap' : 'Rövanşlı Yap',
              ),
              item('flip', Icons.home_outlined, 'Ev Sahibini Değiştir'),
              item('wo_h', Icons.gavel, 'Hükmen Galip: ${sideName(0)}'),
              item('wo_a', Icons.gavel, 'Hükmen Galip: ${sideName(1)}'),
              item('void', Icons.block, 'İki Takım da Elendi'),
              item('clear', Icons.undo, 'Hükmen Kararını Kaldır'),
              for (final p in drawnPools)
                item('reset:$p', Icons.restart_alt, 'Kurayı Sıfırla ($p)'),
            ],
          ),
        );
      },
    );
    if (action == null) return;
    Future<void> ov(String a, Map<String, dynamic> v, [String? done]) => _run(
      () => _db.rpc(
        'playoff_override',
        params: {'p_id': bracketId, 'p_tie': code, 'p_action': a, 'p_value': v},
      ),
      done,
    );
    switch (action) {
      case 'open':
        if (viewer != null && context.mounted) {
          viewer.openNodeMatch(context, node);
        }
      case 'pick_h' || 'pick_a':
        final team = await _pickTeam();
        if (team == null) return;
        await ov('pick', {
          'side': action == 'pick_h' ? 'h' : 'a',
          'team': team.isEmpty ? null : team,
        }, 'Takım güncellendi.');
      case 'legs':
        await ov('legs', {
          'legs': legs == 2 ? 1 : 2,
        }, 'Maç sayısı güncellendi.');
      case 'flip':
        await ov('host_flip', {
          'on': node['flip'] != true,
        }, 'Ev sahibi değişti.');
      case 'wo_h' || 'wo_a':
        if (await _confirm(
          'Hükmen',
          'Eşleşme hükmen sonuçlanacak; galip bir sonraki tura çıkar.',
          'Onayla',
        )) {
          await ov('walkover', {
            'side': action == 'wo_h' ? 'h' : 'a',
          }, 'Hükmen kaydedildi.');
        }
      case 'void':
        if (await _confirm(
          'İki Takım da Elendi',
          'Kimse tur atlamaz; sonraki eşleşmedeki rakip rakipsiz tur atlar.',
          'Onayla',
        )) {
          await ov('void', {'on': true}, 'Kaydedildi.');
        }
      case 'clear':
        await ov('walkover', {'side': null});
        await ov('void', {'on': false}, 'Kaldırıldı.');
      default:
        if (action.startsWith('reset:')) {
          final p = action.substring(6);
          if (await _confirm(
            'Kurayı Sıfırla',
            'Bu kuranın yerleşimi silinir; maçları başlamadıysa yeniden '
                'çekilebilir.',
            'Sıfırla',
          )) {
            await _run(
              () => _db.rpc(
                'playoff_reset_draw',
                params: {'p_id': bracketId, 'p_pool': p},
              ),
              'Kura sıfırlandı.',
            );
          }
        }
    }
  }

  /// Takım seçimi ('' = elle seçimi kaldır).
  Future<String?> _pickTeam() => showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Takım Seç'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, ''),
          child: const Text('Ağaca Göre (Elle Seçimi Kaldır)'),
        ),
        for (final t in teams)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, t.id),
            child: Text(t.name),
          ),
      ],
    ),
  );
}
