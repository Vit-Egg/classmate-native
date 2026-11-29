import 'package:classmate/app/notifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('první běh jen zapíše stav, další oznámí jen nové', () {
    final first = diffSeen(['a', 'b'], (x) => x, null);
    expect(first.fresh, isEmpty);
    expect(first.seen, {'a', 'b'});
    final next = diffSeen(['a', 'b', 'c'], (x) => x, first.seen);
    expect(next.fresh, ['c']);
    expect(diffSeen(['a', 'b', 'c'], (x) => x, next.seen).fresh, isEmpty);
  });
}
