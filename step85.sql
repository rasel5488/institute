-- ============================================================
-- step85: হাজিরা ring রিসিভের পরও বাজতে থাকা ঠেকানো
-- (২০২৭-০১-০১ রাত, HM test: কল রিসিভের পরও ringtone
-- বাজে।)
--
-- Backend-এর ভাগের দোষ তিনটা:
-- ১) guardian_hajira_call-এর should_call সারাদিন true
--    থাকত — status থাকলেই true। অ্যাপ polling-এ বারবার
--    should_call=true দেখে আবার ring বাজাতে পারত,
--    রিসিভের পরও। এখন should_call শুধু শেষ হাজিরা
--    সেভের ২ মিনিটের মধ্যে true, তারপর false।
--    attendance table-এ created_at/updated_at নেই, তাই
--    শেষ সেভের সময় ধরা হয় আজকের সর্বশেষ hajira_call
--    outbox row-এর created_at থেকে — প্রতিবার সেভে
--    নতুন row, window আবার খোলে। Rasel-এর নিয়ম
--    (যতবার দিবে ততবার বাজবে) আগের মতোই থাকল।
-- ২) FCM ttl 600s আর collapse_key প্রতিবার একই ছিল
--    (shop api/_push.js-এ ঠিক করা: ttl 60s, collapse-এ
--    call_key/seq) — দেরিতে পৌঁছানো পুরোনো ring আর
--    হঠাৎ বাজবে না, offline-এ একটার ওপর আরেকটা
--    মিশবেও না।
-- ৩) push_on_attendance-এর exception নীরবে গিলে ফেলা
--    হতো — ring না গেলে কারণ জানা যেত না। এখন
--    hajira_push_errors table-এ error লেখা থাকে
--    (সেভ তবু আটকাবে না)।
-- call_key আগের মতোই: student:date:status:seq।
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
  if exists (select 1 from public.pathangon_schema_version where version > 85)
  then raise exception 'পুরনো step85 আবার চালানো যাবে না: ডাটাবেসে আরও নতুন step চালানো আছে।';
  end if;
end $$;

-- ring push ব্যর্থ হলে কারণ এখানে থাকবে। কেউ পড়তে
-- পারবে না (RLS deny-all, anon/authenticated blocked);
-- শুধু server-side দেখা যাবে।
create table if not exists public.hajira_push_errors (
  id uuid primary key default gen_random_uuid(),
  student_id uuid,
  error text not null,
  created_at timestamptz not null default now()
);
alter table public.hajira_push_errors enable row level security;
revoke all on public.hajira_push_errors
  from public, anon, authenticated;

-- অভিভাবক: ring-এর তথ্য (polling পথ)।
-- should_call শুধু শেষ সেভের ২ মিনিটের মধ্যে।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text; v_seq int;
  v_last timestamptz;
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
  -- আজ এই ছাত্রের ring কতবার গেছে আর শেষটা কখন।
  -- push পথের call_key-র সঙ্গে হুবহু মেলে।
  select count(*), max(created_at) into v_seq, v_last
    from public.push_outbox
   where event_type = 'hajira_call'
     and data->>'student_id' = st.id::text
     and data->>'date' = v_today::text;
  v_variant := case when v_status = 'present'
                    then 'present' else 'absent' end;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    -- শেষ সেভের ২ মিনিট পেরিয়ে গেলে আর ring নয়;
    -- নতুন সেভে নতুন outbox row, window আবার খুলবে।
    'should_call', v_enabled and v_att and v_status is not null
      and v_last is not null
      and v_last > now() - interval '2 minutes',
    'is_enabled', v_enabled,
    'ring_only', true,
    'voice_enabled', false,
    'call_key', case when v_status is null then null
                     else st.id::text || ':' || v_today::text
                          || ':' || v_status
                          || ':' || v_seq::text end,
    'institution_name', m.name,
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'gender', coalesce(st.gender, ''),
    'variant', case when v_status is null then null else v_variant end,
    'text', null,
    'voice', jsonb_build_object(
      'status', 'disabled', 'bucket', null, 'storage_path', null));
end $$;
grant execute on function guardian_hajira_call(uuid, uuid)
  to anon, authenticated;

-- হাজিরা push: প্রতিবার ring, dedupe নেই (step84)।
-- exception হলে সেভ আটকাবে না, কিন্তু error লেখা থাকবে।
create or replace function public.push_on_attendance()
returns trigger language plpgsql security definer
set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_variant text;
  v_enabled boolean; v_seq int;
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
    -- একই ছাত্রের একসঙ্গে দুই সেভে seq যেন না মেলে।
    perform pg_advisory_xact_lock(
      hashtext('hajira:' || st.id::text || ':' || v_today::text));
    select count(*) + 1 into v_seq from public.push_outbox
     where event_type = 'hajira_call'
       and data->>'student_id' = st.id::text
       and data->>'date' = v_today::text;
    v_variant := case when new.status = 'present'
                      then 'present' else 'absent' end;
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
        'ring_only', true,
        'voice_enabled', false,
        'call_key', st.id::text || ':' || v_today::text
                    || ':' || new.status
                    || ':' || v_seq::text,
        'institution_name', m.name,
        'bucket', '',
        'storage_path', ''),
      jsonb_build_object('kind', 'guardian_student',
                         'student_id', st.id));
  exception when others then
    -- সেভ আটকাবে না, কিন্তু কারণ লেখা থাকবে।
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
values (1, 85)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 85),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step85_hajira_ring_window' as step,
  (select version from pathangon_schema_version where id = 1) >= 85
    as version_85,
  pg_get_functiondef('public.guardian_hajira_call(uuid,uuid)'::regprocedure)
    like '%interval ''2 minutes''%' as should_call_2min_window,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    like '%hajira_push_errors%' as exception_logged,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    not like '%old.status = new.status%' as no_same_status_skip,
  exists (select 1 from pg_class
           where relname = 'hajira_push_errors'
             and relrowsecurity) as error_table_rls,
  not has_table_privilege('anon', 'public.hajira_push_errors', 'select')
    and not has_table_privilege('anon', 'public.hajira_push_errors', 'insert')
    as error_table_anon_blocked,
  exists (select 1 from pg_trigger
           where tgname = 'attendance_push'
             and not tgisinternal) as trigger_on;
