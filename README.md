# 🧭🍺 Schluckspecht

**Der Kompass, der immer zum nächsten Getränk zeigt.**

Handy hochhalten, drehen, bis die Nadel nach oben zeigt und alles golden leuchtet, und loslaufen.
Wie der Laden heißt, bleibt geschwärzt, bis du drauftippst.

<p align="center"><img src="assets/icon/icon.png" width="160" alt="App-Icon"></p>

## Funktionen

- **Kompassnadel zum nächsten Ziel**: rechtweisend Nord, geglättet, mit Vibration, wenn du auf Kurs bist
- **Entfernung** in Metern/Kilometern oder Feet/Meilen (Kachel „EINHEIT“ antippen)
- **„Tippen zum Aufdecken“**: Name, Adresse und Öffnungszeiten erst auf Wunsch
- **Route**: öffnet Apple Karten (iPhone) bzw. Google Maps (Android) mit Fußweg
- **Nächster**: blättert zum zweit-, dritt- … zehntnächsten Laden (falls der erste zu hat)
- **Kategorien** (Kopfzeile, „Kategorie wechseln“ oder auf dem Kompass wischen):
  🧭 Hauptsache Promille · 🥃 Spirituosen · 🍺 Getränkemarkt · 🏪 Späti & Kiosk · 🍷 Weinhandlung ·
  ⛽ Tankstelle · 🛒 Supermarkt · 🍻 Kneipe & Bar
- Sucht automatisch neu, sobald es einen näheren Laden geben könnte; Umkreis wächst bis 50 km
- Daten live aus **OpenStreetMap** (Overpass-API), kein Konto und kein API-Key nötig

> **Tipp:** Beim Standort-Dialog **„Genau“** wählen. Mit „Ungefährer Standort“ kann die Position
> Kilometer danebenliegen. Die App warnt dann oben und führt per Tippen in die Einstellungen.
> Der Kompass braucht ab und zu eine Kalibrierung: Handy in einer liegenden 8 schwenken.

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
| `lib/src/ui/` | Kompassrose (CustomPainter), Bildschirm, Bausteine |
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
