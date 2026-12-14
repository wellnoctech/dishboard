-- Lets a signed-in owner create their restaurant from the counter app and
-- become its first member, without ever touching the service-role key.
-- Calling it again with the same name returns the restaurant they already own.

create or replace function public.register_restaurant(restaurant_name text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  rid uuid;
begin
  if uid is null then
    raise exception 'Not signed in';
  end if;

  select r.id into rid
  from public.restaurants r
  join public.members m on m.restaurant_id = r.id
  where m.user_id = uid and r.name = restaurant_name
  limit 1;

  if rid is null then
    insert into public.restaurants (name) values (restaurant_name) returning id into rid;
    insert into public.members (restaurant_id, user_id, role) values (rid, uid, 'owner');
  end if;
  return rid;
end;
$$;

revoke all on function public.register_restaurant(text) from public, anon;
grant execute on function public.register_restaurant(text) to authenticated;
