-- ============================================================
-- レジ専用アカウント（profiles.role = 'pos'）（2026-12-31）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
--
-- レジのタブレットに一度ログインしておく共有アカウント。勤怠の kiosk と同じ考え方。
-- できること：
--   ・店頭会計（今月の注文の行の閲覧・追加・更新。削除はできない）
--   ・お客様の名前の閲覧・追加
--   ・商品・値段の設定（追加・名前・値段・販売停止・タイルの表示や並び順）
-- できないこと：管理画面、ほかの月の注文の閲覧、行の削除、勤怠・日報・在庫など
--
-- 既存の「管理者は〜できる」ルールはそのまま。レジ用のルールを足すだけ（ルールは「どれか1つ当てはまればOK」）
-- ============================================================

-- ── 1. 役割に 'pos' を追加 ──
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('staff', 'admin', 'kiosk', 'pos'));

-- ── 2. レジ用アカウントかどうか ──
create or replace function public.is_pos_user()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'pos');
$$;

-- 日本時間で「今月」の表か
create or replace function public.is_current_month_sheet(p_sheet_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.melon_sheets s
     where s.id = p_sheet_id
       and s.year  = extract(year  from (now() at time zone 'Asia/Tokyo'))::int
       and s.month = extract(month from (now() at time zone 'Asia/Tokyo'))::int
  );
$$;

-- ── 3. 月の表（閲覧は誰でもできる既存ルールあり） ──
drop policy if exists "レジ用は月次シートを作成できる" on public.melon_sheets;
create policy "レジ用は月次シートを作成できる" on public.melon_sheets for insert
  with check (public.is_pos_user());

-- ── 4. 注文の行：今月の表だけ ──
drop policy if exists "レジ用は今月の明細を閲覧できる" on public.melon_entries;
create policy "レジ用は今月の明細を閲覧できる" on public.melon_entries for select
  using (public.is_pos_user() and public.is_current_month_sheet(sheet_id));

drop policy if exists "レジ用は今月の明細を登録できる" on public.melon_entries;
create policy "レジ用は今月の明細を登録できる" on public.melon_entries for insert
  with check (public.is_pos_user() and public.is_current_month_sheet(sheet_id));

drop policy if exists "レジ用は今月の明細を更新できる" on public.melon_entries;
create policy "レジ用は今月の明細を更新できる" on public.melon_entries for update
  using (public.is_pos_user() and public.is_current_month_sheet(sheet_id))
  with check (public.is_pos_user() and public.is_current_month_sheet(sheet_id));

-- ── 5. お客様の名前 ──
drop policy if exists "レジ用は顧客マスタを閲覧できる" on public.customers;
create policy "レジ用は顧客マスタを閲覧できる" on public.customers for select
  using (public.is_pos_user());

drop policy if exists "レジ用は顧客マスタを登録できる" on public.customers;
create policy "レジ用は顧客マスタを登録できる" on public.customers for insert
  with check (public.is_pos_user());

-- ── 6. 値段（元からある品物：月ごとの価格期間） ──
drop policy if exists "レジ用は単価を登録できる" on public.melon_price_periods;
create policy "レジ用は単価を登録できる" on public.melon_price_periods for insert
  with check (public.is_pos_user());

drop policy if exists "レジ用は単価を更新できる" on public.melon_price_periods;
create policy "レジ用は単価を更新できる" on public.melon_price_periods for update
  using (public.is_pos_user()) with check (public.is_pos_user());

-- ── 7. 追加商品とその値段 ──
drop policy if exists "レジ用は追加商品を登録できる" on public.ec_items;
create policy "レジ用は追加商品を登録できる" on public.ec_items for insert
  with check (public.is_pos_user());

drop policy if exists "レジ用は追加商品を更新できる" on public.ec_items;
create policy "レジ用は追加商品を更新できる" on public.ec_items for update
  using (public.is_pos_user()) with check (public.is_pos_user());

drop policy if exists "レジ用は追加商品の価格を登録できる" on public.ec_item_prices;
create policy "レジ用は追加商品の価格を登録できる" on public.ec_item_prices for insert
  with check (public.is_pos_user());

drop policy if exists "レジ用は追加商品の価格を更新できる" on public.ec_item_prices;
create policy "レジ用は追加商品の価格を更新できる" on public.ec_item_prices for update
  using (public.is_pos_user()) with check (public.is_pos_user());

-- 値段を変えるとき、変える日以降の古い価格を消してから入れ直すため
drop policy if exists "レジ用は追加商品の価格を削除できる" on public.ec_item_prices;
create policy "レジ用は追加商品の価格を削除できる" on public.ec_item_prices for delete
  using (public.is_pos_user());

-- ── 8. レジのタイル・商品名・表示の設定 ──
drop policy if exists "レジ用は店頭会計のアイコン設定を編集できる" on public.pos_tile_settings;
create policy "レジ用は店頭会計のアイコン設定を編集できる" on public.pos_tile_settings for all
  using (public.is_pos_user()) with check (public.is_pos_user());

drop policy if exists "レジ用は店頭会計の商品名設定を編集できる" on public.pos_name_settings;
create policy "レジ用は店頭会計の商品名設定を編集できる" on public.pos_name_settings for all
  using (public.is_pos_user()) with check (public.is_pos_user());

drop policy if exists "レジ用は商品表示設定を登録できる" on public.melon_product_visibility;
create policy "レジ用は商品表示設定を登録できる" on public.melon_product_visibility for insert
  with check (public.is_pos_user());

drop policy if exists "レジ用は商品表示設定を更新できる" on public.melon_product_visibility;
create policy "レジ用は商品表示設定を更新できる" on public.melon_product_visibility for update
  using (public.is_pos_user()) with check (public.is_pos_user());

-- ============================================================
-- このSQLのあと（社長の作業）：
--   1. Supabase の Authentication → Users → 「Add user」→「Create new user」で
--      レジ用のメールアドレス（例：reji@（いつもの内部ドメイン））とパスワードを作る
--      （「Auto Confirm User」にチェック）
--   2. 下の1行の メールアドレス を書き換えて Run：
--      update public.profiles set role = 'pos'
--       where id = (select id from auth.users where email = 'reji@example.com');
--   ※パスワードは Claude に送らないでください
-- ============================================================
