-- ============================================================
-- step84: হাজিরা ring প্রতিবার বাজবে (Rasel-এর নির্দেশ
-- ২০২৭-০১-০১ রাত: "হাজিরা যতবার নিবে যতবার দিবে
-- ততবারই বাজবে — test-এ বারবার চেক করতে হবে।")
--
-- আগে (step70): একই status আবার সেভ করলে trigger ফিরে
-- যেত, আর আজ শেষ ring একই status হলে আবার ring যেত না।
-- call_key-ও ছিল স্থির (student:date:status), তাই অ্যাপ
-- "আগেই বাজানো হয়েছে" বলে বাদ দিতে পারত। ফলে test-এ
-- বারবার হাজিরা দিলে notification এলেও ring বাজত না।
--
-- এখন: dedupe শর্ত দুটোই নেই। প্রতিবার attendance
-- insert/update-এ (status একই থাকলেও) ring push যাবে।
-- call_key-তে ক্রমিক নম্বর (seq) যোগ হয়েছে —
-- student:date:status:seq — প্রতিবার আলাদা, তাই অ্যাপ
-- প্রতিবার নতুন ring হিসেবে বাজাবে।
-- guardian_hajira_call (polling পথ)-ও একই seq দিয়ে
-- একই call_key দেয়, তাই push আর polling একই ঘটনায়
-- দুইবার বাজবে না, কিন্তু নতুন সেভে নতুন key আসবে।
-- বাকি শর্ত আগের মতোই: তারিখ আজ (Dhaka), ছাত্র active,
-- hajira settings on, attendance module on।
-- ============================================================

-- version table নিশ্চিত করে guard: এর চেয়ে নতুন step
-- চালানো থাকলে থামো।
create table if not exists pathangon_schema_version (
  id int primary key check (id = 1),
  version int not null,
  updated_at timestamptz not null default now()
);
alter table pathangon_schema_version enable row level security;
revoke all on pathangon_schema_version
  from public, anon, authenticated;
do $$ begin
  if exists (select 1 from public.pathangon_schema_version where version > 84)
  then raise exception 'পুরনো step84 আবার চালানো যাবে না: ডাটাবেসে আরও নতুন step চালানো আছে।';
  end if;
end $$;

-- অভিভাবক: ring-এর তথ্য (polling পথ), call_key-তে seq।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text; v_seq int;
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
  -- আজ এই ছাত্রের ring কতবার গেছে — সর্বশেষটার ক্রম।
  -- push পথের call_key-র সঙ্গে হুবহু মেলে।
  select count(*) into v_seq from public.push_outbox
   where event_type = 'hajira_call'
     and data->>'student_id' = st.id::text
     and data->>'date' = v_today::text;
  v_variant := case when v_status = 'present'
                    then 'present' else 'absent' end;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    'should_call', v_enabled and v_att and v_status is not null,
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

-- হাজিরা push: প্রতিবার ring, dedupe নেই।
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
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_attendance()
  from public, anon, authenticated;
drop trigger if exists attendance_push on public.attendance;
create trigger attendance_push
  after insert or update of status on public.attendance
  for each row execute function public.push_on_attendance();

-- version বসানো।
insert into pathangon_schema_version (id, version)
values (1, 84)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 84),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step84_hajira_ring_every_time' as step,
  (select version from pathangon_schema_version where id = 1) >= 84
    as version_84,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    not like '%old.status = new.status%' as no_same_status_skip,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    not like '%last_status%' as no_last_ring_dedupe,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    like '%pg_advisory_xact_lock%' as seq_lock,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    like '%ring_only%' as push_ring_only,
  pg_get_functiondef('public.guardian_hajira_call(uuid,uuid)'::regprocedure)
    like '%v_seq%' as polling_seq_key,
  exists (select 1 from pg_trigger
           where tgname = 'attendance_push'
             and not tgisinternal) as trigger_on;
