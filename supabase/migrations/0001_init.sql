-- DishBoard cloud replica. The counter hub is the source of truth; these
-- tables only receive one-way uploads and serve the owner's remote view.
--
-- Security hardening (stricter policies, key rotation, audit) is a dedicated
-- phase after the features. The membership policies below are the minimum:
-- a signed-in user can only touch restaurants they belong to.

create table if not exists public.restaurants (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  restaurant_id uuid not null references public.restaurants (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'owner',
  primary key (restaurant_id, user_id)
);

-- Every synced row, whatever its type, as JSON. Keeps the cloud schema from
-- drifting from the hub's and lets reports be built as views.
create table if not exists public.records (
  restaurant_id uuid not null references public.restaurants (id) on delete cascade,
  entity text not null,
  id text not null,
  data jsonb not null,
  deleted boolean not null default false,
  changed_at timestamptz not null,
  received_at timestamptz not null default now(),
  primary key (restaurant_id, entity, id)
);

create index if not exists records_entity_idx
  on public.records (restaurant_id, entity, changed_at desc);

alter table public.restaurants enable row level security;
alter table public.members enable row level security;
alter table public.records enable row level security;

create policy "members read their restaurant" on public.restaurants
  for select to authenticated
  using (id in (select restaurant_id from public.members where user_id = auth.uid()));

create policy "members read their memberships" on public.members
  for select to authenticated
  using (user_id = auth.uid());

create policy "members read their records" on public.records
  for select to authenticated
  using (restaurant_id in (select restaurant_id from public.members where user_id = auth.uid()));

create policy "members upload their records" on public.records
  for insert to authenticated
  with check (restaurant_id in (select restaurant_id from public.members where user_id = auth.uid()));

create policy "members update their records" on public.records
  for update to authenticated
  using (restaurant_id in (select restaurant_id from public.members where user_id = auth.uid()))
  with check (restaurant_id in (select restaurant_id from public.members where user_id = auth.uid()));

-- Owner reports straight from the replica.
create or replace view public.daily_sales
with (security_invoker = true) as
select
  restaurant_id,
  data ->> 'businessDate' as business_date,
  count(*) as orders,
  sum(coalesce((data ->> 'billSnapshot')::jsonb ->> 'grandTotal', '0')::bigint) as sales_paise
from public.records
where entity = 'orders'
  and not deleted
  and data ->> 'status' = 'paid'
group by restaurant_id, data ->> 'businessDate';
