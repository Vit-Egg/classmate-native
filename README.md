# Classmate nativní

Nativní **Classmate pro Windows (.exe) a Android (.apk)** ve Flutteru. Vypadá jako původní Classmate, napojuje se přímo na Bakaláře a Strava.cz a volitelně na [Classmate třídy](https://github.com/Vit-Egg/classmate).

**Stažení:** [classmate.buzz](https://classmate.buzz) · **Licence:** open source, [MIT](LICENSE) · Přehled všech verzí: [Vit-Egg/classmate.cz](https://github.com/Vit-Egg/classmate.cz)

## Instalace

Hotové balíčky jsou ve [Vydáních (Releases)](https://github.com/Vit-Egg/classmate-native/releases/latest):

- **Windows:** `Classmate-Setup-<verze>.exe` (instalace jen pro tebe, bez práv správce), nebo přenosný `…-windows-portable.zip`.
- **Android:** `Classmate-<verze>-android-arm64.apk` (většina telefonů), případně univerzální `…-android.apk`.
  Starou aplikaci Classmate je potřeba nejdřív odinstalovat (nový podpisový klíč).

Aplikace sama hlídá nová vydání a nabídne aktualizaci. Na Androidu je i widget **Classmate – Dnes** (rozvrh s příští hodinou, testy a úkoly).

## Co umí

- Bakaláři přímo ze zařízení (rozvrh, známky, absence, Komens, oznámení o novinkách), Strava.cz.
- Poznámky s nativním editorem (Markdown zkratky, LaTeX, tabulky, obrázky) a tabulemi na kreslení (formát Excalidraw jako na webu).
- Volitelné připojení ke Classmate třídy (přihlášení v prohlížeči): úkoly a testy třídy, nástěnka, pokladna, služby, spolužáci
  a synchronizace vlastních poznámek, úkolů, testů a událostí (na serveru soukromé).

## Vývoj

Potřeba: Flutter (stable), Visual Studio s úlohou „Vývoj desktopových aplikací v C++“, Android SDK + JDK 17, Node.js (generátory).

```bash
flutter pub get
flutter run -d windows        # nebo -d <android zařízení>
flutter build windows         # build/windows/x64/runner/Release/
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
```

## Vzhled z webu

Barvy, motivy a ikony se negenerují ručně, ale z webu starého Classmate (`classmate-for-selfhosting/full`):

```bash
node tool/gen_theme.mjs [cesta/k/full]   # lib/theme/tokens.g.dart z globals.css a lib/theme.ts
node tool/gen_icons.mjs [cesta/k/full]   # assets/icons/*.svg a lib/theme/icons.g.dart z components/Icon.tsx
```

Písma Bricolage Grotesque a Instrument Sans jsou v `assets/fonts` (licence SIL OFL, `assets/fonts/OFL.txt`).

## Struktura

| Složka | Obsah |
|---|---|
| `lib/app/` | aplikace, router, rozložení (postranní menu / spodní lišta), položky menu |
| `lib/theme/` | motiv (tokeny z webu), ikony |
| `lib/widgets/` | základní prvky webu: karta, nadpis stránky, prázdný stav |
| `lib/features/` | stránky |
| `lib/data/` | nastavení, později Bakaláři, Strava, třída, databáze |
| `tool/` | generátory z webu |

## Přispívání

Chyby a nápady hlas přes [Issues](https://github.com/Vit-Egg/classmate-native/issues), úpravy posílej jako pull request. Před odesláním spusť `flutter analyze` a `flutter test`.

Vydání sestavují skripty `tool/package_windows.ps1` a `tool/package_android.ps1` (do složky `dist/`). Android balíčky se podepisují vlastním klíčem, který v repozitáři není (`android/key.properties`); bez něj se sestaví s ladicím podpisem.

## Upozornění, podmínky a soukromí

Classmate je open source pod licencí MIT, bez jakýchkoli záruk: **používáš ho na vlastní nebezpečí**. Je to neoficiální projekt,
není od školy, Bakalářů ani Strava.cz. Podmínky používání a ochranu osobních údajů najdeš v [PODMINKY.md](PODMINKY.md) a na [classmate.cz/podminky](https://classmate.buzz/podminky).

## Licence

Open source pod licencí [MIT](LICENSE). Vzhled a texty vycházejí z původního Classmate, který vytvořil **Šimon Plojhar** ([plojharsim.cz](https://plojharsim.cz)). Classmate není oficiální aplikací žádné školy ani firmy; napojení na Bakaláře a Strava.cz používá neoficiální rozhraní jejich mobilních aplikací.
