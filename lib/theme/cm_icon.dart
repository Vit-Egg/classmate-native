import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

export 'icons.g.dart';

/// Ikona jako na webu (components/Icon.tsx): obrys 1.8 px, barva podle textu kolem.
class CmIcon extends StatelessWidget {
  const CmIcon(this.name, {super.key, this.size = 18, this.color});

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000);
    return SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
    );
  }
}
