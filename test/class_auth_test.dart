import 'package:classmate/data/classroom/class_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PKCE S256: BASE64URL(SHA-256(verifier)) bez =, stejně jako server (ověřeno i v Pythonu)', () {
    expect(ClassClient.pkceChallenge('dBjftJeZ4CVP-mJ92K9DdPpgzmS4Vu5SubV6lRZT8Vg'), 'lSHPq6pUJA86-dwqwP9-128DnB2tF9TqzO7k8c7rM4I');
  });

  test('adresa třídy: doplní https, ořízne cestu, odmítne http', () {
    expect(ClassClient.normalizeUrl('classmate.cz'), 'https://classmate.cz');
    expect(ClassClient.normalizeUrl('https://classmate.cz/dnes?x=1'), 'https://classmate.cz');
    expect(() => ClassClient.normalizeUrl('http://classmate.cz'), throwsA(anything));
  });
}
