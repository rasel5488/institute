-- step48: company-settings school-system থেকে madrasa-system-এ আনা
-- শুধু টেবিল তৈরি হয়; আসল row কোড প্রথম load-এ পুরোনো জায়গা থেকে
-- কপি করবে। school-system এখানে মোছা/বদলানো হয় না।
create table if not exists public.company_settings (
  id text primary key check (id = 'company-settings'),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.company_settings enable row level security;
revoke all on table public.company_settings from anon, authenticated;
grant select, insert, update, delete
  on table public.company_settings to service_role;

-- যাচাই: সব true হতে হবে
select 'step48' as step,
  to_regclass('public.company_settings') is not null as table_exists,
  (select relrowsecurity from pg_class
    where oid = 'public.company_settings'::regclass) as rls_on,
  has_table_privilege('service_role',
    'public.company_settings', 'select') as service_select,
  has_table_privilege('service_role',
    'public.company_settings', 'insert') as service_insert,
  has_table_privilege('service_role',
    'public.company_settings', 'update') as service_update,
  not has_table_privilege('anon',
    'public.company_settings', 'select') as anon_blocked,
  not has_table_privilege('authenticated',
    'public.company_settings', 'select') as authenticated_blocked;
