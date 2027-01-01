-- ============================================================
-- step86: হাজিরা সেভ করা অডিও আবার চালু (HM নির্দেশ
-- ২০২৭-০১-০১ রাত: ring নয়, কল রিসিভের পর সেভ করা
-- অডিও বাজবে। step70-তে HM সিদ্ধান্তে ring-only হয়েছিল,
-- HM নিজেই এখন ফেরত চাইছেন।)
--
-- পুরনো ব্যবস্থাই ফিরছে, শেষ নকশা (step42) অনুযায়ী:
-- সব প্রতিষ্ঠানের জন্য একই দুই shared ফাইল, প্রতিষ্ঠানের
-- নাম বলা হয় না (Rasel নির্দেশ 2026-12-29):
--   shared/v2/present.wav, shared/v2/absent.wav
--   bucket: hajira-voice (public read)
-- ফাইল দুটো 2026-12-29-এ তৈরি ও যাচাই হয়েছিল (step43
-- মন্তব্য)। তবু live-এ আছে কিনা এই SQL storage দেখে
-- status মিলিয়ে দেবে; না থাকলে pending থাকবে আর
-- shop /api/hajira-voice ping-এ আবার বানাবে।
--
-- step84/85-এর আচরণ অপরিবর্তিত: প্রতিবার সেভে push,
-- call_key-তে seq, should_call শুধু শেষ সেভের ২ মিনিট।
-- বদল শুধু: voice_enabled=true, ring_only=false, আর
-- push/polling-এ আসল bucket/storage_path/voice_url/text।
-- ============================================================

create table if not exists pathangon_schema_version (
  id int primary key check (id = 1),
  version int not null,
  updated_at timestamptz not null default now()
);
alter table pathangon_schema_version enable row level security;
revoke all on pathangon_schema_version
  from public, anon, authenticated;
do $$ begin
  if exists (select 1 from public.pathangon_schema_version where version > 86)
  then raise exception 'পুরনো step86 আবার চালানো যাবে না: ডাটাবেসে আরও নতুন step চালানো আছে।';
  end if;
end $$;

-- কলের কথা (step42 shared লেখা; নাম/ধরন/লিঙ্গ দেখা হয় না)।
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select case when p_status = 'present' then
    'আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য দোয়া করুন।'
  else
    'আসসালামু আলাইকুম। আপনার সন্তান আজ প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।'
  end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- সেটিং + দুই variant সারি (shared path) নিশ্চিত করা।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare m madrasas; s text; v_text text;
begin
  select * into m from madrasas where id = p_madrasa_id;
  if m.id is null then return; end if;
  -- payment_pending / বন্ধ প্রতিষ্ঠানে operational লেখা
  -- block_pending_write trigger আটকে দেয়; সেখানে ensure
  -- চুপচাপ বাদ যাবে, error ছুড়বে না (polling/push নিরাপদ)।
  if coalesce((to_jsonb(m)->>'is_active')::boolean, true) = false
     or to_jsonb(m)->>'activation_status' = 'payment_pending'
  then return; end if;
  begin
  insert into hajira_call_settings (madrasa_id) values (m.id)
  on conflict (madrasa_id) do nothing;
  delete from hajira_voice_files
   where madrasa_id = m.id and variant not in ('present', 'absent');
  foreach s in array array['present', 'absent'] loop
    v_text := hajira_call_text('', '', '', s);
    insert into hajira_voice_files
      (madrasa_id, variant, text_content, storage_path)
    values (m.id, s, v_text, 'shared/v2/' || s || '.wav')
    on conflict (madrasa_id, variant) do update
      set text_content = excluded.text_content,
          storage_path = excluded.storage_path,
          status = case
            when hajira_voice_files.text_content
                   <> excluded.text_content
              or hajira_voice_files.storage_path
                   <> excluded.storage_path
            then 'pending'
            else hajira_voice_files.status end,
          updated_at = now()
      where hajira_voice_files.text_content
              <> excluded.text_content
         or hajira_voice_files.storage_path
              <> excluded.storage_path;
  end loop;
  exception when others then
    -- এক প্রতিষ্ঠানের বাধা পুরো migration/polling আটকাবে না
    return;
  end;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- bucket নিশ্চিত + endpoint-এর service_role অনুমতি (step36)।
do $$
begin
  if exists (select 1 from information_schema.schemata
              where schema_name = 'storage') then
    insert into storage.buckets (id, name, public)
    values ('hajira-voice', 'hajira-voice', true)
    on conflict (id) do update set public = true;
  end if;
end $$;
grant select, update on hajira_voice_files to service_role;
revoke all on hajira_voice_files from public, anon, authenticated;

-- সব প্রতিষ্ঠানের সারি মেলানো; storage-এ ফাইল সত্যিই
-- থাকলে ওই path-এর সব সারি ready (step43-এর নিয়ম)।
do $$
declare r record;
begin
  for r in select id from madrasas loop
    begin
      perform hajira_voice_ensure(r.id);
    exception when others then
      -- payment_pending ইত্যাদি একটা আটকালে বাকিরা এগোবে
      null;
    end;
  end loop;
  if exists (select 1 from information_schema.schemata
              where schema_name = 'storage') then
    begin
      update hajira_voice_files f
         set status = 'ready', error = '',
             generated_at = coalesce(f.generated_at, now()),
             updated_at = now()
       where f.status in ('pending', 'failed')
         and not exists (select 1 from madrasas mm
                          where mm.id = f.madrasa_id
                            and (coalesce((to_jsonb(mm)->>'is_active')::boolean, true) = false
                                 or to_jsonb(mm)->>'activation_status'
                                      = 'payment_pending'))
         and exists (select 1 from storage.objects o
                      where o.bucket_id = 'hajira-voice'
                        and o.name = f.storage_path);
    exception when others then null;
    end;
  end if;
end $$;

-- অভিভাবক polling: voice ফেরত, should_call ২ মিনিট (step85)।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text; v_seq int;
  v_last timestamptz; vf hajira_voice_files;
begin
  st := guardian_student(p_token, p_student_id);
  select * into m from madrasas where id = st.madrasa_id;
  perform hajira_voice_ensure(st.madrasa_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_enabled := coalesce((select is_enabled
                           from hajira_call_settings
                          where madrasa_id = st.madrasa_id), true);
  if v_att then
    select status into v_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;
  select count(*), max(created_at) into v_seq, v_last
    from public.push_outbox
   where event_type = 'hajira_call'
     and data->>'student_id' = st.id::text
     and data->>'date' = v_today::text;
  v_variant := case when v_status = 'present'
                    then 'present' else 'absent' end;
  select * into vf from hajira_voice_files
   where madrasa_id = st.madrasa_id and variant = v_variant;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    'should_call', v_enabled and v_att and v_status is not null
      and v_last is not null
      and v_last > now() - interval '2 minutes',
    'is_enabled', v_enabled,
    'ring_only', false,
    'voice_enabled', true,
    'call_key', case when v_status is null then null
                     else st.id::text || ':' || v_today::text
                          || ':' || v_status
                          || ':' || v_seq::text end,
    'institution_name', m.name,
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'gender', coalesce(st.gender, ''),
    'variant', case when v_status is null then null else v_variant end,
    'text', case when v_status is null then null
                 else hajira_call_text('', '', '', v_status) end,
    'voice', case when v_status is null then null
                  else jsonb_build_object(
                    'status', coalesce(vf.status, 'pending'),
                    'bucket', 'hajira-voice',
                    'storage_path', coalesce(vf.storage_path,
                      'shared/v2/' || v_variant || '.wav'),
                    'url', 'https://tqrtftnqtpiawfcqqgqz.supabase.co'
                      || '/storage/v1/object/public/hajira-voice/'
                      || coalesce(vf.storage_path,
                           'shared/v2/' || v_variant || '.wav'))
                  end);
end $$;
grant execute on function guardian_hajira_call(uuid, uuid)
  to anon, authenticated;

-- হাজিরা push: প্রতিবার (step84), error log (step85),
-- payload-এ আসল voice file।
create or replace function public.push_on_attendance()
returns trigger language plpgsql security definer
set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_variant text;
  v_enabled boolean; v_seq int; vf hajira_voice_files;
  v_path text;
begin
  begin
    v_today := (now() at time zone 'Asia/Dhaka')::date;
    if new.att_date <> v_today then return new; end if;
    select * into st from students
     where id = new.student_id and is_active;
    if st.id is null then return new; end if;
    select * into m from madrasas where id = new.madrasa_id;
    v_enabled := coalesce((select is_enabled
                             from hajira_call_settings
                            where madrasa_id = new.madrasa_id), true)
      and not exists (select 1 from madrasa_modules
                       where madrasa_id = new.madrasa_id
                         and module_key = 'attendance'
                         and not is_enabled);
    if not v_enabled then return new; end if;
    perform pg_advisory_xact_lock(
      hashtext('hajira:' || st.id::text || ':' || v_today::text));
    select count(*) + 1 into v_seq from public.push_outbox
     where event_type = 'hajira_call'
       and data->>'student_id' = st.id::text
       and data->>'date' = v_today::text;
    v_variant := case when new.status = 'present'
                      then 'present' else 'absent' end;
    perform hajira_voice_ensure(new.madrasa_id);
    select * into vf from hajira_voice_files
     where madrasa_id = new.madrasa_id and variant = v_variant;
    v_path := coalesce(vf.storage_path,
                       'shared/v2/' || v_variant || '.wav');
    perform public.push_enqueue(
      new.madrasa_id, 'hajira_call',
      'hajira:' || st.id::text || ':' || v_today::text
        || ':' || v_seq::text,
      '', '',
      jsonb_build_object(
        'type', 'hajira_call',
        'student_id', st.id, 'student_name', st.name,
        'date', v_today, 'status', new.status,
        'variant', v_variant,
        'ring_only', false,
        'voice_enabled', true,
        'voice_status', coalesce(vf.status, 'pending'),
        'call_key', st.id::text || ':' || v_today::text
                    || ':' || new.status
                    || ':' || v_seq::text,
        'institution_name', m.name,
        'text', hajira_call_text('', '', '', new.status),
        'bucket', 'hajira-voice',
        'storage_path', v_path,
        'voice_url', 'https://tqrtftnqtpiawfcqqgqz.supabase.co'
          || '/storage/v1/object/public/hajira-voice/' || v_path),
      jsonb_build_object('kind', 'guardian_student',
                         'student_id', st.id));
  exception when others then
    begin
      insert into public.hajira_push_errors (student_id, error)
      values (new.student_id, sqlerrm);
    exception when others then null;
    end;
  end;
  return new;
end $$;
revoke execute on function public.push_on_attendance()
  from public, anon, authenticated;
drop trigger if exists attendance_push on public.attendance;
create trigger attendance_push
  after insert or update of status on public.attendance
  for each row execute function public.push_on_attendance();

insert into pathangon_schema_version (id, version)
values (1, 86)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 86),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step86_hajira_voice_back' as step,
  (select version from pathangon_schema_version where id = 1) >= 86
    as version_86,
  pg_get_functiondef('public.guardian_hajira_call(uuid,uuid)'::regprocedure)
    like '%''voice_enabled'', true%' as polling_voice_on,
  pg_get_functiondef('public.guardian_hajira_call(uuid,uuid)'::regprocedure)
    like '%interval ''2 minutes''%' as should_call_2min_window,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    like '%''voice_enabled'', true%' as push_voice_on,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    like '%voice_url%' as push_voice_url,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    not like '%old.status = new.status%' as no_same_status_skip,
  has_table_privilege('service_role', 'public.hajira_voice_files', 'select')
    and has_table_privilege('service_role', 'public.hajira_voice_files', 'update')
    as service_role_grants,
  not has_table_privilege('anon', 'public.hajira_voice_files', 'select')
    as anon_blocked,
  exists (select 1 from pg_trigger
           where tgname = 'attendance_push'
             and not tgisinternal) as trigger_on,
  (select count(*) from hajira_voice_files
    where variant in ('present', 'absent')
      and storage_path in ('shared/v2/present.wav',
                           'shared/v2/absent.wav')) as shared_rows,
  (select count(*) from hajira_voice_files
    where status = 'ready') as ready_rows;
