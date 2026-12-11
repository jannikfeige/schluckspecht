// Prüft die Party-Migration in PGlite (Postgres im Speicher) mit nachgebauten Supabase-Schemas.
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const migration = readFileSync(new URL('../../supabase/migrations/20261211120000_party.sql', import.meta.url), 'utf8');
const A = '00000000-0000-0000-0000-00000000000a';
const B = '00000000-0000-0000-0000-00000000000b';
const C = '00000000-0000-0000-0000-00000000000c';

const SUPABASE_STUBS = `
  create role anon nologin;
  create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key);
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

before(async () => {
  db = new PGlite();
  await db.exec(SUPABASE_STUBS);
  await db.exec(`insert into auth.users values ('${A}'), ('${B}'), ('${C}');`);
  await db.exec(migration);
});

let party;

test('A legt eine Party an und ist Mitglied', async () => {
  const r = await as(A, `select * from create_party('Freitagabend', 'Jannik', '#63E6E2')`);
  party = r.rows[0];
  assert.match(party.code, /^[A-Z0-9]{6}$/);
  const m = await as(A, 'select display_name from party_members where party_id = $1', [party.id]);
  assert.deepEqual(m.rows.map((x) => x.display_name), ['Jannik']);
});

test('B sieht die Party erst nach dem Beitritt', async () => {
  const before = await as(B, 'select * from parties');
  assert.equal(before.rows.length, 0);
  await as(B, `select * from join_party($1, 'Lena', '#FF9F0A')`, [party.code.toLowerCase()]);
  const after = await as(B, 'select name from parties');
  assert.deepEqual(after.rows.map((x) => x.name), ['Freitagabend']);
  const members = await as(B, 'select display_name from party_members where party_id = $1 order by joined_at', [party.id]);
  assert.equal(members.rows.length, 2);
});

test('Falscher Code schlägt fehl', async () => {
  await assert.rejects(as(C, `select * from join_party('ZZZZZZ', 'Tom')`), /Keine laufende Party/);
});

test('Jeder ändert nur den eigenen Stand', async () => {
  await as(B, 'update party_members set bac = 0.4, bac_limit = 0.8, updated_at = now() where party_id = $1', [party.id]);
  const r = await as(A, 'select display_name, bac::float as bac from party_members where party_id = $1 order by display_name', [party.id]);
  assert.deepEqual(r.rows, [{ display_name: 'Jannik', bac: 0 }, { display_name: 'Lena', bac: 0.4 }]);
  await assert.rejects(as(B, 'update party_members set party_id = gen_random_uuid() where user_id = $1', [B]), /permission denied/);
});

test('C (kein Mitglied) sieht nichts und kann nicht posten', async () => {
  const r = await as(C, 'select * from party_members');
  assert.equal(r.rows.length, 0);
  await assert.rejects(as(C, `insert into party_posts (party_id, body) values ($1, 'Hallo')`, [party.id]), /row-level security/);
});

test('Posts und Reaktionen unter Mitgliedern', async () => {
  const p = await as(B, `insert into party_posts (party_id, body, image_path) values ($1, 'Erste Runde!', $2) returning id`, [party.id, `${party.id}/x.jpg`]);
  const postId = p.rows[0].id;
  await as(A, `insert into party_reactions (post_id, party_id, emoji) values ($1, $2, '🍻')`, [postId, party.id]);
  await assert.rejects(as(A, `insert into party_reactions (post_id, party_id, emoji) values ($1, $2, '🤮')`, [postId, party.id]), /check constraint/);
  const r = await as(B, 'select emoji from party_reactions where post_id = $1', [postId]);
  assert.deepEqual(r.rows.map((x) => x.emoji), ['🍻']);
  await assert.rejects(as(A, 'delete from party_posts where id = $1 returning id', [postId]).then((x) => { if (!x.rows.length) throw new Error('nicht gelöscht'); }), /nicht gelöscht/);
});

test('Fotos: nur Mitglieder laden in den Party-Ordner hoch und lesen ihn', async () => {
  await as(A, `insert into storage.objects (bucket_id, name, owner) values ('party-photos', $1, $2)`, [`${party.id}/a.jpg`, A]);
  await assert.rejects(as(C, `insert into storage.objects (bucket_id, name, owner) values ('party-photos', $1, $2)`, [`${party.id}/c.jpg`, C]), /row-level security/);
  const seenByB = await as(B, `select name from storage.objects where bucket_id = 'party-photos'`);
  assert.equal(seenByB.rows.length, 1);
  const seenByC = await as(C, `select name from storage.objects where bucket_id = 'party-photos'`);
  assert.equal(seenByC.rows.length, 0);
});

test('Austreten entfernt nur einen selbst', async () => {
  await as(B, 'delete from party_members where party_id = $1 and user_id = $2', [party.id, A]);
  await as(B, 'delete from party_members where party_id = $1 and user_id = $2', [party.id, B]);
  const r = await as(A, 'select display_name from party_members where party_id = $1', [party.id]);
  assert.deepEqual(r.rows.map((x) => x.display_name), ['Jannik']);
});

test('Posts bekommen die Serverzeit, kein Datum in der Zukunft', async () => {
  await as(A, `select * from create_party('Zeittest', 'A', '#63E6E2')`);
  const p = await as(A, `select id from parties where name = 'Zeittest'`);
  const r = await as(
    A,
    `insert into party_posts (party_id, body, created_at) values ($1, 'hallo', '2099-01-01') returning created_at`,
    [p.rows[0].id],
  );
  assert.ok(new Date(r.rows[0].created_at).getFullYear() < 2099);
});
