-- Arabic Palace: shared backend for the customer website and the owner dashboard.
-- Run this once in the Supabase SQL editor (Project > SQL Editor), then run seed.sql.

create extension if not exists pgcrypto;

-- ============ Staff accounts and roles (authorization) ============
create table if not exists staff (
  user_id uuid primary key references auth.users(id) on delete cascade,
  name text, role text not null check (role in ('owner','manager','staff')),
  created_at timestamptz not null default now()
);
alter table staff enable row level security;

create or replace function app_role() returns text
language sql stable security definer set search_path = public as
$$ select role from public.staff where user_id = auth.uid() $$;

drop policy if exists staff_self on staff;
create policy staff_self on staff for select using (user_id = auth.uid());
drop policy if exists staff_owner on staff;
create policy staff_owner on staff for all using (app_role() = 'owner') with check (app_role() = 'owner');

create or replace function touch_updated() returns trigger language plpgsql as
$$ begin new.updated_at = now(); return new; end $$;

-- ============ Data tables: one per collection, with row-level security ============
-- orders, bookings, customers, reviews, menu, content, inventory, payments, expenses
-- 'public read' tables (menu, content) are what the customer website displays.
do $$
declare t text; rd text[]; wr text[]; pub boolean;
begin
  for t, rd, wr, pub in select * from (values
    ('orders',    '{owner,manager,staff}'::text[], '{owner,manager,staff}'::text[], false),
    ('bookings',  '{owner,manager,staff}', '{owner,manager,staff}', false),
    ('customers', '{owner,manager,staff}', '{owner,manager,staff}', false),
    ('reviews',   '{owner,manager,staff}', '{owner,manager,staff}', false),
    ('menu',      '{owner,manager,staff}', '{owner,manager}',       true),
    ('content',   '{owner,manager,staff}', '{owner,manager}',       true),
    ('inventory', '{owner,manager}',       '{owner,manager}',       false),
    ('payments',  '{owner,manager}',       '{owner,manager}',       false),
    ('expenses',  '{owner}',               '{owner}',               false)
  ) as v(t, rd, wr, pub) loop
    execute format('create table if not exists od_%I (id text primary key, data jsonb not null default ''{}''::jsonb, updated_at timestamptz not null default now())', t);
    execute format('alter table od_%I enable row level security', t);
    execute format('drop policy if exists p_read on od_%I', t);
    execute format('drop policy if exists p_write on od_%I', t);
    if pub then
      execute format('create policy p_read on od_%I for select using (true)', t);
    else
      execute format('create policy p_read on od_%I for select using (app_role() = any(%L::text[]))', t, rd);
    end if;
    execute format('create policy p_write on od_%I for all using (app_role() = any(%L::text[])) with check (app_role() = any(%L::text[]))', t, wr, wr);
    execute format('drop trigger if exists od_%s_touch on od_%I', t, t);
    execute format('create trigger od_%s_touch before update on od_%I for each row execute function touch_updated()', t, t);
  end loop;
end $$;

-- ============ Real-time sync: both sites listen to these tables ============
do $$
declare t text;
begin
  foreach t in array array['orders','bookings','customers','reviews','menu','content','inventory','payments','expenses'] loop
    begin
      execute format('alter publication supabase_realtime add table od_%I', t);
    exception when duplicate_object then null; when undefined_object then null;
    end;
  end loop;
end $$;

-- ============ Public actions for the customer website (validated on the server) ============
create sequence if not exists order_no_seq start 1001;

create or replace function place_order(p_name text, p_phone text, p_type text, p_address text,
                                       p_note text, p_pay text, p_items jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare it jsonb; m record; arr jsonb := '[]'::jsonb; total numeric := 0; q int; n int;
        cid text := regexp_replace(coalesce(p_phone,''), '\D', '', 'g'); nowms bigint := (extract(epoch from now())*1000)::bigint;
begin
  if length(trim(coalesce(p_name,''))) < 2 or length(cid) < 9 then raise exception 'Please enter your name and a valid phone number.'; end if;
  if p_type not in ('Dine-in','Takeaway','Delivery') then raise exception 'Invalid order type.'; end if;
  if p_type = 'Delivery' and length(trim(coalesce(p_address,''))) < 3 then raise exception 'Please enter a delivery address.'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 40 then raise exception 'Your order is empty.'; end if;
  if exists (select 1 from od_customers where id = cid and coalesce((data->>'blocked')::boolean,false)) then
    raise exception 'We cannot take online orders from this number. Please call us.'; end if;
  if (select count(*) from od_orders where regexp_replace(coalesce(data->>'phone',''),'\D','','g') = cid
        and (data->>'at')::bigint > nowms - 3600000) >= 5 then
    raise exception 'Too many orders from this number. Please call us.'; end if;
  for it in select * from jsonb_array_elements(p_items) loop
    select * into m from od_menu where id = it->>'id';
    if not found then raise exception 'An item is no longer on the menu. Please refresh.'; end if;
    if coalesce((m.data->>'out')::boolean,false) then raise exception '% is out of stock.', m.data->>'n'; end if;
    q := least(greatest(coalesce((it->>'q')::int,1),1),20);
    arr := arr || jsonb_build_object('n', (m.data->>'n') || case when coalesce(m.data->>'v','') <> '' then ' ('||(m.data->>'v')||')' else '' end,
                                     'q', q, 'p', (m.data->>'p')::numeric);
    total := total + q * (m.data->>'p')::numeric;
  end loop;
  n := nextval('order_no_seq');
  insert into od_orders(id, data) values (gen_random_uuid()::text, jsonb_build_object(
    'no', n, 'status','new', 'at', nowms, 'type', p_type, 'name', left(trim(p_name),80), 'phone', left(trim(p_phone),30),
    'addr', left(coalesce(p_address,''),200), 'note', left(coalesce(p_note,''),300), 'items', arr,
    'pay', jsonb_build_object('method', left(coalesce(p_pay,'Pay on arrival'),30), 'state','pending'),
    'done', null, 'flag', null, 'reason', null, 'st', null));
  insert into od_customers(id, data) values (cid, jsonb_build_object('name', left(trim(p_name),80), 'phone', left(trim(p_phone),30), 'notes','', 'blocked', false, 'at', nowms))
    on conflict (id) do update set data = od_customers.data || jsonb_build_object('name', left(trim(p_name),80));
  return jsonb_build_object('no', n, 'total', total);
end $$;

-- Stable request IDs make retries of the same online order idempotent.
create table if not exists order_requests (
  request_id uuid primary key,
  result jsonb not null,
  created_at timestamptz not null default now()
);
alter table order_requests enable row level security;
revoke all on table order_requests from anon, authenticated;

create or replace function place_order_idempotent(p_request_id uuid, p_name text, p_phone text, p_type text, p_address text,
                                                   p_note text, p_pay text, p_items jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare cached jsonb; result jsonb;
begin
  if p_request_id is null then raise exception 'Order request ID is required.'; end if;
  perform pg_advisory_xact_lock(hashtext(p_request_id::text), 20261228);
  select r.result into cached from public.order_requests r where r.request_id = p_request_id;
  if found then return cached; end if;
  result := public.place_order(p_name, p_phone, p_type, p_address, p_note, p_pay, p_items);
  insert into public.order_requests(request_id, result) values (p_request_id, result);
  return result;
end $$;

grant execute on function place_order_idempotent(uuid,text,text,text,text,text,text,jsonb) to anon, authenticated;

create or replace function place_booking(p_name text, p_phone text, p_date date, p_time text, p_guests int, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare cid text := regexp_replace(coalesce(p_phone,''), '\D', '', 'g'); nowms bigint := (extract(epoch from now())*1000)::bigint;
begin
  if length(trim(coalesce(p_name,''))) < 2 or length(cid) < 9 then raise exception 'Please enter your name and a valid phone number.'; end if;
  if p_date is null or p_date < (now() at time zone 'Africa/Kigali')::date then raise exception 'Please choose a date from today onwards.'; end if;
  if p_guests is null or p_guests < 1 or p_guests > 60 then raise exception 'Please choose between 1 and 60 guests.'; end if;
  if exists (select 1 from od_customers where id = cid and coalesce((data->>'blocked')::boolean,false)) then
    raise exception 'We cannot take online bookings from this number. Please call us.'; end if;
  if (select count(*) from od_bookings where regexp_replace(coalesce(data->>'phone',''),'\D','','g') = cid
        and (data->>'at')::bigint > nowms - 3600000) >= 3 then
    raise exception 'Too many requests from this number. Please call us.'; end if;
  insert into od_bookings(id, data) values (gen_random_uuid()::text, jsonb_build_object(
    'name', left(trim(p_name),80), 'phone', left(trim(p_phone),30), 'date', p_date::text, 'time', left(coalesce(p_time,''),5),
    'guests', p_guests, 'note', left(coalesce(p_note,''),300), 'status','pending', 'at', nowms, 'reason', null));
  insert into od_customers(id, data) values (cid, jsonb_build_object('name', left(trim(p_name),80), 'phone', left(trim(p_phone),30), 'notes','', 'blocked', false, 'at', nowms))
    on conflict (id) do nothing;
  return jsonb_build_object('ok', true);
end $$;

grant execute on function place_order(text,text,text,text,text,text,jsonb) to anon, authenticated;
grant execute on function place_booking(text,text,date,text,int,text) to anon, authenticated;

-- ============ After running this file ============
-- 1. Authentication > Users > Add user (your owner email + password).
-- 2. Make that user the owner:
--      insert into staff (user_id, name, role)
--      select id, 'Owner', 'owner' from auth.users where email = 'YOUR_EMAIL';
-- 3. Authentication > Providers > Email: turn OFF "Allow new users to sign up".
