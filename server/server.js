import http from 'node:http';
import path from 'node:path';
import crypto from 'node:crypto';
import dgram from 'node:dgram';
import { pipeline } from 'node:stream';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { defaults, clean, cleanFace, TOUCH, MAX_TOUCHES, REACTS } from './schema.js';
import { createPeople } from './people.js';
import { fileStore, pickStore, StoreError } from './store.js';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const MAX_UPLOAD = 50 * 1024 * 1024; // Supabase 무료가 받는 가장 큰 파일
const MAX_UPLOADING = 3; // 한꺼번에 받는 사진 수. 무료 서버는 메모리가 512MB다
const HELLO = 10000; // 이 안에 인사하지 않는 접속은 끊는다 (ms)
const MAX_PIC = 600 * 1024;
const FLOW = 10 * 60 * 1000, MAX_FLOWS = 1000; // 브라우저로 로그인하고 아이디를 정할 때까지 기다리는 시간과 사람 수
const VIAS = ['kakao', 'google'];
const REACT_GAP = 250; // 이모지를 이보다 자주 보내면 버린다 (ms)
const ROOM = /^[a-z0-9]{8}$/;
export const KEEP = 7 * 24 * 3600 * 1000; // 이만큼 아무도 안 연 방은 사진까지 지운다
const newId = () => Array.from(crypto.randomBytes(8), b => 'abcdefghjkmnpqrstuvwxyz234567890'[b % 32]).join('');

function sniff(b) {
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
  if (b.subarray(0, 8).toString('hex') === '89504e470d0a1a0a') return 'image/png';
  if (b.toString('latin1', 0, 4) === 'RIFF' && b.toString('latin1', 8, 12) === 'WEBP') return 'image/webp';
  if (/^ftyp(heic|heix|mif1|hevc)$/.test(b.toString('latin1', 4, 12))) return 'image/heic';
  return null;
}

// 기본 경로로 나가는 네트워크 주소. UDP connect는 패킷을 보내지 않는다.
const lanAddress = () => new Promise(resolve => {
  const s = dgram.createSocket('udp4');
  s.on('error', () => { s.close(); resolve(null); });
  s.connect(53, '8.8.8.8', () => { const a = s.address().address; s.close(); resolve(a); });
});

export function createApp({ dataDir = path.join(ROOT, 'data'), store = fileStore(dataDir), lan = false } = {}) {
  const rooms = new Map(), loading = new Map(), people = createPeople(store);
  const flows = new Map(); // 로그인하는 중인 사람. 번호는 앱만 알고 브라우저 주소에는 나오지 않는다
  let uploading = 0;

  // 같은 방을 동시에 열어도 한 번만 읽어서 모두 같은 것을 쓴다. 못 읽으면 빈 방으로 열지 않고 실패한다
  function getRoom(id) {
    if (rooms.has(id)) return Promise.resolve(rooms.get(id));
    if (!loading.has(id)) loading.set(id, loadRoom(id).finally(() => loading.delete(id)));
    return loading.get(id);
  }
  async function loadRoom(id) {
    const r = { id, photo: null, edits: defaults(), clients: new Map(), open: 0, timer: null }, s = await store.room(id);
    if (s) {
      r.photo = s.photo;
      for (const [k, v] of Object.entries(s.edits)) { const c = clean(k, v); if (c !== undefined) r.edits[k] = c; }
    }
    rooms.set(id, r);
    return r;
  }
  function saveNow(r) {
    clearTimeout(r.timer); r.timer = null;
    if (r.photo) store.saveRoom(r.id, { photo: r.photo, edits: r.edits }).catch(e => console.error('저장 실패:', e.message));
  }
  const save = r => { r.timer ??= setTimeout(() => saveNow(r), store.delay); };
  // 접속이 하나도 없으면 메모리에서 내려놓는다
  const closeRoom = r => { if (!r.open) { if (r.timer) saveNow(r); rooms.delete(r.id); } };

  // 지워지기까지 남은 시간(ms). 사진이 없으면 null
  async function left(ids) {
    const used = await store.used(ids);
    return Object.fromEntries(ids.map(id => {
      const r = rooms.get(id), at = r?.clients.size && r.photo ? Date.now() : used[id];
      return [id, at === undefined ? null : Math.max(0, Math.round(at + KEEP - Date.now()))];
    }));
  }
  async function sweep() {
    for (const r of rooms.values()) if (r.clients.size) saveNow(r); // 열어 둔 방은 오래돼도 남긴다
    try { await store.sweep(Date.now() - KEEP); } catch (e) { console.error('오래된 사진 지우기 실패:', e.message); }
  }
  const send = (ws, m) => { if (ws.readyState === 1) ws.send(JSON.stringify(m)); };
  const cast = (r, m, except) => { for (const ws of r.clients.keys()) if (ws !== except) send(ws, m); };

  const json = (res, code, body) => { res.writeHead(code, { 'content-type': 'application/json', ...(code >= 400 && { connection: 'close' }) }); res.end(JSON.stringify(body)); };
  // 한도를 넘으면 null
  async function body(req, max) {
    if (Number(req.headers['content-length']) > max) return null;
    const chunks = []; let size = 0;
    for await (const c of req) { size += c.length; if (size > max) return null; chunks.push(c); }
    return Buffer.concat(chunks);
  }

  async function upload(req, res, room) {
    const fail = (code, error) => json(res, code, { error });
    if (uploading >= MAX_UPLOADING) return fail(503, '지금 사진을 올리는 사람이 많아요. 잠시 뒤에 다시 시도해 주세요.');
    uploading++;
    try {
      const buf = await body(req, MAX_UPLOAD);
      if (!buf) return fail(413, '사진은 50MB까지 올릴 수 있어요.');
      const type = sniff(buf), size = buf.length;
      if (!type) return fail(415, 'JPG, PNG, WebP, HEIC 사진만 열 수 있어요.');
      let name = 'photo';
      try { name = decodeURIComponent(req.headers['x-name'] || 'photo').replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').slice(0, 120); } catch {}
      const id = newId(), forget = i => store.dropPhoto(room, i).catch(e => console.error('안 쓰는 사진 지우기 실패:', e.message));
      await store.putPhoto(room, id, buf, type); // 받은 바이트를 그대로 보관
      const r = await getRoom(room).catch(e => { forget(id); throw e; }), old = r.photo;
      r.photo = { id, name, type, size };
      r.edits = defaults();
      saveNow(r);
      cast(r, { t: 'photo', photo: r.photo, edits: r.edits });
      json(res, 200, r.photo);
      closeRoom(r);
      if (old) forget(old.id);
    } finally { uploading--; }
  }

  const bearer = req => people.find((req.headers.authorization ?? '').replace(/^Bearer /, ''));
  const readJson = async req => { try { return JSON.parse(await body(req, 2048)); } catch { return null; } };
  const flowOf = id => { const f = flows.get(id); return f && Date.now() - f.at < FLOW ? f : null; };
  const again = '로그인을 마치지 못했어요. 다시 로그인해 주세요.';

  async function signUp(req, res) {
    const m = await readJson(req), f = m?.login === undefined ? null : flowOf(m.login);
    if (m?.login !== undefined && !f?.uid) return json(res, 400, { error: again });
    const made = await people.create(m?.id, m?.name, f);
    if (f && made.token) flows.delete(m.login);
    json(res, made.error ? 400 : 200, made);
  }

  async function startLogin(req, res) {
    const via = (await readJson(req))?.via;
    if (!store.login || !VIAS.includes(via)) return json(res, 400, { error: '이 서버에서는 카카오와 구글 로그인을 쓸 수 없어요.' });
    for (const [id, f] of flows) if (Date.now() - f.at >= FLOW || flows.size >= MAX_FLOWS) flows.delete(id); else break; // 오래된 것부터 들어 있다
    const flow = crypto.randomBytes(24).toString('hex'), verifier = crypto.randomBytes(32).toString('base64url');
    flows.set(flow, { via, verifier, at: Date.now() });
    json(res, 200, { flow, url: store.login.url(via, crypto.createHash('sha256').update(verifier).digest('base64url')) });
  }

  // 쓰던 아이디면 열쇠를, 처음이면 이름만 준다. 이미 등록한 기기에서 부르면 그 아이디에 연결한다
  async function login(req, res) {
    const m = await readJson(req), f = flowOf(m?.flow), me = req.headers.authorization ? bearer(req) : null;
    if (req.headers.authorization && !me) return json(res, 401, { error: '다시 등록해 주세요.' });
    const who = f && typeof m.code === 'string' ? await store.login.who(m.code.slice(0, 200), f.verifier) : null;
    if (!who) return json(res, 400, { error: again });
    const u = me ?? people.byLogin(who.uid);
    if (!u) { f.uid = who.uid; return json(res, 200, { name: who.name }); }
    flows.delete(m.flow);
    const error = await people.link(u, { uid: who.uid, via: f.via });
    if (error) return json(res, 400, { error });
    json(res, 200, { ...people.card(u), logins: people.vias(u), ...(!me && { token: await people.enter(u) }) });
  }

  async function setPic(req, res) {
    const u = bearer(req);
    if (!u) return json(res, 401, { error: '다시 등록해 주세요.' });
    const buf = await body(req, MAX_PIC), type = buf && sniff(buf);
    if (type !== 'image/jpeg' && type !== 'image/png') return json(res, 415, { error: '프로필 사진을 올리지 못했어요.' });
    const id = newId();
    await store.putPic(id, buf, type);
    const old = u.pic;
    people.setPic(u, id);
    if (old) store.dropPic(old).catch(() => {});
    json(res, 200, { pic: id });
  }

  const server = http.createServer(async (req, res) => {
    res.setHeader('x-content-type-options', 'nosniff');
    res.setHeader('referrer-policy', 'no-referrer');
    const notFound = () => { res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' }); res.end('찾을 수 없어요.'); };
    try {
      const { pathname: p } = new URL(req.url, 'http://x');
      let m;
      const foreign = req.headers.origin && new URL(req.headers.origin).host !== req.headers.host;
      if (foreign && req.method !== 'GET') { res.writeHead(403); return res.end(); }
      if (p === '/api/people' && req.method === 'POST') return await signUp(req, res);
      if (p === '/api/login/start' && req.method === 'POST') return await startLogin(req, res);
      if (p === '/api/login' && req.method === 'POST') return await login(req, res);
      if (p === '/api/pic' && req.method === 'POST') return await setPic(req, res);
      if ((m = p.match(/^\/api\/pic\/([^/]+)$/)) && ROOM.test(m[1])) {
        const pic = await store.getPic(m[1]);
        if (!pic) return notFound();
        res.writeHead(200, { 'content-type': sniff(pic), 'cache-control': 'public, max-age=31536000, immutable' });
        return res.end(pic);
      }
      if (p === '/api/rooms' && req.method === 'POST') { res.writeHead(200, { 'content-type': 'application/json' }); return res.end(JSON.stringify({ id: newId() })); }
      if (p === '/api/rooms/left' && req.method === 'POST') {
        let ids = null; try { ids = JSON.parse(await body(req, 2048)); } catch {}
        if (!Array.isArray(ids) || ids.length > 50) return json(res, 400, { error: '방 코드를 읽지 못했어요.' });
        return json(res, 200, await left(ids.filter(i => typeof i === 'string' && ROOM.test(i))));
      }
      if (p === '/api/info') {
        const ip = lan ? await lanAddress() : null;
        res.writeHead(200, { 'content-type': 'application/json' });
        return res.end(JSON.stringify({ lan: ip && `http://${ip}:${server.address().port}` }));
      }
      if ((m = p.match(/^\/api\/rooms\/([^/]+)\/photo$/)) && req.method === 'POST' && ROOM.test(m[1])) {
        return await upload(req, res, m[1]);
      }
      if ((m = p.match(/^\/api\/rooms\/([^/]+)\/photo\/([^/]+)$/)) && ROOM.test(m[1]) && ROOM.test(m[2])) {
        const photo = (rooms.get(m[1]) ?? await store.room(m[1]))?.photo;
        const from = photo?.id === m[2] && await store.getPhoto(m[1], m[2]);
        if (!from) return notFound();
        res.writeHead(200, { 'content-type': photo.type, 'content-length': photo.size, 'cache-control': 'private, max-age=86400' });
        return pipeline(from, res, () => {}); // 받다가 끊기면 양쪽을 같이 닫는다
      }
      if ((m = p.match(/^\/r\/([^/]+)$/)) && ROOM.test(m[1])) {
        res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
        return res.end(`Pairtone 앱을 열고 홈의 링크 버튼을 눌러 이 링크나 코드를 붙여넣으세요.\n\n코드: ${m[1]}\n`);
      }
      notFound();
    } catch (e) {
      console.error(e.message);
      if (e instanceof StoreError && !res.headersSent) return json(res, 503, { error: '저장하는 곳에 연결하지 못했어요. 잠시 뒤에 다시 시도해 주세요.' });
      if (!res.headersSent) res.writeHead(500);
      res.end();
    }
  });

  const wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 });
  server.on('upgrade', async (req, sock, head) => {
    const m = req.url.match(/^\/ws\/([^/?]+)$/);
    let ok = req.url === '/ws' || (m && ROOM.test(m[1]));
    try { if (req.headers.origin && new URL(req.headers.origin).host !== req.headers.host) ok = false; } catch { ok = false; }
    if (!ok) return sock.destroy();
    const lost = () => {};
    sock.on('error', lost);
    let r = null;
    try { if (m) r = await getRoom(m[1]); }
    catch (e) { console.error(e.message); return sock.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n'); }
    sock.off('error', lost);
    wss.handleUpgrade(req, sock, head, ws => {
      const late = setTimeout(() => ws.terminate(), HELLO);
      for (const e of ['message', 'close']) ws.once(e, () => clearTimeout(late));
      if (r) join(ws, r); else people.connect(ws);
    });
    if (r) closeRoom(r); // 연결이 안 됐으면 읽은 방을 내려놓는다
  });

  function join(ws, r) {
    rooms.set(r.id, r); // 같은 순간에 끝난 사진 올리기가 내려놓았을 수 있다
    r.open++;
    ws.alive = true;
    ws.on('pong', () => { ws.alive = true; });
    ws.on('error', () => {});
    let me = null, reacted = 0;
    ws.on('message', raw => {
      let m; try { m = JSON.parse(raw); } catch { return; }
      if (!m || typeof m !== 'object') return;
      if (m.t === 'hello' && !me) {
        const u = m.token ? people.find(m.token) : null;
        // 끊겼다 다시 붙은 사람의 예전 접속이 남아 있으면 친구처럼 보인다. 바로 내보낸다
        ws.key = typeof m.key === 'string' && m.key.length >= 8 ? m.key.slice(0, 40) : null;
        if (ws.key) for (const [o, who] of r.clients) if (o.key === ws.key) { r.clients.delete(o); cast(r, { t: 'leave', id: who.id }); o.terminate(); }
        me = { id: newId(), name: u?.name ?? (String(m.name || '').trim().slice(0, 16) || '친구'), user: u?.id ?? null, pic: u?.pic ?? null };
        r.clients.set(ws, me);
        saveNow(r); // 열기만 해도 7일이 다시 시작된다
        send(ws, { t: 'welcome', me, people: [...r.clients.values()].filter(c => c !== me), photo: r.photo, edits: r.edits });
        cast(r, { t: 'join', who: me }, ws);
      } else if (!me) return;
      else if (m.t === 'set') {
        const patch = {};
        if (r.photo && m.photo === r.photo.id && m.patch && typeof m.patch === 'object')
          for (const [k, v] of Object.entries(m.patch)) {
            const c = clean(k, v);
            if (c === undefined || (c && TOUCH.test(k) && !(k in r.edits) && Object.keys(r.edits).filter(e => TOUCH.test(e)).length >= MAX_TOUCHES)) continue;
            patch[k] = c;
            if (c === false && TOUCH.test(k)) delete r.edits[k]; else r.edits[k] = c;
          }
        // 도착한 순서가 곧 최종 순서. 보낸 사람에게는 ack로 순서를 알려 준다.
        send(ws, { t: 'ack', n: m.n });
        if (Object.keys(patch).length) {
          save(r);
          cast(r, { t: 'set', by: me.id, patch }, ws);
        }
      } else if (m.t === 'face') {
        // 먼저 찾은 얼굴 위치를 모두가 같이 써야 두 화면이 똑같이 보인다. []는 얼굴이 없다는 뜻.
        const face = Array.isArray(m.face) && !m.face.length ? [] : cleanFace(m.face);
        if (!face || !r.photo || m.photo !== r.photo.id) return;
        if (!r.photo.face?.length) { r.photo.face = face; save(r); }
        cast(r, { t: 'face', photo: r.photo.id, face: r.photo.face });
      } else if (m.t === 'cursor') {
        const ok = Number.isFinite(m.x) && Number.isFinite(m.y);
        cast(r, { t: 'cursor', by: me.id, x: ok ? m.x : null, y: ok ? m.y : null }, ws);
      } else if (m.t === 'react') {
        // 보내고 마는 것이라 저장하지 않는다. 틀린 것은 간격 계산에도 넣지 않는다
        const spot = v => Number.isFinite(v) && v >= 0 && v <= 1;
        if (!REACTS.includes(m.e) || !spot(m.x) || !spot(m.y) || Date.now() - reacted < REACT_GAP) return;
        reacted = Date.now();
        cast(r, { t: 'react', by: me.id, e: m.e, x: m.x, y: m.y }, ws);
      } else if (m.t === 'hold') {
        cast(r, { t: 'hold', by: me.id, key: typeof m.key === 'string' ? m.key.slice(0, 20) : null }, ws);
      }
    });
    ws.on('close', () => {
      r.open--;
      if (r.clients.delete(ws)) {
        cast(r, { t: 'leave', id: me.id });
        if (!r.clients.size) saveNow(r);
      }
      closeRoom(r);
    });
  }

  const beat = setInterval(() => {
    for (const ws of wss.clients) { if (!ws.alive) { ws.terminate(); continue; } ws.alive = false; ws.ping(); }
  }, 20000);
  // 폴더에서는 바로, Supabase에서는 친구 목록을 받은 뒤에 시작한다. 서버가 자는 동안 7일이 지난 방도 이때 지운다
  const begin = list => { people.load(list); return sweep(); };
  const first = store.load(), ready = first instanceof Promise ? first.then(begin) : Promise.resolve(begin(first));
  const cleaner = setInterval(sweep, 3600 * 1000);
  server.on('close', () => { clearInterval(beat); clearInterval(cleaner); });
  const flush = () => { rooms.forEach(saveNow); people.flush(); return store.flush(); };
  // 접속을 끊고, 밀린 저장이 끝나기를 기다린다
  async function stop() {
    const closed = [new Promise(r => server.close(r)), ...Array.from(wss.clients, ws => new Promise(r => ws.once('close', r)))];
    wss.clients.forEach(ws => ws.terminate());
    server.closeAllConnections();
    await Promise.all(closed); // 나간 시각까지 적힌 다음에 저장한다
    await flush();
  }
  return { server, wss, ready, sweep, flush, stop };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const local = process.argv.includes('--local'); // 이 컴퓨터에서만 접속
  const port = Number(process.env.PORT) || 4870, lan = !local && !process.env.RENDER;
  const quit = e => { console.error(e.message); process.exit(1); };
  let app;
  try {
    app = createApp({ lan, store: pickStore(process.env, process.env.DATA_DIR || path.join(ROOT, 'data')) });
    await app.ready;
  } catch (e) { quit(e); }
  app.server.on('error', e => quit(e.code === 'EADDRINUSE' ? new Error(`${port}번 포트를 이미 쓰고 있어요. 이미 켜져 있는지 확인해 주세요.`) : e));
  app.server.listen(port, local ? '127.0.0.1' : '0.0.0.0', async () => {
    console.log(`내 컴퓨터:        http://localhost:${port}`);
    const ip = lan && await lanAddress();
    if (ip) console.log(`같은 와이파이 친구: http://${ip}:${port}`);
  });
  let stopping = false;
  for (const s of ['SIGINT', 'SIGTERM']) process.on(s, async () => {
    if (stopping) return;
    stopping = true;
    try { await app.stop(); } catch (e) { quit(e); }
    process.exit(0);
  });
}
