-- Apply this once to an existing Arabic Palace Supabase project after schema.sql.
-- It adds an idempotency wrapper without changing or deleting restaurant records.
create table if not exists public.order_requests (
  request_id uuid primary key,
  result jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.order_requests enable row level security;
revoke all on table public.order_requests from anon, authenticated;

create or replace function public.place_order_idempotent(p_request_id uuid, p_name text, p_phone text, p_type text, p_address text,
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

grant execute on function public.place_order_idempotent(uuid,text,text,text,text,text,text,jsonb) to anon, authenticated;
