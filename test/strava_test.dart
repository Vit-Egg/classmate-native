import 'package:classmate/data/strava/strava.dart';
import 'package:classmate/features/obedy/obedy_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('jídelníček ze Strava.cz: dny, polévka, objednávka, zavřeno, prázdná místa', () {
    final days = parseMenu({
      'table0': [
        {'datum': '01.12.2026', 'druh': 'PO', 'druh_popis': 'Polévka', 'nazev': 'Bramboračka', 'veta': '11', 'cena': '0'},
        {
          'datum': '01.12.2026',
          'druh': 'O1',
          'druh_popis': 'Oběd 1',
          'nazev': 'Svíčková, knedlík',
          'veta': '12',
          'cena': '82,50',
          'pocet': 1,
          'omezeniObj': {'obj': '', 'zm': 'Z'},
          'alergeny': [
            ['1', 'lepek'],
            ['7', 'mléko'],
          ],
          'casKonec': '2026-11-30T23:59:00+01:00',
        },
        {'datum': '01.12.2026', 'druh': 'O2', 'druh_popis': 'Oběd 2', 'nazev': 'Oběd 2', 'veta': '13'},
        {'datum': '2026-12-02', 'omezeniObj': {'den': 'VP'}},
      ],
      'x': [],
    });
    expect(days.map((d) => d.date), ['2026-12-01', '2026-12-02']);
    expect(days.first.meals.length, 2);
    final soup = days.first.meals.first, lunch = days.first.meals.last;
    expect(soup.soup, true);
    expect(lunch.ordered, true);
    expect(lunch.canOrder, true);
    expect(lunch.canCancel, false);
    expect(lunch.price, 82.5);
    expect(lunch.allergens, ['lepek', 'mléko']);
    expect(isLunch(lunch), true);
    expect(days.last.closed, true);
    expect(kc(82.5), '82,50 Kč');
    expect(kc(80), '80 Kč');
  });
}
