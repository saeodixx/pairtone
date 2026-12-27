import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import WebSocket from 'ws';
import { createApp } from '../server.js';

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
const until = async f => { for (let i = 0; i < 200; i++) { const v = f(); if (v) return v; await new Promise(r => setTimeout(r, 10)); } assert.fail('시간 초과: ' + f); };

test('친구 등록, 부르기, 프로필 사진', async t => {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pt-'));
  let app, base;
  const start = async () => { app = createApp({ dataDir }); await new Promise(r => app.server.listen(0, '127.0.0.1', r)); base = 'http://127.0.0.1:' + app.server.address().port; };
  const stop = async () => { app.flush(); app.wss.clients.forEach(c => c.terminate()); await new Promise(r => app.server.close(r)); };
  await start();
  t.after(async () => { await stop(); fs.rmSync(dataDir, { recursive: true, force: true }); });

  const join = async (id, name) => (await fetch(base + '/api/people', { method: 'POST', body: JSON.stringify({ id, name }) })).json();
  async function on(token) {
    const ws = new WebSocket(base.replace('http', 'ws') + '/ws'), c = { ws, state: null, said: [], unknown: false, send: m => ws.send(JSON.stringify(m)) };
    ws.on('message', d => { const m = JSON.parse(d); if (m.t === 'state') c.state = m; if (m.t === 'say') c.said.push(m.text); if (m.t === 'unknown') c.unknown = true; });
    await new Promise(r => ws.once('open', r));
    c.send({ t: 'hello', token });
    await until(() => c.state || c.unknown);
    return c;
  }

  const a = (await join('Jiwoo.log', '지우')).token, b = (await join('haneul_', '하늘')).token;
  assert.ok(a && b);
  for (const [id, name] of [['jiwoo.log', '남'], ['ab', '짧음'], ['../etc', '남'], ['good.id', ' ']]) assert.ok((await join(id, name)).error, id);
  assert.ok(!fs.readFileSync(path.join(dataDir, 'people.json'), 'utf8').includes(a), '열쇠를 그대로 저장하지 않는다');
  assert.ok((await on('가짜')).unknown);

  const A = await on(a), B = await on(b);
  A.send({ t: 'add', id: 'nobody' }); await until(() => A.said.some(s => s.includes('없어요')));
  A.send({ t: 'call', id: 'haneul_', room: 'abcd2345' }); // 친구가 아니면 부를 수 없다
  A.send({ t: 'add', id: '@haneul_' });
  await until(() => B.state.requests[0]?.name === '지우');
  assert.equal(B.state.calls.length, 0);
  B.send({ t: 'accept', id: 'jiwoo.log' });
  await until(() => A.state.friends[0]?.online && B.state.friends[0]?.online);
  assert.equal(B.state.requests.length, 0);

  A.send({ t: 'call', id: 'haneul_', room: 'abcd2345' });
  const call = await until(() => B.state.calls[0]);
  assert.deepEqual([call.id, call.room], ['jiwoo.log', 'abcd2345']);
  B.send({ t: 'done', room: 'abcd2345' }); await until(() => !B.state.calls.length);

  assert.equal((await fetch(base + '/api/pic', { method: 'POST', body: PNG })).status, 401);
  assert.equal((await fetch(base + '/api/pic', { method: 'POST', body: '<svg/>', headers: { authorization: 'Bearer ' + a } })).status, 415);
  const { pic } = await (await fetch(base + '/api/pic', { method: 'POST', body: PNG, headers: { authorization: 'Bearer ' + a } })).json();
  await until(() => B.state.friends[0].pic === pic);
  assert.deepEqual(Buffer.from(await (await fetch(`${base}/api/pic/${pic}`)).arrayBuffer()), PNG);
  assert.equal((await fetch(`${base}/api/pic/..%2fpeople.json`)).status, 404);

  B.ws.close(); await until(() => A.state.friends[0].online === false);

  // 서버를 다시 켜도 친구가 남는다
  await stop(); await start();
  const A2 = await on(a);
  assert.equal(A2.state.friends[0].id, 'haneul_');
  A2.send({ t: 'remove', id: 'haneul_' }); await until(() => !A2.state.friends.length);
});
