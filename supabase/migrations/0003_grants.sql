-- New Supabase projects do not grant table privileges automatically.
-- Signed-in users get exactly what the row-level policies then filter.
grant usage on schema public to authenticated;
grant select on public.restaurants to authenticated;
grant select on public.members to authenticated;
grant select, insert, update on public.records to authenticated;
