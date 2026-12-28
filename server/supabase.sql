-- Supabase의 SQL Editor에 통째로 붙여넣고 Run을 한 번 누른다. 다시 눌러도 괜찮다.
create table if not exists public.rooms (
  id text primary key,
  state jsonb not null,
  used_at timestamptz not null default now() -- 마지막으로 연 때. 7일이 지나면 서버가 지운다
);
create index if not exists rooms_used_at on public.rooms (used_at);

create table if not exists public.people (
  id text primary key,
  data jsonb not null
);

-- 우리 서버(secret 열쇠)만 읽고 쓴다. 공개용 열쇠로는 아무것도 못 본다
alter table public.rooms enable row level security;
alter table public.people enable row level security;
revoke all on public.rooms, public.people from anon, authenticated;
grant select, insert, update, delete on public.rooms, public.people to service_role;

-- 사진을 두는 비공개 저장소. 50MB는 무료에서 받는 가장 큰 파일
insert into storage.buckets (id, name, public, file_size_limit)
values ('pairtone', 'pairtone', false, 52428800)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;
