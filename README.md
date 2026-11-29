# Classmate nativní

Nativní **Classmate pro Windows (.exe) a Android (.apk)** ve Flutteru. Vypadá jako starý Classmate, napojuje se přímo na Bakaláře a Strava.cz a volitelně na server třídního Classmate. Plán: [PLAN.md](PLAN.md).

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
