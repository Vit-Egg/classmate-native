import 'package:classmate/theme/cm_theme.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('barvy odpovídají globals.css starého Classmate', () {
    expect(cmLight.bg, const Color(0xFFF4F2EE));
    expect(cmDark.bg, const Color(0xFF0F1013));
    expect(cmLight.accent, const Color(0xFF0E7C56));
    expect(cmRadius, 22);
  });

  test('výchozí motiv je máta', () {
    expect(accentById('neexistuje').id, 'mint');
    expect(cmAccents.length, 9);
  });
}
