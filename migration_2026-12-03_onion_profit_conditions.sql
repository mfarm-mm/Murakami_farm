-- ============================================================
-- 玉ねぎ収支：計算の条件（単価・時給）を履歴として記録する（2026-12-03）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
--
-- 内容：
--   玉ねぎ収支レポート（onion_profit.html）の「実績」モードで使う、計算の条件の履歴。
--   1行 ＝「この日（effective_from）から、この単価・時給だった」。
--   日報の日付ごとに、その日以前で一番新しい行の条件で計算する。
--   シミュレーションモードの条件は従来どおりブラウザに保存し、このテーブルは使わない。
--   初期データとして、これまでの初期値（2026-10-01から）を1行入れる。
-- ============================================================

create table public.onion_profit_conditions (
  id              uuid primary key default gen_random_uuid(),
  effective_from  date not null unique,
  wage            numeric not null default 0 check (wage >= 0),           -- 時給(円/人時)
  price_japan     numeric not null default 0 check (price_japan >= 0),    -- ベスト日本 単価(円/kg)
  price_china     numeric not null default 0 check (price_china >= 0),    -- ベスト中国 単価(円/kg)
  price_rainbow   numeric not null default 0 check (price_rainbow >= 0),  -- レインボー 売値(円/kg)
  cost_rainbow    numeric not null default 0 check (cost_rainbow >= 0),   -- レインボー 仕入値(円/kg)
  memo            text not null default '',
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

alter table public.onion_profit_conditions enable row level security;

-- 収支は管理者だけが見る・編集する
create policy "管理者は玉ねぎ収支の条件を閲覧・編集できる"
  on public.onion_profit_conditions for all
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'))
  with check (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

insert into public.onion_profit_conditions
  (effective_from, wage, price_japan, price_china, price_rainbow, cost_rainbow, memo)
values
  ('2026-10-01', 3000, 50, 25, 280, 175, '初期値（玉ねぎ一次加工収益評価.xlsx より）');

-- ============================================================
-- 完了！
-- ============================================================
