-- ============================================================
-- step79: প্রতিষ্ঠানের নিজের Gemini API key + অভিভাবক AI কল
-- (রাসেল ভাইয়ের নির্দেশ ২০২৭-০১-০১)
--  ১) প্রতি প্রতিষ্ঠানের নিজের Gemini key: এনক্রিপ্ট করা রূপে
--     institution_ai_keys টেবিলে (শুধু service_role; anon/
--     authenticated-এর কোনো access নেই)। Key বসানো/বদলানো/
--     মোছা shop সার্ভার (api/institution-ai-key.js) দিয়ে হয় —
--     সেখানে মুহতামিম token যাচাই + Gemini দিয়ে key পরীক্ষা +
--     AES-256-GCM এনক্রিপশন হয়। এই SQL শুধু টেবিল বানায়;
--     key কখনো RPC দিয়ে ফেরত যায় না, শুধু আছে/নেই অবস্থা।
--  ২) অনুপস্থিত শিক্ষার্থীর অভিভাবককে AI ভয়েস কল (অ্যাপ/ওয়েব
--     ইন্টারনেট কল, SIM কল নয়): কারণ জেনে admin রিপোর্টে।
--  ৩) মাসিক বেতন না-দেওয়া অভিভাবককে AI ভয়েস কল: কোন মাস
--     দেওয়া, কোন মাস বাকি — শুধু ওই বাচ্চার হিসাব।
--  ৪) Admin control: দুই কলেরই on/off, সময় (অনুপস্থিতির
--     সময়; বেতনের তারিখ+সময়), retry (সীমিত), এখনই পাঠান,
--     রিপোর্ট তালিকা। কল queue-তে ছোট batch-এ যায়, একসঙ্গে
--     সব নয় (মিনিটের token সীমা মানতে)।
--  ৫) payment_pending / বন্ধ প্রতিষ্ঠানে কল যাবে না; key না
--     থাকলে কল বসবে না, সৎ বাংলা বার্তা আসবে। PathAngon-এর
--     shared key দিয়ে প্রতিষ্ঠানের সহকারী/কল চলবে না।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।
-- ============================================================

-- ---------- version guard ----------
create table if not exists pathangon_schema_version (
  id int primary key check (id = 1),
  version int not null,
  updated_at timestamptz not null default now()
);
alter table pathangon_schema_version enable row level security;
revoke all on pathangon_schema_version
  from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pathangon_schema_version
              where version > 79) then
    raise exception 'এই ডাটাবেসে আরও নতুন step চালানো আছে। পুরনো step79 আবার চালানো যাবে না।';
  end if;
end $$;

-- ---------- ১) প্রতিষ্ঠানের নিজের Gemini key (এনক্রিপ্ট করা) ----------
create table if not exists public.institution_ai_keys (
  madrasa_id uuid primary key
    references public.madrasas(id) on delete cascade,
  key_enc text not null,
  last_check_ok boolean,
  last_check_at timestamptz,
  last_check_note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.admin_users(id)
    on delete set null
);
alter table public.institution_ai_keys enable row level security;
revoke all on table public.institution_ai_keys
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.institution_ai_keys to service_role;

-- ---------- ২) AI কলের সেটিংস (প্রতিষ্ঠানপ্রতি এক সারি) ----------
create table if not exists public.ai_call_settings (
  madrasa_id uuid primary key
    references public.madrasas(id) on delete cascade,
  absence_enabled boolean not null default false,
  absence_time time not null default '10:00',
  fee_enabled boolean not null default false,
  fee_day int not null default 5
    check (fee_day between 1 and 28),
  fee_time time not null default '17:00',
  max_retries int not null default 2
    check (max_retries between 0 and 3),
  retry_gap_minutes int not null default 60
    check (retry_gap_minutes between 15 and 720),
  batch_size int not null default 3
    check (batch_size between 1 and 5),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.admin_users(id)
    on delete set null
);
alter table public.ai_call_settings enable row level security;
revoke all on table public.ai_call_settings
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.ai_call_settings to service_role;

-- ---------- ৩) AI কলের queue / রিপোর্ট ----------
create table if not exists public.ai_call_jobs (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null
    references public.madrasas(id) on delete cascade,
  student_id uuid not null
    references public.students(id) on delete cascade,
  kind text not null check (kind in ('absence', 'fee')),
  guardian_mobile text not null
    check (guardian_mobile ~ '^01[0-9]{9}$'),
  status text not null default 'queued' check (status in
    ('queued', 'ringing', 'connected', 'answered',
     'no_answer', 'declined', 'failed', 'cancelled')),
  dedupe_key text not null unique,
  scheduled_at timestamptz not null default now(),
  next_attempt_at timestamptz not null default now(),
  attempts int not null default 0,
  ring_expires_at timestamptz,
  answered_at timestamptz,
  ended_at timestamptz,
  reason_text text not null default '',
  feedback_text text not null default '',
  -- অনুপস্থিতির কল: ছুটি কয়দিন, প্রতিষ্ঠানকে জানানো হয়েছিল কিনা
  leave_days int check (leave_days is null
    or leave_days between 0 and 365),
  institution_informed boolean,
  last_error text not null default '',
  created_by uuid references public.admin_users(id)
    on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists ai_call_jobs_due_idx
  on public.ai_call_jobs (status, next_attempt_at)
  where status = 'queued';
create index if not exists ai_call_jobs_madrasa_idx
  on public.ai_call_jobs (madrasa_id, created_at desc);
create index if not exists ai_call_jobs_guardian_idx
  on public.ai_call_jobs (madrasa_id, guardian_mobile, status);
create index if not exists ai_call_jobs_ringing_idx
  on public.ai_call_jobs (ring_expires_at)
  where status in ('ringing', 'connected');
alter table public.ai_call_jobs enable row level security;
revoke all on table public.ai_call_jobs
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.ai_call_jobs to service_role;

-- ---------- ভেতরের সাহায্যকারী ----------
-- প্রতিষ্ঠান চালু ও payment_pending নয় তো?
create or replace function public.ai_call_institution_ok(
  p_madrasa uuid) returns boolean
language sql stable security definer
set search_path = public, extensions as $$
  select exists (
    select 1 from public.madrasas m
     where m.id = p_madrasa and m.is_active
       and coalesce(m.activation_status, 'live')
           <> 'payment_pending')
$$;
revoke execute on function public.ai_call_institution_ok(uuid)
  from public, anon, authenticated;

create or replace function public.ai_call_has_key(p_madrasa uuid)
returns boolean
language sql stable security definer
set search_path = public, extensions as $$
  select exists (select 1 from public.institution_ai_keys
                  where madrasa_id = p_madrasa)
$$;
revoke execute on function public.ai_call_has_key(uuid)
  from public, anon, authenticated;

-- মুহতামিম যাচাই + প্রতিষ্ঠান চালু যাচাই (admin RPC-গুলোর জন্য)
create or replace function public.ai_call_require_muhtamim(
  p_token uuid) returns public.admin_users
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a public.admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  return a;
end $$;
revoke execute on function public.ai_call_require_muhtamim(uuid)
  from public, anon, authenticated;

-- ---------- ৪) Admin: অবস্থা + সেটিংস + রিপোর্ট ----------
-- Key-র কোনো অংশ ফেরত যায় না — শুধু আছে/নেই ও শেষ পরীক্ষা।
create or replace function public.admin_ai_call_status(
  p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  k public.institution_ai_keys;
  s public.ai_call_settings;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
begin
  a := public.ai_call_require_muhtamim(p_token);
  select * into k from public.institution_ai_keys
   where madrasa_id = a.madrasa_id;
  select * into s from public.ai_call_settings
   where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'ok', true,
    'key_set', k.madrasa_id is not null,
    'key_last_check_ok', k.last_check_ok,
    'key_last_check_at', k.last_check_at,
    'key_last_check_note', coalesce(k.last_check_note, ''),
    'settings', jsonb_build_object(
      'absence_enabled', coalesce(s.absence_enabled, false),
      'absence_time',
        to_char(coalesce(s.absence_time, '10:00'::time), 'HH24:MI'),
      'fee_enabled', coalesce(s.fee_enabled, false),
      'fee_day', coalesce(s.fee_day, 5),
      'fee_time',
        to_char(coalesce(s.fee_time, '17:00'::time), 'HH24:MI'),
      'max_retries', coalesce(s.max_retries, 2),
      'retry_gap_minutes', coalesce(s.retry_gap_minutes, 60),
      'batch_size', coalesce(s.batch_size, 3)),
    'today', jsonb_build_object(
      'absence_absent', (
        select count(*) from public.attendance at
         where at.madrasa_id = a.madrasa_id
           and at.att_date = v_today and at.status = 'absent'),
      'queued', (
        select count(*) from public.ai_call_jobs j
         where j.madrasa_id = a.madrasa_id
           and j.status in ('queued', 'ringing', 'connected'))),
    'report', coalesce((
      select jsonb_agg(row_to_json(r)::jsonb order by r.created_at desc)
        from (
          select j.id, j.kind, j.status, j.attempts,
                 j.scheduled_at, j.next_attempt_at,
                 j.answered_at, j.ended_at, j.created_at,
                 j.reason_text, j.feedback_text, j.last_error,
                 j.leave_days, j.institution_informed,
                 st.name as student_name,
                 coalesce(c.name, '') as class_name,
                 st.guardian_name
            from public.ai_call_jobs j
            join public.students st on st.id = j.student_id
            left join public.classes c on c.id = st.class_id
           where j.madrasa_id = a.madrasa_id
           order by j.created_at desc
           limit 100) r), '[]'::jsonb),
    'inbound', coalesce((
      select jsonb_agg(row_to_json(r2)::jsonb
               order by r2.started_at desc)
        from (
          select id, guardian_mobile, feedback_text,
                 started_at, ended_at
            from public.assistant_inbound_calls
           where madrasa_id = a.madrasa_id
             and feedback_text <> ''
           order by started_at desc limit 20) r2),
      '[]'::jsonb));
end $$;
revoke execute on function public.admin_ai_call_status(uuid)
  from public;
grant execute on function public.admin_ai_call_status(uuid)
  to anon, authenticated;

create or replace function public.admin_ai_call_settings_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  v_absence_time time;
  v_fee_time time;
  v_fee_day int;
  v_retries int;
  v_gap int;
  v_batch int;
begin
  a := public.ai_call_require_muhtamim(p_token);
  begin
    v_absence_time := coalesce(nullif(p->>'absence_time', ''),
      '10:00')::time;
    v_fee_time := coalesce(nullif(p->>'fee_time', ''), '17:00')::time;
  exception when others then
    raise exception 'সময় ঠিকমতো দিন (যেমন সকাল ১০টা = 10:00)।';
  end;
  v_fee_day := coalesce(nullif(p->>'fee_day', '')::int, 5);
  v_retries := coalesce(nullif(p->>'max_retries', '')::int, 2);
  v_gap := coalesce(nullif(p->>'retry_gap_minutes', '')::int, 60);
  v_batch := coalesce(nullif(p->>'batch_size', '')::int, 3);
  if v_fee_day < 1 or v_fee_day > 28 then
    raise exception 'বেতন মনে করানোর তারিখ ১ থেকে ২৮-এর মধ্যে দিন।';
  end if;
  if v_retries < 0 or v_retries > 3 then
    raise exception 'আবার চেষ্টা সর্বোচ্চ ৩ বার রাখা যাবে।';
  end if;
  if v_gap < 15 or v_gap > 720 then
    raise exception 'আবার চেষ্টার ব্যবধান ১৫ মিনিট থেকে ১২ ঘণ্টার মধ্যে রাখুন।';
  end if;
  if v_batch < 1 or v_batch > 5 then
    raise exception 'একসঙ্গে সর্বোচ্চ ৫টা কল রাখা যাবে।';
  end if;
  insert into public.ai_call_settings (
    madrasa_id, absence_enabled, absence_time, fee_enabled,
    fee_day, fee_time, max_retries, retry_gap_minutes,
    batch_size, updated_by)
  values (
    a.madrasa_id,
    coalesce((p->>'absence_enabled')::boolean, false),
    v_absence_time,
    coalesce((p->>'fee_enabled')::boolean, false),
    v_fee_day, v_fee_time, v_retries, v_gap, v_batch, a.id)
  on conflict (madrasa_id) do update set
    absence_enabled = excluded.absence_enabled,
    absence_time = excluded.absence_time,
    fee_enabled = excluded.fee_enabled,
    fee_day = excluded.fee_day,
    fee_time = excluded.fee_time,
    max_retries = excluded.max_retries,
    retry_gap_minutes = excluded.retry_gap_minutes,
    batch_size = excluded.batch_size,
    updated_at = now(),
    updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true,
    'message_bn', 'সেটিংস সংরক্ষণ হয়েছে।');
end $$;
revoke execute on function
  public.admin_ai_call_settings_save(uuid, jsonb) from public;
grant execute on function
  public.admin_ai_call_settings_save(uuid, jsonb)
  to anon, authenticated;

-- ---------- ৫) কল queue-তে বসানো ----------
-- অনুপস্থিত: আজকের absent শিক্ষার্থী (একদিনে একবারই)।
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
  on conflict (dedupe_key) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function
  public.ai_call_enqueue_absence(uuid, uuid)
  from public, anon, authenticated;

-- বেতন: মাসিক বেতনের বকেয়া আছে এমন শিক্ষার্থী (মাসে একবার;
-- পুরো পরিশোধ হলে কল বসবে না)।
create or replace function public.ai_call_enqueue_fee(
  p_madrasa uuid, p_created_by uuid default null)
returns int
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_month date := date_trunc('month',
    (now() at time zone 'Asia/Dhaka')::date)::date;
  v_count int := 0;
  st public.students;
  v_due numeric;
begin
  if not public.ai_call_institution_ok(p_madrasa)
     or not public.ai_call_has_key(p_madrasa)
     or not module_enabled(p_madrasa, 'fees') then
    return 0;
  end if;
  perform monthly_fee_ensure(p_madrasa);
  for st in
    select * from public.students
     where madrasa_id = p_madrasa and is_active
       and right(normalize_mobile(guardian_mobile), 11)
           ~ '^01[0-9]{9}$'
  loop
    select coalesce(sum(
             (e->>'due_amount')::numeric), 0) into v_due
      from jsonb_array_elements(
        student_monthly_fee_breakdown(st)->'monthly_fees') e;
    if coalesce(v_due, 0) > 0 then
      insert into public.ai_call_jobs (
        madrasa_id, student_id, kind, guardian_mobile,
        dedupe_key, created_by)
      values (
        st.madrasa_id, st.id, 'fee',
        right(normalize_mobile(st.guardian_mobile), 11),
        'fee:' || st.id::text || ':'
          || to_char(v_month, 'YYYY-MM'),
        p_created_by)
      on conflict (dedupe_key) do nothing;
      if found then v_count := v_count + 1; end if;
    end if;
  end loop;
  return v_count;
end $$;
revoke execute on function
  public.ai_call_enqueue_fee(uuid, uuid)
  from public, anon, authenticated;

-- Admin: এখনই পাঠান (অনুপস্থিত / বেতন)
create or replace function public.admin_ai_call_send_now(
  p_token uuid, p_kind text) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  v_count int;
begin
  a := public.ai_call_require_muhtamim(p_token);
  if p_kind not in ('absence', 'fee') then
    raise exception 'কলের ধরন ঠিক আসেনি।';
  end if;
  if not public.ai_call_institution_ok(a.madrasa_id) then
    raise exception 'প্রতিষ্ঠান চালু না থাকলে বা পেমেন্ট বাকি থাকলে কল যাবে না।';
  end if;
  if not public.ai_call_has_key(a.madrasa_id) then
    raise exception 'আগে এই পেজ থেকে প্রতিষ্ঠানের নিজের Gemini API key বসান। key ছাড়া সহকারী ও কল চলবে না।';
  end if;
  if p_kind = 'absence' then
    v_count := public.ai_call_enqueue_absence(a.madrasa_id, a.id);
  else
    v_count := public.ai_call_enqueue_fee(a.madrasa_id, a.id);
  end if;
  -- queue-তে বসা কলগুলো এখনই বাজানোর চেষ্টা (batch মেনে)
  perform public.ai_call_dispatch(a.madrasa_id);
  return jsonb_build_object('ok', true, 'queued', v_count,
    'message_bn', case
      when v_count > 0 then
        'কল queue-তে বসেছে। অল্প অল্প করে অভিভাবকদের অ্যাপে/ওয়েবসাইটে রিং যাবে।'
      else
        'নতুন কল বসেনি — হয় আজকের/এই মাসের কল আগেই বসেছে, নয়তো কেউ বাকি নেই।'
      end);
end $$;
revoke execute on function
  public.admin_ai_call_send_now(uuid, text) from public;
grant execute on function
  public.admin_ai_call_send_now(uuid, text)
  to anon, authenticated;

-- Admin: queue-র কল বাতিল
create or replace function public.admin_ai_call_cancel(
  p_token uuid, p_job_id uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  v_n int;
begin
  a := public.ai_call_require_muhtamim(p_token);
  update public.ai_call_jobs
     set status = 'cancelled', ended_at = now(),
         updated_at = now()
   where id = p_job_id and madrasa_id = a.madrasa_id
     and status = 'queued';
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', v_n > 0);
end $$;
revoke execute on function
  public.admin_ai_call_cancel(uuid, uuid) from public;
grant execute on function
  public.admin_ai_call_cancel(uuid, uuid) to anon, authenticated;

-- ---------- ৬) Dispatch: ছোট batch-এ রিং ----------
-- মেয়াদ পেরোনো ringing/connected শেষ করে retry বসায়;
-- তারপর প্রতিষ্ঠানপ্রতি batch_size পর্যন্ত নতুন রিং।
-- Push: guardian_student audience (অ্যাপে রিং); ওয়েবসাইটে
-- অভিভাবক প্যানেল poll করে একই কল ধরতে পারবে।
create or replace function public.ai_call_dispatch(
  p_madrasa uuid default null) returns int
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_rung int := 0;
  r record;
  v_batch int;
  v_active int;
  v_gap int;
  v_retries int;
begin
  -- মেয়াদ শেষ: ringing ৬০ সেকেন্ড, connected সর্বোচ্চ ১০ মিনিট
  update public.ai_call_jobs j
     set status = case
           when j.status = 'connected' then 'answered'
           when j.attempts > coalesce(s.max_retries, 2)
             then 'no_answer' else 'queued' end,
         next_attempt_at = now() + make_interval(
           mins => coalesce(s.retry_gap_minutes, 60)),
         ring_expires_at = null,
         ended_at = case
           when j.status = 'connected'
             or j.attempts > coalesce(s.max_retries, 2)
             then now() else j.ended_at end,
         last_error = case when j.status = 'connected'
           then j.last_error else 'no_answer_timeout' end,
         updated_at = now()
    from public.ai_call_settings s
   where s.madrasa_id = j.madrasa_id
     and j.status in ('ringing', 'connected')
     and j.ring_expires_at is not null
     and j.ring_expires_at <= now()
     and (p_madrasa is null or j.madrasa_id = p_madrasa);
  -- সেটিংস সারি না থাকা প্রতিষ্ঠানের মেয়াদ-শেষ কল
  update public.ai_call_jobs j
     set status = case
           when j.status = 'connected' then 'answered'
           when j.attempts > 2 then 'no_answer'
           else 'queued' end,
         next_attempt_at = now() + interval '60 minutes',
         ring_expires_at = null,
         ended_at = case
           when j.status = 'connected' or j.attempts > 2
             then now() else j.ended_at end,
         last_error = case when j.status = 'connected'
           then j.last_error else 'no_answer_timeout' end,
         updated_at = now()
   where j.status in ('ringing', 'connected')
     and j.ring_expires_at is not null
     and j.ring_expires_at <= now()
     and (p_madrasa is null or j.madrasa_id = p_madrasa)
     and not exists (select 1 from public.ai_call_settings s
                      where s.madrasa_id = j.madrasa_id);

  for r in
    select j.*
      from public.ai_call_jobs j
     where j.status = 'queued'
       and j.next_attempt_at <= now()
       and (p_madrasa is null or j.madrasa_id = p_madrasa)
       and public.ai_call_institution_ok(j.madrasa_id)
       and public.ai_call_has_key(j.madrasa_id)
     order by j.next_attempt_at, j.created_at
     limit 200
  loop
    select coalesce(s.batch_size, 3),
           coalesce(s.retry_gap_minutes, 60),
           coalesce(s.max_retries, 2)
      into v_batch, v_gap, v_retries
      from public.ai_call_settings s
     where s.madrasa_id = r.madrasa_id;
    v_batch := coalesce(v_batch, 3);
    select count(*) into v_active
      from public.ai_call_jobs
     where madrasa_id = r.madrasa_id
       and status in ('ringing', 'connected');
    if v_active >= v_batch then
      continue;
    end if;
    -- একই অভিভাবকের একটাই চলতি AI কল
    if exists (select 1 from public.ai_call_jobs
                where madrasa_id = r.madrasa_id
                  and guardian_mobile = r.guardian_mobile
                  and status in ('ringing', 'connected')
                  and id <> r.id) then
      continue;
    end if;
    update public.ai_call_jobs
       set status = 'ringing',
           attempts = attempts + 1,
           ring_expires_at = now() + interval '60 seconds',
           updated_at = now()
     where id = r.id and status = 'queued';
    if not found then continue; end if;
    perform public.push_enqueue(
      r.madrasa_id,
      'ai_call',
      'ai_call:' || r.id::text || ':' || (r.attempts + 1)::text,
      'প্রতিষ্ঠান থেকে কল',
      'সহকারী কথা বলতে চাইছেন। অ্যাপ খুলে কল ধরুন।',
      jsonb_build_object(
        'type', 'ai_call',
        'related_id', r.id,
        'kind', r.kind),
      jsonb_build_object(
        'kind', 'guardian_student',
        'student_id', r.student_id));
    v_rung := v_rung + 1;
  end loop;
  return v_rung;
end $$;
revoke execute on function public.ai_call_dispatch(uuid)
  from public, anon, authenticated;
grant execute on function public.ai_call_dispatch(uuid)
  to service_role;

-- ---------- ৭) সময়মতো enqueue (cron প্রতি ৫ মিনিট) ----------
create or replace function public.ai_call_schedule_tick()
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_now timestamp := now() at time zone 'Asia/Dhaka';
  s record;
  v_abs int := 0;
  v_fee int := 0;
  v_rung int := 0;
begin
  for s in
    select * from public.ai_call_settings
     where absence_enabled or fee_enabled
  loop
    if s.absence_enabled
       and v_now::time >= s.absence_time then
      v_abs := v_abs
        + public.ai_call_enqueue_absence(s.madrasa_id, null);
    end if;
    if s.fee_enabled
       and extract(day from v_now)::int = s.fee_day
       and v_now::time >= s.fee_time then
      v_fee := v_fee
        + public.ai_call_enqueue_fee(s.madrasa_id, null);
    end if;
  end loop;
  v_rung := public.ai_call_dispatch(null);
  return jsonb_build_object('ok', true,
    'absence_queued', v_abs, 'fee_queued', v_fee,
    'ringing', v_rung);
end $$;
revoke execute on function public.ai_call_schedule_tick()
  from public, anon, authenticated;
grant execute on function public.ai_call_schedule_tick()
  to service_role;

do $$
begin
  if to_regclass('cron.job') is null then
    raise notice 'pg_cron নেই: AI কল cron বসেনি';
    return;
  end if;
  begin
    execute 'select cron.unschedule(jobid) from cron.job'
         || ' where jobname = $1'
      using 'pathangon_ai_call';
    execute 'select cron.schedule($1, $2, $3)'
      using 'pathangon_ai_call', '*/5 * * * *',
            'select public.ai_call_schedule_tick()';
  exception when others then
    raise notice 'AI কল cron বসেনি (%): admin এখনই পাঠান চাপলে কল যাবে', sqlerrm;
  end;
end $$;

-- ---------- ৮) অভিভাবক: চলতি কল, ধরা/কাটা, ফলাফল ----------
create or replace function public.guardian_ai_call_pending(
  p_token uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  s public.sessions;
  j public.ai_call_jobs;
  v_name text;
begin
  begin
    s := require_guardian(p_token);
  exception when others then
    return jsonb_build_object('ok', false, 'code', 'unauthorized');
  end;
  -- মেয়াদ পেরোনো রিং আগে পরিষ্কার (retry dispatch-এ বসবে)
  perform public.ai_call_dispatch(s.madrasa_id);
  select * into j from public.ai_call_jobs
   where madrasa_id = s.madrasa_id
     and guardian_mobile = s.guardian_mobile
     and status in ('ringing', 'connected')
     and ring_expires_at > now()
   order by created_at desc
   limit 1;
  if j.id is null then
    return jsonb_build_object('ok', true, 'call', null);
  end if;
  select coalesce(nullif(trim(st2.name), ''), m.name) into v_name
    from public.madrasas m
    left join public.institution_settings st2
      on st2.madrasa_id = m.id
   where m.id = s.madrasa_id;
  return jsonb_build_object('ok', true, 'call',
    jsonb_build_object(
      'id', j.id, 'kind', j.kind, 'status', j.status,
      'institution_name', coalesce(v_name, ''),
      'student_name', (select name from public.students
                        where id = j.student_id),
      'expires_at', j.ring_expires_at));
end $$;
revoke execute on function public.guardian_ai_call_pending(uuid)
  from public;
grant execute on function public.guardian_ai_call_pending(uuid)
  to anon, authenticated;

-- অভিভাবক কল ধরলেন/কাটলেন/শেষ করলেন + কারণ-ফিডব্যাক সেভ
-- p: {action: accept|decline|end|result, reason, feedback}
create or replace function public.guardian_ai_call_update(
  p_token uuid, p_job_id uuid, p jsonb) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  s public.sessions;
  j public.ai_call_jobs;
  v_action text := coalesce(p->>'action', '');
begin
  begin
    s := require_guardian(p_token);
  exception when others then
    return jsonb_build_object('ok', false, 'code', 'unauthorized');
  end;
  select * into j from public.ai_call_jobs
   where id = p_job_id and madrasa_id = s.madrasa_id
     and guardian_mobile = s.guardian_mobile;
  if j.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;
  if v_action = 'accept' then
    update public.ai_call_jobs
       set status = 'connected', answered_at = now(),
           ring_expires_at = now() + interval '10 minutes',
           updated_at = now()
     where id = j.id and status = 'ringing'
       and ring_expires_at > now();
    if not found then
      return jsonb_build_object('ok', false, 'code', 'expired');
    end if;
  elsif v_action = 'decline' then
    -- কেটে দিলেও সীমিত retry (না-ধরার মতোই); সীমা শেষে declined
    update public.ai_call_jobs jj
       set status = case
             when jj.attempts > coalesce(s2.max_retries, 2)
               then 'declined' else 'queued' end,
           next_attempt_at = now() + make_interval(
             mins => coalesce(s2.retry_gap_minutes, 60)),
           ended_at = case
             when jj.attempts > coalesce(s2.max_retries, 2)
               then now() else jj.ended_at end,
           last_error = 'declined',
           ring_expires_at = null, updated_at = now()
      from (select 1) dummy
      left join public.ai_call_settings s2
        on s2.madrasa_id = jj.madrasa_id
     where jj.id = j.id and jj.status in ('ringing', 'connected');
  elsif v_action in ('end', 'result') then
    -- result: শুধু তথ্য সেভ, কল চলতে থাকে; end: কথা শেষ।
    -- answered হয়ে গেলেও আবার result এলে তথ্য হালনাগাদ হয়।
    update public.ai_call_jobs
       set status = case when v_action = 'end'
             then 'answered' else status end,
           ended_at = case when v_action = 'end'
             then now() else ended_at end,
           ring_expires_at = case when v_action = 'end'
             then null else ring_expires_at end,
           reason_text = case
             when coalesce(trim(p->>'reason'), '') <> ''
               then left(trim(p->>'reason'), 1000)
             else reason_text end,
           feedback_text = case
             when coalesce(trim(p->>'feedback'), '') <> ''
               then left(trim(p->>'feedback'), 1000)
             else feedback_text end,
           leave_days = case
             when nullif(p->>'leave_days', '') is not null
               then least(greatest(
                 (p->>'leave_days')::int, 0), 365)
             else leave_days end,
           institution_informed = case
             when p ? 'institution_informed'
               and p->'institution_informed' <> 'null'::jsonb
               then (p->>'institution_informed')::boolean
             else institution_informed end,
           updated_at = now()
     where id = j.id
       and status in ('ringing', 'connected', 'answered');
    if not found then
      return jsonb_build_object('ok', false, 'code', 'expired');
    end if;
  else
    return jsonb_build_object('ok', false, 'code', 'bad_action');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function
  public.guardian_ai_call_update(uuid, uuid, jsonb) from public;
grant execute on function
  public.guardian_ai_call_update(uuid, uuid, jsonb)
  to anon, authenticated;

-- ---------- ৯) সার্ভারের জন্য কলের তথ্য (শুধু service_role) ----------
-- shop api/ai-call-token.js ডাকে: ওই বাচ্চার দরকারি তথ্যই,
-- অন্য কারো ব্যক্তিগত তথ্য নয়। Key এখানে আসে না।
create or replace function public.ai_call_context(
  p_job_id uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  j public.ai_call_jobs;
  st public.students;
  v_inst text;
  v_class text;
  v_break jsonb;
begin
  select * into j from public.ai_call_jobs where id = p_job_id;
  if j.id is null then
    return jsonb_build_object('found', false);
  end if;
  select * into st from public.students where id = j.student_id;
  select coalesce(nullif(trim(s.name), ''), m.name),
         m.institution_type
    into v_inst, v_class
    from public.madrasas m
    left join public.institution_settings s
      on s.madrasa_id = m.id
   where m.id = j.madrasa_id;
  v_break := student_monthly_fee_breakdown(st);
  return jsonb_build_object(
    'found', true,
    'job_id', j.id,
    'kind', j.kind,
    'status', j.status,
    'madrasa_id', j.madrasa_id,
    'institution_name', coalesce(v_inst, ''),
    'institution_type', coalesce(v_class, 'madrasa'),
    'student_name', st.name,
    'guardian_name', coalesce(st.guardian_name, ''),
    'class_name', coalesce((select name from public.classes
                             where id = st.class_id), ''),
    'monthly_fees', coalesce(v_break->'monthly_fees', '[]'::jsonb),
    'running_month', v_break->'running_month',
    'notes', coalesce((
      select jsonb_agg(n.body order by n.created_at)
        from public.assistant_notes n
       where n.madrasa_id = j.madrasa_id), '[]'::jsonb));
end $$;
revoke execute on function public.ai_call_context(uuid)
  from public, anon, authenticated;
grant execute on function public.ai_call_context(uuid)
  to service_role;


-- ---------- ১০) অভিভাবক নিজে কল করলে (inbound) ----------
-- অভিভাবক app/নিজের প্যানেল থেকে সহকারীকে কল করতে পারবেন;
-- চেনা অভিভাবক হিসেবে সহকারী তাঁর সন্তানের হিসাব জানবে।
-- ওয়েবসাইটের সাধারণ কলকারী: প্রতিষ্ঠান/সার্ভিসের কথা, ব্যক্তিগত
-- তথ্য নয়। একসঙ্গে সীমিত কল (ডিফল্ট ৩), বেশি হলে ভদ্র অপেক্ষা।
create table if not exists public.assistant_inbound_calls (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null
    references public.madrasas(id) on delete cascade,
  guardian_mobile text not null default '',
  feedback_text text not null default '',
  started_at timestamptz not null default now(),
  expires_at timestamptz not null
    default now() + interval '6 minutes',
  ended_at timestamptz
);
create index if not exists assistant_inbound_active_idx
  on public.assistant_inbound_calls (madrasa_id, expires_at)
  where ended_at is null;
alter table public.assistant_inbound_calls
  enable row level security;
revoke all on table public.assistant_inbound_calls
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.assistant_inbound_calls to service_role;

create or replace function public.assistant_inbound_acquire(
  p_madrasa uuid, p_mobile text default '',
  p_limit int default 3) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_active int;
  v_id uuid;
begin
  -- advisory lock: একই প্রতিষ্ঠানে একসঙ্গে গণনা-বসানো নিরাপদ
  perform pg_advisory_xact_lock(
    hashtextextended(p_madrasa::text, 79));
  update public.assistant_inbound_calls
     set ended_at = now()
   where madrasa_id = p_madrasa and ended_at is null
     and expires_at <= now();
  select count(*) into v_active
    from public.assistant_inbound_calls
   where madrasa_id = p_madrasa and ended_at is null;
  if v_active >= greatest(1, least(coalesce(p_limit, 3), 5)) then
    return jsonb_build_object('ok', false, 'code', 'busy',
      'active', v_active);
  end if;
  insert into public.assistant_inbound_calls
    (madrasa_id, guardian_mobile)
  values (p_madrasa, coalesce(p_mobile, ''))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'session_id', v_id,
    'active', v_active + 1);
end $$;
revoke execute on function
  public.assistant_inbound_acquire(uuid, text, int)
  from public, anon, authenticated;
grant execute on function
  public.assistant_inbound_acquire(uuid, text, int)
  to service_role;

create or replace function public.assistant_inbound_release(
  p_session uuid, p_feedback text default '')
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
begin
  update public.assistant_inbound_calls
     set ended_at = coalesce(ended_at, now()),
         feedback_text = case
           when coalesce(trim(p_feedback), '') <> ''
             then left(trim(p_feedback), 1000)
           else feedback_text end
   where id = p_session;
  return jsonb_build_object('ok', found);
end $$;
revoke execute on function
  public.assistant_inbound_release(uuid, text)
  from public, anon, authenticated;
grant execute on function
  public.assistant_inbound_release(uuid, text)
  to service_role;

-- চেনা অভিভাবকের context (শুধু service_role; shop সার্ভার ডাকে)।
-- শুধু ওই অভিভাবকের সন্তানদের দরকারি তথ্য: আজকের হাজিরা,
-- এই মাসের উপস্থিতি, কোন মাসের বেতন দেওয়া/বাকি।
create or replace function public.guardian_assistant_context(
  p_token uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  s public.sessions;
  m public.madrasas;
  v_inst text;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_month date := date_trunc('month',
    (now() at time zone 'Asia/Dhaka')::date)::date;
  v_children jsonb;
begin
  begin
    s := require_guardian(p_token);
  exception when others then
    return jsonb_build_object('found', false,
      'code', 'unauthorized');
  end;
  select * into m from public.madrasas where id = s.madrasa_id;
  if m.id is null or not m.is_active
     or coalesce(m.activation_status, 'live')
        = 'payment_pending' then
    return jsonb_build_object('found', false,
      'code', 'payment_pending');
  end if;
  select coalesce(nullif(trim(st2.name), ''), m.name) into v_inst
    from public.madrasas mm
    left join public.institution_settings st2
      on st2.madrasa_id = mm.id
   where mm.id = m.id;
  if module_enabled(m.id, 'fees') then
    perform monthly_fee_ensure(m.id);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'name', st.name,
      'class_name', coalesce(c.name, ''),
      'roll_no', st.roll_no,
      'guardian_name', coalesce(st.guardian_name, ''),
      'today_status', case
        when module_enabled(m.id, 'attendance') then coalesce((
          select at.status from public.attendance at
           where at.student_id = st.id
             and at.att_date = v_today), 'not_marked')
        else null end,
      'month_present', case
        when module_enabled(m.id, 'attendance') then (
          select count(*) from public.attendance at
           where at.student_id = st.id
             and at.status = 'present'
             and at.att_date >= v_month
             and at.att_date < v_month + interval '1 month')
        else null end,
      'month_absent', case
        when module_enabled(m.id, 'attendance') then (
          select count(*) from public.attendance at
           where at.student_id = st.id
             and at.status = 'absent'
             and at.att_date >= v_month
             and at.att_date < v_month + interval '1 month')
        else null end,
      'monthly_fees', case
        when module_enabled(m.id, 'fees')
          then coalesce(student_monthly_fee_breakdown(st)
                 ->'monthly_fees', '[]'::jsonb)
        else '[]'::jsonb end,
      'running_month', case
        when module_enabled(m.id, 'fees')
          then student_monthly_fee_breakdown(st)
                 ->'running_month'
        else null end)
      order by st.created_at), '[]'::jsonb)
    into v_children
    from public.students st
    left join public.classes c on c.id = st.class_id
   where st.madrasa_id = m.id and st.is_active
     and right(normalize_mobile(st.guardian_mobile), 11)
         = s.guardian_mobile;
  return jsonb_build_object(
    'found', true,
    'madrasa_id', m.id,
    'slug', m.slug,
    'institution_name', coalesce(v_inst, ''),
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'guardian_mobile', s.guardian_mobile,
    'children', v_children,
    'notes', coalesce((
      select jsonb_agg(n.body order by n.created_at)
        from public.assistant_notes n
       where n.madrasa_id = m.id), '[]'::jsonb));
end $$;
revoke execute on function
  public.guardian_assistant_context(uuid)
  from public, anon, authenticated;
grant execute on function
  public.guardian_assistant_context(uuid) to service_role;

-- ---------- version বসানো + যাচাই ----------
insert into pathangon_schema_version (id, version)
values (1, 79)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 79),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step79' as step,
  (select version from pathangon_schema_version where id = 1) >= 79
    as version_79,
  to_regclass('public.institution_ai_keys') is not null
    as ai_keys_table,
  to_regclass('public.ai_call_settings') is not null
    as ai_call_settings_table,
  to_regclass('public.ai_call_jobs') is not null
    as ai_call_jobs_table,
  not has_table_privilege('anon',
    'public.institution_ai_keys', 'select')
    as key_table_anon_blocked,
  not has_table_privilege('anon',
    'public.ai_call_jobs', 'select')
    as jobs_anon_blocked,
  to_regprocedure('public.admin_ai_call_status(uuid)')
    is not null as admin_status_fn,
  to_regprocedure(
    'public.admin_ai_call_settings_save(uuid,jsonb)')
    is not null as admin_settings_fn,
  to_regprocedure('public.admin_ai_call_send_now(uuid,text)')
    is not null as admin_send_fn,
  to_regprocedure('public.guardian_ai_call_pending(uuid)')
    is not null as guardian_pending_fn,
  to_regprocedure(
    'public.guardian_ai_call_update(uuid,uuid,jsonb)')
    is not null as guardian_update_fn,
  not has_function_privilege('anon',
    'public.ai_call_context(uuid)', 'execute')
    as context_service_only,
  not has_function_privilege('anon',
    'public.ai_call_dispatch(uuid)', 'execute')
    as dispatch_service_only,
  not has_function_privilege('anon',
    'public.ai_call_enqueue_fee(uuid,uuid)', 'execute')
    as enqueue_fee_service_only,
  to_regclass('public.assistant_inbound_calls') is not null
    as inbound_table,
  not has_table_privilege('anon',
    'public.assistant_inbound_calls', 'select')
    as inbound_anon_blocked,
  not has_function_privilege('anon',
    'public.guardian_assistant_context(uuid)', 'execute')
    as guardian_context_service_only,
  not has_function_privilege('anon',
    'public.assistant_inbound_acquire(uuid,text,int)',
    'execute') as inbound_acquire_service_only;
