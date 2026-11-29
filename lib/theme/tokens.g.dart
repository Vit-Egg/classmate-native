// VYGENEROVÁNO nástrojem tool/gen_theme.mjs z globals.css a lib/theme.ts starého Classmate. Neupravovat ručně.
// ignore_for_file: constant_identifier_names
import 'package:flutter/painting.dart';

/// Barvy jednoho motivu (světlý nebo tmavý) – odpovídají CSS proměnným v :root.
class CmColors {
  const CmColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.muted,
    required this.accent,
    required this.accentInk,
    required this.accentSoft,
    required this.btn,
    required this.btnInk,
    required this.danger,
    required this.warn,
    required this.hGray,
    required this.hPurple,
    required this.hGreen,
    required this.hAmber,
    required this.hBlue,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color surface3;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color muted;
  final Color accent;
  final Color accentInk;
  final Color accentSoft;
  final Color btn;
  final Color btnInk;
  final Color danger;
  final Color warn;
  final Color hGray;
  final Color hPurple;
  final Color hGreen;
  final Color hAmber;
  final Color hBlue;

  CmColors withAccent(CmAccentShade a) => CmColors(
        bg: bg,
        surface: surface,
        surface2: surface2,
        surface3: surface3,
        border: border,
        borderStrong: borderStrong,
        text: text,
        muted: muted,
        accent: a.color,
        accentInk: a.ink,
        accentSoft: a.soft,
        btn: btn,
        btnInk: btnInk,
        danger: danger,
        warn: warn,
        hGray: hGray,
        hPurple: hPurple,
        hGreen: hGreen,
        hAmber: hAmber,
        hBlue: hBlue,
      );
}

const cmLight = CmColors(
  bg: Color(0xFFF4F2EE),
  surface: Color(0xFFFFFFFF),
  surface2: Color(0xFFECEAE5),
  surface3: Color(0xFFE4E1DB),
  border: Color(0x12000000),
  borderStrong: Color(0x24000000),
  text: Color(0xFF16181B),
  muted: Color(0xFF6B6F76),
  accent: Color(0xFF0E7C56),
  accentInk: Color(0xFFFFFFFF),
  accentSoft: Color(0xFFDCF2E8),
  btn: Color(0xFF15181B),
  btnInk: Color(0xFFFFFFFF),
  danger: Color(0xFFD6402C),
  warn: Color(0xFFA8680A),
  hGray: Color(0xFF6C7480),
  hPurple: Color(0xFF7D4A8C),
  hGreen: Color(0xFF4A8A58),
  hAmber: Color(0xFFC08A0A),
  hBlue: Color(0xFF2F7EA6),
);

const cmDark = CmColors(
  bg: Color(0xFF0F1013),
  surface: Color(0xFF181A1E),
  surface2: Color(0xFF212429),
  surface3: Color(0xFF2A2D33),
  border: Color(0x12FFFFFF),
  borderStrong: Color(0x29FFFFFF),
  text: Color(0xFFF1F2F4),
  muted: Color(0xFF8D939C),
  accent: Color(0xFF4AE0A0),
  accentInk: Color(0xFF04251A),
  accentSoft: Color(0xFF123B2D),
  btn: Color(0xFFEEEFF1),
  btnInk: Color(0xFF14161A),
  danger: Color(0xFFF27D6B),
  warn: Color(0xFFE8B13C),
  hGray: Color(0xFF8A93A1),
  hPurple: Color(0xFFA266B8),
  hGreen: Color(0xFF56A468),
  hAmber: Color(0xFFD9A21B),
  hBlue: Color(0xFF3B8DB8),
);

/// --radius
const double cmRadius = 22;

/// --shadow (světlý motiv; tmavý je bez stínu)
const List<BoxShadow> cmShadowLight = [BoxShadow(color: Color(0x0A000000), offset: Offset(0, 1), blurRadius: 2)];
const List<BoxShadow> cmShadowDark = [];

class CmAccentShade {
  const CmAccentShade(this.color, this.ink, this.soft);
  final Color color;
  final Color ink;
  final Color soft;
}

class CmAccent {
  const CmAccent(this.id, this.name, this.light, this.dark);
  final String id;
  final String name;
  final CmAccentShade light;
  final CmAccentShade dark;
}

const List<CmAccent> cmAccents = [
  CmAccent('mint', 'Máta', CmAccentShade(Color(0xFF0E7C56), Color(0xFFFFFFFF), Color(0xFFDCF2E8)), CmAccentShade(Color(0xFF4AE0A0), Color(0xFF04251A), Color(0xFF123B2D))),
  CmAccent('blue', 'Modrá', CmAccentShade(Color(0xFF1D63D6), Color(0xFFFFFFFF), Color(0xFFDCE8FB)), CmAccentShade(Color(0xFF6AA9FF), Color(0xFF04162E), Color(0xFF14284A))),
  CmAccent('cyan', 'Azurová', CmAccentShade(Color(0xFF0B7F8C), Color(0xFFFFFFFF), Color(0xFFD6EEF1)), CmAccentShade(Color(0xFF4CD3E0), Color(0xFF02262B), Color(0xFF123238))),
  CmAccent('violet', 'Fialová', CmAccentShade(Color(0xFF6D3FD1), Color(0xFFFFFFFF), Color(0xFFE8DFFA)), CmAccentShade(Color(0xFFB794FF), Color(0xFF1A0B36), Color(0xFF2A1D4D))),
  CmAccent('pink', 'Růžová', CmAccentShade(Color(0xFFC2307A), Color(0xFFFFFFFF), Color(0xFFFADCEA)), CmAccentShade(Color(0xFFFF8FC3), Color(0xFF3A0720), Color(0xFF3F1730))),
  CmAccent('red', 'Červená', CmAccentShade(Color(0xFFC93A2D), Color(0xFFFFFFFF), Color(0xFFFADCD9)), CmAccentShade(Color(0xFFFF7A70), Color(0xFF330806), Color(0xFF3F1B19))),
  CmAccent('orange', 'Oranžová', CmAccentShade(Color(0xFFC2570A), Color(0xFFFFFFFF), Color(0xFFFBE4D0)), CmAccentShade(Color(0xFFFFA04D), Color(0xFF2E1500), Color(0xFF3D2610))),
  CmAccent('yellow', 'Žlutá', CmAccentShade(Color(0xFF8F6D00), Color(0xFFFFFFFF), Color(0xFFF6ECC8)), CmAccentShade(Color(0xFFF2CC3C), Color(0xFF2B2100), Color(0xFF3A3012))),
  CmAccent('graphite', 'Grafit', CmAccentShade(Color(0xFF3A3F47), Color(0xFFFFFFFF), Color(0xFFE4E6EA)), CmAccentShade(Color(0xFFD4D7DD), Color(0xFF15171A), Color(0xFF2A2D33))),
];
