import 'package:flutter/painting.dart';

import 'tokens.g.dart';

/// Barvy předmětů (--h-gray … --h-blue). Výchozí přiřazení podle názvu je stejné jako hueFor() v sync.ts.
enum Hue { gray, purple, green, amber, blue }

Hue hueFor(String name) {
  var sum = 0;
  for (final r in name.runes) {
    sum += r > 0xFFFF ? ((r - 0x10000) >> 10) + 0xD800 : r; // JS charCodeAt(0) vrací u znaků mimo BMP první polovinu páru
  }
  return Hue.values[sum % Hue.values.length];
}

extension HueColor on CmColors {
  Color hue(Hue h) => switch (h) {
        Hue.gray => hGray,
        Hue.purple => hPurple,
        Hue.green => hGreen,
        Hue.amber => hAmber,
        Hue.blue => hBlue,
      };
}

/// color-mix(in srgb, a p%, b)
Color mix(Color a, double p, Color b) => Color.lerp(b, a, p)!;
