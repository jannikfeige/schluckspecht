-- Sortiments-Meldungen: Nutzer melden, was es in einem Laden gibt (optional mit Preis),
-- andere bestätigen („Gibt's noch“) oder widersprechen („Stimmt nicht“).
-- Läden werden über ihre OpenStreetMap-ID angesprochen, z. B. node/123 oder way/456.
-- Voraussetzung: anonyme Anmeldung in Supabase Auth ist aktiviert.


-- ---------- Tabellen ----------

create table public.shop_reports (
  id           uuid primary key default gen_random_uuid(),
  osm_id       text not null check (osm_id ~ '^(node|way|relation)/[0-9]{1,15}$'),
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind         text not null check (kind in ('beer', 'wine', 'sparkling', 'spirits', 'mixed', 'other')),
  product      text not null check (char_length(btrim(product)) between 2 and 60),
  price_cents  integer check (price_cents between 1 and 100000),
  created_at   timestamptz not null default now()
);
create index shop_reports_osm_created on public.shop_reports (osm_id, created_at desc);
create index shop_reports_user_created on public.shop_reports (user_id, created_at desc);

create table public.shop_report_votes (
  report_id   uuid not null references public.shop_reports (id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  vote        smallint not null check (vote in (1, -1)),
  created_at  timestamptz not null default now(),
  primary key (report_id, user_id)
);

-- ---------- Missbrauch begrenzen ----------

-- Höchstens 40 Meldungen pro Nutzer in 24 Stunden.
create or replace function public.shop_reports_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Zeit und Absender setzt der Server, nicht die App (sonst ließe sich das Limit umgehen).
  new.created_at := now();
  new.user_id := auth.uid();
  if (select count(*) from public.shop_reports
      where user_id = new.user_id and created_at > now() - interval '24 hours') >= 40 then
    raise exception 'Zu viele Meldungen' using errcode = 'P0001';
  end if;
  new.product := btrim(new.product);
  return new;
end;
$$;

create trigger shop_reports_rate_limit
  before insert on public.shop_reports
  for each row execute function public.shop_reports_rate_limit();

-- ---------- Stimmen absichern ----------

create or replace function public.is_own_report(p_report uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.shop_reports where id = p_report and user_id = auth.uid());
$$;

create or replace function public.shop_report_votes_stamp()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.user_id := auth.uid();
  new.created_at := now();
  return new;
end;
$$;

create trigger shop_report_votes_stamp
  before insert on public.shop_report_votes
  for each row execute function public.shop_report_votes_stamp();

-- ---------- Lesen nur über eine Funktion ----------
-- Andere sehen Meldungen nur zusammengefasst, ohne Nutzer-IDs: Sonst ließe sich aus den
-- Meldungen nachbauen, welches Gerät wann in welchen Läden war.
-- Ausgeblendet: widerlegte Meldungen (mind. 3 „Stimmt nicht“ und mehr als doppelt so viele
-- wie „Gibt's noch“) und alles, was älter als ein Jahr ist.

create or replace function public.shop_reports_for(p_osm_id text)
returns table (
  id uuid,
  kind text,
  product text,
  price_cents integer,
  created_at timestamptz,
  confirms integer,
  disputes integer,
  mine boolean,
  my_vote smallint
)
language sql
stable
security definer
set search_path = public
as $$
  select r.id, r.kind, r.product, r.price_cents, r.created_at,
         coalesce(sum(case when v.vote = 1 then 1 else 0 end), 0)::int  as confirms,
         coalesce(sum(case when v.vote = -1 then 1 else 0 end), 0)::int as disputes,
         r.user_id = auth.uid() as mine,
         coalesce(max(case when v.user_id = auth.uid() then v.vote end), 0)::smallint as my_vote
  from public.shop_reports r
  left join public.shop_report_votes v on v.report_id = r.id
  where r.osm_id = p_osm_id
    and r.created_at > now() - interval '365 days'
    and auth.uid() is not null
  group by r.id
  having not (coalesce(sum(case when v.vote = -1 then 1 else 0 end), 0) >= 3
              and coalesce(sum(case when v.vote = -1 then 1 else 0 end), 0)
                > 2 * coalesce(sum(case when v.vote = 1 then 1 else 0 end), 0))
  order by confirms desc, r.created_at desc
  limit 60;
$$;

revoke all on function public.shop_reports_for(text) from public, anon;
grant execute on function public.shop_reports_for(text) to authenticated;
revoke all on function public.is_own_report(uuid) from public, anon;
grant execute on function public.is_own_report(uuid) to authenticated;

-- ---------- Row Level Security ----------

alter table public.shop_reports      enable row level security;
alter table public.shop_report_votes enable row level security;

-- Direkt sieht jeder nur seine eigenen Zeilen; alles andere geht über shop_reports_for().
create policy "Eigene Meldungen lesen" on public.shop_reports
  for select to authenticated using (user_id = auth.uid());
create policy "Eigene Meldung anlegen" on public.shop_reports
  for insert to authenticated with check (user_id = auth.uid());
create policy "Eigene Meldung löschen" on public.shop_reports
  for delete to authenticated using (user_id = auth.uid());

create policy "Eigene Stimmen lesen" on public.shop_report_votes
  for select to authenticated using (user_id = auth.uid());
create policy "Stimme abgeben, nicht für eigene Meldung" on public.shop_report_votes
  for insert to authenticated
  with check (user_id = auth.uid() and not public.is_own_report(report_id));
create policy "Eigene Stimme ändern" on public.shop_report_votes
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and not public.is_own_report(report_id));
create policy "Eigene Stimme zurücknehmen" on public.shop_report_votes
  for delete to authenticated using (user_id = auth.uid());

grant select, insert, delete on public.shop_reports to authenticated;
grant select, insert, update, delete on public.shop_report_votes to authenticated;
