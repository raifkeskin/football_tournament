import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/logo_background.dart';
import 'admin_form.dart';
import 'admin_page.dart';

/// Bellekte üretilmiş (dosyası olmayan) resimlerin baytları.
final _memoryBytes = Expando<Uint8List>();

/// Kullanıcının logo için seçtiği hâl: 'clean' (arka planı temizlenmiş) ya
/// da 'original'. Yükleme bu seçime uyar, yeniden temizlemez.
final _logoChoice = Expando<String>();

/// Seçilen (henüz yüklenmemiş) resmin önizlemesi. Web'de `XFile.path` bir
/// blob adresidir ve `Image.file` çalışmaz; orada ağ resmi olarak okunur.
ImageProvider pickedImageProvider(XFile file) {
  final bytes = _memoryBytes[file];
  if (bytes != null) return MemoryImage(bytes);
  return kIsWeb ? NetworkImage(file.path) : FileImage(File(file.path));
}

/// Bellekte hazırlanmış (ör. standarda getirilmiş) PNG logo. Yükleme onu
/// olduğu gibi gönderir, yeniden işlemez.
XFile preparedLogoFile(Uint8List png) {
  final f = XFile.fromData(png, name: 'logo.png', mimeType: 'image/png');
  _memoryBytes[f] = png;
  _logoChoice[f] = 'clean';
  return f;
}

/// Logo yüklenirken: kullanıcı orijinali mi, temizlenmiş hâli mi seçti?
/// null: seçim yapılmadı (eski akış; yükleme kendisi temizler).
String? pickedLogoChoice(XFile file) => _logoChoice[file];

/// Sponsor şeridinde "Koyu Zemin" seçilmiş logonun arkasındaki kutu rengi.
const kSponsorLogoDarkBox = Color(0xFF0F172A);

/// Sponsor şeridinde logonun arkasına koyu kutu konacak mı ("Koyu Zemin").
final _logoDarkBg = Expando<bool>();

/// Seçilen logo için "Koyu Zemin" seçildi mi?
bool pickedLogoDarkBg(XFile file) => _logoDarkBg[file] ?? false;

/// Seçilen logonun arka planını temizler ve hâlleri yan yana gösterip
/// hangisinin kalacağını sorar. Temizlenecek bir şey yoksa orijinal döner.
/// Pencere kapatılırsa `null` (logo değişmez).
///
/// Temizleme kenardan dolgu yapar; logonun çerçevesinde boşluk varsa
/// içteki beyazlar da silinebilir. Bu yüzden seçim kullanıcıya bırakılır.
///
/// [onWhite]: logo beyaz zeminde gösterilecek (sponsor şeridi). Önizlemeler
/// beyaz zeminde çizilir; logo neredeyse tamamen beyazsa "Koyu Logo" ve
/// "Koyu Zemin" seçenekleri de sunulur.
Future<XFile?> preparePickedLogo(
  BuildContext context,
  XFile picked, {
  bool onWhite = false,
}) async {
  Uint8List? png;
  Uint8List? original;
  Uint8List? dark;
  try {
    original = await picked.readAsBytes();
    png = await compute(removeLogoBackground, original);
    if (onWhite) {
      final base = png ?? original;
      if (await compute(isLightLogo, base)) {
        dark = await compute(darkenLightLogo, base);
      }
    }
  } catch (e) {
    debugPrint('Logo arka planı kaldırılamadı: $e');
  }
  if (original == null || (png == null && dark == null) || !context.mounted) {
    _logoChoice[picked] = 'original';
    return picked;
  }
  _memoryBytes[picked] = original;
  _logoChoice[picked] = 'original';

  XFile memFile(Uint8List bytes) {
    final f = XFile.fromData(bytes, name: 'logo.png', mimeType: 'image/png');
    _memoryBytes[f] = bytes;
    _logoChoice[f] = 'clean';
    return f;
  }

  // Açık renkli logoda (beyaz şeritte kaybolur) yalnız Koyu Logo / Koyu
  // Zemin sunulur; orijinal ve temizlenmiş hâli beyazda görünmez.
  final options = <Widget>[
    if (png != null && dark == null)
      _LogoOption(
        bytes: png,
        label: 'Arka Planı Temiz',
        hint: 'Zemin şeffaf',
        onWhite: onWhite,
        onTap: (ctx) => Navigator.pop(ctx, memFile(png!)),
      ),
    if (dark == null)
      _LogoOption(
        bytes: original,
        label: 'Orijinal',
        hint: 'Olduğu gibi',
        onWhite: onWhite,
        onTap: (ctx) => Navigator.pop(ctx, picked),
      ),
    if (dark != null) ...[
      _LogoOption(
        bytes: dark,
        label: 'Koyu Logo',
        hint: 'Renkler ters çevrilir',
        onWhite: onWhite,
        onTap: (ctx) => Navigator.pop(ctx, memFile(dark!)),
      ),
      _LogoOption(
        bytes: png ?? original,
        label: 'Koyu Zemin',
        hint: 'Arkasına koyu kutu',
        onWhite: onWhite,
        darkBox: true,
        onTap: (ctx) {
          final f = png == null ? picked : memFile(png);
          _logoDarkBg[f] = true;
          Navigator.pop(ctx, f);
        },
      ),
    ],
  ];

  final note = dark != null
      ? 'Logonuz açık renkli; beyaz şeritte ve gol videolarının sponsor '
            'bandında görünmez. Koyu Logo ya da Koyu Zemin seçin.'
      : 'Temizlemede logonun içindeki beyaz alanlar da silinebilir. '
            'Bozuk görünüyorsa orijinali seçin.';

  return showDialog<XFile>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20),
      child: AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(ctx),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
          decoration: adminDialogDecoration(),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AdminDialogHeader(
                  icon: Icons.auto_fix_high_rounded,
                  title: 'Logo Görünümü',
                  subtitle: 'Uygulamada hangisi kullanılsın?',
                ),
                const SizedBox(height: 16),
                for (var i = 0; i < options.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: options[i]),
                      const SizedBox(width: 12),
                      Expanded(
                        child: i + 1 < options.length
                            ? options[i + 1]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  note,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Seçim kutusu: logo, uygulamada nasıl görünecekse öyle (koyu zemin; ya da
/// [onWhite] ise şeritteki gibi beyaz zemin, [darkBox] ise koyu kutu içinde).
class _LogoOption extends StatelessWidget {
  const _LogoOption({
    required this.bytes,
    required this.label,
    required this.hint,
    required this.onTap,
    this.onWhite = false,
    this.darkBox = false,
  });

  final Uint8List bytes;
  final String label;
  final String hint;
  final void Function(BuildContext ctx) onTap;
  final bool onWhite;
  final bool darkBox;

  @override
  Widget build(BuildContext context) {
    Widget preview = Image.memory(bytes, fit: BoxFit.contain);
    if (darkBox) {
      preview = Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: kSponsorLogoDarkBox,
          borderRadius: BorderRadius.circular(8),
        ),
        child: preview,
      );
    }
    if (onWhite) {
      preview = Container(
        padding: const EdgeInsets.all(10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
        ),
        child: preview,
      );
    }
    return Material(
      color: const Color(0xFF0F172A),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => onTap(context),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kAdminAccent.withValues(alpha: 0.35)),
          ),
          child: Column(
            children: [
              AspectRatio(aspectRatio: onWhite ? 1.5 : 1, child: preview),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kAdminMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bellekte kesilmiş (kadrajı ayarlanmış) JPEG fotoğraf; önizleme web'de de
/// baytlardan okunur.
XFile preparedPhotoFile(Uint8List jpg) {
  final f = XFile.fromData(jpg, name: 'photo.jpg', mimeType: 'image/jpeg');
  _memoryBytes[f] = jpg;
  return f;
}
