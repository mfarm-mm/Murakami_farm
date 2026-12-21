-- ============================================================
-- イモ日報（イモの加工作業の日報）（2026-12-20）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
--
-- 内容：
--   玉ねぎ日報と同じ作りで、イモの加工作業の日報を記録する。
--   1日・イモの種類（じゃがいも・さつまいも…）ごとに1件。
--   入力：サイン、使用原料（入れ物×個数）、時間と人数、出来高（15kg入り×ケース／半端は重さ）、
--         やり直しの区別、きょうのようす（data 列にまとめて保存。形は js/imo-common.js を参照）
--   スタッフ（共用アカウント）が入力・修正し、削除は管理者だけ。
-- ============================================================

create table public.imo_reports (
  id          uuid primary key default gen_random_uuid(),
  date        date not null,
  kind        text not null,                 -- イモの種類（例：じゃがいも）
  data        jsonb not null default '{}'::jsonb,
  updated_by  uuid references auth.users(id),
  updated_at  timestamptz not null default now(),
  unique (date, kind)
);

alter table public.imo_reports enable row level security;

create policy "ログイン済みユーザーはイモ日報を閲覧できる"
  on public.imo_reports for select
  using (auth.role() = 'authenticated');

create policy "ログイン済みユーザーはイモ日報を登録できる"
  on public.imo_reports for insert
  with check (auth.role() = 'authenticated');

create policy "ログイン済みユーザーはイモ日報を修正できる"
  on public.imo_reports for update
  using (auth.role() = 'authenticated')
  with check (auth.role() = 'authenticated');

create policy "管理者はイモ日報を削除できる"
  on public.imo_reports for delete
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

grant select, insert, update, delete on public.imo_reports to authenticated;

-- ============================================================
-- 完了！
-- ============================================================
