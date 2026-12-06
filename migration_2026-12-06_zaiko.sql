-- ============================================================
-- 在庫管理（農薬など）（2026-12-06）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
--
-- 内容：
--   別に作っていた「バーコード在庫アプリ」（Googleスプレッドシート＋Apps Script）の機能を
--   このアプリ（zaiko.html）に取り込むためのテーブル・関数・画像の保存場所。
--   1. zaiko_items   … 品目（バーコード・名前・グループ・単位・現在庫・警告ライン・写真）
--   2. zaiko_history … 入庫・出庫・棚卸・登録・修正の記録（だれが・いつ・いくつ）
--   3. 入出庫・品目の保存は関数（zaiko_stock_operation / zaiko_save_item）で行い、
--      在庫数の更新と記録の追加を同時に行う（2人が同時に操作しても数がずれない）
--   4. 写真の保存場所（Storage バケット zaiko-images。だれでも閲覧可・ログイン済みのみ追加可）
--
--   使えるのは 管理者（admin）とスタッフ（staff）。勤怠タブレット（kiosk）は使えない。
--   品目の削除は管理者のみ（記録は品目名を文字で残すので消えない）。
-- ============================================================

-- ── 0. 使ってよい人か（管理者・スタッフ） ──
create or replace function public.zaiko_can_use()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'staff'));
$$;

revoke all on function public.zaiko_can_use() from public, anon;
grant execute on function public.zaiko_can_use() to authenticated;

-- ── 1. 品目 ──
create table public.zaiko_items (
  id          uuid primary key default gen_random_uuid(),
  barcode     text unique,                       -- JANなど。バーコードのない品目は空でよい
  name        text not null,
  category    text not null default '',          -- グループ（殺虫剤・殺菌剤・除草剤 など自由に）
  unit        text not null default '本',
  quantity    numeric(12, 2) not null default 0 check (quantity >= 0),
  min_qty     numeric(12, 2) not null default 1, -- この数以下になったら「のこりわずか」
  image_url   text,
  note        text not null default '',
  updated_at  timestamptz not null default now(),
  updated_by  text not null default '',          -- 操作した人の名前（社員リストから選ぶ）
  created_at  timestamptz not null default now()
);

create index zaiko_items_category_idx on public.zaiko_items (category, name);

alter table public.zaiko_items enable row level security;

create policy "管理者とスタッフは在庫の品目を閲覧できる"
  on public.zaiko_items for select
  using (public.zaiko_can_use());

-- 追加・変更は関数経由。管理者は削除もできる
create policy "管理者は在庫の品目を削除できる"
  on public.zaiko_items for delete
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- ── 2. 記録 ──
create table public.zaiko_history (
  id          uuid primary key default gen_random_uuid(),
  item_id     uuid references public.zaiko_items(id) on delete set null,
  item_name   text not null,
  barcode     text,
  category    text not null default '',
  unit        text not null default '',
  op_type     text not null check (op_type in ('入庫', '出庫', '棚卸', '登録', '修正')),
  change_qty  numeric(12, 2) not null default 0,  -- 入庫 +、出庫 −、棚卸・修正は差分
  after_qty   numeric(12, 2) not null,
  staff_name  text not null default '',
  created_by  uuid default auth.uid(),
  created_at  timestamptz not null default now()
);

create index zaiko_history_created_idx on public.zaiko_history (created_at desc);
create index zaiko_history_item_idx on public.zaiko_history (item_id, created_at desc);

alter table public.zaiko_history enable row level security;

create policy "管理者とスタッフは在庫の記録を閲覧できる"
  on public.zaiko_history for select
  using (public.zaiko_can_use());

-- ── 3-1. 入庫・出庫・棚卸 ──
-- p_type：'入庫'（+数）／'出庫'（−数）／'棚卸'（実際の数にそろえる）
-- 出庫で在庫が足りないときはエラー（not_enough_stock）
create or replace function public.zaiko_stock_operation(
  p_item_id uuid,
  p_type    text,
  p_qty     numeric,
  p_staff   text
)
returns numeric
language plpgsql
security definer
set search_path = public
as $$
declare
  it public.zaiko_items%rowtype;
  new_qty numeric;
begin
  if not public.zaiko_can_use() then raise exception 'not_allowed'; end if;
  if p_qty is null or p_qty < 0 or (p_type <> '棚卸' and p_qty = 0) then raise exception 'bad_quantity'; end if;
  if coalesce(trim(p_staff), '') = '' then raise exception 'staff_required'; end if;

  select * into it from public.zaiko_items where id = p_item_id for update;
  if not found then raise exception 'item_not_found'; end if;

  if p_type = '入庫' then
    new_qty := it.quantity + p_qty;
  elsif p_type = '出庫' then
    if p_qty > it.quantity then raise exception 'not_enough_stock'; end if;
    new_qty := it.quantity - p_qty;
  elsif p_type = '棚卸' then
    new_qty := p_qty;
  else
    raise exception 'bad_type';
  end if;

  update public.zaiko_items
     set quantity = new_qty, updated_at = now(), updated_by = trim(p_staff)
   where id = it.id;

  insert into public.zaiko_history (item_id, item_name, barcode, category, unit, op_type, change_qty, after_qty, staff_name)
  values (it.id, it.name, it.barcode, it.category, it.unit, p_type, new_qty - it.quantity, new_qty, trim(p_staff));

  return new_qty;
end;
$$;

revoke all on function public.zaiko_stock_operation(uuid, text, numeric, text) from public, anon;
grant execute on function public.zaiko_stock_operation(uuid, text, numeric, text) to authenticated;

-- ── 3-2. 品目の登録・修正 ──
-- p_id が null なら新規登録（p_barcode が既にあれば、その品目の修正として扱う＝取り込みの上書き用）
-- 在庫数が変わったときは記録（登録／修正）を残す
create or replace function public.zaiko_save_item(
  p_id        uuid,
  p_barcode   text,
  p_name      text,
  p_category  text,
  p_unit      text,
  p_quantity  numeric,
  p_min_qty   numeric,
  p_image_url text,
  p_note      text,
  p_staff     text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  it public.zaiko_items%rowtype;
  v_barcode text := nullif(trim(coalesce(p_barcode, '')), '');
  v_id uuid;
begin
  if not public.zaiko_can_use() then raise exception 'not_allowed'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'name_required'; end if;
  if coalesce(trim(p_staff), '') = '' then raise exception 'staff_required'; end if;
  if p_quantity is null or p_quantity < 0 then raise exception 'bad_quantity'; end if;

  if p_id is not null then
    select * into it from public.zaiko_items where id = p_id for update;
    if not found then raise exception 'item_not_found'; end if;
  elsif v_barcode is not null then
    select * into it from public.zaiko_items where barcode = v_barcode for update;
  end if;

  if it.id is null then
    insert into public.zaiko_items (barcode, name, category, unit, quantity, min_qty, image_url, note, updated_by)
    values (v_barcode, trim(p_name), trim(coalesce(p_category, '')), coalesce(nullif(trim(p_unit), ''), '本'),
            p_quantity, coalesce(p_min_qty, 1), nullif(trim(coalesce(p_image_url, '')), ''),
            coalesce(p_note, ''), trim(p_staff))
    returning id into v_id;

    insert into public.zaiko_history (item_id, item_name, barcode, category, unit, op_type, change_qty, after_qty, staff_name)
    values (v_id, trim(p_name), v_barcode, trim(coalesce(p_category, '')), coalesce(nullif(trim(p_unit), ''), '本'),
            '登録', p_quantity, p_quantity, trim(p_staff));
    return v_id;
  end if;

  update public.zaiko_items
     set barcode = v_barcode,
         name = trim(p_name),
         category = trim(coalesce(p_category, '')),
         unit = coalesce(nullif(trim(p_unit), ''), '本'),
         quantity = p_quantity,
         min_qty = coalesce(p_min_qty, 1),
         image_url = nullif(trim(coalesce(p_image_url, '')), ''),
         note = coalesce(p_note, ''),
         updated_at = now(),
         updated_by = trim(p_staff)
   where id = it.id;

  if p_quantity <> it.quantity then
    insert into public.zaiko_history (item_id, item_name, barcode, category, unit, op_type, change_qty, after_qty, staff_name)
    values (it.id, trim(p_name), v_barcode, trim(coalesce(p_category, '')), coalesce(nullif(trim(p_unit), ''), '本'),
            '修正', p_quantity - it.quantity, p_quantity, trim(p_staff));
  end if;

  return it.id;
end;
$$;

revoke all on function public.zaiko_save_item(uuid, text, text, text, text, numeric, numeric, text, text, text) from public, anon;
grant execute on function public.zaiko_save_item(uuid, text, text, text, text, numeric, numeric, text, text, text) to authenticated;

-- ── 4. 写真の保存場所 ──
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('zaiko-images', 'zaiko-images', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "管理者とスタッフは在庫の写真を追加できる"
  on storage.objects for insert
  with check (bucket_id = 'zaiko-images' and public.zaiko_can_use());

create policy "管理者は在庫の写真を削除できる"
  on storage.objects for delete
  using (bucket_id = 'zaiko-images'
         and exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- ============================================================
-- 完了！
-- ============================================================
