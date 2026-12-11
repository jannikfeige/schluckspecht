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

test('Niemand meldet im Namen anderer: der Server setzt den echten Absender', async () => {
  const r = await as(
    B,
    `insert into shop_reports (osm_id, kind, product, user_id) values ('node/42', 'wine', 'Riesling', '${A}') returning user_id`,
  );
  assert.equal(r.rows[0].user_id, B);
  await as(B, `delete from shop_reports where product = 'Riesling'`);
});

test('Zeit und Absender setzt der Server', async () => {
  const r = await as(
    B,
    `insert into shop_reports (osm_id, kind, product, created_at) values ('node/7', 'wine', 'Riesling', '2099-01-01') returning created_at, user_id`,
  );
  assert.ok(new Date(r.rows[0].created_at).getFullYear() < 2099, 'kein Datum in der Zukunft');
  assert.equal(r.rows[0].user_id, B);
  await as(B, `delete from shop_reports where osm_id = 'node/7'`);
});

test('Ohne Anmeldung kein Zugriff', async () => {
  await assert.rejects(as(null, `select * from shop_reports_for('node/42')`));
  await assert.rejects(as(null, `insert into shop_reports (osm_id, kind, product) values ('node/1', 'beer', 'Pils')`));
});

test('Andere sehen keine Nutzer-IDs, nur die Zusammenfassung', async () => {
  const direct = await as(D, `select * from shop_reports`);
  assert.equal(direct.rows.length, 0, 'fremde Zeilen sind direkt nicht lesbar');
  const r = await as(D, `select * from shop_reports_for('node/42')`);
  assert.equal(r.rows.length, 1);
  assert.equal(r.rows[0].mine, false);
  assert.ok(!('user_id' in r.rows[0]));
  const own = await as(A, `select mine from shop_reports_for('node/42')`);
  assert.equal(own.rows[0].mine, true);
});

test('Eigene Meldung nicht selbst bestätigen', async () => {
  await assert.rejects(as(A, `insert into shop_report_votes (report_id, vote) values ($1, 1)`, [report.id]));
});

test('Andere stimmen ab, ändern ihre Stimme; Zähler und eigene Stimme stimmen', async () => {
  await as(B, `insert into shop_report_votes (report_id, vote) values ($1, 1)`, [report.id]);
  await as(C, `insert into shop_report_votes (report_id, vote) values ($1, 1)`, [report.id]);
  // Stimme ändern per Upsert (so macht es die App)
  await as(
    C,
    `insert into shop_report_votes (report_id, user_id, vote) values ($1, $2, -1)
     on conflict (report_id, user_id) do update set vote = excluded.vote`,
    [report.id, C],
  );
  const r = await as(C, `select product, confirms, disputes, my_vote from shop_reports_for('node/42')`);
  assert.deepEqual(r.rows, [{ product: 'Augustiner Helles', confirms: 1, disputes: 1, my_vote: -1 }]);
  const votes = await as(D, `select * from shop_report_votes`);
  assert.equal(votes.rows.length, 0, 'fremde Stimmen sind nicht lesbar');
});

test('Fremde Stimmen und Meldungen lassen sich nicht ändern oder löschen', async () => {
  await as(D, `update shop_report_votes set vote = 1 where user_id = $1`, [C]);
  await as(D, `delete from shop_reports where id = $1`, [report.id]);
  const r = await as(C, `select confirms, disputes from shop_reports_for('node/42')`);
  assert.deepEqual(r.rows, [{ confirms: 1, disputes: 1 }]);
});

test('Widerlegt erst bei mind. 3 dagegen und mehr als doppelt so vielen wie dafür', async () => {
  await as(D, `insert into shop_report_votes (report_id, vote) values ($1, -1)`, [report.id]);
  await as(E, `insert into shop_report_votes (report_id, vote) values ($1, -1)`, [report.id]);
  let r = await as(F, `select count(*)::int as n from shop_reports_for('node/42')`);
  assert.equal(r.rows[0].n, 0, '3 dagegen, 1 dafür: weg');
  await as(F, `insert into shop_report_votes (report_id, vote) values ($1, 1)`, [report.id]);
  r = await as(F, `select count(*)::int as n from shop_reports_for('node/42')`);
  assert.equal(r.rows[0].n, 1, '3 dagegen, 2 dafür: wieder sichtbar');
});

test('Eigene Meldung löschen nimmt die Stimmen mit', async () => {
  await as(A, `delete from shop_reports where id = $1`, [report.id]);
  const r = await db.query(`select count(*)::int as n from shop_report_votes`);
  assert.equal(r.rows[0].n, 0);
});

test('Tageslimit: höchstens 40 Meldungen pro Nutzer, auch mit altem Datum nicht zu umgehen', async () => {
  for (let i = 0; i < 40; i++) {
    await as(
      B,
      `insert into shop_reports (osm_id, kind, product, created_at) values ('node/${i + 1}', 'beer', 'Pils ${i}', now() - interval '2 days')`,
    );
  }
  await assert.rejects(
    as(B, `insert into shop_reports (osm_id, kind, product) values ('node/99', 'beer', 'Noch eins')`),
    /Zu viele Meldungen/,
  );
});
