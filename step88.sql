-- ============================================================
-- step88: হাজিরা সেভ যেন AI কলের কাজে আটকে না থাকে
-- (HM খবর ২০২৭-০১-০২ সকাল: হাজিরাই নিচ্ছে না।
-- step87-এর পর সন্দেহ।)
--
-- step87-এর trigger-এ exception দিয়ে সেভ আটকানোর পথ
-- ছিল না (পুরো body exception-এ মোড়া)। কিন্তু absent
-- সেভে একই transaction-এর ভেতরে পুরো
-- ai_call_dispatch() চলত: মেয়াদ-শেষ sweep + queue-র
-- ২০০টা job পর্যন্ত scan, প্রতি job-এ settings/active/
-- অভিভাবক query, job row update, push insert। ক্লাসের
-- হাজিরা এক transaction-এ সারি ধরে সেভ হয়, তাই প্রতি
-- absent সারিতে এই ভারী dispatch আবার চলত। অন্য
-- transaction (cron, অভিভাবক polling, আরেক শিক্ষকের
-- সেভ) job row তালা ধরে রাখলে সেভ অপেক্ষায় থাকত;
-- statement timeout-এ কাটলে সেই cancel exception
-- handler ধরে না — পুরো হাজিরা সেভ rollback।
--
-- এখন: সেভের ভেতরে শুধু ওই একজন শিক্ষার্থীর job-এর
-- হালকা dispatch (ai_call_dispatch_one) — queue scan
-- নেই, sweep নেই। পুরো dispatch আগের মতোই cron
-- (৫ মিনিট) ও অভিভাবক polling-এ চলবে backstop হিসেবে।
-- সঙ্গে trigger-এর কাজে lock_timeout ৩০০ms: কোনো তালায়
-- তার বেশি অপেক্ষা হলে AI অংশ বাদ দিয়ে সেভ এগিয়ে
-- যাবে (job queue-তে থাকবে, cron ধরবে)। আগের
-- lock_timeout সেভের বাকি অংশের জন্য ফিরিয়ে দেওয়া হয়।
-- absent হলেই সঙ্গে সঙ্গে রিং আগের মতোই থাকল।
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
  if exists (select 1 from public.pathangon_schema_version where version > 88)
  then raise exception 'পুরনো step88 আবার চালানো যাবে না: ডাটাবেসে আরও নতুন step চালানো আছে।';
  end if;
end $$;

-- শুধু একটা job রিং করানো (সেভের ভেতরে হালকা পথ)।
-- batch ভরা থাকলে বা একই অভিভাবকের কল চললে job
-- queue-তেই থাকে; cron/polling-এর পুরো dispatch ধরবে।
create or replace function public.ai_call_dispatch_one(
  p_job uuid) returns int
language plpgsql security definer
set search_path = public, extensions as $$
declare
  j public.ai_call_jobs;
  v_batch int;
begin
  select * into j from public.ai_call_jobs
   where id = p_job and status = 'queued'
     and next_attempt_at <= now();
  if j.id is null then return 0; end if;
  if not public.ai_call_institution_ok(j.madrasa_id)
     or not public.ai_call_has_key(j.madrasa_id) then
    return 0;
  end if;
  select coalesce(s.batch_size, 3) into v_batch
    from public.ai_call_settings s
   where s.madrasa_id = j.madrasa_id;
  v_batch := coalesce(v_batch, 3);
  if (select count(*) from public.ai_call_jobs
       where madrasa_id = j.madrasa_id
         and status in ('ringing', 'connected')) >= v_batch then
    return 0;
  end if;
  if exists (select 1 from public.ai_call_jobs
              where madrasa_id = j.madrasa_id
                and guardian_mobile = j.guardian_mobile
                and status in ('ringing', 'connected')
                and id <> j.id) then
    return 0;
  end if;
  update public.ai_call_jobs
     set status = 'ringing',
         attempts = attempts + 1,
         ring_expires_at = now() + interval '60 seconds',
         updated_at = now()
   where id = j.id and status = 'queued';
  if not found then return 0; end if;
  perform public.push_enqueue(
    j.madrasa_id,
    'ai_call',
    'ai_call:' || j.id::text || ':' || (j.attempts + 1)::text,
    'প্রতিষ্ঠান থেকে কল',
    'সহকারী কথা বলতে চাইছেন। অ্যাপ খুলে কল ধরুন।',
    jsonb_build_object(
      'type', 'ai_call',
      'related_id', j.id,
      'kind', j.kind),
    jsonb_build_object(
      'kind', 'guardian_student',
      'student_id', j.student_id));
  return 1;
end $$;
revoke execute on function public.ai_call_dispatch_one(uuid)
  from public, anon, authenticated;

-- হাজিরা সেভ -> absent হলে সঙ্গে সঙ্গে ওই job-এর রিং;
-- absent থেকে সরে গেলে queue-র job বাতিল।
-- কোনো ভুল/তালা-অপেক্ষায় সেভ আটকাবে না।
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
        if public.ai_call_enqueue_absence_student(
             new.madrasa_id, new.student_id) > 0 then
          select id into v_job from public.ai_call_jobs
           where dedupe_key = 'absence:' || new.student_id::text
                              || ':' || v_today::text;
          if v_job is not null then
            perform public.ai_call_dispatch_one(v_job);
          end if;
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
values (1, 88)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 88),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step88_attendance_save_unblocked' as step,
  (select version from pathangon_schema_version where id = 1) >= 88
    as version_88,
  to_regprocedure('public.ai_call_dispatch_one(uuid)')
    is not null as dispatch_one_fn,
  exists (select 1 from pg_trigger
           where tgname = 'attendance_ai_call'
             and not tgisinternal) as trigger_on,
  pg_get_functiondef('public.ai_call_on_attendance()'::regprocedure)
    like '%ai_call_dispatch_one%' as light_dispatch_on_save,
  pg_get_functiondef('public.ai_call_on_attendance()'::regprocedure)
    not like '%perform public.ai_call_dispatch(%'
    as no_full_dispatch_on_save,
  pg_get_functiondef('public.ai_call_on_attendance()'::regprocedure)
    like '%lock_timeout%' as lock_wait_bounded,
  not has_function_privilege('anon',
    'public.ai_call_dispatch_one(uuid)', 'execute')
    as anon_blocked;
