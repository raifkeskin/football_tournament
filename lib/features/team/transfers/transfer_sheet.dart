import 'package:flutter/material.dart';

import '../../../core/utils/team_colors.dart';
import '../../../core/utils/tr_suffix.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/team_crest.dart';
import '../widgets/squad_popups.dart';
import 'transfer_service.dart';

/// Transfer Et penceresi: futbolcu, nereden → nereye, tarih ve "Transfer
/// haberi yayınlansın" seçimi (transferi yapanın kararı). Onaylanırsa haber
/// seçimi, vazgeçilirse null döner.
Future<bool?> showTransferSheet(
  BuildContext context, {
  required String playerName,
  required String photoUrl,
  required TransferTeam from,
  required TransferTeam to,
  required bool direct,
}) {
  var publish = true;
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final date = '${two(now.day)}.${two(now.month)}.${now.year}';
  final headline =
      '$playerName, ${from.name}${trEk(from.name, 'den')} '
      '${to.name}${trEk(to.name, 'e')} transfer oldu';
  Widget team(TransferTeam t) => SizedBox(
    width: 96,
    child: Column(
      children: [
        TeamCrest(name: t.name, logoUrl: t.logo, size: 46, circle: true),
        const SizedBox(height: 6),
        Text(
          t.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5),
        ),
      ],
    ),
  );
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: const Color(0xFF111A2B),
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSt) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Transfer Et',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      TeamPalette.of(from.color, null)
                          .background
                          .withValues(alpha: 0.35),
                      const Color(0xFF162033),
                      TeamPalette.of(to.color, null)
                          .background
                          .withValues(alpha: 0.35),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    team(from),
                    Expanded(
                      child: Column(
                        children: [
                          SquadPlayerAvatar(
                            name: playerName,
                            photoUrl: photoUrl,
                            size: 60,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            playerName,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: kAdminAccent,
                          ),
                        ],
                      ),
                    ),
                    team(to),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF162033),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    ListTile(
                      dense: true,
                      title: const Text(
                        'Transfer tarihi',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                      subtitle: Text(
                        direct ? '$date · bugün' : '$date · onaylandığı gün',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const Divider(height: 1, color: Colors.white12),
                    SwitchListTile(
                      value: publish,
                      activeThumbColor: Colors.white,
                      activeTrackColor: kAdminAccent,
                      onChanged: (v) => setSt(() => publish = v),
                      title: const Text(
                        'Transfer haberi yayınlansın',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        publish
                            ? 'Haberler\'de dekupeli transfer kartı çıkar.'
                            : 'Haber çıkmaz; yalnız Transferler listesine '
                                  'yazılır.',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (publish) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white24),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TRANSFER · HABER ÖNİZLEMESİ',
                        style: TextStyle(
                          color: kAdminAccent,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        headline,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBBF24).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  direct
                      ? '${from.name} kadrosundan çıkıp ${to.name} kadrosuna '
                            'geçer. Geçmiş maç ve golleri ${from.name} adına '
                            'kalır. ${from.name} sorumlusuna ve futbolcuya '
                            'bildirim gider.'
                      : 'Talep bölge sorumlusunun onayına gider; onaylanınca '
                            '${from.name} kadrosundan çıkıp ${to.name} '
                            'kadrosuna geçer${publish ? ', haber de onayla birlikte çıkar' : ''}.',
                  style: const TextStyle(
                    color: Color(0xFFFDE68A),
                    fontSize: 12.5,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: const BorderSide(color: Colors.white24),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text(
                          'Vazgeç',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, publish),
                        style: FilledButton.styleFrom(
                          backgroundColor: kAdminAccent,
                          foregroundColor: kAdminOnAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          direct ? 'Transferi Tamamla' : 'Talep Gönder',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
