-- step49: lead anon insert বন্ধ; শুধু service_role
alter table public.pathangon_leads enable row level security;
drop policy if exists "website can insert lead" on public.pathangon_leads;
revoke all on table public.pathangon_leads from anon, authenticated;
grant select, insert, update, delete on table public.pathangon_leads to service_role;
select 'step49' as step,
 not has_table_privilege('anon','public.pathangon_leads','insert') as anon_insert_blocked,
 not has_table_privilege('authenticated','public.pathangon_leads','insert') as authenticated_insert_blocked,
 has_table_privilege('service_role','public.pathangon_leads','insert') as service_insert,
 (select relrowsecurity from pg_class where oid='public.pathangon_leads'::regclass) as rls_on;
