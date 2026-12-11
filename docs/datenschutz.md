# Datenschutz

Stand: 11.12.2026

Schluckspecht kommt fast ohne Server aus. Diese Seite erklärt, welche Daten wohin gehen, wie lange sie
bleiben und wie du sie löschst.

## Verantwortlich

jannikfeige, Entwickler von Schluckspecht. Kontakt über die
[Issues dieses Repos](https://github.com/jannikfeige/schluckspecht/issues).

## Was auf deinem Handy bleibt

Diese Daten verlassen dein Handy nie:

- Getränke, Uhrzeiten, Verlauf und Statistik des Promille-Trackers
- Profil (Gewicht, Größe, Alter, Geschlecht), Limit und Heimweg-Einstellungen
- Vertrauensperson und Heimatadresse
- dein genauer Standort (siehe unten, was für die Suche rausgeht)

Löschen: App löschen, oder im Tracker den Abend bzw. den Verlauf löschen.

## Was an fremde Dienste geht

| Dienst | Was | Wofür |
| --- | --- | --- |
| Overpass-Server für OpenStreetMap-Daten (overpass-api.de, ersatzweise overpass.private.coffee, maps.mail.ru, overpass.kumi.systems) | ein Ausschnitt um deinen Standort | Läden in der Nähe finden |
| tile.openstreetmap.org | welche Kartenkacheln du lädst, deine IP-Adresse | Karte anzeigen |
| Apple Karten / Google Maps | Ziel bzw. Heimatadresse, wenn du „Route“, „Nach Hause“ oder „Taxi“ tippst | Navigation (öffnet die jeweilige App) |
| wen du auswählst (Nachrichten, WhatsApp …) | ein Karten-Link mit deinem Standort, nur wenn du „Standort teilen“ tippst | Bescheid geben, wo du bist |

Diese Dienste haben eigene Datenschutzerklärungen. Schluckspecht schickt ihnen keine Kennung von dir.

## Party-Modus und Sortiments-Meldungen (Server)

Nur diese beiden Funktionen nutzen den Schluckspecht-Server. Er läuft bei **Supabase**
(Supabase Inc.) im Rechenzentrum **Frankfurt am Main** (AWS eu-central-1). Supabase verarbeitet die
Daten in unserem Auftrag (Vertrag zur Auftragsverarbeitung).

**Anmeldung:** Die App meldet sich anonym an. Es gibt kein Konto, keine E-Mail und keine
Telefonnummer, nur eine zufällige Kennung pro Gerät.

**Party-Modus** – gespeichert und mit den Mitgliedern der Party geteilt:

- Spitzname und Farbe
- dein **geschätzter Promillewert** und dein **Limit**
- Posts, Fotos und Reaktionen

Der geschätzte Promillewert ist eine Angabe über deine Gesundheit. Er wird nur geteilt, wenn du vor
dem ersten Start oder Beitritt **ausdrücklich zustimmst** (Art. 9 Abs. 2 lit. a DSGVO). Die Zustimmung
kannst du jederzeit widerrufen, indem du die Party verlässt oder „Meine Daten löschen“ tippst.
Einzelne Getränke, Gewicht und Standort werden nie geteilt.

**Sortiments-Meldungen** („Laden hat Club-Mate, 1,20 €“): Inhalt der Meldung, der Laden und deine
Stimmen. Andere sehen Meldungen nur zusammengefasst, ohne deine Kennung.

**Wer was sieht:** Party-Daten sehen nur Mitglieder derselben Party. Fotos liegen in einem privaten
Speicher, Links darauf laufen nach 6 Stunden ab.

**Technisch nötig:** Supabase protokolliert Anfragen samt IP-Adresse zur Sicherheit und
Fehlersuche und löscht diese Protokolle nach kurzer Zeit (im kostenlosen Tarif nach spätestens 1 Tag).

**Rechtsgrundlage:** deine Einwilligung (Party-Modus), sonst die Bereitstellung der Funktion, die
du nutzt (Art. 6 Abs. 1 lit. b DSGVO).

### Wie lange

| Daten | Gelöscht |
| --- | --- |
| Partys mit Mitgliedern, Posts, Fotos, Reaktionen | 7 Tage nach Ende der Party (Partys laufen 24 Stunden) |
| eigener Post oder eigenes Foto | sofort, wenn du ihn löschst |
| Mitgliedschaft | sofort, wenn du die Party verlässt |
| Sortiments-Meldungen | nach einem Jahr nicht mehr angezeigt, gelöscht mit deiner Kennung |
| anonyme Kennung samt allem, was daran hängt | nach 90 Tagen ohne Nutzung |
| alles von dir | **sofort**, Party-Reiter → „Meine Daten löschen“ |

## Deine Rechte

Du hast das Recht auf Auskunft, Berichtigung, Löschung, Einschränkung, Datenübertragbarkeit und
Widerspruch sowie auf Widerruf deiner Einwilligung. Weil der Server dich nur über eine zufällige
Kennung kennt, geht Löschen am schnellsten direkt in der App. Für alles andere: Issue im Repo.
Du kannst dich außerdem bei einer Datenschutz-Aufsichtsbehörde beschweren.

## Kein Tracking

Keine Werbung, keine Analyse-Tools, keine Crash-Reporter, keine Weitergabe an Dritte.
