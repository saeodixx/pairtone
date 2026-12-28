// 진짜 Supabase, 카카오, 구글 없이 로그인까지 해 보는 서버: node fake/run.js [auto]
import { createApp } from '../server.js';
import { supabaseStore } from '../store.js';
import { fakeSupabase, KEY } from './supabase.js';

const sb = await fakeSupabase();
sb.auto = process.argv.includes('auto');
const app = createApp({ store: supabaseStore({ url: sb.url, key: KEY, delay: 10 }) });
await app.ready;
const port = Number(process.env.PORT ?? 4871);
app.server.listen(port, '127.0.0.1', () => console.log(`가짜 서버 ${port}, 가짜 Supabase ${new URL(sb.url).port}`));
