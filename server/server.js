import http from 'node:http';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import dgram from 'node:dgram';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { defaults, clean, cleanFace, TOUCH, MAX_TOUCHES, REACTS } from './schema.js';
import { createPeople, USER } from './people.js';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const MAX_UPLOAD = 100 * 1024 * 1024;
const MAX_PIC = 600 * 1024;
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

export function createApp({ dataDir = path.join(ROOT, 'data'), lan = false } = {}) {
  const rooms = new Map(), people = createPeople(dataDir);

  function getRoom(id) {
    let r = rooms.get(id);
    if (r) return r;
    r = { id, photo: null, edits: defaults(), clients: new Map(), timer: null, dir: path.join(dataDir, id) };
    try {
      const s = JSON.parse(fs.readFileSync(path.join(r.dir, 'state.json'), 'utf8'));
      r.photo = s.photo;
      for (const [k, v] of Object.entries(s.edits)) { const c = clean(k, v); if (c !== undefined) r.edits[k] = c; }
    } catch (e) { if (e.code !== 'ENOENT') console.error(`방 ${id} 불러오기 실패:`, e.message); }
    rooms.set(id, r);
    return r;
  }
  function saveNow(r) {
    clearTimeout(r.timer); r.timer = null;
    if (!r.photo) return;
    try {
      fs.mkdirSync(r.dir, { recursive: true });
      const f = path.join(r.dir, 'state.json');
      fs.writeFileSync(f + '.tmp', JSON.stringify({ photo: r.photo, edits: r.edits }));
      fs.renameSync(f + '.tmp', f);
    } catch (e) { console.error('저장 실패:', e.message); }
  }
  const save = r => { r.timer ??= setTimeout(() => saveNow(r), 400); };

  // 방을 열거나 고치거나 나갈 때마다 폴더가 새로 쓰이므로, 폴더 시각이 곧 마지막으로 연 때다
  const lastUsed = id => (rooms.get(id)?.clients.size ? Date.now() : fs.statSync(path.join(dataDir, id)).mtimeMs);
  // 지워지기까지 남은 시간(ms). 사진이 없으면 null
  function left(id) {
    if (!fs.existsSync(path.join(dataDir, id, 'state.json'))) return null;
    return Math.max(0, Math.round(lastUsed(id) + KEEP - Date.now()));
  }
  function sweep() {
    let names = [];
    try { names = fs.readdirSync(dataDir, { withFileTypes: true }).filter(d => d.isDirectory() && ROOM.test(d.name)).map(d => d.name); }
    catch (e) { if (e.code !== 'ENOENT') console.error('오래된 사진 찾기 실패:', e.message); }
    for (const id of names) {
      try {
        if (Date.now() - lastUsed(id) < KEEP) continue;
        clearTimeout(rooms.get(id)?.timer);
        rooms.delete(id);
        fs.rmSync(path.join(dataDir, id), { recursive: true, force: true });
      } catch (e) { console.error(`방 ${id} 지우기 실패:`, e.message); } // 한 시간 뒤에 다시 해 본다
    }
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

  async function upload(req, res, r) {
    const fail = (code, error) => json(res, code, { error });
    const buf = await body(req, MAX_UPLOAD);
    if (!buf) return fail(413, '사진은 100MB까지 올릴 수 있어요.');
    const type = sniff(buf), size = buf.length;
    if (!type) return fail(415, 'JPG, PNG, WebP, HEIC 사진만 열 수 있어요.');
    let name = 'photo';
    try { name = decodeURIComponent(req.headers['x-name'] || 'photo').replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').slice(0, 120); } catch {}
    const id = newId();
    await fsp.mkdir(r.dir, { recursive: true });
    await fsp.writeFile(path.join(r.dir, id), buf); // 받은 바이트를 그대로 보관
    r.photo = { id, name, type, size };
    r.edits = defaults();
    saveNow(r);
    cast(r, { t: 'photo', photo: r.photo, edits: r.edits });
    json(res, 200, r.photo);
  }

  async function signUp(req, res) {
    const buf = await body(req, 2048);
    let m = null; try { m = JSON.parse(buf); } catch {}
    const made = people.create(m?.id, m?.name);
    json(res, made.error ? 400 : 200, made);
  }

  async function setPic(req, res) {
    const u = people.find((req.headers.authorization ?? '').replace(/^Bearer /, ''));
    if (!u) return json(res, 401, { error: '다시 등록해 주세요.' });
    const buf = await body(req, MAX_PIC), type = buf && sniff(buf);
    if (type !== 'image/jpeg' && type !== 'image/png') return json(res, 415, { error: '프로필 사진을 올리지 못했어요.' });
    const dir = path.join(dataDir, 'pics'), id = newId();
    await fsp.mkdir(dir, { recursive: true });
    await fsp.writeFile(path.join(dir, id), buf);
    const old = u.pic;
    people.setPic(u, id);
    if (old) fsp.rm(path.join(dir, old), { force: true }).catch(() => {});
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
      if (p === '/api/pic' && req.method === 'POST') return await setPic(req, res);
      if ((m = p.match(/^\/api\/pic\/([^/]+)$/)) && ROOM.test(m[1])) {
        const pic = await fsp.readFile(path.join(dataDir, 'pics', m[1])).catch(() => null);
        if (!pic) return notFound();
        res.writeHead(200, { 'content-type': sniff(pic), 'cache-control': 'public, max-age=31536000, immutable' });
        return res.end(pic);
      }
      if (p === '/api/rooms' && req.method === 'POST') { res.writeHead(200, { 'content-type': 'application/json' }); return res.end(JSON.stringify({ id: newId() })); }
      if (p === '/api/rooms/left' && req.method === 'POST') {
        let ids = null; try { ids = JSON.parse(await body(req, 2048)); } catch {}
        if (!Array.isArray(ids) || ids.length > 50) return json(res, 400, { error: '방 코드를 읽지 못했어요.' });
        return json(res, 200, Object.fromEntries(ids.filter(i => typeof i === 'string' && ROOM.test(i)).map(i => [i, left(i)])));
      }
      if (p === '/api/info') {
        const ip = lan ? await lanAddress() : null;
        res.writeHead(200, { 'content-type': 'application/json' });
        return res.end(JSON.stringify({ lan: ip && `http://${ip}:${server.address().port}` }));
      }
      if ((m = p.match(/^\/api\/rooms\/([^/]+)\/photo$/)) && req.method === 'POST' && ROOM.test(m[1])) {
        return await upload(req, res, getRoom(m[1]));
      }
      if ((m = p.match(/^\/api\/rooms\/([^/]+)\/photo\/([^/]+)$/)) && ROOM.test(m[1]) && ROOM.test(m[2])) {
        const r = getRoom(m[1]);
        if (r.photo?.id !== m[2]) return notFound();
        res.writeHead(200, { 'content-type': r.photo.type, 'content-length': r.photo.size, 'cache-control': 'private, max-age=86400' });
        return fs.createReadStream(path.join(r.dir, m[2])).on('error', () => res.destroy()).pipe(res);
      }
      if ((m = p.match(/^\/r\/([^/]+)$/)) && ROOM.test(m[1])) {
        res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
        return res.end(`Pairtone 앱을 열고 홈의 링크 버튼을 눌러 이 링크나 코드를 붙여넣으세요.\n\n코드: ${m[1]}\n`);
      }
      notFound();
    } catch (e) {
      console.error(e.message);
      if (!res.headersSent) res.writeHead(500);
      res.end();
    }
  });

  const wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 });
  server.on('upgrade', (req, sock, head) => {
    const m = req.url.match(/^\/ws\/([^/?]+)$/);
    let ok = req.url === '/ws' || (m && ROOM.test(m[1]));
    try { if (req.headers.origin && new URL(req.headers.origin).host !== req.headers.host) ok = false; } catch { ok = false; }
    if (!ok) return sock.destroy();
    wss.handleUpgrade(req, sock, head, ws => (m ? join(ws, getRoom(m[1])) : people.connect(ws)));
  });

  function join(ws, r) {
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
      if (!r.clients.delete(ws)) return;
      cast(r, { t: 'leave', id: me.id });
      if (!r.clients.size) { saveNow(r); rooms.delete(r.id); }
    });
  }

  const beat = setInterval(() => {
    for (const ws of wss.clients) { if (!ws.alive) { ws.terminate(); continue; } ws.alive = false; ws.ping(); }
  }, 20000);
  sweep();
  const cleaner = setInterval(sweep, 3600 * 1000);
  server.on('close', () => { clearInterval(beat); clearInterval(cleaner); });
  return { server, wss, sweep, flush: () => { rooms.forEach(saveNow); people.flush(); } };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const local = process.argv.includes('--local'); // 이 컴퓨터에서만 접속
  const port = Number(process.env.PORT) || 4870;
  const app = createApp({ lan: !local, dataDir: process.env.DATA_DIR || undefined });
  app.server.on('error', e => { console.error(e.code === 'EADDRINUSE' ? `${port}번 포트를 이미 쓰고 있어요. 이미 켜져 있는지 확인해 주세요.` : e.message); process.exit(1); });
  app.server.listen(port, local ? '127.0.0.1' : '0.0.0.0', async () => {
    console.log(`내 컴퓨터:        http://localhost:${port}`);
    const ip = !local && await lanAddress();
    if (ip) console.log(`같은 와이파이 친구: http://${ip}:${port}`);
  });
  for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => { app.flush(); process.exit(0); });
}
