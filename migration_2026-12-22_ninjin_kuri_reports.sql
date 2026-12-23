-- ============================================================
-- ニンジン日報・栗日報（加工日報）（2026-12-22）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
-- 「Success. No rows returned」と出れば成功です
--
-- 内容：
--   イモ日報（imo_reports）と同じ形の表を、ニンジン用（ninjin_reports）と栗用（kuri_reports）に作る。
--   画面はイモ日報と同じもの（imo.html?crop=ninjin / imo.html?crop=kuri）を使う。
-- ============================================================

-- ── ニンジン日報 ──
create table public.ninjin_reports (
  id          uuid primary key default gen_random_uuid(),
  date        date not null,
  kind        text not null,                 -- 種類（例：にんじん）
  data        jsonb not null default '{}'::jsonb,
  updated_by  uuid references auth.users(id),
  updated_at  timestamptz not null default now(),
  unique (date, kind)
);

alter table public.ninjin_reports enable row level security;

create policy "ログイン済みユーザーはニンジン日報を閲覧できる"
  on public.ninjin_reports for select
  using (auth.role() = 'authenticated');

create policy "ログイン済みユーザーはニンジン日報を登録できる"
  on public.ninjin_reports for insert
  with check (auth.role() = 'authenticated');

create policy "ログイン済みユーザーはニンジン日報を修正できる"
  on public.ninjin_reports for update
  using (auth.role() = 'authenticated')
  with check (auth.role() = 'authenticated');

create policy "管理者はニンジン日報を削除できる"
  on public.ninjin_reports for delete
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

grant select, insert, update, delete on public.ninjin_reports to authenticated;


-- ── 栗日報 ──
create table public.kuri_reports (
  id          uuid primary key default gen_random_uuid(),
  date        date not null,
  kind        text not null,                 -- 種類（例：にんじん）
  data        jsonb not null default '{}'::jsonb,
  updated_by  uuid references auth.users(id),
  updated_at  timestamptz not null default now(),
  unique (date, kind)
);

alter table public.kuri_reports enable row level security;

create policy "ログイン済みユーザーは栗日報を閲覧できる"
  on public.kuri_reports for select
  using (auth.role() = 'authenticated');

create policy "ログイン済みユーザーは栗日報を登録できる"
  on public.kuri_reports for insert
  with check (auth.role() = 'authenticated');

create policy "ログイン済みユーザーは栗日報を修正できる"
  on public.kuri_reports for update
  using (auth.role() = 'authenticated')
  with check (auth.role() = 'authenticated');

create policy "管理者は栗日報を削除できる"
  on public.kuri_reports for delete
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

grant select, insert, update, delete on public.kuri_reports to authenticated;

-- ============================================================
-- 完了！
-- ============================================================
