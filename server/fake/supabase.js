// 진짜 계정 없이 시험하는 가짜 Supabase. 공식 문서의 주소와 모양만 흉내 낸다.
import http from 'node:http';

export const KEY = 'sb_secret_test';

export async function fakeSupabase() {
  const tables = { rooms: new Map(), people: new Map() }, files = new Map(), log = [];
  const f = { tables, files, log, down: false, slow: 0, maxRows: 1000 };
  const server = http.createServer(async (req, res) => {
    const chunks = []; for await (const c of req) chunks.push(c);
    const raw = Buffer.concat(chunks), url = new URL(req.url, 'http://x'), say = (code, b) => { res.writeHead(code, { 'content-type': 'application/json' }); res.end(b === undefined ? '' : JSON.stringify(b)); };
    log.push(req.method + ' ' + decodeURIComponent(req.url));
    if (f.slow) await new Promise(r => setTimeout(r, f.slow));
    if (f.down) return say(503, { message: 'down' });
    if (req.headers.apikey !== KEY) return say(401, { message: 'Invalid API key' });
    let m;
    if ((m = url.pathname.match(/^\/rest\/v1\/(\w+)$/))) {
      const t = tables[m[1]]; if (!t) return say(404, { code: 'PGRST205' });
      const prefer = req.headers.prefer ?? '';
      if (req.method === 'POST') {
        // 진짜 jsonb도 빈 글자와 반쪽 이모지는 받지 않는다
        if (/\\u0000|\\ud[89a-f][0-9a-f]{2}/i.test(raw.toString())) return say(400, { code: '22P05' });
        const rows = JSON.parse(raw);
        if (!prefer.includes('resolution=merge-duplicates') && rows.some(r => t.has(r.id))) return say(409, {});
        for (const r of rows) t.set(r.id, { ...t.get(r.id), ...r });
        return say(201);
      }
      let rows = [...t.values()].sort((a, b) => (a.id < b.id ? -1 : 1));
      for (const [k, v] of url.searchParams) {
        if (['select', 'order', 'limit', 'offset'].includes(k)) continue;
        const [, op, arg] = v.match(/^(\w+)\.(.*)$/);
        rows = rows.filter(r => (op === 'eq' ? r[k] === arg : op === 'in' ? arg.slice(1, -1).split(',').includes(r[k]) : op === 'lt' ? new Date(r[k]) < new Date(arg) : assert(op)));
      }
      if (req.method === 'DELETE') { rows.forEach(r => t.delete(r.id)); return prefer.includes('return=representation') ? say(200, rows) : say(204); }
      const from = Number(url.searchParams.get('offset') ?? 0), n = Math.min(f.maxRows, Number(url.searchParams.get('limit') ?? Infinity));
      return say(200, rows.slice(from, from + n));
    }
    if (url.pathname === '/storage/v1/bucket/pairtone') return say(200, { id: 'pairtone', public: false });
    if (url.pathname === '/storage/v1/object/pairtone' && req.method === 'DELETE') { for (const p of JSON.parse(raw).prefixes) files.delete(p); return say(200, []); }
    if ((m = url.pathname.match(/^\/storage\/v1\/object\/(authenticated\/)?pairtone\/(.+)$/))) {
      if (req.method === 'POST') { files.set(m[2], { type: req.headers['content-type'], buf: raw }); return say(200, { Key: 'pairtone/' + m[2] }); }
      const file = files.get(m[2]);
      if (!file) return say(400, { statusCode: '404', error: 'not_found', message: 'Object not found' });
      res.writeHead(200, { 'content-type': file.type }); return res.end(file.buf);
    }
    say(404, {});
  });
  const assert = op => { throw new Error('모르는 조건: ' + op); };
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  f.url = 'http://127.0.0.1:' + server.address().port;
  f.close = () => { server.closeAllConnections(); return new Promise(r => server.close(r)); };
  return f;
}
