import 'package:flutter/material.dart';

import 'tokens.g.dart';

export 'tokens.g.dart';

const String fontBody = 'InstrumentSans';
const String fontDisplay = 'BricolageGrotesque';

/// Šířka, pod kterou web přepíná na mobilní rozložení (@media (max-width: 860px)).
const double cmMobileBreakpoint = 860;

/// Motiv Classmate dostupný přes `context.cm` – barvy a typografie 1:1 s globals.css.
class CmTheme extends ThemeExtension<CmTheme> {
  const CmTheme({required this.c, required this.dark});

  final CmColors c;
  final bool dark;

  List<BoxShadow> get shadow => dark ? cmShadowDark : cmShadowLight;

  /// body { font-size: 15px; line-height: 1.4 }
  TextStyle get body => TextStyle(fontFamily: fontBody, fontSize: 15, height: 1.4, color: c.text);

  /// .brand-name
  TextStyle get brand => TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: 25, letterSpacing: -0.045 * 25, height: 1, color: c.text);

  /// h1.title (na mobilu 32px)
  TextStyle title(bool mobile) {
    final size = mobile ? 32.0 : 40.0;
    return TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w800, fontSize: size, letterSpacing: -0.045 * size, height: 1.05, color: c.text);
  }

  /// h2.section
  TextStyle get section => TextStyle(fontFamily: fontDisplay, fontWeight: FontWeight.w700, fontSize: 17, letterSpacing: -0.02 * 17, color: c.text);

  /// .subtitle / .eyebrow
  TextStyle get subtitle => TextStyle(fontFamily: fontBody, fontSize: 14, height: 1.4, color: c.muted);

  @override
  CmTheme copyWith({CmColors? c, bool? dark}) => CmTheme(c: c ?? this.c, dark: dark ?? this.dark);

  @override
  CmTheme lerp(CmTheme? other, double t) => t < 0.5 || other == null ? this : other;
}

extension CmThemeX on BuildContext {
  CmTheme get cm => Theme.of(this).extension<CmTheme>()!;
  bool get isMobile => MediaQuery.sizeOf(this).width <= cmMobileBreakpoint;
}

CmAccent accentById(String id) => cmAccents.firstWhere((a) => a.id == id, orElse: () => cmAccents.first);

ThemeData buildTheme({required bool dark, required String accentId}) {
  final a = accentById(accentId);
  final c = (dark ? cmDark : cmLight).withAccent(dark ? a.dark : a.light);
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: c.accent,
    onPrimary: c.accentInk,
    secondary: c.accent,
    onSecondary: c.accentInk,
    error: c.danger,
    onError: c.surface,
    surface: c.surface,
    onSurface: c.text,
  );
  final base = TextStyle(fontFamily: fontBody, color: c.text);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    fontFamily: fontBody,
    textTheme: TextTheme(
      bodyMedium: base.copyWith(fontSize: 15, height: 1.4),
      bodyLarge: base.copyWith(fontSize: 15, height: 1.4),
      bodySmall: base.copyWith(fontSize: 13, color: c.muted),
      labelLarge: base.copyWith(fontSize: 15),
    ),
    textSelectionTheme: TextSelectionThemeData(selectionColor: c.accent.withValues(alpha: 0.35), cursorColor: c.accent),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: c.surface2,
    dividerColor: c.border,
    extensions: [CmTheme(c: c, dark: dark)],
  );
}
