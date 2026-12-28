import test from 'node:test';
import assert from 'node:assert/strict';
import WebSocket from 'ws';
import { createApp } from '../server.js';
import { supabaseStore, pickStore } from '../store.js';
import { fakeSupabase, KEY } from '../fake/supabase.js';

const until = async f => { for (let i = 0; i < 200; i++) { const v = f(); if (v) return v; await new Promise(r => setTimeout(r, 10)); } assert.fail('시간 초과: ' + f); };

async function setup(t) {
  const sb = await fakeSupabase(), x = { sb };
  x.start = async () => {
    x.app = createApp({ store: supabaseStore({ url: sb.url, key: KEY, delay: 10 }) });
    await x.app.ready;
    await new Promise(r => x.app.server.listen(0, '127.0.0.1', r));
    x.base = 'http://127.0.0.1:' + x.app.server.address().port;
  };
  x.post = async (at, body, token) => {
    const res = await fetch(x.base + at, { method: 'POST', body: JSON.stringify(body), headers: token ? { authorization: 'Bearer ' + token } : {} });
    return { status: res.status, ...(await res.json()) };
  };
  // 앱이 하는 일: 주소를 받아 브라우저로 열고, 돌아온 코드를 서버에 준다
  x.browse = async (via = 'kakao') => {
    const { flow, url } = await x.post('/api/login/start', { via });
    const code = (await (await fetch(url)).text()).match(/pairtone:\/\/login\?code=([\w-]+)/)[1];
    return { flow, code, url };
  };
  x.login = async (via, token) => { const b = await x.browse(via); return { flow: b.flow, ...(await x.post('/api/login', { flow: b.flow, code: b.code }, token)) }; };
  x.on = async token => {
    const ws = new WebSocket(x.base.replace('http', 'ws') + '/ws'), c = { ws, state: null, unknown: false };
    ws.on('message', d => { const m = JSON.parse(d); if (m.t === 'state') c.state = m; if (m.t === 'unknown') c.unknown = true; });
    await new Promise(r => ws.once('open', r));
    ws.send(JSON.stringify({ t: 'hello', token }));
    await until(() => c.state || c.unknown);
    return c;
  };
  await x.start();
  t.after(async () => { await x.app.stop(); await sb.close(); });
  return x;
}

test('처음 로그인하면 아이디를 정하고, 다른 폰에서 로그인하면 같은 계정이다', async t => {
  const x = await setup(t), { sb } = x;
  const { url } = await x.browse('google');
  const q = new URL(url).searchParams;
  assert.deepEqual([q.get('provider'), q.get('redirect_to'), q.get('code_challenge_method')], ['google', 'pairtone://login', 's256']);

  const first = await x.login('kakao');
  assert.deepEqual([first.status, first.name, first.token], [200, '지우', undefined], '아직 아이디가 없다');
  assert.equal((await x.post('/api/people', { id: 'no', name: '지우', login: first.flow })).status, 400);
  const made = await x.post('/api/people', { id: 'jiwoo.log', name: '지우', login: first.flow }); // 아이디를 고쳐 다시 낸다
  assert.ok(made.token);
  assert.equal((await x.post('/api/people', { id: 'second', name: '지우', login: first.flow })).status, 400, '로그인 한 번에 계정 하나');

  const again = await x.login('kakao');
  assert.deepEqual([again.id, again.name], ['jiwoo.log', '지우']);
  assert.notEqual(again.token, made.token);
  const A = await x.on(made.token), B = await x.on(again.token);
  assert.ok(A.state && B.state, '예전 폰도 계속 쓴다');
  assert.deepEqual(A.state.me.logins, ['kakao']);

  await x.app.stop(); await x.start();
  assert.ok((await x.on(made.token)).state && (await x.on(again.token)).state, '서버가 다시 켜져도 둘 다 쓴다');
  assert.equal((await x.login('kakao')).id, 'jiwoo.log');
  const saved = JSON.stringify([...sb.tables.people.values()]);
  assert.ok(!saved.includes(made.token) && !saved.includes(again.token), '열쇠를 그대로 저장하지 않는다');
});

test('쓰던 아이디에 로그인을 연결한다. 남의 것이 된 로그인은 연결하지 않는다', async t => {
  const x = await setup(t);
  const a = (await x.post('/api/people', { id: 'jiwoo.log', name: '지우' })).token, b = (await x.post('/api/people', { id: 'haneul_', name: '하늘' })).token;
  const A = await x.on(a), B = await x.on(b);
  assert.deepEqual(A.state.me.logins, []);
  assert.equal((await x.login('kakao', a)).id, 'jiwoo.log');
  await until(() => A.state.me.logins.length);
  const no = await x.login('kakao', b);
  assert.equal(no.status, 400);
  assert.match(no.error, /이미/);
  assert.ok(!no.error.includes('jiwoo'), '누구 것인지는 알려 주지 않는다');
  assert.equal((await x.login('google', a)).id, 'jiwoo.log');
  await until(() => A.state.me.logins.length === 2);
  assert.equal((await x.login('kakao', 'fake')).status, 401);
  assert.equal((await x.login('google')).id, 'jiwoo.log');

  A.ws.send(JSON.stringify({ t: 'add', id: 'haneul_' })); await until(() => B.state.requests.length);
  B.ws.send(JSON.stringify({ t: 'accept', id: 'jiwoo.log' })); await until(() => B.state.friends.length);
  assert.ok(!JSON.stringify(B.state).includes('uid-1') && !('logins' in B.state.friends[0]), '친구에게는 로그인 정보가 안 보인다');
});

test('로그인이 잘못되면 계정이 생기지 않는다', async t => {
  const x = await setup(t), { sb } = x;
  assert.equal((await x.post('/api/login/start', { via: 'evil' })).status, 400);
  const one = await x.browse(), two = await x.browse();
  assert.equal((await x.post('/api/login', { flow: two.flow, code: one.code })).status, 400, '남의 코드는 못 쓴다');
  assert.equal((await x.post('/api/login', { flow: 'x', code: one.code })).status, 400);
  assert.equal((await x.post('/api/login', null)).status, 400);
  assert.equal((await x.post('/api/people', { id: 'jiwoo.log', name: '지우', login: one.flow })).status, 400, '로그인을 마치지 않았다');
  sb.down = true;
  const { status } = await x.post('/api/login', { flow: one.flow, code: one.code });
  assert.equal(status, 503);
  sb.down = false;
  assert.equal((await x.post('/api/login', { flow: one.flow, code: one.code })).status, 200, '잠깐 끊긴 것은 다시 하면 된다');
  assert.equal(sb.tables.people.size, 0);
});

test('Supabase가 없는 서버는 로그인을 쓰지 않는다고 답한다', async t => {
  const app = createApp({ dataDir: 'data-none' });
  await new Promise(r => app.server.listen(0, '127.0.0.1', r));
  t.after(() => app.stop());
  const res = await fetch(`http://127.0.0.1:${app.server.address().port}/api/login/start`, { method: 'POST', body: '{"via":"kakao"}' });
  assert.equal(res.status, 400);
  assert.match((await res.json()).error, /로그인/);
});

test('가려진 글자가 섞인 열쇠는 켤 때 알려 준다', () => {
  assert.throws(() => pickStore({ SUPABASE_URL: 'https://a.supabase.co', SUPABASE_SECRET_KEY: 'sb_secret_ab••••' }, 'x'), /다른 글자/);
});
