// Prüft die Sortiments-Migration in PGlite (Postgres im Speicher) mit nachgebauten Supabase-Schemas.
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const migration = readFileSync(
  new URL('../../supabase/migrations/20261211120100_shop_reports.sql', import.meta.url),
  'utf8',
);
const users = Array.from({ length: 6 }, (_, i) => `00000000-0000-0000-0000-00000000000${i + 1}`);
const [A, B, C, D, E, F] = users;

const SUPABASE_STUBS = `
  create role anon nologin;
  create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated;
  grant usage on schema public to anon, authenticated;
`;

let db;
async function as(user, sql, params) {
  await db.exec(
    `reset role; select set_config('request.jwt.claim.sub', '${user ?? ''}', false); set role ${user ? 'authenticated' : 'anon'};`,
  );
  try {
    return await db.query(sql, params);
  } finally {
    await db.exec('reset role;');
  }
}

before(async () => {
  db = new PGlite();
  await db.exec(SUPABASE_STUBS);
  await db.exec(`insert into auth.users values ${users.map((u) => `('${u}')`).join(',')};`);
  await db.exec(migration);
});

let report;

test('A meldet ein Produkt mit Preis; Text wird getrimmt', async () => {
  const r = await as(
    A,
    `insert into shop_reports (osm_id, kind, product, price_cents) values ('node/42', 'beer', '  Augustiner Helles ', 179) returning *`,
  );
  report = r.rows[0];
  assert.equal(report.product, 'Augustiner Helles');
  assert.equal(report.user_id, A);
});

test('Ungültiges wird abgelehnt', async () => {
  await assert.rejects(as(A, `insert into shop_reports (osm_id, kind, product) values ('foo/1', 'beer', 'Pils')`));
  await assert.rejects(as(A, `insert into shop_reports (osm_id, kind, product) values ('node/1', 'bier', 'Pils')`));
  await assert.rejects(as(A, `insert into shop_reports (osm_id, kind, product) values ('node/1', 'beer', 'x')`));
  await assert.rejects(
    as(A, `insert into shop_reports (osm_id, kind, product, price_cents) values ('node/1', 'beer', 'Pils', 0)`),
  );
});

test('Niemand meldet im Namen anderer', async () => {
  await assert.rejects(
    as(B, `insert into shop_reports (osm_id, kind, product, user_id) values ('node/42', 'wine', 'Riesling', '${A}')`),
  );
});

test('Ohne Anmeldung kein Zugriff', async () => {
  await assert.rejects(as(null, `select * from shop_report_summary`));
  await assert.rejects(as(null, `insert into shop_reports (osm_id, kind, product) values ('node/1', 'beer', 'Pils')`));
});

test('Andere sehen die Meldung mit Zählern und stimmen ab', async () => {
  await as(B, `insert into shop_report_votes (report_id, vote) values ($1, 1)`, [report.id]);
  await as(C, `insert into shop_report_votes (report_id, vote) values ($1, 1)`, [report.id]);
  // Stimme ändern per Upsert (so macht es die App)
  await as(
    C,
    `insert into shop_report_votes (report_id, user_id, vote) values ($1, $2, -1)
     on conflict (report_id, user_id) do update set vote = excluded.vote`,
    [report.id, C],
  );
  const r = await as(D, `select product, confirms, disputes from shop_report_summary where osm_id = 'node/42'`);
  assert.deepEqual(r.rows, [{ product: 'Augustiner Helles', confirms: 1, disputes: 1 }]);
});

test('Fremde Stimmen und Meldungen lassen sich nicht ändern oder löschen', async () => {
  await as(D, `update shop_report_votes set vote = 1 where user_id = $1`, [C]);
  await as(D, `delete from shop_reports where id = $1`, [report.id]);
  const v = await as(A, `select vote from shop_report_votes where user_id = $1`, [C]);
  assert.equal(v.rows[0].vote, -1);
  const r = await as(A, `select count(*)::int as n from shop_reports`);
  assert.equal(r.rows[0].n, 1);
});

test('Widerlegte Meldungen verschwinden aus der Übersicht', async () => {
  await as(D, `insert into shop_report_votes (report_id, vote) values ($1, -1)`, [report.id]);
  let r = await as(F, `select count(*)::int as n from shop_report_summary`);
  assert.equal(r.rows[0].n, 1, '2 dagegen, 1 dafür: noch sichtbar');
  await as(E, `insert into shop_report_votes (report_id, vote) values ($1, -1)`, [report.id]);
  r = await as(F, `select count(*)::int as n from shop_report_summary`);
  assert.equal(r.rows[0].n, 0, '3 dagegen, 1 dafür: weg');
});

test('Eigene Meldung löschen nimmt die Stimmen mit', async () => {
  await as(A, `delete from shop_reports where id = $1`, [report.id]);
  const r = await as(A, `select count(*)::int as n from shop_report_votes`);
  assert.equal(r.rows[0].n, 0);
});

test('Tageslimit: höchstens 40 Meldungen pro Nutzer', async () => {
  for (let i = 0; i < 40; i++) {
    await as(B, `insert into shop_reports (osm_id, kind, product) values ('node/${i + 1}', 'beer', 'Pils ${i}')`);
  }
  await assert.rejects(
    as(B, `insert into shop_reports (osm_id, kind, product) values ('node/99', 'beer', 'Noch eins')`),
    /Zu viele Meldungen/,
  );
});
