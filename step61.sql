-- step61: আটকে থাকা কল মুক্তি।
-- ১) ringing মেয়াদ শেষ -> missed (আগের মতো)।
-- ২) connected কল সর্বোচ্চ ৬০ মিনিট; তার বেশি হলে auto-end।
-- ৩) call_start-এ নিজের আগের active কল auto-end (নিচে)।
create or replace function public.guardian_call_expire() returns void
language plpgsql security definer
set search_path = public, extensions as $$
begin
  with expired as (
    update public.guardian_calls
       set status = 'missed', ended_at = expires_at,
           end_reason = 'ring_timeout'
     where status = 'ringing' and expires_at <= clock_timestamp()
    returning id),
  cleaned as (
    delete from public.guardian_call_signals
     where call_id in (select id from expired)
       and kind in ('offer','answer','ice')
    returning id)
  insert into public.guardian_call_signals
    (call_id, sender, kind, payload)
  select id, 'guardian', 'end',
         jsonb_build_object('status', 'missed',
                            'reason', 'ring_timeout')
    from expired;
  with stale as (
    update public.guardian_calls
       set status = 'ended', ended_at = clock_timestamp(),
           end_reason = 'max_duration'
     where status = 'connected'
       and coalesce(answered_at, created_at)
           <= clock_timestamp() - interval '60 minutes'
    returning id),
  cleaned as (
    delete from public.guardian_call_signals
     where call_id in (select id from stale)
       and kind in ('offer','answer','ice')
    returning id)
  insert into public.guardian_call_signals
    (call_id, sender, kind, payload)
  select id, 'admin', 'end',
         jsonb_build_object('status', 'ended',
                            'reason', 'max_duration')
    from stale;
end $$;
revoke execute on function public.guardian_call_expire()
  from public, anon, authenticated;

create or replace function public.call_start(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  m public.madrasas;
  st public.students;
  c public.guardian_calls;
  v_mobile text;
  v_caller_name text;
  v_inst_name text;
  v_count int;
  v_tenth timestamptz;
  v_last_ended timestamptz;
  v_retry int;
  v_student_id uuid;
  v_given_mobile text;
begin
  perform public.guardian_call_expire();
  a := session_admin(p_token);
  if a.id is null then
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  if a.role = 'super_admin' or a.madrasa_id is null
     or a.role not in ('muhtamim','teacher','accountant') then
    return public.guardian_call_error('unauthorized',
      'এই কাজের অনুমতি আপনার নেই।');
  end if;
  if a.role = 'accountant'
     and not has_duty(a, 'guardian_call') then
    return public.guardian_call_error('duty_required',
      'অভিভাবক কলের দায়িত্ব আপনাকে দেওয়া হয়নি।');
  end if;
  if p is null or jsonb_typeof(p) <> 'object'
     or coalesce(p->>'student_id', '') !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then
    return public.guardian_call_error('student_not_found',
      'শিক্ষার্থী পাওয়া যায়নি।');
  end if;
  v_student_id := (p->>'student_id')::uuid;
  v_given_mobile :=
    nullif(trim(coalesce(p->>'guardian_mobile', '')), '');
  select * into st from public.students
   where id = v_student_id and madrasa_id = a.madrasa_id
     and is_active;
  if st.id is null then
    return public.guardian_call_error('student_not_found',
      'শিক্ষার্থী পাওয়া যায়নি।');
  end if;
  if a.role = 'teacher' and not exists (
       select 1 from public.teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id
          and tc.madrasa_id = a.madrasa_id) then
    return public.guardian_call_error('not_your_class',
      'এই শিক্ষার্থী আপনার ক্লাস/জামাতের নয়।');
  end if;
  select * into m from public.madrasas where id = a.madrasa_id;
  if m.id is null or not m.is_active then
    return public.guardian_call_error('institution_inactive',
      'প্রতিষ্ঠান এখন চালু নেই।');
  end if;
  if coalesce(m.activation_status, 'live') = 'payment_pending' then
    return public.guardian_call_error('payment_pending',
      'পেমেন্ট সম্পন্ন হয়নি। প্রতিষ্ঠান চালু হলেই কল করা যাবে।');
  end if;
  if coalesce(m.activation_status, 'live') <> 'live' then
    return public.guardian_call_error('institution_inactive',
      'প্রতিষ্ঠান এখন চালু নেই।');
  end if;
  v_mobile := right(normalize_mobile(st.guardian_mobile), 11);
  if v_given_mobile is not null
     and right(normalize_mobile(v_given_mobile), 11) <> v_mobile then
    return public.guardian_call_error('guardian_mismatch',
      'অভিভাবকের মোবাইল নম্বর শিক্ষার্থীর তথ্যের সঙ্গে মেলেনি।');
  end if;
  if v_mobile !~ '^01[0-9]{9}$' then
    return public.guardian_call_error('guardian_mobile_invalid',
      'অভিভাবকের মোবাইল নম্বর ঠিক নেই।');
  end if;

  -- একই caller/অভিভাবকের যুগপৎ চেষ্টা সারিবদ্ধ করা
  perform pg_advisory_xact_lock(hashtextextended(
    'guardian_call:caller:' || a.id::text, 0));
  perform pg_advisory_xact_lock(hashtextextended(
    'guardian_call:guardian:' || a.madrasa_id::text
    || ':' || v_mobile, 0));
  perform public.guardian_call_expire();

  -- step61: নিজের আগের আটকে থাকা কল নতুন শুরুর সময় শেষ।
  -- (page/app বন্ধ হলে connected কল server-এ আটকে থাকত।)
  with old_calls as (
    update public.guardian_calls
       set status = 'ended', ended_at = clock_timestamp(),
           end_reason = 'superseded_by_new_call'
     where caller_admin_id = a.id
       and status in ('ringing','connected')
    returning id),
  cleaned as (
    delete from public.guardian_call_signals
     where call_id in (select id from old_calls)
       and kind in ('offer','answer','ice')
    returning id)
  insert into public.guardian_call_signals
    (call_id, sender, kind, payload)
  select id, 'admin', 'end',
         jsonb_build_object('status', 'ended',
                            'reason', 'superseded_by_new_call')
    from old_calls;
  if exists (select 1 from public.guardian_calls gc
              where gc.madrasa_id = a.madrasa_id
                and gc.guardian_mobile = v_mobile
                and gc.status in ('ringing','connected')) then
    return public.guardian_call_error('call_busy',
      'অভিভাবক এখন অন্য কলে আছেন। কিছুক্ষণ পরে চেষ্টা করুন।');
  end if;
  select count(*) into v_count from public.guardian_calls gc
   where gc.caller_admin_id = a.id
     and gc.created_at > clock_timestamp() - interval '1 hour';
  if v_count >= 10 then
    select gc.created_at into v_tenth from public.guardian_calls gc
     where gc.caller_admin_id = a.id
       and gc.created_at > clock_timestamp() - interval '1 hour'
     order by gc.created_at desc offset 9 limit 1;
    v_retry := greatest(1, ceil(extract(epoch from
      (coalesce(v_tenth, clock_timestamp()) + interval '1 hour'
       - clock_timestamp())))::int);
    return jsonb_build_object('ok', false, 'code', 'rate_limited',
      'error', 'এক ঘণ্টায় সর্বোচ্চ ১০টি কল করা যায়। কিছুক্ষণ পরে চেষ্টা করুন।',
      'retry_after_seconds', v_retry);
  end if;
  select max(gc.ended_at) into v_last_ended
    from public.guardian_calls gc
   where gc.madrasa_id = a.madrasa_id
     and gc.guardian_mobile = v_mobile
     and gc.status in ('ended','cancelled','declined','missed')
     and coalesce(gc.end_reason, '') <> 'superseded_by_new_call'
     and gc.ended_at is not null;
  if v_last_ended is not null
     and v_last_ended > clock_timestamp() - interval '60 seconds' then
    v_retry := greatest(1, ceil(extract(epoch from
      (v_last_ended + interval '60 seconds'
       - clock_timestamp())))::int);
    return jsonb_build_object('ok', false, 'code', 'cooldown',
      'error', 'একই অভিভাবককে আবার কল করতে কিছুক্ষণ অপেক্ষা করুন।',
      'retry_after_seconds', v_retry);
  end if;

  v_caller_name := coalesce(nullif(trim(a.display_name), ''), a.username);
  v_inst_name := coalesce(
    (select nullif(trim(s.name), '') from public.institution_settings s
      where s.madrasa_id = m.id), m.name);
  begin
    insert into public.guardian_calls
      (madrasa_id, student_id, caller_admin_id, guardian_mobile,
       caller_name, institution_name, student_name, guardian_name,
       status, created_at, expires_at)
    values
      (a.madrasa_id, st.id, a.id, v_mobile,
       v_caller_name, v_inst_name, st.name,
       coalesce(st.guardian_name, ''), 'ringing',
       clock_timestamp(), clock_timestamp() + interval '45 seconds')
    returning * into c;
  exception when unique_violation then
    return public.guardian_call_error('call_busy',
      'কল চলছে। কিছুক্ষণ পরে চেষ্টা করুন।');
  end;

  -- push ব্যর্থ হলেও কল থাকবে; অভিভাবক polling-এ পাবেন
  begin
    perform public.push_enqueue(
      a.madrasa_id, 'guardian_call', 'guardian_call:' || c.id::text,
      'অভিভাবক কল',
      v_caller_name || ' (' || v_inst_name || ') কল করছেন — '
        || st.name,
      jsonb_build_object(
        'type', 'call', 'related_id', c.id, 'call_id', c.id,
        'caller_name', v_caller_name,
        'institution_name', v_inst_name,
        'student_id', st.id, 'student_name', st.name,
        'expires_at', c.expires_at),
      jsonb_build_object('kind', 'guardian_student',
                         'student_id', st.id));
  exception when others then
    null;
  end;

  return jsonb_build_object(
    'ok', true, 'call_id', c.id, 'status', c.status,
    'expires_at', c.expires_at, 'ring_seconds', 45,
    'student_id', st.id, 'student_name', st.name,
    'guardian_name', coalesce(st.guardian_name, ''),
    'caller_name', v_caller_name, 'institution_name', v_inst_name);
end $$;

revoke execute on function public.call_start(uuid, jsonb) from public;
grant execute on function public.call_start(uuid, jsonb)
  to anon, authenticated;

select 'step61_stuck_call_release' as step,
  pg_get_functiondef('public.call_start(uuid,jsonb)'::regprocedure)
    like '%superseded_by_new_call%' as own_old_call_auto_end,
  pg_get_functiondef('public.guardian_call_expire()'::regprocedure)
    like '%max_duration%' as connected_max_60min,
  pg_get_functiondef('public.guardian_call_expire()'::regprocedure)
    like '%ring_timeout%' as ringing_expiry_kept;
