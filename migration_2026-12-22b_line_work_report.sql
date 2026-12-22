-- ============================================================
-- LINEで作業を記録する（2026-12-22）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
-- 「Success. No rows returned」と出れば成功です
--
-- 内容：
--   スタッフがLINE公式アカウントに「8:30 こかぶ 収穫 スタート」「おわり」のように送ると、
--   Edge Function「line-webhook」が読み取って、作業日報（daily_work_entries）と
--   作業タスクの開始・完了（task_starts / task_completions）に記録する。
--
--   line_staff_links … どのLINEの人がどのスタッフか（「登録 合言葉 名前」で結びつける）
--   line_work_sessions … 「スタート」してまだ「おわり」していない作業（おわりで日報の1行になる）
--   line_work_log … LINEから受け取った言葉と、記録した結果（「取り消し」と、あとからの確認に使う）
--
--   どれも Edge Function（サービスロール）が書き込み、画面からは管理者だけが見られる。
-- ============================================================

create table public.line_staff_links (
  line_user_id  text primary key,
  staff_id      uuid references public.kintai_staff(id) on delete set null,
  staff_name    text not null,                 -- 社員リストの呼び名
  lang          text not null default 'ja',    -- 返事の言語（ja / id / km）
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table public.line_work_sessions (
  id            uuid primary key default gen_random_uuid(),
  line_user_id  text not null,
  staff_id      uuid references public.kintai_staff(id) on delete set null,
  staff_name    text not null,
  work_date     date not null,
  crop          text not null,
  task_name     text not null,
  task_id       uuid references public.tasks(id) on delete set null,  -- 管理者が登録した作業タスクに当たったとき
  start_time    time not null,
  status        text not null default 'open' check (status in ('open', 'closed', 'cancelled')),
  end_time      time,
  entry_id      uuid references public.daily_work_entries(id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create index line_work_sessions_open_idx on public.line_work_sessions (line_user_id, status);

create table public.line_work_log (
  id                  uuid primary key default gen_random_uuid(),
  line_user_id        text not null,
  staff_name          text,
  message             text not null,           -- 受け取った言葉
  action              text not null,           -- register / start / end / undo / help / unknown / error
  session_id          uuid references public.line_work_sessions(id) on delete set null,
  entry_id            uuid references public.daily_work_entries(id) on delete set null,
  task_start_id       uuid references public.task_starts(id) on delete set null,
  task_completion_id  uuid references public.task_completions(id) on delete set null,
  reply               text,                    -- 返した言葉
  undone              boolean not null default false,
  created_at          timestamptz not null default now()
);

create index line_work_log_user_idx on public.line_work_log (line_user_id, created_at desc);

alter table public.line_staff_links enable row level security;
alter table public.line_work_sessions enable row level security;
alter table public.line_work_log enable row level security;

create policy "管理者はLINEの登録を見られる" on public.line_staff_links for select
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "管理者はLINEの登録を消せる" on public.line_staff_links for delete
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "管理者はLINEの作業記録を見られる" on public.line_work_sessions for select
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));
create policy "管理者はLINEの受信記録を見られる" on public.line_work_log for select
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

grant select, delete on public.line_staff_links to authenticated;
grant select on public.line_work_sessions, public.line_work_log to authenticated;

-- ============================================================
-- 完了！
-- ============================================================
