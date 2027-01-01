-- ============================================================
-- step87: অনুপস্থিত হাজিরা সেভ হলেই সঙ্গে সঙ্গে AI কল
-- (HM নির্দেশ ২০২৭-০১-০১ রাত: absent হলেই AI কল যাক।
-- আগে absent সেভে AI job তৈরি হতো না — শুধু নির্ধারিত
-- সময়ে cron (absence_enabled + absence_time পেরোলে) বা
-- admin "এখনই পাঠান" চাপলে job বসত। তাই সেভের পরপরই
-- কল/খবর কিছুই আসত না।)
--
-- এখন: আজকের হাজিরা absent সেভ হলেই, প্রতিষ্ঠানের
-- absence_enabled চালু থাকলে সঙ্গে সঙ্গে ওই একজন
-- শিক্ষার্থীর AI job বসে ও dispatch হয় (batch সীমা
-- আগের মতোই)। শর্ত আগেরগুলোই: প্রতিষ্ঠান চালু ও
-- payment_pending নয়, নিজের Gemini key আছে, attendance
-- module চালু, অভিভাবকের নম্বর ঠিক আছে।
-- absence_time আর অপেক্ষা করায় না; সময়/cron ও
-- "এখনই পাঠান" পথ আগের মতোই backstop থাকল
-- (setting পরে চালু করলে বা সেভের সময় key না থাকলে)।
--
-- দিনে একজন শিক্ষার্থীর একটাই absence job
-- (dedupe_key absence:student:date) — বারবার absent
-- সেভে বারবার AI কল যাবে না, খরচ/বিরক্তি ঠেকাতে।
-- absent থেকে present/leave হলে queue-তে থাকা job
-- বাতিল হয়; আবার absent হলে বাতিল job-ই ফিরে চালু হয়।
-- হাজিরা সেভ কখনো আটকাবে না: ভুল হলে log রেখে ছাড়।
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
  if exists (select 1 from public.pathangon_schema_version where version > 87)
  then raise exception 'পুরনো step87 আবার চালানো যাবে না: ডাটাবেসে আরও নতুন step চালানো আছে।';
  end if;
end $$;

-- একজন শিক্ষার্থীর absence job (সেভের মুহূর্তে)।
create or replace function public.ai_call_enqueue_absence_student(
  p_madrasa uuid, p_student uuid)
returns int
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_count int := 0;
begin
  if not public.ai_call_institution_ok(p_madrasa)
     or not public.ai_call_has_key(p_madrasa)
     or not module_enabled(p_madrasa, 'attendance')
     or not coalesce((select absence_enabled
                        from public.ai_call_settings
                       where madrasa_id = p_madrasa), false) then
    return 0;
  end if;
  insert into public.ai_call_jobs (
    madrasa_id, student_id, kind, guardian_mobile, dedupe_key)
  select st.madrasa_id, st.id, 'absence',
         right(normalize_mobile(st.guardian_mobile), 11),
         'absence:' || st.id::text || ':' || v_today::text
    from public.attendance at
    join public.students st
      on st.id = at.student_id and st.is_active
   where at.madrasa_id = p_madrasa
     and at.student_id = p_student
     and at.att_date = v_today and at.status = 'absent'
     and right(normalize_mobile(st.guardian_mobile), 11)
         ~ '^01[0-9]{9}$'
  on conflict (dedupe_key) do update
    set status = 'queued',
        next_attempt_at = now(),
        ring_expires_at = null,
        ended_at = null,
        last_error = '',
        updated_at = now()
    where public.ai_call_jobs.status = 'cancelled';
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function
  public.ai_call_enqueue_absence_student(uuid, uuid)
  from public, anon, authenticated;

-- হাজিরা সেভ -> absent হলে সঙ্গে সঙ্গে AI কল;
-- absent থেকে সরে গেলে queue-র job বাতিল।
create or replace function public.ai_call_on_attendance()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
begin
  begin
    if new.att_date <> v_today then return new; end if;
    if new.status = 'absent' then
      if public.ai_call_enqueue_absence_student(
           new.madrasa_id, new.student_id) > 0 then
        perform public.ai_call_dispatch(new.madrasa_id);
      end if;
    else
      update public.ai_call_jobs
         set status = 'cancelled', ended_at = now(),
             ring_expires_at = null, updated_at = now()
       where madrasa_id = new.madrasa_id
         and student_id = new.student_id
         and kind = 'absence' and status = 'queued'
         and dedupe_key = 'absence:' || new.student_id::text
                          || ':' || v_today::text;
    end if;
  exception when others then
    begin
      insert into public.hajira_push_errors (student_id, error)
      values (new.student_id, 'ai_call_on_attendance: ' || sqlerrm);
    exception when others then null;
    end;
  end;
  return new;
end $$;
revoke execute on function public.ai_call_on_attendance()
  from public, anon, authenticated;
drop trigger if exists attendance_ai_call on public.attendance;
create trigger attendance_ai_call
  after insert or update of status on public.attendance
  for each row execute function public.ai_call_on_attendance();

insert into pathangon_schema_version (id, version)
values (1, 87)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 87),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step87_absent_ai_call_immediate' as step,
  (select version from pathangon_schema_version where id = 1) >= 87
    as version_87,
  to_regprocedure(
    'public.ai_call_enqueue_absence_student(uuid,uuid)')
    is not null as enqueue_student_fn,
  exists (select 1 from pg_trigger
           where tgname = 'attendance_ai_call'
             and not tgisinternal) as trigger_on,
  pg_get_functiondef(
    'public.ai_call_enqueue_absence_student(uuid,uuid)'::regprocedure)
    like '%absence_enabled%' as setting_checked,
  pg_get_functiondef('public.ai_call_on_attendance()'::regprocedure)
    like '%ai_call_dispatch%' as dispatch_on_save,
  not has_function_privilege('anon',
    'public.ai_call_enqueue_absence_student(uuid,uuid)', 'execute')
    as anon_blocked;
