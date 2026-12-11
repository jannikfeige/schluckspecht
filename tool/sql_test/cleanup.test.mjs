// Prüft Aufräum-Job und „Meine Daten löschen“ in PGlite mit nachgebauten Supabase-Schemas.
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const read = (f) => readFileSync(new URL(`../../supabase/migrations/${f}`, import.meta.url), 'utf8');
const A = '00000000-0000-0000-0000-00000000000a';
const B = '00000000-0000-0000-0000-00000000000b';
const C = '00000000-0000-0000-0000-00000000000c';
const OLD = '00000000-0000-0000-0000-0000000000dd';

const SUPABASE_STUBS = `
  create role anon nologin;
  create role authenticated nologin;
  create schema auth;
  create table auth.users (
    id uuid primary key,
    is_anonymous boolean not null default true,
    created_at timestamptz not null default now()
  );
  create table auth.sessions (
    id uuid primary key default gen_random_uuid(),
    user_id uuid references auth.users (id) on delete cascade,
    created_at timestamptz default now(),
    updated_at timestamptz default now(),
    refreshed_at timestamp
  );
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated;
  grant usage on schema public to anon, authenticated;
  create schema storage;
  create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner uuid);
  alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as
    $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
  grant usage on schema storage to authenticated;
  grant select, insert, delete on storage.objects to authenticated;
  create publication supabase_realtime;
`;

let db;
async function as(user, sql, params) {
  await db.exec(`reset role; select set_config('request.jwt.claim.sub', '${user ?? ''}', false); set role ${user ? 'authenticated' : 'anon'};`);
  try { return await db.query(sql, params); } finally { await db.exec('reset role;'); }
}
const count = async (sql) => Number((await db.query(sql)).rows[0].n);

let running, ended;

before(async () => {
  db = new PGlite();
  await db.exec(SUPABASE_STUBS);
  await db.exec(`insert into auth.users (id) values ('${A}'), ('${B}'), ('${C}');`);
  await db.exec(`insert into auth.users (id, created_at) values ('${OLD}', now() - interval '200 days');`);
  await db.exec(read('20261211120000_party.sql'));
  await db.exec(read('20261211120100_shop_reports.sql'));
  await db.exec(read('20261211120200_cleanup.sql'));

  running = (await as(A, `select * from create_party('Läuft', 'Jannik')`)).rows[0];
  ended = (await as(B, `select * from create_party('Vorbei', 'Leonie')`)).rows[0];
  await as(C, `select * from join_party($1, 'Tom')`, [running.code]);
  await db.exec(`update parties set ends_at = now() - interval '8 days' where id = '${ended.id}'`);
  await db.exec(`insert into storage.objects (bucket_id, name, owner) values
    ('party-photos', '${running.id}/a.jpg', '${A}'),
    ('party-photos', '${ended.id}/b.jpg', '${B}'),
    ('party-photos', '00000000-0000-0000-0000-0000000000ff/weg.jpg', '${B}')`);
});

test('Fotos von alten und verschwundenen Partys werden gefunden, laufende nicht', async () => {
  const r = await db.query('select public.expired_party_photo_paths() as p');
  assert.deepEqual(r.rows[0].p.sort(), [`00000000-0000-0000-0000-0000000000ff/weg.jpg`, `${ended.id}/b.jpg`].sort());
});

test('Nutzer dürfen den Job nicht aufrufen', async () => {
  await assert.rejects(as(A, 'select public.cleanup_expired()'), /permission denied/);
  await assert.rejects(as(A, 'select public.expired_party_photo_paths()'), /permission denied/);
});

test('Job löscht alte Partys und lange ungenutzte anonyme Konten', async () => {
  const r = (await db.query('select public.cleanup_expired() as r')).rows[0].r;
  assert.equal(r.parties, 1);
  assert.equal(r.users, 1);
  assert.equal(r.photos, 2);
  assert.equal(r.photos_request_sent, false); // ohne Vault/pg_net in den Tests
  assert.equal(await count(`select count(*) n from parties where id = '${ended.id}'`), 0);
  assert.equal(await count(`select count(*) n from parties where id = '${running.id}'`), 1);
  assert.equal(await count(`select count(*) n from auth.users where id = '${OLD}'`), 0);
  assert.equal(await count(`select count(*) n from auth.users`), 3);
});

test('Altes Konto mit frischer Sitzung bleibt', async () => {
  const D = '00000000-0000-0000-0000-0000000000ee';
  await db.exec(`insert into auth.users (id, created_at) values ('${D}', now() - interval '200 days');
                 insert into auth.sessions (user_id, created_at, updated_at, refreshed_at)
                 values ('${D}', now() - interval '200 days', now() - interval '200 days', now()::timestamp - interval '2 days');`);
  await db.query('select public.cleanup_expired()');
  assert.equal(await count(`select count(*) n from auth.users where id = '${D}'`), 1);
});

test('my_photo_paths liefert nur eigene Fotos', async () => {
  const r = await as(B, 'select public.my_photo_paths() as p');
  assert.deepEqual(r.rows[0].p.sort(), [`00000000-0000-0000-0000-0000000000ff/weg.jpg`, `${ended.id}/b.jpg`].sort());
  const a = await as(A, 'select public.my_photo_paths() as p');
  assert.deepEqual(a.rows[0].p, [`${running.id}/a.jpg`]);
  await assert.rejects(as(null, 'select public.my_photo_paths()'), /permission denied/);
});

test('delete_my_data löscht das eigene Konto samt Mitgliedschaften', async () => {
  await as(C, `insert into party_posts (party_id, body) values ($1, 'Prost')`, [running.id]);
  await as(C, 'select public.delete_my_data()');
  assert.equal(await count(`select count(*) n from auth.users where id = '${C}'`), 0);
  assert.equal(await count(`select count(*) n from party_members where user_id = '${C}'`), 0);
  assert.equal(await count(`select count(*) n from party_posts where user_id = '${C}'`), 0);
  // Die Party von A läuft weiter.
  assert.equal(await count(`select count(*) n from party_members where party_id = '${running.id}'`), 1);
});

test('Ohne Anmeldung geht delete_my_data nicht', async () => {
  await assert.rejects(as(null, 'select public.delete_my_data()'), /permission denied/);
});
