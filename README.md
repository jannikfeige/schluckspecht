<p align="center">
  <img src="assets/icon/icon.png" width="128" alt="Schluckspecht-App-Icon">
</p>

<h1 align="center">Schluckspecht</h1>

<p align="center">
  <b>Der Kompass, der immer zum nächsten Getränk zeigt.</b><br>
  Handy hochhalten, drehen, bis die Nadel grün wird, loslaufen.
</p>

<p align="center">
  <a href="https://github.com/jannikfeige/schluckspecht/actions/workflows/build.yml"><img src="https://github.com/jannikfeige/schluckspecht/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <img src="https://img.shields.io/badge/iOS-15%2B-000000?logo=apple&logoColor=white" alt="iOS 15+">
  <img src="https://img.shields.io/badge/Android-7%2B-34A853?logo=android&logoColor=white" alt="Android 7+">
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white" alt="Flutter 3.50">
  <img src="https://img.shields.io/badge/Daten-OpenStreetMap-7EBC6F?logo=openstreetmap&logoColor=white" alt="OpenStreetMap">
</p>

<p align="center">
  <a href="https://github.com/jannikfeige/schluckspecht/releases/download/latest/Schluckspecht.ipa"><img src="https://img.shields.io/badge/iPhone-IPA%20laden-FF9500?style=for-the-badge&logo=apple&logoColor=white" alt="IPA herunterladen"></a>
  &nbsp;
  <a href="https://github.com/jannikfeige/schluckspecht/releases/download/latest/Schluckspecht.apk"><img src="https://img.shields.io/badge/Android-APK%20laden-FF9500?style=for-the-badge&logo=android&logoColor=white" alt="APK herunterladen"></a>
</p>

<p align="center">
  <img src="docs/hero.png" width="860" alt="Schluckspecht im Dunkel- und Hellmodus: Kompass mit Peilung, aufgedeckter Laden, Ziel geradeaus">
</p>

## So funktioniert's

1. **App öffnen.** Sie sucht in OpenStreetMap den nächsten Späti, Getränkemarkt oder was du willst.
2. **Drehen.** Der orange Bogen zeigt, wie weit du noch drehen musst. Zeigt das Handy aufs Ziel, wird alles grün und es vibriert.
3. **Loslaufen.** Die große Zahl zählt die Meter runter. Wie der Laden heißt, bleibt verschwommen, bis du draufdrückst.

> **Tipp:** Beim Standort-Dialog **„Genau“** wählen. Mit „Ungefährer Standort“ kann die Position
> Kilometer danebenliegen; die App warnt dann oben. Spinnt der Kompass, das Handy einmal in einer
> liegenden 8 schwenken.

## Funktionen

- **Kompass im Stil von iOS** mit rechtweisend Nord, ruhig geglättet, hell und dunkel nach Systemeinstellung
- **Entfernung** in Metern oder Fuß: auf die Zahl tippen oder im Kategorie-Sheet umstellen
- **Name hinter Milchglas**, mit Adresse und Öffnungszeiten nach dem Aufdecken
- **Route** öffnet Apple Karten (iPhone) oder Google Maps (Android) zu Fuß
- **Nächster** springt zum zweit-, dritt- … zehntnächsten Laden, falls der erste zu hat
- **8 Kategorien**: Hauptsache Promille · Spirituosen · Getränkemarkt · Späti & Kiosk · Weinhandlung · Tankstelle · Supermarkt · Kneipe & Bar. Wechseln über den Knopf oben rechts oder per Wischen über den Kompass.
- Sucht von selbst neu, sobald ein näherer Laden möglich ist; der Umkreis wächst bis 50 km
- Kein Konto, kein API-Schlüssel, keine Werbung

<p align="center">
  <img src="docs/sheet.png" width="240" alt="Kategorie-Sheet mit gruppierter Liste und Einheiten-Schalter">
</p>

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
flutter run -d chrome --dart-define=DEMO=true  # Demo ohne Sensoren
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
| `lib/src/ui/` | iOS-Oberfläche mit Cupertino-Bausteinen, Kompassrose als CustomPainter |
| `packages/heading_sensor/` | eigenes Plugin für die Kompassrichtung (Android: Rotation-Vector + Missweisung, iOS: CoreLocation) |
| `.github/workflows/build.yml` | Tests → APK (Ubuntu) + IPA (macOS) → Release „latest“ + Branch `builds` |

### Fester Android-Schlüssel (optional)

```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias schluckspecht
base64 -w0 release.jks   # Ausgabe als Secret speichern
```

Repo → *Settings → Secrets and variables → Actions*: `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, optional `ANDROID_KEY_PASSWORD`.

## Datenschutz

Die App schickt deinen Standort nur für die Umkreissuche an einen öffentlichen Overpass-Server
(OpenStreetMap). Es gibt kein Konto, kein Tracking und keine Werbung. Gespeichert werden lokal nur die
gewählte Kategorie und Einheit.

Kartendaten © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright), ODbL.

**Trink verantwortungsvoll. Ab 18 bzw. 16 (Bier/Wein). Nicht betrunken Auto fahren.** 🍻
