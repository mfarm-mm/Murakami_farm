-- ============================================================
-- 在庫管理（農薬など）：保管場所（小屋）ごとの在庫（2026-12-29）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
--
-- 内容：
--   1. zaiko_places … 保管場所（古い小屋・下の小屋）。あとから増やせる
--   2. zaiko_stock  … 品目ごと・場所ごとの在庫数
--      zaiko_items.quantity は今まで通り「合計」。
--      合計 − 場所ごとの合計 ＝「場所未設定」（これまでの在庫はすべてここから始まる）
--   3. zaiko_history に place（場所）を追加
--   4. 関数 zaiko_stock_operation_at（場所を指定して 入庫・出庫・棚卸）
--      出庫は、その場所の在庫 → 足りなければ「場所未設定」から引く
--   5. 合計が場所ごとの合計より少なくならないようにするチェック
-- ============================================================

-- ── 1. 保管場所 ──
create table if not exists public.zaiko_places (
  name        text primary key,
  sort_order  integer not null default 0,
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);

alter table public.zaiko_places enable row level security;

drop policy if exists "管理者とスタッフは保管場所を閲覧できる" on public.zaiko_places;
create policy "管理者とスタッフは保管場所を閲覧できる"
  on public.zaiko_places for select
  using (public.zaiko_can_use());

drop policy if exists "管理者は保管場所を変更できる" on public.zaiko_places;
create policy "管理者は保管場所を変更できる"
  on public.zaiko_places for all
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'))
  with check (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

insert into public.zaiko_places (name, sort_order) values ('古い小屋', 1), ('下の小屋', 2)
on conflict (name) do nothing;

-- ── 2. 場所ごとの在庫 ──
create table if not exists public.zaiko_stock (
  item_id   uuid not null references public.zaiko_items(id) on delete cascade,
  place     text not null references public.zaiko_places(name) on update cascade,
  quantity  numeric(12, 2) not null default 0 check (quantity >= 0),
  updated_at timestamptz not null default now(),
  primary key (item_id, place)
);

alter table public.zaiko_stock enable row level security;

drop policy if exists "管理者とスタッフは場所ごとの在庫を閲覧できる" on public.zaiko_stock;
create policy "管理者とスタッフは場所ごとの在庫を閲覧できる"
  on public.zaiko_stock for select
  using (public.zaiko_can_use());
-- 追加・変更は関数経由のみ

-- ── 3. 記録に場所 ──
alter table public.zaiko_history add column if not exists place text not null default '';

-- ── 5. 合計が場所ごとの合計を下回らないように ──
create or replace function public.zaiko_items_check_place_total()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.quantity < coalesce((select sum(quantity) from public.zaiko_stock where item_id = new.id), 0) then
    raise exception 'below_place_stock';
  end if;
  return new;
end;
$$;

drop trigger if exists zaiko_items_check_place_total on public.zaiko_items;
create trigger zaiko_items_check_place_total
  before update of quantity on public.zaiko_items
  for each row execute function public.zaiko_items_check_place_total();

-- ── 4. 場所を指定して入庫・出庫・棚卸 ──
create or replace function public.zaiko_stock_operation_at(
  p_item_id uuid,
  p_place   text,
  p_type    text,
  p_qty     numeric,
  p_staff   text
)
returns numeric      -- その場所の、操作後の在庫数
language plpgsql
security definer
set search_path = public
as $$
declare
  it public.zaiko_items%rowtype;
  place_qty numeric;
  placed_sum numeric;
  unassigned numeric;
  new_place numeric;
  new_total numeric;
begin
  if not public.zaiko_can_use() then raise exception 'not_allowed'; end if;
  if p_qty is null or p_qty < 0 or (p_type <> '棚卸' and p_qty = 0) then raise exception 'bad_quantity'; end if;
  if coalesce(trim(p_staff), '') = '' then raise exception 'staff_required'; end if;
  if not exists (select 1 from public.zaiko_places where name = p_place) then raise exception 'bad_place'; end if;

  select * into it from public.zaiko_items where id = p_item_id for update;
  if not found then raise exception 'item_not_found'; end if;

  select coalesce((select quantity from public.zaiko_stock where item_id = it.id and place = p_place), 0) into place_qty;
  select coalesce(sum(quantity), 0) into placed_sum from public.zaiko_stock where item_id = it.id;
  unassigned := greatest(it.quantity - placed_sum, 0);

  if p_type = '入庫' then
    new_place := place_qty + p_qty;
    new_total := it.quantity + p_qty;
  elsif p_type = '出庫' then
    if p_qty > place_qty + unassigned then raise exception 'not_enough_stock'; end if;
    new_place := greatest(place_qty - p_qty, 0);   -- 足りない分は「場所未設定」から
    new_total := it.quantity - p_qty;
  elsif p_type = '棚卸' then
    new_place := p_qty;                             -- この場所を数えた数にする（ほかの場所・未設定はそのまま）
    new_total := it.quantity - place_qty + p_qty;
  else
    raise exception 'bad_type';
  end if;

  insert into public.zaiko_stock (item_id, place, quantity, updated_at)
  values (it.id, p_place, new_place, now())
  on conflict (item_id, place) do update set quantity = excluded.quantity, updated_at = now();

  update public.zaiko_items
     set quantity = new_total, updated_at = now(), updated_by = trim(p_staff)
   where id = it.id;

  insert into public.zaiko_history (item_id, item_name, barcode, category, unit, op_type, change_qty, after_qty, staff_name, place)
  values (it.id, it.name, it.barcode, it.category, it.unit, p_type, new_total - it.quantity, new_total, trim(p_staff), p_place);

  return new_place;
end;
$$;

revoke all on function public.zaiko_stock_operation_at(uuid, text, text, numeric, text) from public, anon;
grant execute on function public.zaiko_stock_operation_at(uuid, text, text, numeric, text) to authenticated;
