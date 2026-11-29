import 'package:classmate/app/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('porovnání verzí', () {
    expect(isNewer('v2.0.1', '2.0.0'), isTrue);
    expect(isNewer('2.0.10', '2.0.9'), isTrue);
    expect(isNewer('v2.0.0', '2.0.0'), isFalse);
    expect(isNewer('1.9.9', '2.0.0'), isFalse);
    expect(isNewer('v2.1', '2.0.5'), isTrue);
  });

  test('výběr souboru z vydání', () {
    final names = ['Classmate-2.0.1-android.apk', 'Classmate-2.0.1-android-arm64.apk', 'Classmate-Setup-2.0.1.exe', 'Classmate-2.0.1-windows-portable.zip'];
    expect(pickAsset(names, android: true, arm64: true), 'Classmate-2.0.1-android-arm64.apk');
    expect(pickAsset(names, android: true, arm64: false), 'Classmate-2.0.1-android.apk');
    expect(pickAsset(names, android: false, arm64: false), 'Classmate-Setup-2.0.1.exe');
  });
}
