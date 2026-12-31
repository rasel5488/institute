-- step70: HM সিদ্ধান্ত — hajira call-এ recorded voice বাদ, শুধু ring।
-- Backend/website আর voice পাঠাবে না; পুরনো app ভাঙবে না:
-- সব পুরনো field থাকছে, voice/storage_path খালি (null/''),
-- সঙ্গে ring_only=true, voice_enabled=false। should_call আগের মতোই
-- (ring বাজবে), call_key/variant/status অক্ষত।
-- hajira_voice_files table/ফাইল মোছা হয়নি (rollback-এর জন্য)।

-- voice তৈরি বন্ধ: ensure এখন শুধু settings সারি নিশ্চিত করে।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
begin
  insert into hajira_call_settings (madrasa_id)
  select id from madrasas where id = p_madrasa_id
  on conflict (madrasa_id) do nothing;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- অভিভাবক: ring-এর তথ্য, voice নেই।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text;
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
                          || ':' || v_status end,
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

-- অ্যাডমিন: অবস্থা (voice field পুরনো আকারেই, খালি)।
create or replace function admin_hajira_call_get(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant','teacher']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  perform hajira_voice_ensure(a.madrasa_id);
  return jsonb_build_object(
    'is_enabled', coalesce((select is_enabled
                              from hajira_call_settings
                             where madrasa_id = a.madrasa_id), true),
    'attendance_module_on', not exists (
      select 1 from madrasa_modules
       where madrasa_id = a.madrasa_id
         and module_key = 'attendance' and not is_enabled),
    'ring_only', true,
    'voice_enabled', false,
    'voice_ready', 0,
    'voice_total', 0,
    'voices', '[]'::jsonb);
end $$;
grant execute on function admin_hajira_call_get(uuid)
  to anon, authenticated;

-- হাজিরা push: শুধু ring-এর খবর, voice path নেই।
create or replace function public.push_on_attendance()
returns trigger language plpgsql security definer
set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_variant text;
  v_enabled boolean; v_last_status text; v_seq int;
begin
  begin
    v_today := (now() at time zone 'Asia/Dhaka')::date;
    if new.att_date <> v_today then return new; end if;
    if tg_op = 'UPDATE' and old.status = new.status then
      return new;
    end if;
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
    select data->>'status' into v_last_status
      from public.push_outbox
     where event_type = 'hajira_call'
       and data->>'student_id' = st.id::text
       and data->>'date' = v_today::text
     order by created_at desc limit 1;
    if v_last_status = new.status then return new; end if;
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
                    || ':' || new.status,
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

notify pgrst, 'reload schema';

select 'step70_hajira_ring_only' as step,
  pg_get_functiondef('public.guardian_hajira_call(uuid,uuid)'::regprocedure)
    like '%ring_only%' as guardian_ring_only,
  pg_get_functiondef('public.guardian_hajira_call(uuid,uuid)'::regprocedure)
    not like '%shared/v2%' as guardian_no_voice_path,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    like '%ring_only%' as push_ring_only,
  pg_get_functiondef('public.push_on_attendance()'::regprocedure)
    not like '%shared/v2%' as push_no_voice_path,
  pg_get_functiondef('public.hajira_voice_ensure(uuid)'::regprocedure)
    not like '%hajira_voice_files%' as voice_ensure_off,
  pg_get_functiondef('public.admin_hajira_call_get(uuid)'::regprocedure)
    like '%voice_enabled%' as admin_ring_only;
