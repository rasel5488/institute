-- step36: hajira-voice endpoint-এর service_role অনুমতি
-- সমস্যা: POST /api/hajira-voice 502 দিচ্ছিল —
-- {"error":"upstream","detail":"supabase_403: permission denied
--  for table hajira_voice_files"}
-- কারণ: টেবিলে service_role-এর SELECT/UPDATE grant ছিল না
-- (RLS bypass থাকলেও table privilege লাগে)।
-- শুধু service_role-কে দেওয়া হলো; anon/authenticated আগের মতোই বন্ধ।
grant select, update on hajira_voice_files to service_role;

-- যাচাই
select 'step36' as step,
  has_table_privilege('service_role', 'public.hajira_voice_files', 'select') as sr_select,
  has_table_privilege('service_role', 'public.hajira_voice_files', 'update') as sr_update,
  not has_table_privilege('anon', 'public.hajira_voice_files', 'select') as anon_blocked;
