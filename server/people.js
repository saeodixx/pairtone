// 친구 등록, 접속 표시, 부르기.
import crypto from 'node:crypto';

export const USER = /^[a-z0-9][a-z0-9._]{1,18}[a-z0-9_]$/;
const CALL_TTL = 12 * 3600 * 1000, MAX_LINKS = 500, MAX_KEYS = 10;
const hash = t => crypto.createHash('sha256').update(String(t)).digest('hex');
const cleanName = n => String(n ?? '').trim().slice(0, 16);

export function createPeople(store) {
  const users = new Map(), online = new Map();

  let timer = null;
  function saveNow() {
    clearTimeout(timer); timer = null;
    return store.savePeople([...users.values()].map(({ calls, ...u }) => u));
  }
  const saveSoon = () => saveNow().catch(e => console.error('친구 목록 저장 실패:', e.message));
  const save = () => { timer ??= setTimeout(saveSoon, 300); };

  const card = u => ({ id: u.id, name: u.name, pic: u.pic });
  const vias = u => (u.logins ?? []).map(l => l.via);
  const byLogin = uid => { for (const u of users.values()) if (u.logins?.some(l => l.uid === uid)) return u; return null; };
  const say = (u, m) => { for (const ws of online.get(u.id) ?? []) if (ws.readyState === 1) ws.send(JSON.stringify(m)); };
  function push(u) {
    u.calls = u.calls.filter(c => Date.now() - c.at < CALL_TTL && u.friends.includes(c.from));
    say(u, {
      t: 'state', me: { ...card(u), logins: vias(u) },
      friends: u.friends.map(id => users.get(id)).map(f => ({ ...card(f), online: online.has(f.id), seen: f.seen })),
      requests: u.requests.map(id => card(users.get(id))),
      calls: u.calls.map(c => ({ ...card(users.get(c.from)), room: c.room })),
    });
  }
  const around = u => { push(u); u.friends.forEach(id => push(users.get(id))); };
  const drop = (list, id) => { const i = list.indexOf(id); if (i >= 0) list.splice(i, 1); return i >= 0; };

  function befriend(a, b) {
    drop(a.requests, b.id); drop(b.requests, a.id);
    if (!a.friends.includes(b.id)) a.friends.unshift(b.id);
    if (!b.friends.includes(a.id)) b.friends.unshift(a.id);
    save(); push(a); push(b);
  }

  const act = {
    name(u, m) { const n = cleanName(m.name); if (n) { u.name = n; save(); around(u); } },
    add(u, m) {
      const id = String(m.id ?? '').trim().replace(/^@/, '').toLowerCase(), f = users.get(id);
      if (id === u.id) return '내 아이디예요. 친구의 아이디를 적어 주세요.';
      if (!f) return '그런 아이디가 없어요. 철자를 확인해 주세요.';
      if (u.friends.includes(id)) return `${f.name}님과는 이미 친구예요.`;
      if (u.requests.includes(id)) { befriend(u, f); return `${f.name}님과 친구가 됐어요.`; }
      if (!f.requests.includes(u.id)) {
        if (f.requests.length >= MAX_LINKS) return '지금은 요청을 보낼 수 없어요.';
        f.requests.unshift(u.id); save(); push(f);
      }
      return `${f.name}님에게 친구 요청을 보냈어요.`;
    },
    accept(u, m) { const f = users.get(m.id); if (f && u.requests.includes(f.id)) { befriend(u, f); return `${f.name}님과 친구가 됐어요.`; } },
    reject(u, m) { if (drop(u.requests, m.id)) { save(); push(u); } },
    remove(u, m) { const f = users.get(m.id); if (f && drop(u.friends, f.id)) { drop(f.friends, u.id); save(); push(u); push(f); } },
    call(u, m) {
      const f = users.get(m.id);
      if (!f || !u.friends.includes(f.id) || !/^[a-z0-9]{8}$/.test(m.room)) return;
      f.calls = [{ from: u.id, room: m.room, at: Date.now() }, ...f.calls.filter(c => c.from !== u.id)];
      push(f);
      // 접속 중이면 앱의 대기 카드가 이미 알려 준다
      if (!online.has(f.id)) return `${f.name}님이 앱을 켜면 바로 보여요.`;
    },
    done(u, m) { u.calls = u.calls.filter(c => c.room !== m.room); push(u); },
  };

  return {
    load(list) { for (const u of list) users.set(u.id, { ...u, calls: [] }); },
    flush() { if (timer) saveSoon(); },
    find: token => { const h = hash(token); for (const u of users.values()) if (u.key === h || u.keys?.includes(h)) return u; return null; },
    get: id => users.get(id),
    card,
    vias,
    byLogin,
    /// 로그인한 기기에 새 열쇠를 준다. 처음 만든 기기의 key와 따로 두어 쓰던 기기도 그대로 쓴다
    async enter(u) {
      const token = crypto.randomBytes(24).toString('hex'), old = u.keys;
      u.keys = [...(old ?? []), hash(token)].slice(-MAX_KEYS);
      try { await saveNow(); } catch (e) { u.keys = old; throw e; }
      return token;
    },
    /// 쓰던 아이디에 카카오나 구글을 연결한다. 같은 곳의 다른 계정이면 바꾼다
    async link(u, { uid, via }) {
      const owner = byLogin(uid), old = u.logins;
      if (owner && owner !== u) return '이미 다른 아이디에 연결된 계정이에요. 그 계정으로 로그인하거나 다른 계정을 골라 주세요.';
      u.logins = [...(old ?? []).filter(l => l.via !== via), { uid, via }];
      try { await saveNow(); } catch (e) { u.logins = old; throw e; }
      push(u);
    },
    /// 새 아이디 등록. 이 기기만 아는 열쇠(token)를 한 번만 돌려준다. login은 방금 로그인한 카카오나 구글
    async create(id, name, login) {
      id = String(id ?? '').trim().toLowerCase(); name = cleanName(name);
      if (!name) return { error: '이름을 적어 주세요.' };
      if (!USER.test(id)) return { error: '아이디는 영어 소문자, 숫자, 점, 밑줄로 3~20자예요.' };
      if (users.has(id)) return { error: '이미 쓰고 있는 아이디예요.' };
      if (login && byLogin(login.uid)) return { error: '이미 등록한 계정이에요. 다시 로그인해 주세요.' };
      const token = crypto.randomBytes(24).toString('hex');
      users.set(id, { id, name, pic: null, key: hash(token), friends: [], requests: [], calls: [], seen: Date.now(), ...(login && { logins: [{ uid: login.uid, via: login.via }] }) });
      // 저장하지 못한 열쇠를 주면 서버가 다시 켜졌을 때 아무도 모르는 열쇠가 된다
      try { await saveNow(); } catch (e) { users.delete(id); store.forget(id); throw e; }
      return { token };
    },
    setPic(u, pic) { u.pic = pic; saveSoon(); around(u); },
    connect(ws) {
      ws.alive = true;
      ws.on('pong', () => { ws.alive = true; });
      ws.on('error', () => {});
      let me = null;
      ws.on('message', raw => {
        let m; try { m = JSON.parse(raw); } catch { return; }
        if (!m || typeof m !== 'object') return;
        if (!me) {
          me = m.t === 'hello' ? this.find(m.token) : null;
          if (!me) { ws.send(JSON.stringify({ t: 'unknown' })); return ws.close(); }
          const first = !online.has(me.id);
          if (first) online.set(me.id, new Set());
          online.get(me.id).add(ws);
          return first ? around(me) : push(me);
        }
        if (!Object.hasOwn(act, m.t)) return;
        const text = act[m.t](me, m);
        if (text) ws.send(JSON.stringify({ t: 'say', text }));
      });
      ws.on('close', () => {
        const set = me && online.get(me.id);
        if (!set?.delete(ws) || set.size) return;
        online.delete(me.id); me.seen = Date.now(); save(); around(me);
      });
    },
  };
}
