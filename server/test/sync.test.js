import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import WebSocket from 'ws';
import { createApp } from '../server.js';

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
const room = 'abcd2345';

async function client(base, name, key) {
  const ws = new WebSocket(base.replace('http', 'ws') + '/ws/' + room), q = [], waits = [];
  ws.on('message', d => { q.push(JSON.parse(d)); waits.splice(0).forEach(f => f()); });
  await new Promise(r => ws.once('open', r));
  const c = {
    ws, send: m => ws.send(JSON.stringify(m)),
    async next(t) {
      for (;;) {
        const i = q.findIndex(m => m.t === t);
        if (i >= 0) return q.splice(i, 1)[0];
        await new Promise((r, j) => { const x = setTimeout(() => j(new Error('timeout ' + t)), 2000); waits.push(() => { clearTimeout(x); r(); }); });
      }
    },
  };
  c.send({ t: 'hello', name, key });
  c.hi = await c.next('welcome');
  return c;
}

test('두 사람이 같은 사진을 실시간으로 보정', async t => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pt-'));
  const app = createApp({ dataDir });
  await new Promise(r => app.server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + app.server.address().port;
  t.after(() => { app.wss.clients.forEach(c => c.terminate()); app.server.close(); fs.rmSync(dataDir, { recursive: true, force: true }); });

  const a = await client(base, '가'), b = await client(base, '나');
  assert.equal((await a.next('join')).who.name, '나');
  assert.notEqual(a.hi.me.id, b.hi.me.id);

  const url = `${base}/api/rooms/${room}/photo`;
  assert.equal((await fetch(url, { method: 'POST', body: '<svg/>' })).status, 415);
  assert.equal((await fetch(url, { method: 'POST', body: PNG, headers: { origin: 'http://evil.test' } })).status, 403);
  assert.equal((await fetch(url, { method: 'POST', body: PNG, headers: { 'x-name': encodeURIComponent('바다.png') } })).status, 200);
  const { photo } = await b.next('photo');
  assert.equal(photo.name, '바다.png');
  assert.deepEqual(Buffer.from(await (await fetch(`${url}/${photo.id}`)).arrayBuffer()), PNG, '원본 바이트 그대로');

  a.send({ t: 'set', n: 1, photo: photo.id, patch: { exposure: 999, filter: 'constructor', hack: 1 } });
  assert.deepEqual((await b.next('set')).patch, { exposure: 100 });
  assert.equal((await a.next('ack')).n, 1);

  // 예전 사진에 대한 수정은 무시
  a.send({ t: 'set', n: 2, photo: 'old', patch: { exposure: 5 } });
  await a.next('ack');
  b.send({ t: 'set', n: 1, photo: photo.id, patch: { exposure: -20 } });
  assert.equal((await a.next('set')).patch.exposure, -20);

  // 먼저 찾은 얼굴 위치를 함께 쓴다
  const face = Array.from({ length: 266 }, (_, i) => i / 266);
  a.send({ t: 'face', photo: photo.id, face: [1, 2] });
  a.send({ t: 'face', photo: photo.id, face });
  assert.deepEqual((await b.next('face')).face, face);
  b.send({ t: 'face', photo: photo.id, face: face.map(() => 0) });
  assert.deepEqual((await b.next('face')).face, face);
  a.send({ t: 'set', n: 3, photo: photo.id, patch: { smooth: -5, slim: -40, ai: 'all', aiAmt: 300 } });
  assert.deepEqual((await b.next('set')).patch, { smooth: 0, slim: -40, ai: 'all', aiAmt: 100 });

  // 터치 보정은 획마다 따로, 틀린 획은 받지 않고, false는 지운다
  const line = { k: 'push', r: 0.1, s: 50, p: [0.1, 0.2, 0.3, 0.4] }, k1 = 't_abcdefghi001', k2 = 't_abcdefghi002';
  a.send({ t: 'set', n: 4, photo: photo.id, patch: { [k1]: { ...line, junk: 1 }, [k2]: { ...line, k: 'heal' }, t_x: line, t_abcdefghi003: { ...line, p: [1] } } });
  assert.deepEqual((await b.next('set')).patch, { [k1]: line });
  const lots = Object.fromEntries(Array.from({ length: 150 }, (_, i) => ['t_bbbbbbbbb' + String(i).padStart(3, '0'), { ...line, p: [0, 0] }]));
  const lots2 = Object.fromEntries(Object.entries(lots).map(([k, v]) => [k.replace('bbbbbbbbb', 'ccccccccc'), v]));
  a.send({ t: 'set', n: 5, photo: photo.id, patch: lots }); await b.next('set');
  a.send({ t: 'set', n: 6, photo: photo.id, patch: lots2 });
  assert.equal(Object.keys((await b.next('set')).patch).length, 149, '한 장에 300획까지');
  a.send({ t: 'set', n: 7, photo: photo.id, patch: Object.fromEntries([...Object.keys(lots), ...Object.keys(lots2)].map(k => [k, false])) }); await b.next('set');

  // 모두 나갔다가 들어와도 유지
  a.ws.close(); await b.next('leave'); b.ws.close();
  await new Promise(r => setTimeout(r, 100));
  const c = await client(base, '다');
  assert.equal(c.hi.edits.exposure, -20);
  assert.equal(c.hi.photo.id, photo.id);
  assert.deepEqual(c.hi.photo.face, face);
  assert.deepEqual(Object.keys(c.hi.edits).filter(k => k.startsWith('t_')), [k1]);
});

test('이모지 반응: 틀린 것과 너무 잦은 것은 버리고, 맞는 것만 상대에게 전한다', async t => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pt-'));
  const app = createApp({ dataDir });
  await new Promise(r => app.server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + app.server.address().port;
  t.after(() => { app.wss.clients.forEach(c => c.terminate()); app.server.close(); fs.rmSync(dataDir, { recursive: true, force: true }); });
  assert.equal((await fetch(`${base}/api/rooms/${room}/photo`, { method: 'POST', body: PNG })).status, 200);
  const a = await client(base, '가'), b = await client(base, '나');

  // 틀린 것은 간격 계산에도 넣지 않는다. 넣으면 바로 뒤의 맞는 것까지 버려진다
  for (const bad of [{ e: '🍅', x: .5, y: .5 }, { e: '😱', x: 2, y: .5 }, { e: '😱', x: .5 }, { e: '😱', x: '0', y: 0 }, { x: .5, y: .5 }]) a.send({ t: 'react', ...bad });
  a.send({ t: 'react', e: '😱', x: .25, y: 1, junk: 1 });
  a.send({ t: 'react', e: '🤣', x: .1, y: .1 }); // 너무 빨리 또 보냄
  assert.deepEqual(await b.next('react'), { t: 'react', by: a.hi.me.id, e: '😱', x: .25, y: 1 });
  await new Promise(r => setTimeout(r, 300));
  a.send({ t: 'react', e: '🫠', x: 0, y: 0 });
  assert.equal((await b.next('react')).e, '🫠');
});

test('7일 동안 아무도 안 연 방만 지운다', async t => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pt-')), DAY = 24 * 3600 * 1000;
  const app = createApp({ dataDir });
  await new Promise(r => app.server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + app.server.address().port;
  t.after(() => { app.wss.clients.forEach(c => c.terminate()); app.server.close(); fs.rmSync(dataDir, { recursive: true, force: true }); });
  const dir = id => path.join(dataDir, id), old = 'aaaa2222', fresh = 'bbbb3333';
  const age = (id, days) => { const d = new Date(Date.now() - days * DAY); fs.utimesSync(dir(id), d, d); };
  const left = async ids => (await fetch(base + '/api/rooms/left', { method: 'POST', body: JSON.stringify(ids) })).json();
  for (const id of [old, fresh, room]) assert.equal((await fetch(`${base}/api/rooms/${id}/photo`, { method: 'POST', body: PNG })).status, 200);
  // 방이 아닌 것은 오래돼도 건드리지 않는다
  fs.mkdirSync(dir('pics')); fs.writeFileSync(path.join(dir('pics'), 'x'), 'x'); age('pics', 100);
  fs.writeFileSync(path.join(dataDir, 'people.json'), '[]'); age('people.json', 100);

  age(old, 7.01); age(fresh, 6.9); age(room, 30);
  const c = await client(base, '가'); // 지워지기 전에 열면 다시 7일
  c.ws.close(); await new Promise(r => setTimeout(r, 100));
  const l = await left([old, fresh, room, 'cccc4444', '../x']);
  assert.deepEqual(Object.keys(l), [old, fresh, room, 'cccc4444']);
  assert.equal(l[old], 0);
  assert.ok(Math.abs(l[fresh] - 0.1 * DAY) < 60000);
  assert.ok(l[room] > 6.99 * DAY);
  assert.equal(l.cccc4444, null);

  const on = await client(base, '나'); // 열어 둔 방은 오래돼도 지우지 않는다
  age(room, 30);
  app.sweep();
  assert.deepEqual(fs.readdirSync(dataDir).sort(), [room, fresh, 'people.json', 'pics'].sort());
  assert.equal((await left([old]))[old], null);
  assert.ok((await left([room]))[room] > 6.99 * DAY);
  on.ws.close();
  assert.equal((await fetch(base + '/api/rooms/left', { method: 'POST', body: '{' })).status, 400);
});

test('끊겼다 다시 붙으면 예전 접속은 바로 정리한다', async t => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pt-'));
  const app = createApp({ dataDir });
  await new Promise(r => app.server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + app.server.address().port;
  t.after(() => { app.wss.clients.forEach(c => c.terminate()); app.server.close(); fs.rmSync(dataDir, { recursive: true, force: true }); });

  const old = await client(base, '가', 'key-of-a'), b = await client(base, '나', 'key-of-b');
  const again = await client(base, '가', 'key-of-a');
  assert.deepEqual(again.hi.people.map(p => p.name), ['나'], '내 예전 접속이 친구로 보이지 않는다');
  assert.equal((await b.next('leave')).id, old.hi.me.id);
  const { who } = await b.next('join');
  assert.equal(who.id, again.hi.me.id);
  assert.ok(!('key' in who), '열쇠는 남에게 알리지 않는다');
  const c = await client(base, '다');
  assert.deepEqual(c.hi.people.map(p => p.name).sort(), ['가', '나']);
  await assert.rejects(b.next('leave'), /timeout/, '나갔다는 말은 한 번만');
});
