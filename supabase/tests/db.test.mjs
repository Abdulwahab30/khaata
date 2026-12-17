// Runs the real migration in an in-process Postgres (PGlite) and attacks it.
// cd supabase/tests && npm install && npm test
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const db = new PGlite();
// Minimal stand-in for what Supabase provides.
await db.exec(`
  create role anon; create role authenticated;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
  grant usage on schema auth, public to authenticated, anon;
`);
await db.exec(readFileSync(new URL('../migrations/0001_schema.sql', import.meta.url), 'utf8'));

const id = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const [ALI, AHMED, EVE] = [id(1), id(2), id(3)];
for (const [u, name] of [[ALI, 'Ali'], [AHMED, 'Ahmed'], [EVE, 'Eve']]) {
  await db.query(`insert into auth.users values ($1, $2, $3)`, [u, `${name}@x.test`, { display_name: name }]);
}

async function as(user, sql, params = []) {
  await db.exec(`set role authenticated; set test.uid = '${user}';`);
  try { return (await db.query(sql, params)).rows; }
  finally { await db.exec(`reset role; reset test.uid;`); }
}
const fails = (p, re) => assert.rejects(p, re);
let passed = 0;
const test = async (name, fn) => { await fn(); passed++; console.log('ok -', name); };

const AHMED_C = id(11), BILAL_C = id(12);
await as(ALI, `insert into contacts (id, name) values ($1,'Ahmed'), ($2,'Bilal')`, [AHMED_C, BILAL_C]);

const expense = (eid, shares, extra = {}) => ({
  id: eid, title: 'Dinner', amount_minor: 300000, currency: 'PKR', split_method: 'equal',
  occurred_at: '2026-12-01T20:00:00Z',
  participants: [null, AHMED_C, BILAL_C].map((c, i) => ({ contact_id: c, share_minor: shares[i], is_payer: i === 0 })),
  ...extra,
});
const save = (user, p) => as(user, `select save_expense($1)`, [p]);
const E1 = id(100);

await test('unregistered contacts can be in an expense', async () => {
  await save(ALI, expense(E1, [100000, 100000, 100000]));
  assert.equal((await as(ALI, `select * from expense_participants`)).length, 3);
});
await test('retrying a create does not duplicate', async () => {
  await save(ALI, expense(E1, [100000, 100000, 100000]));
  assert.equal((await as(ALI, `select * from expenses`)).length, 1);
  assert.equal((await as(ALI, `select * from expense_participants`)).length, 3);
});
await test('shares must add up, and nothing is half saved', async () => {
  await fails(save(ALI, expense(id(101), [100000, 100000, 1])), /shares_do_not_match_total/);
  const bad = expense(id(102), [100000, 100000, 100000]);
  bad.participants[2].contact_id = id(999);
  await fails(save(ALI, bad), /unknown_contact/);
  assert.equal((await as(ALI, `select * from expenses`)).length, 1);
});
await test('strangers see nothing and cannot write', async () => {
  for (const t of ['expenses', 'expense_participants', 'contacts', 'settlements', 'notifications']) {
    assert.equal((await as(EVE, `select * from ${t}`)).length, 0, t);
  }
  await fails(save(EVE, expense(E1, [100000, 100000, 100000], { base_version: 1 })), /not_allowed/);
  await fails(save(EVE, expense(id(103), [100000, 100000, 100000])), /unknown_contact/);
  await fails(as(EVE, `select delete_expense($1)`, [E1]), /not_allowed/);
});
await test('clients cannot write financial tables or link accounts directly', async () => {
  await fails(as(ALI, `update expense_participants set share_minor = 0`), /permission denied/);
  await fails(as(ALI, `delete from expenses`), /permission denied/);
  await fails(as(ALI, `update contacts set linked_user_id = $1`, [EVE]), /permission denied/);
  await fails(as(ALI, `select notify($1,'x','x','x','x','x')`, [EVE]), /permission denied/);
});

let code;
await test('linking needs acceptance and carries history over', async () => {
  code = (await db.query(`select khaata_code from profiles where id=$1`, [AHMED])).rows[0].khaata_code;
  const [found] = await as(ALI, `select * from find_profile($1)`, [code]);
  assert.equal(found.id, AHMED);
  const [{ send_invite: inv }] = await as(ALI, `select send_invite($1,$2)`, [AHMED, AHMED_C]);
  assert.equal((await as(AHMED, `select * from expenses`)).length, 0);
  await fails(as(EVE, `select respond_invite($1,true)`, [inv]), /not_allowed/);
  await as(AHMED, `select respond_invite($1,true)`, [inv]);
  assert.equal((await as(AHMED, `select * from expenses`)).length, 1);
  assert.equal((await as(AHMED, `select linked_user_id from contacts`))[0].linked_user_id, ALI);
});
await test('a participant answers only for themselves', async () => {
  await as(AHMED, `select respond_share($1,false,'I was not there')`, [E1]);
  const rows = await as(ALI, `select user_id, status from expense_participants order by status`);
  assert.equal(rows.find((r) => r.user_id === AHMED).status, 'disputed');
  assert.equal(rows.find((r) => r.user_id === null).status, 'pending');
  await fails(as(EVE, `select respond_share($1,true)`, [E1]), /not_allowed/);
  await fails(save(AHMED, expense(E1, [0, 0, 300000], { base_version: 1 })), /not_allowed/);
});
await test('editing checks the version and notifies', async () => {
  await save(ALI, expense(E1, [100000, 50000, 150000], { base_version: 1 }));
  await fails(save(ALI, expense(E1, [100000, 100000, 100000], { base_version: 1 })), /version_conflict/);
  const n = await as(AHMED, `select type from notifications where type like 'expense%'`);
  assert.deepEqual(n.map((x) => x.type).sort(), ['expense_updated']); // the expense predates the link, so no 'added' push
});
await test('a khaata is visible to its members and only its owner changes it', async () => {
  const B = id(300);
  const book = { id: B, name: 'Murree Trip', color: 1, member_ids: [AHMED_C], archived: false };
  await as(ALI, `select save_book($1)`, [book]);
  await as(ALI, `select save_book($1)`, [book]);
  assert.equal((await as(AHMED, `select * from books`)).length, 1);
  assert.equal((await as(EVE, `select * from books`)).length, 0);
  assert.equal((await as(EVE, `select * from book_members`)).length, 0);
  await fails(as(EVE, `select save_book($1)`, [{ ...book, member_ids: [] }]), /not_allowed/);
  await fails(as(AHMED, `select save_book($1)`, [{ ...book, member_ids: [] }]), /not_allowed/);
  await fails(save(ALI, expense(id(301), [100000, 100000, 100000], { book_id: B })), /not_in_book/);
  // An expense Ahmed has no share in is still visible to them as a member.
  const solo = expense(id(302), [200000, 0, 100000], { book_id: B });
  solo.participants = [solo.participants[0]];
  solo.participants[0].share_minor = 300000;
  await save(ALI, solo);
  assert.equal((await as(AHMED, `select * from expenses where book_id = $1`, [B])).length, 1);
  assert.equal((await as(EVE, `select * from expenses`)).length, 0);
});
await test('any joined member can write in a khaata, whoever paid', async () => {
  const B = id(300); // Ali's book: Ali (owner), Ahmed (joined), Bilal (not registered)
  await as(ALI, `select save_book($1)`, [{ id: B, name: 'Murree Trip', member_ids: [AHMED_C, BILAL_C] }]);
  const row = (contact_id, share_minor, is_payer = false) => ({ contact_id, share_minor, is_payer });
  // Ahmed records that Bilal paid; null means the book's owner.
  await save(AHMED, expense(id(400), [], { book_id: B, participants: [row(null, 100000), row(AHMED_C, 100000), row(BILAL_C, 100000, true)] }));
  const rows = await as(ALI, `select * from expense_participants where expense_id = $1`, [id(400)]);
  assert.equal(rows.length, 3);
  assert.equal(rows.find((r) => r.contact_id === null).user_id, ALI);
  assert.equal(rows.find((r) => r.contact_id === AHMED_C).status, 'confirmed');
  assert.ok((await as(ALI, `select * from notifications where route = $1`, ['/expense/' + id(400)])).length);
  // The owner sees an entry they have no share in, and may remove it; editing stays with its writer.
  const mine = expense(id(401), [], { book_id: B, participants: [row(AHMED_C, 150000, true), row(BILAL_C, 150000)] });
  await save(AHMED, mine);
  assert.equal((await as(ALI, `select * from expenses where id = $1`, [id(401)])).length, 1);
  await fails(save(ALI, { ...mine, base_version: 1 }), /not_allowed/);
  await as(ALI, `select delete_expense($1)`, [id(401)]);
  // Ahmed settles with Bilal, who is not one of Ahmed's contacts.
  const pay = { id: id(402), book_id: B, contact_id: BILAL_C, direction: 'paid', amount_minor: 100000, currency: 'PKR', paid_at: '2026-12-03T10:00:00Z' };
  await as(AHMED, `select create_settlement($1)`, [pay]);
  assert.equal((await as(AHMED, `select to_name from settlements where id = $1`, [pay.id]))[0].to_name, 'Bilal');
  // Outsiders still cannot write in it.
  await fails(save(EVE, expense(id(403), [], { book_id: B, participants: [row(null, 300000, true)] })), /not_allowed/);
  await fails(as(EVE, `select create_settlement($1)`, [{ ...pay, id: id(404) }]), /not_allowed/);
  await fails(save(AHMED, expense(id(405), [], { book_id: B, participants: [row(id(999), 300000, true)] })), /not_in_book/);
  await as(ALI, `select delete_expense($1)`, [id(400)]);
  await as(ALI, `select reverse_settlement($1)`, [pay.id]).catch(() => {});
});
await test('a khaata QR lets its holder join, and stops working once someone is removed', async () => {
  const B = id(500);
  const book = { id: B, name: 'Flat', member_ids: [BILAL_C] };
  await as(ALI, `select save_book($1)`, [book]);
  const token = async () => (await as(ALI, `select join_token from books where id = $1`, [B]))[0].join_token;
  const first = await token();
  await fails(as(EVE, `select join_book($1, 'guess')`, [B]), /bad_code/);
  assert.equal((await as(EVE, `select * from books`)).length, 0);
  await as(EVE, `select join_book($1, $2)`, [B, first]);
  await as(EVE, `select join_book($1, $2)`, [B, first]);
  assert.equal((await as(ALI, `select * from book_members where book_id = $1`, [B])).length, 2);
  assert.equal((await as(EVE, `select * from books`)).length, 1);
  assert.equal((await as(EVE, `select * from contacts where linked_user_id = $1`, [ALI])).length, 1);
  await as(ALI, `select save_book($1)`, [book]); // Eve removed
  assert.notEqual(await token(), first);
  assert.equal((await as(EVE, `select * from books`)).length, 0);
  await fails(as(EVE, `select join_book($1, $2)`, [B, first]), /bad_code/);
});
await test('a payment waits for the recipient, who alone can confirm it', async () => {
  const mine = (await as(AHMED, `select id from contacts`))[0].id;
  const s = { id: id(200), contact_id: mine, direction: 'paid', amount_minor: 20000, currency: 'PKR', paid_at: '2026-12-02T10:00:00Z' };
  await as(AHMED, `select create_settlement($1)`, [s]);
  await as(AHMED, `select create_settlement($1)`, [s]);
  assert.deepEqual(await as(ALI, `select status from settlements`), [{ status: 'pending' }]);
  await fails(as(AHMED, `select respond_settlement($1,true)`, [s.id]), /not_allowed/);
  await fails(as(EVE, `select respond_settlement($1,true)`, [s.id]), /not_allowed/);
  await as(ALI, `select respond_settlement($1,true)`, [s.id]);
  await fails(as(ALI, `select respond_settlement($1,false)`, [s.id]), /already_resolved/);
  await as(ALI, `select reverse_settlement($1)`, [s.id]);
  assert.deepEqual(await as(ALI, `select status from settlements`), [{ status: 'reversed' }]);
});
await test('deletion is soft and audited; account deletion keeps history', async () => {
  await as(ALI, `select delete_expense($1)`, [E1]);
  assert.equal((await as(AHMED, `select deleted_at from expenses where id = $1`, [E1]))[0].deleted_at != null, true);
  assert.ok((await db.query(`select * from audit_logs where action='expense_deleted'`)).rows.length);
  await as(AHMED, `select delete_account()`);
  assert.equal((await as(ALI, `select * from expense_participants where expense_id = $1`, [E1])).length, 3);
});

console.log(`\n${passed} database tests passed`);
