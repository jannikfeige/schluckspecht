-- Aufräumen und „Meine Daten löschen“.
--
-- Was gelöscht wird:
--   * Partys 7 Tage nach ihrem Ende, samt Mitgliedern, Posts, Reaktionen und Fotos.
--   * Anonyme Konten nach 90 Tagen ohne Nutzung, samt allem, was daran hängt.
--   * Auf Wunsch sofort alles eines Nutzers (delete_my_data).
--
-- Fotos: Supabase sperrt DELETE auf storage.objects, weil sonst die Dateien selbst liegen blieben.
-- Der tägliche Job schickt deshalb per pg_net eine Lösch-Anfrage an die Storage-API. Dafür liegen
-- Projekt-URL und ein eigener Secret-Key im Vault (Namen siehe unten, Anleitung in docs/server.md).
-- Fehlen sie, bleiben Fotos liegen, aber niemand kommt mehr an sie heran: Die Leseregel verlangt
-- die Mitgliedschaft in der Party, und die ist dann gelöscht.

-- ---------- Erweiterungen (nur wo vorhanden, z. B. nicht in den lokalen Tests) ----------

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron with schema pg_catalog;
  end if;
end;
$$;

-- ---------- Fotos, die weg können ----------

-- Fotos von Partys, die es nicht mehr gibt oder die seit p_days Tagen vorbei sind.
create or replace function public.expired_party_photo_paths(p_days int default 7, p_limit int default 1000)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(s.name), '{}')
  from (
    select o.name
    from storage.objects o
    where o.bucket_id = 'party-photos'
      and not exists (
        select 1 from public.parties p
        where p.id::text = (storage.foldername(o.name))[1]
          and p.ends_at > now() - make_interval(days => p_days)
      )
    order by o.name
    limit p_limit
  ) s;
$$;

-- ---------- Täglicher Job ----------

create or replace function public.cleanup_expired(p_days int default 7, p_inactive_days int default 90)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_paths   text[] := public.expired_party_photo_paths(p_days);
  v_url     text;
  v_key     text;
  v_sent    boolean := false;
  v_parties int;
  v_users   int;
begin
  -- 1. Fotos über die Storage-API löschen lassen (läuft im Hintergrund über pg_net).
  if cardinality(v_paths) > 0
     and to_regclass('vault.decrypted_secrets') is not null
     and to_regprocedure('net.http_delete(text,jsonb,jsonb,integer,jsonb)') is not null then
    execute $q$
      select max(decrypted_secret) filter (where name = 'schluckspecht_project_url'),
             max(decrypted_secret) filter (where name = 'schluckspecht_cleanup_key')
      from vault.decrypted_secrets
    $q$ into v_url, v_key;

    if v_url is not null and v_key is not null then
      execute 'select net.http_delete(url => $1, headers => $2, body => $3, timeout_milliseconds => 20000)'
        using rtrim(v_url, '/') || '/storage/v1/object/party-photos',
              jsonb_build_object('apikey', v_key, 'Content-Type', 'application/json'),
              jsonb_build_object('prefixes', to_jsonb(v_paths));
      v_sent := true;
    end if;
  end if;

  -- 2. Alte Partys (Mitglieder, Posts und Reaktionen hängen per on delete cascade daran).
  delete from public.parties where ends_at < now() - make_interval(days => p_days);
  get diagnostics v_parties = row_count;

  -- 3. Anonyme Konten, die lange nicht genutzt wurden.
  delete from auth.users u
  where u.is_anonymous
    and u.created_at < now() - make_interval(days => p_inactive_days)
    and not exists (
      select 1 from auth.sessions s
      where s.user_id = u.id
        and greatest(s.refreshed_at::timestamptz, s.updated_at, s.created_at)
            > now() - make_interval(days => p_inactive_days)
    );
  get diagnostics v_users = row_count;

  return jsonb_build_object(
    'photos', cardinality(v_paths), 'photos_request_sent', v_sent,
    'parties', v_parties, 'users', v_users
  );
end;
$$;

revoke all on function public.expired_party_photo_paths(int, int) from public, anon, authenticated;
revoke all on function public.cleanup_expired(int, int) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('schluckspecht-aufraeumen', '17 4 * * *', 'select public.cleanup_expired()');
  end if;
end;
$$;

-- ---------- „Meine Daten löschen“ ----------

-- Pfade aller eigenen Fotos, auch aus Partys, die man schon verlassen hat (dort greift die
-- Leseregel nicht mehr). Löschen darf man sie danach über die Storage-API selbst.
create or replace function public.my_photo_paths()
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(o.name), '{}')
  from storage.objects o
  where o.bucket_id = 'party-photos' and o.owner = auth.uid() and auth.uid() is not null;
$$;

revoke all on function public.my_photo_paths() from public, anon;
grant execute on function public.my_photo_paths() to authenticated;

-- Löscht das eigene (anonyme) Konto. Daran hängt per on delete cascade alles andere:
-- Mitgliedschaften, Posts, Reaktionen, Sortiments-Meldungen, Abstimmungen und selbst angelegte
-- Partys. Die eigenen Fotos löscht die App vorher über die Storage-API; was dabei liegen bleibt,
-- räumt der tägliche Job ab.
create or replace function public.delete_my_data()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Nicht angemeldet' using errcode = '28000';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_data() from public, anon;
grant execute on function public.delete_my_data() to authenticated;
