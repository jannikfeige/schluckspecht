# Server einrichten (Supabase)

Party-Modus und Sortiments-Meldungen brauchen einen eigenen Supabase-Server. Alles andere
(Kompass, Karte, Promille-Tracker, Heimweg) läuft ohne Server. Ist keiner eingerichtet, zeigt die
App dort einen Hinweis statt eines Fehlers.

## 1. Projekt anlegen

Neues Projekt auf [supabase.com](https://supabase.com) anlegen (der kostenlose Plan reicht) oder
Supabase selbst hosten.

## 2. Anonyme Anmeldung einschalten

Freunde sollen ohne Konto mitmachen können. Die App meldet jedes Gerät deshalb anonym an.

- **Supabase Cloud:** *Authentication → Sign In / Providers →* „Allow anonymous sign-ins“ einschalten.
- **Selbst gehostet:** in der `.env` `ENABLE_ANONYMOUS_USERS=true` setzen und `docker compose up -d auth`.

Supabase begrenzt anonyme Anmeldungen standardmäßig auf 30 pro Stunde und IP-Adresse.

## 3. Datenbank anlegen

Beide Migrationen der Reihe nach im SQL-Editor ausführen (oder per `psql … -f`):

| Datei | Legt an |
| --- | --- |
| [`20261211120000_party.sql`](../supabase/migrations/20261211120000_party.sql) | Partys, Mitglieder, Posts, Reaktionen, `create_party()`, `join_party()`, privater Foto-Bucket `party-photos`, Realtime |
| [`20261211120100_shop_reports.sql`](../supabase/migrations/20261211120100_shop_reports.sql) | Sortiments-Meldungen, Abstimmungen („Gibt’s noch“ / „Stimmt nicht“), Lesefunktion `shop_reports_for()`, Tageslimit 40 Meldungen pro Nutzer |

Row Level Security sorgt dafür, dass:

- nur Mitglieder einer Party deren Daten und Fotos sehen und jeder nur seinen eigenen Stand ändert,
- andere Meldungen nur zusammengefasst und ohne Nutzer-IDs lesbar sind (sonst ließe sich nachbauen,
  welches Gerät wann in welchen Läden war),
- jeder nur eigene Meldungen anlegt und löscht, nur selbst abstimmt und nicht für die eigene Meldung,
- Zeitstempel und Absender immer der Server setzt (kein Umgehen des Tageslimits),
- Meldungen mit mindestens 3 Gegenstimmen und mehr als doppelt so vielen Gegen- wie Fürstimmen verschwinden.

**Empfehlung gegen Missbrauch:** Da anonyme Konten nichts kosten, unter *Authentication → Attack
Protection* ein Captcha (hCaptcha/Turnstile) für Anmeldungen einschalten, sobald die App größer wird.

Die Tests dazu laufen in der CI gegen Postgres im Speicher: `npm ci --prefix tool/sql_test && npm test --prefix tool/sql_test`.

## 4. Schlüssel in GitHub hinterlegen

Repo → *Settings → Secrets and variables → Actions → New repository secret*:

| Name | Wert |
| --- | --- |
| `SUPABASE_URL` | Projekt-URL, z. B. `https://abcd1234.supabase.co` |
| `SUPABASE_ANON_KEY` | der **anon** bzw. **publishable** Key (*Project Settings → API*) |

Den **service_role**-Key niemals verwenden, er umgeht alle Zugriffsregeln.

Danach einmal pushen oder den Workflow *Build APK & IPA* manuell starten: Die CI baut IPA und APK mit
dem Server. Lokal geht es so:

```bash
flutter run --dart-define=SUPABASE_URL=https://… --dart-define=SUPABASE_ANON_KEY=…
```

## Optional: Alte Daten aufräumen

Partys laufen 24 Stunden. Mit `pg_cron` (in Supabase enthalten) lassen sich alte Partys samt Fotos
täglich löschen:

```sql
select cron.schedule('partys-aufraeumen', '17 5 * * *', $$
  delete from storage.objects
  where bucket_id = 'party-photos'
    and (storage.foldername(name))[1]::uuid in (select id from public.parties where ends_at < now() - interval '7 days');
  delete from public.parties where ends_at < now() - interval '7 days';
$$);
```

Meldungen älter als ein Jahr blendet `shop_reports_for()` von selbst aus. Gelöschte Party-Posts nehmen ihr Foto mit.
