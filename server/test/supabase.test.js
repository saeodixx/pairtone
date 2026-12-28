import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import WebSocket from 'ws';
import { createApp, KEEP } from '../server.js';
import { supabaseStore } from '../store.js';
import { fakeSupabase, KEY } from '../fake/supabase.js';

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
const wait = ms => new Promise(r => setTimeout(r, ms));
const until = async f => { for (let i = 0; i < 300; i++) { const v = await f(); if (v) return v; await wait(10); } assert.fail('시간 초과: ' + f); };
const room = 'abcd2345';

/// 켤 때마다 저장소를 새로 만든다. Render가 서버를 재우면 남는 것이 Supabase뿐인 것과 같다
async function boot(t, db) {
  const app = createApp({ store: supabaseStore({ url: db.url, key: KEY, delay: 20 }) });
  await app.ready;
  await new Promise(r => app.server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + app.server.address().port;
  let on = true;
  const stop = async () => { if (on) { on = false; await app.stop(); } };
  db.apps.push(stop);
  const open = async (at, hello) => {
    const ws = new WebSocket(base.replace('http', 'ws') + at), got = [];
    ws.on('message', d => got.push(JSON.parse(d))); ws.on('error', () => {});
    await new Promise((r, j) => { ws.once('open', r); ws.once('error', j); });
    const c = { ws, got, send: m => ws.send(JSON.stringify(m)), last: k => got.filter(m => m.t === k).at(-1) };
    c.send({ t: 'hello', ...hello });
    return c;
  };
  return {
    app, base, stop,
    room: async (name, id = room) => { const c = await open('/ws/' + id, { name }); c.hi = await until(() => c.last('welcome')); return c; },
    me: async token => { const c = await open('/ws', { token }); await until(() => c.last('state')); return c; },
    join: async (id, name) => (await fetch(base + '/api/people', { method: 'POST', body: JSON.stringify({ id, name }) })),
    photo: (id = room) => fetch(`${base}/api/rooms/${id}/photo`, { method: 'POST', body: PNG }),
    left: async ids => (await fetch(base + '/api/rooms/left', { method: 'POST', body: JSON.stringify(ids) })).json(),
  };
}
// 서버를 먼저 끄고 Supabase를 끈다
async function setup(t) {
  const db = await fakeSupabase(); db.apps = [];
  t.after(async () => { db.down = false; for (const stop of db.apps) await stop(); await db.close(); });
  return db;
}

test('서버가 껐다 켜져도 친구, 사진, 보정이 그대로다', async t => {
  const db = await setup(t);
  let s = await boot(t, db);
  const { token } = await (await s.join('jiwoo.log', '지우')).json(), b = (await (await s.join('haneul_', '하늘')).json()).token;
  assert.equal(db.tables.people.size, 2, '열쇠를 주기 전에 저장을 마친다');
  assert.ok(!JSON.stringify([...db.tables.people.values()]).includes(token), '열쇠를 그대로 저장하지 않는다');
  const A = await s.me(token), B = await s.me(b);
  A.send({ t: 'add', id: 'haneul_' }); await until(() => B.last('state').requests.length);
  B.send({ t: 'accept', id: 'jiwoo.log' }); await until(() => A.last('state').friends.length);
  const { pic } = await (await fetch(s.base + '/api/pic', { method: 'POST', body: PNG, headers: { authorization: 'Bearer ' + token } })).json();

  const { id } = await (await s.photo()).json(), a = await s.room('가');
  const face = Array.from({ length: 266 }, (_, i) => i / 266);
  a.send({ t: 'face', photo: id, face });
  for (let n = 1; n <= 40; n++) a.send({ t: 'set', n, photo: id, patch: { exposure: n } });
  await until(() => a.last('ack')?.n === 40);
  const before = Date.now();
  await s.stop(); // 저장이 끝나기를 기다렸다가 꺼진다
  assert.ok(db.tables.people.get('jiwoo.log').data.seen >= before, '끌 때 나간 시각도 남는다');

  s = await boot(t, db);
  const c = await s.room('나');
  assert.equal(c.hi.photo.id, id);
  assert.equal(c.hi.edits.exposure, 40);
  assert.deepEqual(c.hi.photo.face, face);
  assert.deepEqual(Buffer.from(await (await fetch(`${s.base}/api/rooms/${room}/photo/${id}`)).arrayBuffer()), PNG);
  assert.deepEqual(Buffer.from(await (await fetch(`${s.base}/api/pic/${pic}`)).arrayBuffer()), PNG);
  assert.equal((await fetch(`${s.base}/api/pic/zzzz2222`)).status, 404);
  const st = (await s.me(token)).last('state');
  assert.deepEqual([st.me.pic, st.friends[0].id], [pic, 'haneul_']);
});

test('모두 나갔다가 바로 들어와도, 저장이 느려도 마지막 보정이 보인다', async t => {
  const db = await setup(t), s = await boot(t, db);
  const { id } = await (await s.photo()).json();
  db.slow = 60;
  for (let i = 1; i <= 4; i++) {
    const a = await s.room('가');
    assert.equal(a.hi.edits.exposure, (i - 1) * 10);
    a.send({ t: 'set', n: 1, photo: id, patch: { exposure: i * 10 } });
    await until(() => a.last('ack'));
    a.ws.close(); await wait(15);
  }
  await s.stop();
  assert.equal(db.tables.rooms.get(room).state.edits.exposure, 40);
});

test('7일 지난 방은 사진 파일까지 지우고, 자는 동안 지난 것은 켤 때 지운다', async t => {
  const db = await setup(t);
  let s = await boot(t, db);
  for (const id of ['aaaa2222', 'bbbb3333', room]) assert.equal((await s.photo(id)).status, 200);
  const age = (id, ms) => { db.tables.rooms.get(id).used_at = new Date(Date.now() - ms).toISOString(); };
  const on = await s.room('가');
  await until(async () => (await s.left([room]))[room] > KEEP - 5000);
  await wait(50);
  age('aaaa2222', KEEP + 1000); age('bbbb3333', KEEP - 60000); age(room, KEEP * 2);
  await s.app.sweep();
  assert.deepEqual([...db.tables.rooms.keys()].sort(), [room, 'bbbb3333'].sort(), '열어 둔 방은 남는다');
  assert.equal(db.files.size, 2);
  const l = await s.left(['aaaa2222', 'bbbb3333', room, 'cccc4444']);
  assert.equal(l.aaaa2222, null); assert.equal(l.cccc4444, null);
  assert.ok(l.bbbb3333 > 50000 && l.bbbb3333 <= 60000); assert.ok(l[room] > KEEP - 5000);
  on.ws.close(); await s.stop();
  age('bbbb3333', KEEP + 1000);
  s = await boot(t, db);
  await until(() => !db.tables.rooms.has('bbbb3333') && db.files.size === 1);
});

test('사진을 바꾸면 예전 파일은 지운다', async t => {
  const db = await setup(t), s = await boot(t, db);
  await s.photo(); const { id } = await (await s.photo()).json();
  await until(() => db.files.size === 1);
  assert.ok(db.files.has(`rooms/${room}/${id}`));
});

test('Supabase가 멈추면 됐다고 하지 않고, 돌아오면 밀린 것을 저장한다', async t => {
  const db = await setup(t), s = await boot(t, db);
  const { id } = await (await s.photo()).json(), a = await s.room('가');
  await wait(50);
  db.down = true;
  const r = await s.join('good.id', '지우');
  assert.equal(r.status, 503); assert.ok((await r.json()).error);
  assert.equal((await s.photo('dddd4444')).status, 503);
  a.send({ t: 'set', n: 1, photo: id, patch: { exposure: 7 } });
  await until(() => a.last('ack')); await wait(80);
  await assert.rejects(s.room('나', 'eeee5555'), '못 읽은 방을 빈 방으로 열지 않는다');
  db.down = false;
  assert.equal((await s.join('good.id', '지우')).status, 200, '실패한 아이디는 다시 등록할 수 있다');
  await s.stop();
  assert.equal(db.tables.rooms.get(room).state.edits.exposure, 7);
});

test('이름이 이모지 가운데에서 잘려도 저장이 막히지 않는다', async t => {
  const db = await setup(t), s = await boot(t, db);
  assert.equal((await s.join('emoji.id', 'a'.repeat(15) + '😱')).status, 200);
  assert.equal((await s.join('null.id', 'a' + String.fromCharCode(0) + 'b')).status, 200);
  assert.equal(db.tables.people.size, 2);
});

test('사람이 1000명을 넘어도 모두 불러온다', async t => {
  const db = await setup(t); db.maxRows = 100;
  for (let i = 0; i < 250; i++) db.tables.people.set('user' + i, { id: 'user' + i, data: { id: 'user' + i, name: 'x', pic: null, key: '', friends: [], requests: [], seen: 0 } });
  const s = await boot(t, db);
  assert.equal((await s.join('user249', '남')).status, 400);
});

test('설정이 틀리면 조용히 켜지지 않고 까닭을 알려 준다', async t => {
  const db = await setup(t), file = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'server.js');
  const run = env => new Promise(done => {
    const { SUPABASE_URL, SUPABASE_SECRET_KEY, RENDER, ...rest } = process.env;
    const p = spawn(process.execPath, [file, '--local'], { env: { ...rest, PORT: '48991', ...env } });
    let out = ''; p.stdout.on('data', d => { out += d; }); p.stderr.on('data', d => { out += d; });
    const x = setTimeout(() => p.kill(), 8000);
    p.on('exit', code => { clearTimeout(x); done({ code, out }); });
  });
  const cases = [
    [{ RENDER: 'true' }, /SUPABASE_URL/],
    [{ SUPABASE_URL: db.url }, /SUPABASE_SECRET_KEY/],
    [{ SUPABASE_URL: db.url, SUPABASE_SECRET_KEY: 'sb_publishable_x' }, /secret/],
    [{ SUPABASE_URL: db.url, SUPABASE_SECRET_KEY: 'sb_secret_wrong9' }, /열쇠/],
  ];
  for (const [env, why] of cases) { const { code, out } = await run(env); assert.equal(code, 1, out); assert.match(out, why); assert.ok(!out.includes('wrong9'), '열쇠를 기록에 남기지 않는다'); }
});
