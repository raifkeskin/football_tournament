import 'package:football_tournament/core/theme/app_fonts.dart';
import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

/// Yeni ana sayfa (home_v2) bölüm başlığı: turnuva renginde şerit (üst
/// banttaki gibi koyu → ana renk geçişi, altta ikinci renkte çizgi); solda
/// başlık, sağda "Tümü ›" gibi bağlantı. [onTap] verilirse şeridin her
/// yerine dokunmak o ekranı açar.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    this.action,
    this.onTap,
    this.topGap = 18,
    this.attached = false,
  });

  final String title;
  final String? action;
  final VoidCallback? onTap;

  /// Üstteki boşluk (ilk bölümde daha az).
  final double topGap;

  /// Altındaki içerikle tek kart (tasarım A): alt boşluk yok, yalnız üst
  /// köşeler yuvarlak.
  final bool attached;

  @override
  Widget build(BuildContext context) {
    if (KeskinBox.on) return _keskin();
    final t = ActiveTournament.theme.value;
    final p = t?.primary ?? const Color(0xFF0F766E);
    final pd = t?.primaryDark ?? const Color(0xFF064E3B);
    final s = t?.secondary ?? Colors.white;
    final act = (action ?? '').trim();
    return Padding(
      padding: EdgeInsets.only(top: topGap, bottom: attached ? 0 : 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 36,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: attached
                ? const BorderRadius.vertical(top: Radius.circular(14))
                : BorderRadius.circular(10),
            gradient: LinearGradient(colors: [pd, p]),
          ),
          // İçerik şeridin tam yüksekliğini alır: yazı dikeyde ortalı, solda.
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Alt çizgi ayrı çizilir (köşesi yuvarlak kutuda tek kenarlı
              // çerçeve kullanılamaz).
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2,
                child: ColoredBox(color: s),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 6, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          letterSpacing: 0.8,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (act.isNotEmpty && onTap != null)
                      Material(
                        color: Colors.black.withValues(alpha: 0.22),
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: onTap,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            child: Text(
                              '$act ›',
                              style: TextStyle(
                                fontFamily: AppFonts.body,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Keskin: şerit yok; eğik vurgu çizgisi + büyük harf eğik başlık, sağda
  /// eğik bağlantı, altta vurgu renginde çizgi.
  Widget _keskin() {
    final k = AppStyle.t;
    final act = (action ?? '').trim();
    return Padding(
      padding: EdgeInsets.only(top: topGap, bottom: attached ? 0 : 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 0),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: k.accent, width: 2)),
          ),
          child: Row(
            children: [
              StyleSkew(
                skew: -0.6,
                child: Container(width: 20, height: 6, color: k.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  trUpper(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    letterSpacing: 0.6,
                    color: k.ink,
                  ),
                ),
              ),
              if (act.isNotEmpty && onTap != null)
                InkWell(
                  onTap: onTap,
                  child: KeskinBlock(
                    color: Colors.white.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Text(
                      '${trUpper(act)} ›',
                      style: TextStyle(
                        fontFamily: AppFonts.body,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: k.accent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
