-- ============================================================
-- step89: absent হাজিরা যতবার সেভ, ততবার AI কল
-- (HM নির্দেশ ২০২৭-০১-০২: এখন testing পর্যায়, backend-এ
-- দিনে একটা absent AI কল সীমা থাকবে না।)
--
-- আগে (step87/88): dedupe_key ছিল
-- absence:student:date — দিনে একজন শিক্ষার্থীর একটাই
-- absence job। একবার কল answered/no_answer হয়ে গেলে
-- আবার absent সেভ করলেও নতুন কল যেত না, test-এ
-- বারবার যাচাই করা যেত না।
--
-- এখন: প্রতিবার absent সেভে নতুন job
-- (dedupe_key-তে প্রতিবার আলাদা uuid) আর সঙ্গে সঙ্গে
-- ওই job-এর হালকা dispatch (step88-এর dispatch_one)।
-- আগের job answered থাকলেও নতুন কল যাবে।
-- শর্ত আগেরগুলোই: absence_enabled চালু, প্রতিষ্ঠান
-- চালু ও payment_pending নয়, নিজের Gemini key আছে,
-- attendance module চালু, অভিভাবকের নম্বর ঠিক।
-- batch সীমা আগের মতোই: batch ভরা থাকলে বা একই
-- অভিভাবকের কল চললে job queue-তে থাকে, cron/polling
-- ধরবে — কল বাদ যাবে না, একটু পরে যাবে।
-- absent থেকে present/leave হলে queue-তে থাকা সব
-- absence job বাতিল (আগে একটাই থাকত, এখন অনেকগুলো
-- থাকতে পারে)। ringing/connected কল কাটা হয় না।
-- cron/"এখনই পাঠান" backstop: আজ ওই শিক্ষার্থীর
-- কোনো absence job থাকলে নতুন করে বসায় না — সেভের
-- বাইরে বাড়তি কল যাবে না, cron প্রতি ৫ মিনিটে
-- নতুন jobও বানাবে না।
-- হাজিরা সেভ কখনো আটকাবে না: lock_timeout ৩০০ms ও
-- exception log step88-এর মতোই।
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
  if exists (select 1 from public.pathangon_schema_version where version > 89)
  then raise exception 'পুরনো step89 আবার চালানো যাবে না: ডাটাবেসে আরও নতুন step চালানো আছে।';
  end if;
end $$;

-- একজন শিক্ষার্থীর absence job (সেভের মুহূর্তে)।
-- প্রতিবার নতুন job; job-এর id ফেরত দেয় dispatch-এর জন্য।
-- আগের সংস্করণ int ফেরত দিত, তাই drop করে নতুন করে বানানো।
drop function if exists
  public.ai_call_enqueue_absence_student(uuid, uuid);
create function public.ai_call_enqueue_absence_student(
  p_madrasa uuid, p_student uuid)
returns uuid
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_job uuid;
begin
  if not public.ai_call_institution_ok(p_madrasa)
     or not public.ai_call_has_key(p_madrasa)
     or not module_enabled(p_madrasa, 'attendance')
     or not coalesce((select absence_enabled
                        from public.ai_call_settings
                       where madrasa_id = p_madrasa), false) then
    return null;
  end if;
  insert into public.ai_call_jobs (
    madrasa_id, student_id, kind, guardian_mobile, dedupe_key)
  select st.madrasa_id, st.id, 'absence',
         right(normalize_mobile(st.guardian_mobile), 11),
         'absence:' || st.id::text || ':' || v_today::text
           || ':' || gen_random_uuid()::text
    from public.attendance at
    join public.students st
      on st.id = at.student_id and st.is_active
   where at.madrasa_id = p_madrasa
     and at.student_id = p_student
     and at.att_date = v_today and at.status = 'absent'
     and right(normalize_mobile(st.guardian_mobile), 11)
         ~ '^01[0-9]{9}$'
  returning id into v_job;
  return v_job;
end $$;
revoke execute on function
  public.ai_call_enqueue_absence_student(uuid, uuid)
  from public, anon, authenticated;

-- cron/"এখনই পাঠান" backstop: আজ কোনো absence job
-- থাকলে (সেভ থেকে হোক বা আগের) নতুন বসাবে না।
create or replace function public.ai_call_enqueue_absence(
  p_madrasa uuid, p_created_by uuid default null)
returns int
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_count int := 0;
begin
  if not public.ai_call_institution_ok(p_madrasa)
     or not public.ai_call_has_key(p_madrasa)
     or not module_enabled(p_madrasa, 'attendance') then
    return 0;
  end if;
  insert into public.ai_call_jobs (
    madrasa_id, student_id, kind, guardian_mobile,
    dedupe_key, created_by)
  select st.madrasa_id, st.id, 'absence',
         right(normalize_mobile(st.guardian_mobile), 11),
         'absence:' || st.id::text || ':' || v_today::text,
         p_created_by
    from public.attendance at
    join public.students st
      on st.id = at.student_id and st.is_active
   where at.madrasa_id = p_madrasa
     and at.att_date = v_today and at.status = 'absent'
     and right(normalize_mobile(st.guardian_mobile), 11)
         ~ '^01[0-9]{9}$'
     and not exists (
       select 1 from public.ai_call_jobs j
        where j.madrasa_id = st.madrasa_id
          and j.student_id = st.id
          and j.kind = 'absence'
          and j.dedupe_key like
              'absence:' || st.id::text || ':'
              || v_today::text || '%')
  on conflict (dedupe_key) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function
  public.ai_call_enqueue_absence(uuid, uuid)
  from public, anon, authenticated;

-- হাজিরা সেভ -> absent হলে প্রতিবার নতুন AI কল;
-- absent থেকে সরে গেলে queue-র সব absence job বাতিল।
-- কোনো ভুল/তালা-অপেক্ষায় সেভ আটকাবে না (step88)।
create or replace function public.ai_call_on_attendance()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_old_lock_timeout text := current_setting('lock_timeout');
  v_job uuid;
begin
  begin
    perform set_config('lock_timeout', '300ms', true);
    if new.att_date = v_today then
      if new.status = 'absent' then
        v_job := public.ai_call_enqueue_absence_student(
                   new.madrasa_id, new.student_id);
        if v_job is not null then
          perform public.ai_call_dispatch_one(v_job);
        end if;
      else
        update public.ai_call_jobs
           set status = 'cancelled', ended_at = now(),
               ring_expires_at = null, updated_at = now()
         where madrasa_id = new.madrasa_id
           and student_id = new.student_id
           and kind = 'absence' and status = 'queued'
           and dedupe_key like
               'absence:' || new.student_id::text || ':'
               || v_today::text || '%';
      end if;
    end if;
  exception when others then
    begin
      insert into public.hajira_push_errors (student_id, error)
      values (new.student_id, 'ai_call_on_attendance: ' || sqlerrm);
    exception when others then null;
    end;
  end;
  perform set_config('lock_timeout', v_old_lock_timeout, true);
  return new;
end $$;
revoke execute on function public.ai_call_on_attendance()
  from public, anon, authenticated;
drop trigger if exists attendance_ai_call on public.attendance;
create trigger attendance_ai_call
  after insert or update of status on public.attendance
  for each row execute function public.ai_call_on_attendance();

insert into pathangon_schema_version (id, version)
values (1, 89)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 89),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step89_absent_ai_call_every_save' as step,
  (select version from pathangon_schema_version where id = 1) >= 89
    as version_89,
  to_regprocedure(
    'public.ai_call_enqueue_absence_student(uuid,uuid)')
    is not null as enqueue_student_fn,
  pg_get_function_result(
    'public.ai_call_enqueue_absence_student(uuid,uuid)'::regprocedure)
    = 'uuid' as enqueue_returns_job_id,
  pg_get_functiondef(
    'public.ai_call_enqueue_absence_student(uuid,uuid)'::regprocedure)
    like '%gen_random_uuid%' as new_job_every_save,
  pg_get_functiondef(
    'public.ai_call_enqueue_absence_student(uuid,uuid)'::regprocedure)
    not like '%on conflict%' as no_daily_dedupe,
  exists (select 1 from pg_trigger
           where tgname = 'attendance_ai_call'
             and not tgisinternal) as trigger_on,
  pg_get_functiondef('public.ai_call_on_attendance()'::regprocedure)
    like '%ai_call_dispatch_one%' as dispatch_on_save,
  pg_get_functiondef('public.ai_call_on_attendance()'::regprocedure)
    like '%lock_timeout%' as lock_wait_bounded,
  pg_get_functiondef(
    'public.ai_call_enqueue_absence(uuid,uuid)'::regprocedure)
    like '%not exists%' as cron_no_extra_job,
  not has_function_privilege('anon',
    'public.ai_call_enqueue_absence_student(uuid,uuid)', 'execute')
    as anon_blocked;
