# Classmate nativní – plán

Stav (2026-11-27 večer): nástroje nainstalované, **Windows .exe + instalátor a Android .apk se sestavují** (`tool\package_windows.ps1`, `tool\package_android.ps1` → `dist\`).

| Hotovo | Poznámka |
|---|---|
| Fáze 0 | motiv a ikony generované z webu, písma, postranní menu / spodní lišta, ikona aplikace, okno (velikost, minimum, jedna instance), instalátor Inno Setup, přenosný ZIP |
| Fáze 1 | Bakaláři (přihlášení, tokeny v DPAPI/Keystore, offline kopie), Rozvrh, Známky (předvídač, vysvědčení), Absence (grafy, hranice), Komunikace (Komens, nástěnka, odeslané, přílohy, psaní a odpovědi) |
| Fáze 2 | Dnes (pozdrav, osa dne, rozvrh / volno / zítřek, testy, úkoly, volitelné panely, úprava rozložení), osobní Úkoly (+ domácí úkoly z Bakalářů), Testy a zkoušení, Předměty (přehled i detail) |
| Fáze 3 | Obědy ze Strava.cz, Kalendář, připojení ke třídě (přihlášení + 2FA, úkoly a testy třídy s odškrtáváním, Nástěnka, Pokladna, Služby, Spolužáci – jen čtení) |
| Fáze 4 | Poznámky s nativním editorem (formátování, seznamy, úkoly, citace, kód, tabulky, obrázky, LaTeX, zpět/znovu, koš), Trofeje, F11 celá obrazovka, podpisový klíč pro Android |
| Zbývá | společné úpravy poznámek (Yjs), poznámky třídy, synchronizace osobních dat (třída / classmate-sync), Studium s AI, oznámení a widgety, auto-aktualizace |

## 1. Cíl

Nativní aplikace **Classmate pro Windows (.exe) a Android (.apk)**, která:

- **vypadá a chová se přesně jako starý Classmate** (vzor: `classmate-selfhost/full`): stejné menu, stránky, barvy, písma, zaoblení, animace, světlý i tmavý motiv, barva zvýraznění, sezónní motivy,
- je **sama napojená na Bakaláře** (rozvrh, suplování, známky, absence, Komunikace/Komens) a volitelně na **Strava.cz** (obědy) – přímo z telefonu/počítače, bez prostředníka,
- má **nativní editor poznámek** (žádný WebView), kompatibilní s poznámkami na serveru třídy včetně společných úprav v reálném čase,
- se **dobrovolně připojí ke třídě** (server třídního Classmate, např. classmate.cz) – pak se do aplikace načtou úkoly, testy, poznámky, kalendář, pokladna, nástěnka, služby atd. třídy,
- je **co nejsvižnější**: offline-first, okamžité spuštění z lokální databáze, žádné čekání na síť při přepínání stránek.

## 2. Technologie: Flutter

| Vrstva | Volba |
|---|---|
| Jazyk / UI | **Dart + Flutter** (stabilní kanál), jedno UI pro Windows i Android, kompilace do nativního kódu (AOT) |
| Stav aplikace | Riverpod |
| Lokální databáze | **drift** (SQLite) – offline cache Bakalářů, třídy i osobních dat |
| HTTP | `dio` (cookies pro Bakaláře/Strava, Bearer pro třídu), SSE klient pro živé změny |
| Tajné údaje | `flutter_secure_storage` → Windows DPAPI, Android Keystore |
| Společné úpravy poznámek | **yrs** (Rust port Yjs, binárně kompatibilní) přes `flutter_rust_bridge` |
| Vzorce | `flutter_math_fork` (KaTeX v Dartu) |
| Grafy (známky, absence) | `fl_chart` |
| Oznámení | Android: FCM (už je na serveru) + lokální; Windows: toast + ikona v oznamovací oblasti |
| Widgety | Android: `home_widget` (+ malý kus Kotlinu, převzato ze stávající `classmate-app`) |

Proč Flutter: vlastní vykreslování = jde napodobit web do pixelu na obou platformách; nativní výkon; jeden kód.

## 3. Dva režimy

| | **Bez třídy** (výchozí) | **Se třídou** (volitelně) |
|---|---|---|
| Bakaláři, Strava | ✓ přímo ze zařízení | ✓ přímo ze zařízení (do třídy se **nic** z Bakalářů neposílá) |
| Úkoly, testy, poznámky, předměty, kalendář | osobní, uložené v zařízení | osobní **+ třídní** ze serveru (rozlišené štítkem) |
| Nástěnka, pokladna, služby, spolužáci, žebříček | – | ✓ ze serveru třídy |
| Synchronizace osobních dat mezi Windows a Androidem | volitelně přes **vlastní sync server** (viz 3.1), jinak export/import | volitelně přes **server třídy** nebo přes vlastní sync server |
| Účet | žádný (nebo účet na vlastním sync serveru) | e-mail + heslo (+2FA) třídního Classmate → token zařízení |

Připojení ke třídě: Nastavení → **Připojit ke třídě** → adresa serveru (nebo QR z pozvánky) → přihlášení. Odpojením se třídní data z zařízení smažou, osobní zůstanou.

### 3.1 Synchronizace osobních dat

Nastavení → **Synchronizace** – uživatel vybere jednu možnost:

1. **Vypnuto** – data jen v zařízení.
2. **Přes server třídy** (jen když je připojena třída) – osobní úkoly, testy a poznámky se ukládají na server třídy jako soukromé položky uživatele (to server už umí: osobní poznámky a úkoly patří jen autorovi).
3. **Přes vlastní server – `classmate-sync`** – nový **malý** server, mnohem lehčí než `classmate-for-selfhosting/full`:
   - jeden kontejner (Docker), Dart nebo Node + SQLite, pár MB paměti, bez webového rozhraní (jen stránka se stavem a QR pro spárování),
   - jeden účet, zařízení se párují QR kódem / jednorázovým kódem → token zařízení,
   - API: `POST /sync/push`, `GET /sync/pull?since=…` (záznamy se časovou značkou a verzí), `PUT/GET /blobs/:hash` (obrázky, nahrávky), SSE `/events` pro okamžité změny, Yjs aktualizace poznámek,
   - volitelně **šifrování end-to-end** (klíč jen v zařízeních, server vidí jen šifrovaná data),
   - Bakaláři ani Strava se přes něj **nesynchronizují** (každé zařízení se přihlašuje samo), jen osobní data a nastavení.
   - Bude v novém repu jako složka `sync-server/` + `docker-compose.yml`, nasazení na CasaOS stejně jako lite.

Synchronizační vrstva v aplikaci je jedna (fronta změn + verze záznamů); servery třídy a `classmate-sync` jsou dva „cíle“ se stejným rozhraním v kódu.

## 4. Vzhled 1:1 se starým Classmate

1. **Design tokeny**: skript přečte `:root` z `classmate-selfhost/full/src/app/globals.css` (páry `light-dark(…)`, `--radius: 22px`, `--h-*` barvy předmětů, akcenty z `AccentPicker`, sezóny `data-season`) a vygeneruje `lib/theme/tokens.g.dart`. Když se web změní, tokeny se přegenerují.
2. **Písma**: Bricolage Grotesque (nadpisy) a Instrument Sans (text) přibalená v aplikaci (licence OFL), stejné velikosti a `letter-spacing` jako v CSS.
3. **Ikony**: SVG cesty z `components/Icon.tsx` se převedou na vlastní ikonový font / `CustomPainter`, aby byly totožné.
4. **Rozložení**: stejné jako web – postranní menu (`Sidebar.tsx`, skupiny Hlavní/Další, varianty Učení/Administrativa/Nástroje) na širokém okně; pod 860 px mobilní rozložení jako web (spodní lišta, `MobileDays`, `WeekSwipe`).
5. **Kontrola přesnosti**: pro každou stránku snímek webu (Playwright, šířky 390 a 1280 px, světlý i tmavý) vs. snímek aplikace (Flutter golden testy) a porovnání po pixelech. Cíl: rozdíl jen v antialiasingu.

## 5. Stránky (podle menu starého Classmate)

| Stránka | Data bez třídy | Data se třídou | Fáze |
|---|---|---|---|
| Dnes | Bakaláři (rozvrh, suplování, nové známky, Komens), osobní úkoly/testy, obědy | + třídní úkoly/testy, nástěnka, služby, zvonění | 2 |
| Rozvrh | Bakaláři (stálý, aktuální, suplování, týdny) | + štítky třídy u hodin | 1 |
| Kalendář | Bakaláři akce + osobní | + třídní kalendář | 3 |
| Úkoly | osobní | + třídní (hotovo/nehotovo za mě) | 2 |
| Testy a zkoušení | osobní | + třídní | 2 |
| Studium (AI) | vlastní klíč Gemini v zařízení | AI přes server třídy | 6 |
| Komunikace (Komens) | Bakaláři, přílohy | – | 1 |
| Obědy | Strava.cz (jídelníček, kredit, objednávky) | – | 3 |
| Předměty | z Bakalářů + osobní | + třídní | 2 |
| Poznámky | osobní (v zařízení) | + třídní, sdílené, společné úpravy | 4–5 |
| Známky | Bakaláři: průměry, grafy, rozložení, předpověď (`MarkPredictor`) | – | 1 |
| Trofeje | počítané v zařízení | + ze serveru | 6 |
| Absence | Bakaláři, grafy, limit | – | 1 |
| Nástěnka, Pokladna, Služby, Spolužáci | – | ze serveru třídy (platba kartou přes Stripe v prohlížeči) | 3 |
| Nastavení | motiv, akcent, Bakaláři, Strava, připojení ke třídě, oznámení | + 2FA, zařízení | 1–3 |

Vynechané: Správa, Widgety (webové vložení), registrace, Todoist a MCP. **Tréninkový deník až později** – v této verzi se s ním nepočítá (menu ho nezobrazí).

## 6. Bakaláři a Strava (přímo ze zařízení)

- Převod `classmate-selfhost/full/src/lib/bakalari.ts`, `bk.ts` a `normalize.ts` do Dartu: přihlášení (`/api/login`, password grant), obnova tokenu, `/api/3/timetable/actual|permanent`, `/substitutions`, `/marks`, `/absence/student`, `/komens/messages/*`, přílohy, akce.
- **Heslo se neukládá**, jen refresh token v DPAPI/Keystore. Výběr školy: zadání adresy nebo vyhledání v seznamu škol Bakalářů.
- Stejná ochrana jako na serveru (jen https, žádné vnitřní adresy).
- Synchronizace: při spuštění, při návratu do aplikace a na pozadí (Android WorkManager ~15 min, Windows při běhu v oznamovací oblasti). Nové známky / suplování / Komens → lokální oznámení.
- Strava.cz: převod klienta z `full` (jídelníček, kredit, objednávka/zrušení jen na pokyn uživatele).
- Upozornění v aplikaci a README: neoficiální klient, data zůstávají v zařízení.

## 7. Připojení ke třídě (server třídního Classmate)

Server už má většinu potřebného:

- `POST /api/v1/auth/login` + `/auth/2fa` → token zařízení, `GET /auth/me`, `POST /auth/logout`, `/auth/devices`.
- REST `/api/v1`: Dnes, Rozvrh, Předměty, Úkoly, Testy, Poznámky, Kalendář, Nástěnka, Pokladna, Služby, Spolužáci, Trofeje, Zprávy, Synchronizace + `POST /tools/{nástroj}` pro zbytek.
- `/api/app/device`, `/inbox`, `/snapshot` pro push a widgety.

Aplikace: změny se ukážou hned (optimisticky), uloží se do fronty a odešlou; při konfliktu vyhrává server a aplikace to oznámí.

### Co se musí doplnit na serveru (`classmate-trida/classmate-server`)

1. **Bearer token i mimo `/api/v1`**: `getCurrentUser()` v cestách poznámek (`/poznamky/[id]/spoluprace`, `obrazek`, `audio`, `priloha`, `stahnout`) bere jen cookie → přidat ověření tokenu zařízení.
2. **Poznámka jako JSON**: API dnes vrací `markdown`. Přidat `GET/PUT /api/v1/notes/:id/doc` s ProseMirror JSON + číslem verze (kvůli konfliktům) a nahrávání obrázků přes API.
3. **Živé změny pro aplikaci**: SSE `GET /api/v1/events` (nový úkol, změna pokladny, zpráva…), aby Windows nemusel zjišťovat změny dotazováním.
4. Push pro Windows není potřeba (běží SSE, když je aplikace v oznamovací oblasti). FCM pro Android už je.

## 8. Nativní editor poznámek

Server ukládá poznámky jako **ProseMirror JSON** (schéma `lib/note-schema.ts`: StarterKit, Highlight, TaskList, TaskItem vnořené, TableKit, NoteImage) a společné úpravy jako **Yjs dokument** (pole `default`, protokol: SSE server→klient + POST s base64 aktualizacemi, `lib/collab.ts`).

Editor musí umět totéž co web (`NoteEditor.tsx`):

- odstavce, nadpisy 1–3, tučné, kurzíva, přeškrtnutí, kód, zvýraznění, odkazy,
- seznamy, **vnořené úkoly** se zaškrtáváním, citace, blok kódu, vodorovná čára,
- **tabulky** (přidat/odebrat řádek a sloupec, záhlaví),
- **obrázky** (vložení, přetažení, schránka; nahrání na server nebo uložení v zařízení),
- **LaTeX** jako text mezi `$…$` a `$$…$$`, vykreslený mimo kurzor (jako `latexSuite.ts`) včetně snippetů (`//` zlomek, `sq` odmocnina, `@a` α…) a Tab pro vyskočení,
- Markdown zkratky při psaní (`#`, `-`, `[]`, ```` ``` ````), zpět/znovu, hledání,
- **společné úpravy**: kurzory ostatních se jmény a barvami, stav připojení,
- historie verzí, koncept při výpadku sítě (`note-draft`), export.

Postup:

1. **Model dokumentu v Dartu** = ProseMirror JSON (uzly a značky 1:1 se schématem serveru). Vlastní editor nad tímto modelem (vlastní `RenderObject` / na základě `super_editor`; o základu rozhodne 2denní ověření v Fázi 4 – kritéria: tabulky, vnořené úkoly, IME a čeština na Windows, výkon na dlouhé poznámce).
2. **Bez spolupracovníků**: ukládání celého JSON s číslem verze (nový endpoint z bodu 7.2).
3. **Se spolupracovníky**: `yrs` drží Y.XmlFragment ve stejné struktuře jako `y-prosemirror/@tiptap/y-tiptap`; úpravy v editoru → Yjs operace → POST; příchozí SSE → změna modelu. Automatický test: dokument upravený z webu a z aplikace musí po synchronizaci dát stejný JSON.
4. **Tabule (Excalidraw)** a **nahrávky**: přehrávání nahrávek a zobrazení tabule nativně ve Fázi 5; kreslení na tabuli nativně později (vlastní kreslicí plátno ukládající formát Excalidraw).

## 9. Oznámení, widgety, pozadí

- **Android**: FCM pro třídu, lokální oznámení pro Bakaláře, trvalá notifikace „Zvonění za …“, widgety Teď / Rozvrh dnes / Úkoly / Testy (převzetí z `classmate-app`).
- **Windows**: ikona v oznamovací oblasti, toasty, volitelné spuštění po přihlášení do Windows, malé okno „Teď“ (odpočet do zvonění).

## 10. Sestavení a distribuce

- **Android .apk**: **nahrazuje stávající aplikaci**, ale **původní podpisový klíč neexistuje** (`classmate-release.jks` ani `keystore.properties` nejsou k dispozici). Android proto novou verzi nenainstaluje jako aktualizaci staré. Postup:
  - **nový klíč vytvořen 2026-11-27:** `android/classmate-native-release.jks` + heslo v `android/key.properties` (oba mimo git, **zálohovat mimo počítač** – bez nich nepůjde vydat další aktualizace). RSA 4096, alias `classmate`, platnost do roku 2081, otisk SHA-256 `DA:44:8E:7A:19:04:97:23:78:59:F0:53:CD:68:E0:9A:93:95:48:30:22:8A:0E:F3:22:97:B1:07:EA:9D:23:98`,
  - ID balíčku zůstane `cz.classmate.app` a `versionCode` vyšší než 1.0.24,
  - stará aplikace (verze ≤ 1.0.24) dostane přes `latest.json` poslední „aktualizaci“ = oznámení „Stáhni novou aplikaci, tuhle odinstaluj“ s odkazem; po odinstalaci se nová nainstaluje normálně,
  - na serveru se v `ANDROID_APP_CERTS` (`/.well-known/assetlinks.json`) vymění otisk certifikátu za nový.
  Funkce starého obalu (widgety, trvalá notifikace, sdílení, odkazy na server) musí nová aplikace umět taky.
- **Windows .exe**: instalátor (Inno Setup) → `Classmate-Setup.exe`, plus přenosná verze ve ZIPu. Bez certifikátu pro podepisování kódu ukáže Windows SmartScreen varování.
- **Aktualizace**: `latest.json` stejně jako u Android aplikace (kontrola při spuštění, stažení, ověření SHA-256).
- **GitHub Actions**: sestavení .apk a .exe při každém vydání.
- Kód v **novém repu `Vit-Egg/classmate-native`** (aplikace + `sync-server/`). Změny serveru třídy (bod 7) jdou do repa `Vit-Egg/classmate`.

## 11. Struktura projektu

```
classmate-native/
  lib/
    app/            navigace, rozložení (sidebar / mobil), router
    theme/          tokens.g.dart (generované), písma, ikony
    features/       dnes, rozvrh, kalendar, ukoly, testy, poznamky, znamky, absence, komunikace, obedy, predmety, trida…
    data/
      bakalari/     klient + normalizace (převod z TS)
      strava/
      classmate/    klient /api/v1, SSE, fronta změn
      db/           drift tabulky
    editor/         model ProseMirror, editor, LaTeX, tabulky, collab
  rust/             yrs most (flutter_rust_bridge)
  sync-server/      malý server pro synchronizaci osobních dat (classmate-sync)
  android/  windows/
  tool/             generátor tokenů a ikon z webu, porovnání snímků
  test/  integration_test/
```

## 12. Fáze

| Fáze | Obsah | Výsledek |
|---|---|---|
| 0 | Instalace nástrojů, kostra projektu, tokeny, písma, ikony, sidebar a mobilní rozložení, porovnání snímků | prázdný Classmate vypadající jako web, .exe + .apk |
| 1 | Bakaláři: přihlášení, Rozvrh, Známky (grafy), Absence, Komunikace; Nastavení | použitelná aplikace bez třídy |
| 2 | Dnes, osobní úkoly, testy, předměty (lokálně) | plnohodnotný „starý Classmate“ offline |
| 3 | Připojení ke třídě (server: bod 7.3), třídní úkoly/testy/kalendář, nástěnka, pokladna, služby, spolužáci; Obědy (Strava) | aplikace se třídou |
| 4 | Nativní editor poznámek (bez spolupráce): všechny uzly, LaTeX, tabulky, obrázky; server: body 7.1–7.2 | psaní poznámek |
| 5 | Společné úpravy (yrs), kurzory, historie, nahrávky, zobrazení tabule | poznámky jako na webu |
| 5b | Synchronizace osobních dat: přes server třídy + `classmate-sync` server (Docker, párování QR, volitelně E2E) | stejná data na Windows i Androidu |
| 6 | Oznámení a widgety (náhrada starého obalu), Studium (AI), trofeje, auto-aktualizace, CI, vydání jako aktualizace `cz.classmate.app` | verze 1.0 |
| později | Tréninkový deník | – |

## 13. Rizika

- **Editor poznámek** je největší kus práce (hlavně tabulky, vnořené úkoly a čeština přes IME na Windows). Proto má vlastní ověření před rozhodnutím.
- **Kompatibilita Yjs**: struktura XmlFragmentu musí přesně sedět s `@tiptap/y-tiptap`, jinak by se poznámky rozbily. Řeší automatický křížový test.
- **Neoficiální API Bakalářů / Strava** se může změnit – klient izolovaný v jedné složce, chyby hlásit srozumitelně.
- **„Přesně jako web“**: CSS dělá věci, které Flutter nemá zadarmo (`backdrop-filter`, některé animace). Porovnání snímků to odhalí včas.

## 14. Rozhodnutí (2026-11-27)

1. Nativní aplikace **nahradí** stávající Android obal (`cz.classmate.app`). Původní klíč neexistuje → nový klíč, přechod přes odinstalaci staré aplikace (bod 10).
2. Kód v **novém repu** `Vit-Egg/classmate-native`.
3. Obsahuje **Obědy (Strava), Studium s AI a Trofeje**. Tréninkový deník až později.
4. Synchronizace osobních dat: volitelně **přes server třídy** (když je připojena) nebo **přes vlastní lehký server** `classmate-sync`.

## 15. Instalace (až po odsouhlasení plánu)

Flutter SDK (stabilní), Microsoft OpenJDK 17, Android command-line tools + SDK 35, úloha „Vývoj desktopových aplikací v C++“ ve Visual Studiu 18 Community, Rust (rustup) pro yrs. Celkem asi 10–12 GB.
