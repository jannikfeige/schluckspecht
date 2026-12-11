-- Party-Modus: gemeinsam tracken, Posts mit Bild, Reaktionen.
-- Geteilt wird nur der geschätzte Promillewert und das Limit, keine einzelnen Getränke.
-- Voraussetzung: anonyme Anmeldung in Supabase Auth ist aktiviert.


-- ---------- Tabellen ----------

create table public.parties (
  id          uuid primary key default gen_random_uuid(),
  code        text not null unique check (code ~ '^[A-Z0-9]{6}$'),
  name        text not null check (char_length(name) between 1 and 40),
  created_by  uuid not null default auth.uid() references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now(),
  ends_at     timestamptz not null default now() + interval '24 hours'
);

create table public.party_members (
  party_id       uuid not null references public.parties (id) on delete cascade,
  user_id        uuid not null default auth.uid() references auth.users (id) on delete cascade,
  display_name   text not null check (char_length(display_name) between 1 and 24),
  color          text not null default '#63E6E2' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  bac            numeric(4,2) not null default 0 check (bac between 0 and 6),
  bac_limit      numeric(3,1) not null default 0.5 check (bac_limit between 0.1 and 3),
  updated_at     timestamptz not null default now(),
  joined_at      timestamptz not null default now(),
  primary key (party_id, user_id)
);

create table public.party_posts (
  id          uuid primary key default gen_random_uuid(),
  party_id    uuid not null references public.parties (id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  body        text check (char_length(body) <= 280),
  image_path  text,
  created_at  timestamptz not null default now(),
  check (coalesce(char_length(body), 0) > 0 or image_path is not null)
);
create index party_posts_party_created on public.party_posts (party_id, created_at desc);

create table public.party_reactions (
  post_id     uuid not null references public.party_posts (id) on delete cascade,
  party_id    uuid not null references public.parties (id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  emoji       text not null check (emoji in ('🍻', '😂', '💧', '❤️')),
  created_at  timestamptz not null default now(),
  primary key (post_id, user_id, emoji)
);
create index party_reactions_party on public.party_reactions (party_id);

-- ---------- Hilfsfunktionen ----------

-- Ist der angemeldete Nutzer Mitglied der Party? (security definer, damit RLS nicht rekursiv prüft)
create or replace function public.is_party_member(p_party uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.party_members m
    where m.party_id = p_party and m.user_id = auth.uid()
  );
$$;

-- Party anlegen und selbst beitreten. Gibt die Party zurück.
create or replace function public.create_party(p_name text, p_display_name text, p_color text default '#63E6E2')
returns public.parties
language plpgsql
security definer
set search_path = public
as $$
declare
  v_party public.parties;
  v_code  text;
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  if auth.uid() is null then
    raise exception 'Nicht angemeldet' using errcode = '28000';
  end if;
  loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code || substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.parties where code = v_code);
  end loop;

  insert into public.parties (code, name, created_by)
  values (v_code, trim(p_name), auth.uid())
  returning * into v_party;

  insert into public.party_members (party_id, user_id, display_name, color)
  values (v_party.id, auth.uid(), trim(p_display_name), p_color);

  return v_party;
end;
$$;

-- Mit Code beitreten (oder Namen/Farbe aktualisieren, wenn schon Mitglied).
create or replace function public.join_party(p_code text, p_display_name text, p_color text default '#63E6E2')
returns public.parties
language plpgsql
security definer
set search_path = public
as $$
declare
  v_party public.parties;
begin
  if auth.uid() is null then
    raise exception 'Nicht angemeldet' using errcode = '28000';
  end if;

  select * into v_party from public.parties
  where code = upper(trim(p_code)) and ends_at > now();
  if not found then
    raise exception 'Keine laufende Party mit diesem Code' using errcode = 'P0002';
  end if;

  if (select count(*) from public.party_members where party_id = v_party.id) >= 30
     and not public.is_party_member(v_party.id) then
    raise exception 'Die Party ist voll' using errcode = 'P0001';
  end if;

  insert into public.party_members (party_id, user_id, display_name, color)
  values (v_party.id, auth.uid(), trim(p_display_name), p_color)
  on conflict (party_id, user_id)
  do update set display_name = excluded.display_name, color = excluded.color;

  return v_party;
end;
$$;

revoke all on function public.create_party(text, text, text) from public, anon;
revoke all on function public.join_party(text, text, text) from public, anon;
grant execute on function public.create_party(text, text, text) to authenticated;
grant execute on function public.join_party(text, text, text) to authenticated;
grant execute on function public.is_party_member(uuid) to authenticated;

-- Zeit und Absender setzt der Server (sonst könnte ein Post mit Datum in der Zukunft
-- für immer oben im Feed stehen).
create or replace function public.party_stamp()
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

create trigger party_posts_stamp before insert on public.party_posts
  for each row execute function public.party_stamp();
create trigger party_reactions_stamp before insert on public.party_reactions
  for each row execute function public.party_stamp();

-- ---------- Row Level Security ----------

alter table public.parties         enable row level security;
alter table public.party_members   enable row level security;
alter table public.party_posts     enable row level security;
alter table public.party_reactions enable row level security;

-- Partys: sehen nur Mitglieder. Anlegen nur über create_party.
create policy "Mitglieder sehen ihre Party" on public.parties
  for select to authenticated using (public.is_party_member(id));
create policy "Ersteller darf Party ändern" on public.parties
  for update to authenticated using (created_by = auth.uid()) with check (created_by = auth.uid());
create policy "Ersteller darf Party löschen" on public.parties
  for delete to authenticated using (created_by = auth.uid());

-- Mitglieder: sehen sich gegenseitig, ändern nur sich selbst, dürfen austreten.
create policy "Mitglieder sehen Mitglieder" on public.party_members
  for select to authenticated using (public.is_party_member(party_id));
create policy "Eigenen Stand aktualisieren" on public.party_members
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "Party verlassen" on public.party_members
  for delete to authenticated using (user_id = auth.uid());

-- Posts
create policy "Mitglieder sehen Posts" on public.party_posts
  for select to authenticated using (public.is_party_member(party_id));
create policy "Mitglieder posten" on public.party_posts
  for insert to authenticated with check (user_id = auth.uid() and public.is_party_member(party_id));
create policy "Eigene Posts löschen" on public.party_posts
  for delete to authenticated using (user_id = auth.uid());

-- Reaktionen
create policy "Mitglieder sehen Reaktionen" on public.party_reactions
  for select to authenticated using (public.is_party_member(party_id));
create policy "Mitglieder reagieren" on public.party_reactions
  for insert to authenticated with check (
    user_id = auth.uid()
    and public.is_party_member(party_id)
    and exists (select 1 from public.party_posts p where p.id = post_id and p.party_id = party_reactions.party_id)
  );
create policy "Eigene Reaktion entfernen" on public.party_reactions
  for delete to authenticated using (user_id = auth.uid());

grant select, update, delete on public.parties to authenticated;
grant select, update, delete on public.party_members to authenticated;
grant select, insert, delete on public.party_posts to authenticated;
grant select, insert, delete on public.party_reactions to authenticated;

-- Nur Stand, Limit, Name und Farbe sind änderbar, nicht Party oder Nutzer.
revoke update on public.party_members from authenticated;
grant update (display_name, color, bac, bac_limit, updated_at) on public.party_members to authenticated;
revoke update on public.parties from authenticated;
grant update (name, ends_at) on public.parties to authenticated;

-- ---------- Realtime ----------

alter table public.party_members   replica identity full;
alter table public.party_posts     replica identity full;
alter table public.party_reactions replica identity full;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.party_members, public.party_posts, public.party_reactions;
  end if;
end;
$$;

-- ---------- Fotos (Storage) ----------
-- Privater Bucket; Pfad: <party_id>/<datei>.jpg

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('party-photos', 'party-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "Mitglieder sehen Party-Fotos" on storage.objects
  for select to authenticated
  using (bucket_id = 'party-photos' and public.is_party_member(((storage.foldername(name))[1])::uuid));

create policy "Mitglieder laden Party-Fotos hoch" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'party-photos' and owner = auth.uid()
              and public.is_party_member(((storage.foldername(name))[1])::uuid));

create policy "Eigene Party-Fotos löschen" on storage.objects
  for delete to authenticated
  using (bucket_id = 'party-photos' and owner = auth.uid());
