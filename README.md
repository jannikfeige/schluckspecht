<p align="center">
  <img src="assets/icon/icon.png" width="128" alt="Schluckspecht-App-Icon">
</p>

<h1 align="center">Schluckspecht</h1>

<p align="center">
  <b>Kompass, Karte und Promille-Tracker für den Abend.</b><br>
  Findet den nächsten Späti, zeigt was es dort gibt, behält deine Promille im Blick und bringt dich heim.
</p>

<p align="center">
  <a href="https://github.com/jannikfeige/schluckspecht/actions/workflows/build.yml"><img src="https://github.com/jannikfeige/schluckspecht/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <img src="https://img.shields.io/badge/iOS-15%2B-000000?logo=apple&logoColor=white" alt="iOS 15+">
  <img src="https://img.shields.io/badge/Android-7%2B-34A853?logo=android&logoColor=white" alt="Android 7+">
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white" alt="Flutter 3.50">
  <img src="https://img.shields.io/badge/Daten-OpenStreetMap-7EBC6F?logo=openstreetmap&logoColor=white" alt="OpenStreetMap">
  <a href="LICENSE"><img src="https://img.shields.io/badge/Lizenz-Alle%20Rechte%20vorbehalten-8E8E93" alt="Lizenz: Alle Rechte vorbehalten"></a>
</p>

<p align="center">
  <a href="https://github.com/jannikfeige/schluckspecht/releases/download/latest/Schluckspecht.ipa"><img src="https://img.shields.io/badge/iPhone-IPA%20laden-FF9500?style=for-the-badge&logo=apple&logoColor=white" alt="IPA herunterladen"></a>
  &nbsp;
  <a href="https://github.com/jannikfeige/schluckspecht/releases/download/latest/Schluckspecht.apk"><img src="https://img.shields.io/badge/Android-APK%20laden-FF9500?style=for-the-badge&logo=android&logoColor=white" alt="APK herunterladen"></a>
</p>

<p align="center">
  <img src="docs/hero.png" width="900" alt="Kompass und Promille-Reiter, jeweils im hellen und im dunklen Modus">
</p>

## Was drin ist

| Reiter | |
| --- | --- |
| 🧭 **Kompass** | Nadel zum nächsten Laden, Entfernung, Name hinter Milchglas. Auf Kurs wird alles grün und es vibriert. |
| 🗺️ **Karte** | Alle Läden in der Umgebung, Filter nach Kategorie. Antippen zeigt die Laden-Details. |
| ◯ **Promille** | Getränke eintragen, geschätzter Wert als Ring, Prognose, eigenes Limit, Wasser-Tracker, Kurve und frühere Abende. |
| 👥 **Party** | Party starten, Freunde per Code einladen, live sehen, wo alle ungefähr stehen. Feed mit Fotos und Reaktionen. |
| 🏠 **Heimweg** | Wann du unter 0,5 und wieder bei 0,0 ‰ bist, Navigation nach Hause, Taxi, Standort teilen, Vertrauensperson, 112. |

**Design wie iOS 26/27:** schwebende Tab-Leiste, Knöpfe und Sheets aus Liquid Glass, Inhalte
darunter deckend; hell und dunkel nach Systemeinstellung, bei „Kontrast erhöhen“ ohne Transparenz.
Eine Akzentfarbe (Bernstein) nur für Hauptaktionen und den gewählten Reiter.

**Laden-Details** (aus Karte oder Kompass): Öffnungszeiten und Adresse, dazu das Sortiment aus drei Quellen:

1. **Community:** Nutzer melden, was es gibt und was es kostet. Andere bestätigen („Gibt’s noch“) oder widersprechen; Widerlegtes verschwindet.
2. **OpenStreetMap:** was dort eingetragen ist (Bier, Wein, Spirituosen, Biermarken der Kneipe).
3. **Typisch:** Faustregel je Ladentyp, klar als solche markiert.

Mit **Kompass** zeigt die Nadel direkt auf den gewählten Laden statt auf den nächsten.

<p align="center">
  <img src="docs/details.png" width="900" alt="Laden-Details und Sheet „Was trinkst du?“, jeweils hell und dunkel">
</p>

## Hell und dunkel

Die App folgt der Einstellung des iPhones (*Einstellungen → Anzeige & Helligkeit*: Hell, Dunkel
oder Automatisch). Jeder Reiter, jedes Sheet und die Karte gibt es in beiden Varianten:

<table>
  <tr>
    <td align="center"><b>Kompass</b><br><img src="docs/mode-kompass.png" width="380" alt="Kompass hell und dunkel"></td>
    <td align="center"><b>Karte</b><br><img src="docs/mode-karte.png" width="380" alt="Karte hell und dunkel"></td>
  </tr>
  <tr>
    <td align="center"><b>Promille</b><br><img src="docs/mode-promille.png" width="380" alt="Promille hell und dunkel"></td>
    <td align="center"><b>Party</b><br><img src="docs/mode-party.png" width="380" alt="Party hell und dunkel"></td>
  </tr>
  <tr>
    <td align="center"><b>Heimweg</b><br><img src="docs/mode-heimweg.png" width="380" alt="Heimweg hell und dunkel"></td>
    <td align="center"><b>Jeweils links hell, rechts dunkel.</b><br>Bei „Kontrast erhöhen“ werden die Glasflächen deckend.</td>
  </tr>
</table>

## So funktioniert's

1. **App öffnen.** Sie sucht in OpenStreetMap den nächsten Späti, Getränkemarkt oder was du willst.
2. **Drehen.** Der orange Bogen zeigt, wie weit du noch drehen musst. Zeigt das Handy aufs Ziel, wird alles grün.
3. **Loslaufen.** Die große Zahl zählt die Meter runter. Unterwegs trägst du im Reiter „Promille“ ein, was du trinkst.

> **Tipp:** Beim Standort-Dialog **„Genau“** wählen. Mit „Ungefährer Standort“ kann die Position
> Kilometer danebenliegen; die App warnt dann oben. Spinnt der Kompass, das Handy einmal in einer
> liegenden 8 schwenken.

> **Wichtig:** Der Promillewert ist eine Schätzung (Widmark/Watson), kein Messergebnis. Ob du fahren
> darfst, entscheidet kein Handy. Für Fahranfänger und alle unter 21 gelten in Deutschland 0,0 ‰.

## Server

Party-Modus und Community-Sortiment laufen über einen Supabase-Server in Frankfurt; alles andere
braucht keinen. Die Builds aus der CI sind fertig damit verbunden. Aufbau, Aufräum-Job und
Neu-Aufsetzen: [docs/server.md](docs/server.md).

## Installieren

Die fertigen Dateien liegen unter **Releases → „latest“** (und auf dem Branch `builds`).
Jeder Push auf `main` baut sie neu (GitHub Actions).

### iPhone (`Schluckspecht.ipa`)

Die IPA ist **unsigniert**. Apple lässt Apps außerhalb des App Stores nur mit Signatur zu. Am einfachsten geht das so:

**Sideloadly (Mac/PC):**
1. [Sideloadly](https://sideloadly.io) installieren, iPhone per Kabel anschließen.
2. `Schluckspecht.ipa` reinziehen, Apple-ID eintragen, **Start**.
3. Auf dem iPhone: *Einstellungen → Allgemein → VPN & Geräteverwaltung →* deiner Apple-ID vertrauen.
4. iOS 16+: *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* einschalten (Neustart).

**AltStore / SideStore (direkt am iPhone):** IPA in Safari laden → „Teilen“ → in AltStore/SideStore öffnen.

> Mit einer kostenlosen Apple-ID läuft die App **7 Tage** und muss dann neu signiert werden
> (AltStore/SideStore erledigen das automatisch). Mit einem Apple-Developer-Account (99 €/Jahr)
> hält sie ein Jahr, und TestFlight wird möglich.

### Android (`Schluckspecht.apk`)

APK auf dem Handy herunterladen und öffnen. Einmalig *Installation aus unbekannten Quellen* für den
Browser oder Dateimanager erlauben. Fertig.

> Ohne hinterlegten Release-Schlüssel signiert die CI mit einem wechselnden Debug-Schlüssel. Ein Update
> kann dann „App nicht installiert“ melden: alte Version deinstallieren und neu installieren, oder einen
> festen Schlüssel hinterlegen (siehe unten).

## Entwickeln

```bash
flutter pub get
flutter test
flutter run                                    # echtes Gerät (Kompass + GPS)
flutter run -d chrome --dart-define=DEMO=true  # Demo ohne Sensoren und Server
npm ci --prefix tool/sql_test && npm test --prefix tool/sql_test  # Datenbank-Tests
flutter build apk --release
flutter build ios --release --no-codesign      # nur auf macOS
```

Flutter **3.50.2** (stable). Neues Icon: `python3 tool/make_icon.py && dart run flutter_launcher_icons`.

### Aufbau

| Pfad | Inhalt |
|---|---|
| `lib/src/compass_controller.dart` | Zustand: Standort, Richtung, Suche, Auswahl |
| `lib/src/services/overpass.dart` | OpenStreetMap-Suche mit Server-Fallback und wachsendem Radius |
| `lib/src/services/ranking.dart` | Sortieren, Duplikate, „muss neu gesucht werden?“ |
| `lib/src/ui/` | Reiter-Gerüst, Kompass-Bildschirm, gemeinsame Bausteine |
| `lib/src/map/` | Karte mit Filter (flutter_map, OpenStreetMap-Kacheln) |
| `lib/src/shops/` | Laden-Details: Sortiment aus OSM, Faustregel, Community-Meldungen |
| `lib/src/tracker/` | Promille-Rechnung (Widmark/Watson, Michaelis-Menten-Abbau), Speicher, Oberfläche, Heimweg |
| `lib/src/party/` | Party-Modus über Supabase (anonyme Anmeldung, Realtime, Fotos) |
| `lib/src/backend/` | Server-Konfiguration (`--dart-define`) |
| `supabase/migrations/` | Datenbank für Party und Sortiment, getestet in `tool/sql_test/` |
| `packages/heading_sensor/` | eigenes Plugin für die Kompassrichtung (Android: Rotation-Vector + Missweisung, iOS: CoreLocation) |
| `.github/workflows/build.yml` | Tests → APK (Ubuntu) + IPA (macOS) → Release „latest“ + Branch `builds` |

### Fester Android-Schlüssel (optional)

```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias schluckspecht
base64 -w0 release.jks   # Ausgabe als Secret speichern
```

Repo → *Settings → Secrets and variables → Actions*: `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, optional `ANDROID_KEY_PASSWORD`.

## Lizenz

**Alle Rechte vorbehalten.** Der Code ist zum Ansehen öffentlich, aber nicht zur freien Nutzung:
Kopieren, Verändern, Weitergeben oder Einbauen in eigene Projekte ist ohne Erlaubnis nicht
gestattet. Die veröffentlichten App-Dateien darfst du privat installieren. Details in
[LICENSE](LICENSE). Bestandteile Dritter und die OpenStreetMap-Daten behalten ihre eigenen Lizenzen.

## Datenschutz

Getränke, Profil, Verlauf, Heimatadresse und Vertrauensperson bleiben auf dem Gerät. Für die
Umkreissuche geht ein Ausschnitt um deinen Standort an einen öffentlichen Overpass-Server
(OpenStreetMap), Kartenkacheln kommen von tile.openstreetmap.org. Kein Konto, kein Tracking, keine
Werbung.

Nur Party-Modus und Sortiments-Meldungen nutzen den Server (Supabase, Frankfurt), anonym und ohne Konto.
Im Party-Modus wird der geschätzte Promillewert nur nach ausdrücklicher Zustimmung geteilt, nie die
einzelnen Getränke. Partys werden 7 Tage nach dem Ende gelöscht, alles andere sofort über
„Meine Daten löschen“. Details: [docs/datenschutz.md](docs/datenschutz.md).

Kartendaten © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright), ODbL.

**Trink verantwortungsvoll. Ab 18 bzw. 16 (Bier/Wein). Nicht betrunken Auto fahren.** 🍻
