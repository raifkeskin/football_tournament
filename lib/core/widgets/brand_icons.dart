import 'package:flutter/widgets.dart';

/// Marka logoları (Font Awesome Free 7 Brands; simgeler CC BY 4.0, yazı tipi
/// SIL OFL 1.1 — assets/fonts/LICENSE-FontAwesome.txt). font_awesome_flutter
/// paketi kullanılmadığı hâlde iki yazı tipini (~490 KB) uygulamaya
/// ekliyordu; yalnız marka yazı tipi bizde, derlemede bu simgelere küçülür.
class BrandIcons {
  BrandIcons._();

  static const youtube = IconData(0xf167, fontFamily: 'FABrands');
  static const whatsapp = IconData(0xf232, fontFamily: 'FABrands');
  static const instagram = IconData(0xf16d, fontFamily: 'FABrands');
}

/// Marka logosu. FaIcon gibi glifin kendi genişliğinde çizilir (Icon kare
/// kutuya oturtur; logolar eski görünümüyle aynı kalsın).
class BrandIcon extends StatelessWidget {
  const BrandIcon(this.icon, {super.key, this.color, this.size});

  final IconData icon;
  final Color? color;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return ExcludeSemantics(
      child: RichText(
        overflow: TextOverflow.visible,
        textDirection: Directionality.of(context),
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            inherit: false,
            color: color ?? theme.color,
            fontSize: size ?? theme.size ?? 24,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            height: 1.0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
      ),
    );
  }
}
