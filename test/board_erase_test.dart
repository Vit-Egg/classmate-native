import 'package:classmate/data/notes/board_scene.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('guma vyřízne jen oblast z čáry a zbytek nechá', () {
    final line = newLinear('line', 0, 0, 100, 0, '#000000', 2);
    final res = eraseFromPolyline(line, 50, 0, 10);
    expect(res, isNotNull);
    expect(res!.length, 2);
    final (x1, _, w1, _) = elementRect(res[0]);
    final (x2, _, w2, _) = elementRect(res[1]);
    expect(x1, closeTo(0, 0.01));
    expect(x1 + w1, lessThan(41));
    expect(x2, greaterThan(59));
    expect(x2 + w2, closeTo(100, 0.01));
  });

  test('guma mimo čáru nic nezmění', () {
    final line = newLinear('line', 0, 0, 100, 0, '#000000', 2);
    expect(eraseFromPolyline(line, 50, 40, 10), isNull);
  });

  test('guma na konci čáry ji zkrátí na jeden kus', () {
    final line = newLinear('line', 0, 0, 100, 0, '#000000', 2);
    final res = eraseFromPolyline(line, 100, 0, 10);
    expect(res!.length, 1);
  });
}
