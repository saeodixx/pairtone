// 방, 사진, 친구 목록을 두는 곳. 이 컴퓨터의 폴더와 Supabase 두 가지이고 쓰는 법은 같다.
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { Readable } from 'node:stream';

export class StoreError extends Error {}
const ROOM = /^[a-z0-9]{8}$/;

export function fileStore(dir) {
  const at = (...p) => path.join(dir, ...p);
  function writeJson(f, v) {
    fs.mkdirSync(path.dirname(f), { recursive: true });
    fs.writeFileSync(f + '.tmp', JSON.stringify(v));
    fs.renameSync(f + '.tmp', f);
  }
  // 방을 열거나 고치거나 나갈 때마다 폴더가 새로 쓰이므로, 폴더 시각이 곧 마지막으로 연 때다
  const used = id => fs.statSync(at(id)).mtimeMs;
  return {
    delay: 400,
    load() {
      try { return JSON.parse(fs.readFileSync(at('people.json'), 'utf8')); }
      catch (e) { if (e.code === 'ENOENT') return []; throw new Error('친구 목록 파일을 읽지 못했어요: ' + e.message); }
    },
    async savePeople(list) { writeJson(at('people.json'), list); },
    forget() {},
    async room(id) {
      try { return JSON.parse(fs.readFileSync(at(id, 'state.json'), 'utf8')); }
      catch (e) { if (e.code === 'ENOENT') return null; throw new StoreError(`방 ${id} 불러오기 실패: ${e.message}`); }
    },
    async saveRoom(id, state) { writeJson(at(id, 'state.json'), state); },
    async used(ids) { return Object.fromEntries(ids.filter(id => fs.existsSync(at(id, 'state.json'))).map(id => [id, used(id)])); },
    async sweep(before) {
      let names = [];
      try { names = fs.readdirSync(dir, { withFileTypes: true }).filter(d => d.isDirectory() && ROOM.test(d.name)).map(d => d.name); }
      catch (e) { if (e.code !== 'ENOENT') throw e; }
      for (const id of names) {
        try { if (used(id) <= before) fs.rmSync(at(id), { recursive: true, force: true }); }
        catch (e) { console.error(`방 ${id} 지우기 실패:`, e.message); } // 한 시간 뒤에 다시 해 본다
      }
    },
    async putPhoto(room, id, buf) { await fsp.mkdir(at(room), { recursive: true }); await fsp.writeFile(at(room, id), buf); },
    async getPhoto(room, id) { return fs.createReadStream(at(room, id)); },
    async dropPhoto(room, id) { await fsp.rm(at(room, id), { force: true }); },
    async putPic(id, buf) { await fsp.mkdir(at('pics'), { recursive: true }); await fsp.writeFile(at('pics', id), buf); },
    async getPic(id) { return fsp.readFile(at('pics', id)).catch(() => null); },
    async dropPic(id) { await fsp.rm(at('pics', id), { force: true }); },
    async flush() {},
  };
}

const PAGE = 1000, BATCH = 100, BUCKET = 'pairtone', NUL = String.fromCharCode(0);
// jsonb는 빈 글자(NUL)와 반쪽짜리 이모지를 받지 않는다
const pack = v => JSON.stringify(v, (_, x) => (typeof x === 'string' ? x.toWellFormed().replaceAll(NUL, '') : x));

export function supabaseStore({ url, key, delay = 3000 }) {
  const base = new URL(url).origin;
  // 새 열쇠(sb_secret_)는 apikey에만 넣는다. 예전 열쇠(JWT)는 Authorization에도 있어야 한다
  const auth = { apikey: key, ...(!key.startsWith('sb_') && { authorization: 'Bearer ' + key }) };

  async function call(what, at, { ok = [], timeout = 10000, headers, ...init } = {}) {
    let res;
    try { res = await fetch(base + at, { ...init, headers: { ...auth, ...headers }, signal: AbortSignal.timeout(timeout) }); }
    catch (e) { throw new StoreError(`Supabase ${what} 실패: ${e.cause?.code ?? e.name}`); }
    if (res.ok || ok.includes(res.status)) return res;
    const why = await res.text().catch(() => '');
    throw Object.assign(new StoreError(`Supabase ${what} 실패 (${res.status}): ${why.slice(0, 200)}`), { status: res.status });
  }
  const read = async (what, at, init) => {
    const res = await call(what, at, init);
    try { return await res.json(); } catch (e) { throw new StoreError(`Supabase ${what} 실패: ${e.message}`); }
  };

  // 밀린 줄을 한 번에 하나씩 순서대로 보낸다. 같은 줄이 또 바뀌면 마지막 것만 남는다.
  // 실패한 것은 그대로 남아서 다음에 저장할 때 같이 간다.
  function writer(table) {
    const pending = new Map();
    let running = null;
    async function run() {
      try {
        while (pending.size) {
          const batch = [...pending].slice(0, BATCH);
          await call('저장', '/rest/v1/' + table, {
            method: 'POST', body: `[${batch.map(([, row]) => row).join()}]`,
            headers: { 'content-type': 'application/json', prefer: 'resolution=merge-duplicates,return=minimal' },
          });
          for (const [id, row] of batch) if (pending.get(id) === row) pending.delete(id);
        }
      } finally { running = null; }
    }
    return { pending, drain: () => (pending.size || running ? running ??= run() : Promise.resolve()) };
  }
  const rooms = writer('rooms'), people = writer('people'), known = new Map();

  const put = (p, buf, type) => call('사진 올리기', `/storage/v1/object/${BUCKET}/${p}`, { method: 'POST', body: buf, timeout: 120000, headers: { 'content-type': type, 'x-upsert': 'true' } });
  // 없는 파일은 400으로 답하기도 한다
  const get = async p => {
    const res = await call('사진 받기', `/storage/v1/object/authenticated/${BUCKET}/${p}`, { timeout: 300000, ok: [400, 404] });
    if (res.ok) return res;
    await res.body?.cancel();
    return null;
  };
  const drop = async list => {
    for (let i = 0; i < list.length; i += PAGE)
      await call('사진 지우기', '/storage/v1/object/' + BUCKET, { method: 'DELETE', body: JSON.stringify({ prefixes: list.slice(i, i + PAGE) }), headers: { 'content-type': 'application/json' } });
  };

  return {
    delay,
    async load() {
      const all = [];
      try {
        for (;;) { // 한 번에 주는 줄 수에 한도가 있다
          const rows = await read('친구 목록 읽기', `/rest/v1/people?select=id,data&order=id&limit=${PAGE}&offset=${all.length}`);
          if (!rows.length) break;
          all.push(...rows);
        }
        await read('사진 저장소 확인', '/storage/v1/bucket/' + BUCKET);
      } catch (e) {
        if (e.status === 401 || e.status === 403) throw new Error('Supabase 열쇠가 맞지 않아요. SUPABASE_SECRET_KEY와 server/supabase.sql 실행을 확인해 주세요.');
        if (e.status === 400 || e.status === 404) throw new Error('Supabase에 표나 사진 저장소가 없어요. server/supabase.sql을 SQL Editor에서 한 번 실행해 주세요.');
        throw e;
      }
      for (const r of all) known.set(r.id, pack(r.data));
      return all.map(r => r.data);
    },
    /// 바뀐 사람만 보낸다
    async savePeople(list) {
      for (const u of list) {
        const s = pack(u);
        if (known.get(u.id) === s) continue;
        known.set(u.id, s);
        people.pending.set(u.id, pack({ id: u.id, data: u }));
      }
      await people.drain();
    },
    forget(id) { known.delete(id); people.pending.delete(id); },
    async room(id) {
      const wait = rooms.pending.get(id);
      if (wait) return JSON.parse(wait).state;
      return (await read('방 읽기', `/rest/v1/rooms?id=eq.${id}&select=state`))[0]?.state ?? null;
    },
    async saveRoom(id, state) {
      rooms.pending.set(id, pack({ id, state, used_at: new Date().toISOString() }));
      await rooms.drain();
    },
    async used(ids) {
      if (!ids.length) return {};
      const rows = await read('남은 날짜 읽기', `/rest/v1/rooms?id=in.(${ids.join()})&select=id,used_at`);
      for (const id of ids) if (rooms.pending.has(id)) rows.push(JSON.parse(rooms.pending.get(id)));
      return Object.fromEntries(rows.map(r => [r.id, Date.parse(r.used_at)]));
    },
    async sweep(before) {
      await rooms.drain();
      const gone = await read('오래된 방 지우기', `/rest/v1/rooms?used_at=lt.${new Date(before).toISOString()}&select=id,state`, { method: 'DELETE', headers: { prefer: 'return=representation' } });
      await drop(gone.filter(r => r.state?.photo?.id).map(r => `rooms/${r.id}/${r.state.photo.id}`));
    },
    putPhoto: (room, id, buf, type) => put(`rooms/${room}/${id}`, buf, type),
    async getPhoto(room, id) { const res = await get(`rooms/${room}/${id}`); return res && Readable.fromWeb(res.body); },
    dropPhoto: (room, id) => drop([`rooms/${room}/${id}`]),
    putPic: (id, buf, type) => put('pics/' + id, buf, type),
    async getPic(id) { const res = await get('pics/' + id); return res && Buffer.from(await res.arrayBuffer()); },
    dropPic: id => drop(['pics/' + id]),
    async flush() { await Promise.all([rooms.drain(), people.drain()]); },
    /// 카카오, 구글 로그인. 폰의 브라우저가 열 주소와, 돌아온 코드로 누구인지 알아내는 일
    login: {
      url: (via, challenge) => `${base}/auth/v1/authorize?${new URLSearchParams({ provider: via, redirect_to: 'pairtone://login', code_challenge: challenge, code_challenge_method: 's256' })}`,
      async who(code, verifier) {
        const res = await call('로그인', '/auth/v1/token?grant_type=pkce', {
          method: 'POST', ok: [400, 404, 422], headers: { 'content-type': 'application/json' }, body: JSON.stringify({ auth_code: code, code_verifier: verifier }),
        });
        const user = (await res.json().catch(() => null))?.user;
        if (!res.ok || !user?.id) return null;
        return { uid: String(user.id), name: String(user.user_metadata?.name ?? user.user_metadata?.full_name ?? '') };
      },
    },
  };
}

/// 환경 변수로 저장할 곳을 고른다. 반만 채웠거나 Render인데 비었으면 켜지 않는다
export function pickStore(env, dir) {
  const url = env.SUPABASE_URL?.trim(), key = env.SUPABASE_SECRET_KEY?.trim();
  if (!url && !key) {
    if (env.RENDER) throw new Error('SUPABASE_URL과 SUPABASE_SECRET_KEY를 넣어 주세요. 없으면 서버가 잠들 때 사진과 친구가 모두 사라져요.');
    return fileStore(dir);
  }
  if (!url || !key) throw new Error('둘 다 있어야 하는데 하나가 비어 있어요: ' + (url ? 'SUPABASE_SECRET_KEY' : 'SUPABASE_URL'));
  if (!/^https?:\/\//.test(url)) throw new Error('SUPABASE_URL은 https://로 시작하는 주소예요.');
  if (/[^\x21-\x7e]/.test(key)) throw new Error('SUPABASE_SECRET_KEY에 다른 글자가 섞여 있어요. 가려진 점(••••)이 아니라 복사 버튼으로 복사한 열쇠를 넣어 주세요.');
  if (key.startsWith('sb_publishable_')) throw new Error('SUPABASE_SECRET_KEY에 공개용 열쇠가 들어 있어요. sb_secret_으로 시작하는 secret 열쇠를 넣어 주세요.');
  return supabaseStore({ url, key });
}
