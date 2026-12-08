import 'package:classmate/data/classroom/class_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PKCE S256: BASE64URL(SHA-256(verifier)) bez =, stejně jako server (ověřeno i v Pythonu)', () {
    expect(ClassClient.pkceChallenge('dBjftJeZ4CVP-mJ92K9DdPpgzmS4Vu5SubV6lRZT8Vg'), 'lSHPq6pUJA86-dwqwP9-128DnB2tF9TqzO7k8c7rM4I');
  });

  test('adresa třídy: doplní https, ořízne cestu, odmítne http', () {
    expect(ClassClient.normalizeUrl('trida.skola.cz'), 'https://trida.skola.cz');
    expect(ClassClient.normalizeUrl('https://trida.skola.cz/dnes?x=1'), 'https://trida.skola.cz');
    expect(() => ClassClient.normalizeUrl('http://trida.skola.cz'), throwsA(anything));
  });

  test('adresy projektu vedou na server třídy app.classmate.buzz', () {
    expect(ClassClient.normalizeUrl('classmate.cz'), 'https://app.classmate.buzz');
    expect(ClassClient.normalizeUrl('https://www.classmate.cz/dnes'), 'https://app.classmate.buzz');
    expect(ClassClient.normalizeUrl('app.classmate.cz'), 'https://app.classmate.buzz');
    expect(ClassClient.normalizeUrl('classmate.buzz'), 'https://app.classmate.buzz');
    expect(ClassClient.normalizeUrl('https://trida.skola.cz/'), 'https://trida.skola.cz');
  });
}
