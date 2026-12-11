# Server (Supabase)

Party-Modus und Sortiments-Meldungen brauchen einen Server. Alles andere (Kompass, Karte,
Promille-Tracker, Heimweg) läuft ohne. Ist keiner eingerichtet, zeigt die App dort einen Hinweis statt
eines Fehlers.

## Aktueller Stand

| | |
| --- | --- |
| Anbieter | Supabase Cloud, kostenloser Plan |
| Projekt | `schluckspecht` (Ref `mkqfpeptmbcytghydjbo`) |
| Region | Frankfurt am Main (`eu-central-1`) |
| URL | `https://mkqfpeptmbcytghydjbo.supabase.co` |
| App-Schlüssel | Publishable Key, steht in [`build.yml`](../.github/workflows/build.yml) |
| Migrationen | alle drei aus [`supabase/migrations`](../supabase/migrations) eingespielt |
| Anonyme Anmeldung | an, höchstens 30 pro Stunde und IP-Adresse |
| Aufräumen | täglich 04:17 UTC per `pg_cron` |
| Wach halten | [`keepalive.yml`](../.github/workflows/keepalive.yml) alle drei Tage |

Der **Publishable Key** darf öffentlich sein: Er steckt sowieso in jeder App, die Daten schützt Row Level
Security. Der **Secret Key** und der alte **service_role**-Key umgehen alle Regeln und gehören nie in
die App, ins Repo oder in einen Chat.

**Datenbank-Passwort:** wurde beim Anlegen zufällig erzeugt und nirgends gespeichert. Wer es braucht
(z. B. für `psql`), setzt es im Dashboard neu: *Project Settings → Database → Reset database password*.

## Was der Server speichert

| Datei | Legt an |
| --- | --- |
| [`20261211120000_party.sql`](../supabase/migrations/20261211120000_party.sql) | Partys, Mitglieder, Posts, Reaktionen, `create_party()`, `join_party()`, privater Foto-Bucket `party-photos`, Realtime |
| [`20261211120100_shop_reports.sql`](../supabase/migrations/20261211120100_shop_reports.sql) | Sortiments-Meldungen, Abstimmungen („Gibt’s noch“ / „Stimmt nicht“), Lesefunktion `shop_reports_for()`, Tageslimit 40 Meldungen pro Nutzer |
| [`20261211120200_cleanup.sql`](../supabase/migrations/20261211120200_cleanup.sql) | täglicher Aufräum-Job, `delete_my_data()` und `my_photo_paths()` für „Meine Daten löschen“ |

Row Level Security sorgt dafür, dass:

- nur Mitglieder einer Party deren Daten und Fotos sehen und jeder nur seinen eigenen Stand ändert,
- andere Meldungen nur zusammengefasst und ohne Nutzer-IDs lesbar sind (sonst ließe sich nachbauen,
  welches Gerät wann in welchen Läden war),
- jeder nur eigene Meldungen anlegt und löscht, nur selbst abstimmt und nicht für die eigene Meldung,
- Zeitstempel und Absender immer der Server setzt (kein Umgehen des Tageslimits),
- Meldungen mit mindestens 3 Gegenstimmen und mehr als doppelt so vielen Gegen- wie Fürstimmen verschwinden.

Die Tests dazu laufen in der CI gegen Postgres im Speicher: `npm ci --prefix tool/sql_test && npm test --prefix tool/sql_test`.

## Aufräumen und Löschen

Der Job `schluckspecht-aufraeumen` ruft täglich `public.cleanup_expired()` auf:

| Was | Wann |
| --- | --- |
| Partys samt Mitgliedern, Posts und Reaktionen | 7 Tage nach Ende |
| Fotos von Partys, die vorbei sind oder nicht mehr existieren | 7 Tage nach Ende |
| anonyme Konten samt allem, was daran hängt | 90 Tage ohne Nutzung |

**Fotos** darf nur die Storage-API löschen (Supabase sperrt `DELETE` auf `storage.objects`, sonst
blieben die Dateien liegen). Der Job schickt dafür per `pg_net` eine Lösch-Anfrage. Dazu liegen zwei
Einträge im **Vault** (*Project Settings → Vault*):

| Name | Inhalt |
| --- | --- |
| `schluckspecht_project_url` | Projekt-URL |
| `schluckspecht_cleanup_key` | eigener Secret Key `cleanup` (*Project Settings → API Keys*) |

Wird der Key `cleanup` gelöscht oder erneuert, den Vault-Eintrag anpassen:

```sql
select vault.update_secret(
  (select id from vault.secrets where name = 'schluckspecht_cleanup_key'),
  'sb_secret_…neuer Key…'
);
```

Prüfen, ob der Job läuft und was er getan hat:

```sql
select * from cron.job_run_details order by start_time desc limit 5;
select public.cleanup_expired();   -- von Hand, gibt zurück, was gelöscht wurde
```

**„Meine Daten löschen“** in der App löscht erst die eigenen Fotos über die Storage-API
(`my_photo_paths()`), dann das anonyme Konto (`delete_my_data()`). Alles andere hängt per
`on delete cascade` daran: Mitgliedschaften, Posts, Reaktionen, Meldungen, Stimmen und selbst gestartete
Partys.

## Kostenloser Plan: Grenzen

- **Einschlafen:** Projekte ohne Anfragen schlafen nach 7 Tagen ein. Das verhindert
  [`keepalive.yml`](../.github/workflows/keepalive.yml). Ist es doch passiert: Dashboard →
  Projekt → *Restore project*.
- **Größe:** 500 MB Datenbank, 1 GB Dateispeicher, 50.000 aktive Nutzer im Monat. Fotos werden
  in der App auf 1280 px verkleinert (ca. 150–300 KB) und nach einer Woche gelöscht.
- **Missbrauch:** Wird die App größer, unter *Authentication → Attack Protection* ein Captcha
  (Turnstile/hCaptcha) für Anmeldungen einschalten. Das braucht dann auch eine Änderung in der App.

## Neu aufsetzen (z. B. eigener Server)

1. Projekt anlegen (Supabase Cloud, Region Frankfurt) oder Supabase selbst hosten.
2. Anonyme Anmeldung einschalten: *Authentication → Sign In / Providers →* „Allow anonymous sign-ins“
   (selbst gehostet: `ENABLE_ANONYMOUS_USERS=true` in der `.env`).
3. Die drei Migrationen der Reihe nach im SQL-Editor ausführen.
4. Secret Key `cleanup` anlegen und mit der Projekt-URL in den Vault legen:
   ```sql
   select vault.create_secret('https://….supabase.co', 'schluckspecht_project_url');
   select vault.create_secret('sb_secret_…', 'schluckspecht_cleanup_key');
   ```
5. URL und Publishable Key als Repo-Secrets `SUPABASE_URL` und `SUPABASE_ANON_KEY` hinterlegen (die haben
   Vorrang vor den Werten in `build.yml`), dann den Workflow *Build APK & IPA* starten.

Lokal geht es so:

```bash
flutter run --dart-define=SUPABASE_URL=https://… --dart-define=SUPABASE_ANON_KEY=sb_publishable_…
```
