
-- ============================================================
-- step60: অভিভাবক কল (guardian call) backend
-- (local তৈরি; live চালানো হয়নি)
-- নিয়ম: প্রতিষ্ঠানের মোহতামিম সব শিক্ষার্থীর অভিভাবককে,
-- শিক্ষক শুধু নিজের ক্লাস/জামাতের শিক্ষার্থীর অভিভাবককে,
-- হিসাবরক্ষক শুধু 'guardian_call' দায়িত্ব থাকলে কল করতে
-- পারবেন। সুপার অ্যাডমিন পারবেন না। প্রতিষ্ঠান live না হলে
-- (payment_pending/বন্ধ) কল নয়। রিং ৪৫ সেকেন্ড; মেয়াদ
-- পেরোলে lazy expiry-তে missed। WebRTC signaling
-- (offer/answer/ice) এই টেবিল দিয়েই যাবে; ICE/TURN
-- authorize আলাদা RPC-তে যাচাই হবে।
-- App v1.71 আকার: call_start(p_token,p), call_signal_send
-- (p_token,p) kind offer/answer/ice/accept/reject/end,
-- call_signals(p_token,p), call_pending(p_token),
-- call_end(p_token,p)। পুরনো নাম/আকার alias হিসেবেও আছে।
-- সব RPC ভুলে exception ছোড়ে না — {ok:false, code, error}
-- ফেরত দেয় (error বাংলায়)। token ভেতরে যাচাই হয় বলে
-- RPC anon/authenticated-কে দেওয়া; helper সবার জন্য বন্ধ।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।
-- ============================================================

-- ---------- ১) 'guardian_call' দায়িত্ব ----------
alter table public.user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table public.user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary','complaints','jamaat_group','ai_scan','guardian_call'));

-- আগের সব entry হুবহু, শুধু guardian_call যোগ
create or replace function public.duty_catalog() returns jsonb
language sql immutable set search_path = public, extensions as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','complaints','name','অভিযোগ বাক্স'),
    jsonb_build_object('key','jamaat_group','name','জামাত গ্রুপ'),
    jsonb_build_object('key','ai_scan','name','AI স্ক্যান'),
    jsonb_build_object('key','guardian_call','name','অভিভাবক কল'),
    jsonb_build_object('key','fees','name','ফি ও রসিদ'),
    jsonb_build_object('key','donors','name','দাতা ও যাকাত'),
    jsonb_build_object('key','accounts','name','আয়-ব্যয়'),
    jsonb_build_object('key','bkash','name','বিকাশ পেমেন্ট'),
    jsonb_build_object('key','exams','name','পরীক্ষা ও ফলাফল'),
    jsonb_build_object('key','routine','name','রুটিন'),
    jsonb_build_object('key','leave','name','ছুটির আবেদন'),
    jsonb_build_object('key','library','name','লাইব্রেরি'),
    jsonb_build_object('key','gallery','name','ছবি গ্যালারি'),
    jsonb_build_object('key','files','name','ফাইল / পিডিএফ'),
    jsonb_build_object('key','notices','name','নোটিশ'))
$$;
revoke execute on function public.duty_catalog()
  from public, anon, authenticated;

-- ---------- ২) কলের টেবিল ----------
-- নামগুলো snapshot: পরে শিক্ষার্থী/শিক্ষকের নাম বদলালেও
-- চলতি কলের পর্দায় আগের নামই থাকবে।
create table if not exists public.guardian_calls (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null
    references public.madrasas(id) on delete cascade,
  student_id uuid not null
    references public.students(id) on delete cascade,
  caller_admin_id uuid not null
    references public.admin_users(id) on delete cascade,
  guardian_mobile text not null
    check (guardian_mobile ~ '^01[0-9]{9}$'),
  caller_name text not null default '',
  institution_name text not null default '',
  student_name text not null default '',
  guardian_name text not null default '',
  status text not null default 'ringing' check (status in
    ('ringing','connected','ended','cancelled','declined','missed')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  answered_at timestamptz,
  ended_at timestamptz,
  end_reason text
);
-- এক caller ও এক অভিভাবকের একটাই চলতি কল (unique partial)
create unique index if not exists guardian_calls_active_caller_idx
  on public.guardian_calls (caller_admin_id)
  where status in ('ringing','connected');
create unique index if not exists guardian_calls_active_guardian_idx
  on public.guardian_calls (madrasa_id, guardian_mobile)
  where status in ('ringing','connected');
create index if not exists guardian_calls_active_student_idx
  on public.guardian_calls (student_id)
  where status in ('ringing','connected');
create index if not exists guardian_calls_ringing_expiry_idx
  on public.guardian_calls (expires_at) where status = 'ringing';
create index if not exists guardian_calls_caller_created_idx
  on public.guardian_calls (caller_admin_id, created_at desc);
create index if not exists guardian_calls_guardian_ended_idx
  on public.guardian_calls (madrasa_id, guardian_mobile, ended_at desc);
alter table public.guardian_calls enable row level security;
revoke all on table public.guardian_calls
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.guardian_calls to service_role;

create table if not exists public.guardian_call_signals (
  id bigint generated always as identity primary key,
  call_id uuid not null
    references public.guardian_calls(id) on delete cascade,
  sender text not null check (sender in ('admin','guardian')),
  kind text not null check (kind in
    ('offer','answer','ice','accept','reject','end')),
  payload jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists guardian_call_signals_call_id_idx
  on public.guardian_call_signals (call_id, id);
alter table public.guardian_call_signals enable row level security;
revoke all on table public.guardian_call_signals
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.guardian_call_signals to service_role;

-- ---------- ৩) ভেতরের সাহায্যকারী (সবার জন্য বন্ধ) ----------
create or replace function public.guardian_call_error(
  p_code text, p_error text) returns jsonb
language sql immutable set search_path = public, extensions as $$
  select jsonb_build_object('ok', false, 'code', p_code, 'error', p_error)
$$;
revoke execute on function public.guardian_call_error(text, text)
  from public, anon, authenticated;

-- lazy expiry: রিংয়ের মেয়াদ পেরোনো কল missed; offer/answer/
-- ice payload মুছে যাবে, কিন্তু অন্য পক্ষের poll-এর জন্য ছোট
-- 'end' event থেকে যাবে।
-- ended_at = expires_at (রিং আসলে তখনই শেষ; দেরিতে ধরা পড়লেও
-- cooldown ওই সময় থেকেই গুনবে)।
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
end $$;
revoke execute on function public.guardian_call_expire()
  from public, anon, authenticated;

-- require_guardian exception ছোড়ে; এখানে ধরে null সেশন ফেরত
create or replace function public.guardian_call_guardian_session(
  p_token uuid) returns public.sessions
language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_s public.sessions;
begin
  begin
    v_s := require_guardian(p_token);
  exception when others then
    v_s := null;
  end;
  return v_s;
end $$;
revoke execute on function public.guardian_call_guardian_session(uuid)
  from public, anon, authenticated;

-- যেকোনো বৈধ সেশন আছে কিনা (unauthorized বনাম not_found আলাদা করতে)
create or replace function public.guardian_call_session_ok(
  p_token uuid) returns boolean
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a public.admin_users; v_s public.sessions;
begin
  a := session_admin(p_token);
  if a.id is not null then return true; end if;
  v_s := public.guardian_call_guardian_session(p_token);
  return v_s.token is not null;
end $$;
revoke execute on function public.guardian_call_session_ok(uuid)
  from public, anon, authenticated;

-- এই কলের কোন পক্ষ? caller admin হলে 'admin', মিলে যাওয়া
-- অভিভাবক হলে 'guardian', নইলে null (অস্তিত্ব ফাঁস হবে না)
create or replace function public.guardian_call_side(
  p_token uuid, p_call public.guardian_calls) returns text
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a public.admin_users; v_s public.sessions;
begin
  a := session_admin(p_token);
  if a.id is not null and p_call.caller_admin_id = a.id then
    return 'admin';
  end if;
  v_s := public.guardian_call_guardian_session(p_token);
  if v_s.token is not null
     and p_call.madrasa_id = v_s.madrasa_id
     and p_call.guardian_mobile
         = right(normalize_mobile(v_s.guardian_mobile), 11) then
    return 'guardian';
  end if;
  return null;
end $$;
revoke execute on function
  public.guardian_call_side(uuid, public.guardian_calls)
  from public, anon, authenticated;

create or replace function public.guardian_call_json(
  p_call public.guardian_calls) returns jsonb
language sql stable set search_path = public, extensions as $$
  select jsonb_build_object(
    'id', p_call.id,
    'call_id', p_call.id,
    'madrasa_id', p_call.madrasa_id,
    'student_id', p_call.student_id,
    'caller_admin_id', p_call.caller_admin_id,
    'guardian_mobile', p_call.guardian_mobile,
    'caller_name', p_call.caller_name,
    'institution_name', p_call.institution_name,
    'student_name', p_call.student_name,
    'guardian_name', p_call.guardian_name,
    'status', p_call.status,
    'created_at', p_call.created_at,
    'expires_at', p_call.expires_at,
    'answered_at', p_call.answered_at,
    'ended_at', p_call.ended_at,
    'end_reason', p_call.end_reason)
$$;
revoke execute on function
  public.guardian_call_json(public.guardian_calls)
  from public, anon, authenticated;

-- ---------- ৪) কল শুরু ----------
-- App আকার: p = {student_id, guardian_mobile?}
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

  if exists (select 1 from public.guardian_calls gc
              where gc.caller_admin_id = a.id
                and gc.status in ('ringing','connected')) then
    return public.guardian_call_error('call_busy',
      'আপনার একটি কল চলছে। আগের কল শেষ করে আবার চেষ্টা করুন।');
  end if;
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

-- পুরনো আকার alias
create or replace function public.call_start(
  p_token uuid, p_student_id uuid) returns jsonb
language sql security definer
set search_path = public, extensions as $$
  select public.call_start(p_token,
    jsonb_build_object('student_id', p_student_id))
$$;
revoke execute on function public.call_start(uuid, uuid) from public;
grant execute on function public.call_start(uuid, uuid)
  to anon, authenticated;

-- ---------- ৫) অভিভাবক: আসা কল আছে কিনা (call_pending) ----------
create or replace function public.call_pending(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare v_s public.sessions; c public.guardian_calls;
begin
  perform public.guardian_call_expire();
  v_s := public.guardian_call_guardian_session(p_token);
  if v_s.token is null then
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  select * into c from public.guardian_calls gc
   where gc.madrasa_id = v_s.madrasa_id
     and gc.guardian_mobile
         = right(normalize_mobile(v_s.guardian_mobile), 11)
     and gc.status = 'ringing'
   order by gc.created_at desc limit 1;
  if c.id is null then
    return jsonb_build_object('ok', true, 'call', null);
  end if;
  return jsonb_build_object('ok', true, 'call', jsonb_build_object(
    'call_id', c.id, 'status', c.status,
    'caller_name', c.caller_name,
    'institution_name', c.institution_name,
    'student_id', c.student_id, 'student_name', c.student_name,
    'guardian_name', c.guardian_name,
    'created_at', c.created_at, 'expires_at', c.expires_at));
end $$;
revoke execute on function public.call_pending(uuid) from public;
grant execute on function public.call_pending(uuid)
  to anon, authenticated;

-- পুরনো নাম alias
create or replace function public.call_incoming(p_token uuid)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select public.call_pending(p_token)
$$;
revoke execute on function public.call_incoming(uuid) from public;
grant execute on function public.call_incoming(uuid)
  to anon, authenticated;

-- ---------- ৬) কলের অবস্থা (শুধু দুই পক্ষ) ----------
create or replace function public.call_get(
  p_token uuid, p_call_id uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare c public.guardian_calls;
begin
  perform public.guardian_call_expire();
  select * into c from public.guardian_calls where id = p_call_id;
  if c.id is null
     or public.guardian_call_side(p_token, c) is null then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  return jsonb_build_object('ok', true,
    'call', public.guardian_call_json(c));
end $$;
revoke execute on function public.call_get(uuid, uuid) from public;
grant execute on function public.call_get(uuid, uuid)
  to anon, authenticated;

-- ---------- ৭) answer/decline/cancel/end (একই ভেতরের নিয়ম) ----------
create or replace function public.guardian_call_transition(
  p_token uuid, p_call_id uuid, p_action text) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare c public.guardian_calls; v_side text; v_signal_id bigint;
begin
  perform public.guardian_call_expire();
  select * into c from public.guardian_calls
   where id = p_call_id for update;
  if c.id is not null then
    v_side := public.guardian_call_side(p_token, c);
  end if;
  if c.id is null or v_side is null then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  if (p_action in ('answer','decline') and v_side <> 'guardian')
     or (p_action = 'cancel' and v_side <> 'admin') then
    return public.guardian_call_error('unauthorized',
      'এই কাজের অনুমতি আপনার নেই।');
  end if;
  -- শেষ হয়ে যাওয়া কলে আবার ডাকলেও একই অবস্থা (idempotent)
  if c.status in ('ended','cancelled','declined','missed') then
    return jsonb_build_object('ok', true, 'call_id', c.id,
      'status', c.status, 'answered_at', c.answered_at,
      'ended_at', c.ended_at, 'end_reason', c.end_reason,
      'signal_id', null);
  end if;

  -- অবস্থা বদলের সঙ্গে ছোট control event-ও signal-এ থাকবে,
  -- যাতে অন্য পক্ষ poll-এ accept/reject/end kind পায়।
  -- terminal হলে offer/answer/ice payload মুছে যাবে,
  -- control event থাকবে।
  if p_action = 'answer' then
    if c.status = 'ringing' then
      update public.guardian_calls
         set status = 'connected', answered_at = clock_timestamp()
       where id = c.id returning * into c;
      insert into public.guardian_call_signals
        (call_id, sender, kind, payload)
      values (c.id, 'guardian', 'accept',
              jsonb_build_object('status', 'connected'))
      returning id into v_signal_id;
    else
      -- connected অবস্থায় আবার answer idempotent ok
      select max(id) into v_signal_id
        from public.guardian_call_signals
       where call_id = c.id and kind = 'accept';
    end if;
  elsif p_action = 'decline' then
    if c.status <> 'ringing' then
      return public.guardian_call_error('invalid_state',
        'কলটি এখন এই অবস্থায় নেই।');
    end if;
    update public.guardian_calls
       set status = 'declined', ended_at = clock_timestamp(),
           end_reason = 'declined_by_guardian'
     where id = c.id returning * into c;
    delete from public.guardian_call_signals
     where call_id = c.id and kind in ('offer','answer','ice');
    insert into public.guardian_call_signals
      (call_id, sender, kind, payload)
    values (c.id, 'guardian', 'reject',
            jsonb_build_object('status', 'declined'))
    returning id into v_signal_id;
  elsif p_action = 'cancel' then
    if c.status <> 'ringing' then
      return public.guardian_call_error('invalid_state',
        'কলটি এখন এই অবস্থায় নেই।');
    end if;
    update public.guardian_calls
       set status = 'cancelled', ended_at = clock_timestamp(),
           end_reason = 'cancelled_by_caller'
     where id = c.id returning * into c;
    delete from public.guardian_call_signals
     where call_id = c.id and kind in ('offer','answer','ice');
    insert into public.guardian_call_signals
      (call_id, sender, kind, payload)
    values (c.id, 'admin', 'end',
            jsonb_build_object('status', 'cancelled'))
    returning id into v_signal_id;
  elsif p_action = 'end' then
    update public.guardian_calls
       set status = case
             when c.status = 'connected' then 'ended'
             when v_side = 'admin' then 'cancelled'
             else 'declined' end,
           ended_at = clock_timestamp(),
           end_reason = case
             when c.status = 'connected' then 'ended'
             when v_side = 'admin' then 'cancelled_by_caller'
             else 'declined_by_guardian' end
     where id = c.id returning * into c;
    delete from public.guardian_call_signals
     where call_id = c.id and kind in ('offer','answer','ice');
    insert into public.guardian_call_signals
      (call_id, sender, kind, payload)
    values (c.id, v_side, 'end',
            jsonb_build_object('status', c.status))
    returning id into v_signal_id;
  else
    return public.guardian_call_error('invalid_state',
      'কলটি এখন এই অবস্থায় নেই।');
  end if;

  return jsonb_build_object('ok', true, 'call_id', c.id,
    'status', c.status, 'answered_at', c.answered_at,
    'ended_at', c.ended_at, 'end_reason', c.end_reason,
    'signal_id', v_signal_id);
end $$;
revoke execute on function
  public.guardian_call_transition(uuid, uuid, text)
  from public, anon, authenticated;

create or replace function public.call_answer(
  p_token uuid, p_call_id uuid) returns jsonb
language sql security definer
set search_path = public, extensions as $$
  select public.guardian_call_transition(p_token, p_call_id, 'answer')
$$;
revoke execute on function public.call_answer(uuid, uuid) from public;
grant execute on function public.call_answer(uuid, uuid)
  to anon, authenticated;

create or replace function public.call_decline(
  p_token uuid, p_call_id uuid) returns jsonb
language sql security definer
set search_path = public, extensions as $$
  select public.guardian_call_transition(p_token, p_call_id, 'decline')
$$;
revoke execute on function public.call_decline(uuid, uuid) from public;
grant execute on function public.call_decline(uuid, uuid)
  to anon, authenticated;

create or replace function public.call_cancel(
  p_token uuid, p_call_id uuid) returns jsonb
language sql security definer
set search_path = public, extensions as $$
  select public.guardian_call_transition(p_token, p_call_id, 'cancel')
$$;
revoke execute on function public.call_cancel(uuid, uuid) from public;
grant execute on function public.call_cancel(uuid, uuid)
  to anon, authenticated;

create or replace function public.call_end(
  p_token uuid, p_call_id uuid) returns jsonb
language sql security definer
set search_path = public, extensions as $$
  select public.guardian_call_transition(p_token, p_call_id, 'end')
$$;
revoke execute on function public.call_end(uuid, uuid) from public;
grant execute on function public.call_end(uuid, uuid)
  to anon, authenticated;

-- App আকার: p = {call_id}
create or replace function public.call_end(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
begin
  if p is null or jsonb_typeof(p) <> 'object'
     or coalesce(p->>'call_id', '') !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  return public.guardian_call_transition(
    p_token, (p->>'call_id')::uuid, 'end');
end $$;
revoke execute on function public.call_end(uuid, jsonb) from public;
grant execute on function public.call_end(uuid, jsonb)
  to anon, authenticated;

-- ---------- ৮) WebRTC signaling ----------
-- App আকার: p = {call_id, kind, payload}
-- kind: offer (admin), answer/accept/reject (guardian),
-- ice/end (দুজন)। accept = connected, reject = declined,
-- end = ringing-এ admin cancelled / guardian declined,
-- connected-এ ended। control kind-এর ছোট event signal
-- টেবিলেই থাকে, যাতে অন্য পক্ষ poll-এ kind পায়।
create or replace function public.call_signal_send(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  c public.guardian_calls;
  v_side text;
  v_call_id uuid;
  v_kind text;
  v_payload jsonb;
  v_count int;
  v_id bigint;
  v_result jsonb;
begin
  perform public.guardian_call_expire();
  if p is null or jsonb_typeof(p) <> 'object'
     or coalesce(p->>'call_id', '') !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  v_call_id := (p->>'call_id')::uuid;
  v_kind := lower(trim(coalesce(p->>'kind', '')));
  v_payload := p->'payload';
  select * into c from public.guardian_calls
   where id = v_call_id for update;
  if c.id is not null then
    v_side := public.guardian_call_side(p_token, c);
  end if;
  if c.id is null or v_side is null then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  if v_kind not in ('offer','answer','ice','accept','reject','end') then
    return public.guardian_call_error('bad_signal',
      'সিগন্যাল ঠিক নয়।');
  end if;
  if (v_kind = 'offer' and v_side <> 'admin')
     or (v_kind in ('answer','accept','reject')
         and v_side <> 'guardian') then
    return public.guardian_call_error('signal_not_allowed',
      'এই সিগন্যাল পাঠানোর অনুমতি আপনার নেই।');
  end if;

  if v_kind in ('accept','reject','end') then
    if c.status in ('ended','cancelled','declined','missed') then
      if v_kind = 'accept' then
        return public.guardian_call_error('call_not_active',
          'কলটি এখন চালু নেই।');
      end if;
      -- reject/end আবার এলেও idempotent ok
      select max(id) into v_id from public.guardian_call_signals
       where call_id = c.id and kind = v_kind and sender = v_side;
      return jsonb_build_object('ok', true, 'signal_id', v_id,
        'call_id', c.id, 'status', c.status);
    end if;
    v_result := public.guardian_call_transition(p_token, c.id,
      case v_kind when 'accept' then 'answer'
                  when 'reject' then 'decline'
                  else 'end' end);
    if v_kind = 'accept'
       and v_result->>'status' in
         ('ended','cancelled','declined','missed') then
      return public.guardian_call_error('call_not_active',
        'কলটি এখন চালু নেই।');
    end if;
    if coalesce((v_result->>'ok')::boolean, false) then
      return jsonb_build_object('ok', true,
        'signal_id', (v_result->>'signal_id')::bigint,
        'call_id', c.id, 'status', v_result->>'status');
    end if;
    return v_result;
  end if;

  if c.status not in ('ringing','connected') then
    return public.guardian_call_error('call_not_active',
      'কলটি এখন চালু নেই।');
  end if;
  if v_payload is null or jsonb_typeof(v_payload) <> 'object'
     or octet_length(convert_to(v_payload::text, 'UTF8')) > 16384 then
    return public.guardian_call_error('bad_signal',
      'সিগন্যাল ঠিক নয় বা আকারে বড়।');
  end if;
  select count(*) into v_count from public.guardian_call_signals
   where call_id = c.id;
  if v_count >= 300 then
    return public.guardian_call_error('bad_signal',
      'এই কলের সিগন্যালের সীমা শেষ হয়ে গেছে।');
  end if;
  insert into public.guardian_call_signals
    (call_id, sender, kind, payload)
  values (c.id, v_side, v_kind, v_payload)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'signal_id', v_id,
    'call_id', c.id, 'status', c.status);
end $$;
revoke execute on function public.call_signal_send(uuid, jsonb)
  from public;
grant execute on function public.call_signal_send(uuid, jsonb)
  to anon, authenticated;

-- পুরনো আকার alias
create or replace function public.call_signal_send(
  p_token uuid, p_call_id uuid, p_kind text, p_payload jsonb)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select public.call_signal_send(p_token, jsonb_build_object(
    'call_id', p_call_id, 'kind', p_kind, 'payload', p_payload))
$$;
revoke execute on function
  public.call_signal_send(uuid, uuid, text, jsonb) from public;
grant execute on function
  public.call_signal_send(uuid, uuid, text, jsonb)
  to anon, authenticated;

create or replace function public.call_signal_poll(
  p_token uuid, p_call_id uuid, p_after_id bigint default 0)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  c public.guardian_calls;
  v_side text;
  v_after bigint := greatest(coalesce(p_after_id, 0), 0);
  v_signals jsonb;
  v_last bigint;
begin
  perform public.guardian_call_expire();
  select * into c from public.guardian_calls where id = p_call_id;
  if c.id is not null then
    v_side := public.guardian_call_side(p_token, c);
  end if;
  if c.id is null or v_side is null then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'sender', x.sender, 'kind', x.kind,
           'payload', x.payload, 'created_at', x.created_at)
         order by x.id), '[]'::jsonb),
         coalesce(max(x.id), v_after)
    into v_signals, v_last
    from (select * from public.guardian_call_signals
           where call_id = c.id and sender <> v_side
             and id > v_after
           order by id limit 100) x;
  return jsonb_build_object('ok', true, 'status', c.status,
    'signals', v_signals, 'last_id', v_last);
end $$;
revoke execute on function
  public.call_signal_poll(uuid, uuid, bigint) from public;
grant execute on function
  public.call_signal_poll(uuid, uuid, bigint)
  to anon, authenticated;

-- App আকার: p = {call_id, after_id}
create or replace function public.call_signals(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare v_after bigint := 0;
begin
  if p is null or jsonb_typeof(p) <> 'object'
     or coalesce(p->>'call_id', '') !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  if coalesce(p->>'after_id', '') ~ '^-?[0-9]{1,18}$' then
    v_after := (p->>'after_id')::bigint;
  end if;
  return public.call_signal_poll(
    p_token, (p->>'call_id')::uuid, v_after);
end $$;
revoke execute on function public.call_signals(uuid, jsonb)
  from public;
grant execute on function public.call_signals(uuid, jsonb)
  to anon, authenticated;

-- ---------- ৯) ICE/TURN authorize ----------
create or replace function public.call_ice_authorize(
  p_token uuid, p_call_id uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare c public.guardian_calls; v_side text;
begin
  perform public.guardian_call_expire();
  select * into c from public.guardian_calls where id = p_call_id;
  if c.id is not null then
    v_side := public.guardian_call_side(p_token, c);
  end if;
  if c.id is null or v_side is null then
    if public.guardian_call_session_ok(p_token) then
      return public.guardian_call_error('not_found',
        'কল পাওয়া যায়নি।');
    end if;
    return public.guardian_call_error('unauthorized',
      'লগইন মেয়াদ শেষ। আবার লগইন করুন।');
  end if;
  if c.status not in ('ringing','connected') then
    return public.guardian_call_error('call_not_active',
      'কলটি এখন চালু নেই।');
  end if;
  return jsonb_build_object('ok', true, 'side', v_side,
    'call_id', c.id, 'status', c.status);
end $$;
revoke execute on function public.call_ice_authorize(uuid, uuid)
  from public;
grant execute on function public.call_ice_authorize(uuid, uuid)
  to anon, authenticated;

-- ---------- ১০) push: guardian_call দেরিতে নয়, retry নয় ----------
-- সর্বশেষ push_claim_batch হুবহু, শুধু guardian_call pending
-- ৪৫ সেকেন্ড পেরোলে failed/expired_call (claim নয়), আর
-- আটকে থাকা processing-ও আবার পাঠানো হবে না।
create or replace function public.push_claim_batch(
  p_limit int default 20) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare v_out jsonb := '[]'::jsonb; r record; v_devices jsonb;
begin
  -- পুরোনো হাজিরা-কল দেরিতে বাজানো যাবে না: ৩০ মিনিট পেরোলে বাদ
  update public.push_outbox
     set status = 'failed', last_error = 'expired_hajira'
   where event_type = 'hajira_call' and status = 'pending'
     and created_at < now() - interval '30 minutes';
  -- অভিভাবক কলের রিং ৪৫ সেকেন্ড; তারপর push গেলে মৃত কল বাজবে
  update public.push_outbox
     set status = 'failed', last_error = 'expired_call'
   where event_type = 'guardian_call'
     and created_at <= now() - interval '45 seconds'
     and (status = 'pending'
          or (status = 'processing'
              and locked_at < now() - interval '10 minutes'));
  for r in
    select o.* from public.push_outbox o
     where (o.status = 'pending' and o.next_attempt_at <= now())
        or (o.status = 'processing'
            and o.locked_at < now() - interval '10 minutes')
     order by o.created_at
     limit greatest(1, least(coalesce(p_limit, 20), 100))
     for update skip locked
  loop
    update public.push_outbox
       set status = 'processing', attempts = attempts + 1,
           locked_at = now()
     where id = r.id;
    -- ফোন বেছে delivery বসানো (আগে পাঠানো হয়ে গেলে বাদ)
    insert into public.push_deliveries (outbox_id, device_id)
    select r.id, d.id
      from public.push_resolve_devices(r.madrasa_id, r.audience) d
    on conflict (outbox_id, device_id) do nothing;
    update public.push_deliveries dl
       set attempts = dl.attempts + 1
     where dl.outbox_id = r.id and dl.status <> 'sent';
    select coalesce(jsonb_agg(jsonb_build_object(
             'delivery_id', dl.id, 'device_id', dl.device_id,
             'fcm_token', d.fcm_token, 'platform', d.platform)),
           '[]'::jsonb)
      into v_devices
      from public.push_deliveries dl
      join public.app_devices d on d.id = dl.device_id
     where dl.outbox_id = r.id and dl.status <> 'sent'
       and d.is_active;
    if jsonb_array_length(v_devices) = 0 then
      -- পাঠানোর মতো ফোন নেই; polling-ই ভরসা, সারি বন্ধ
      update public.push_outbox
         set status = case when exists (
               select 1 from public.push_deliveries
                where outbox_id = r.id and status = 'sent')
             then 'sent' else 'no_devices' end,
             sent_at = now()
       where id = r.id;
      continue;
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'id', r.id, 'madrasa_id', r.madrasa_id,
      'event_type', r.event_type, 'title', r.title,
      'body', r.body, 'data', r.data,
      'attempts', r.attempts + 1, 'devices', v_devices));
  end loop;
  return v_out;
end $$;
revoke execute on function public.push_claim_batch(int)
  from public, anon, authenticated;
grant execute on function public.push_claim_batch(int)
  to service_role;

-- সর্বশেষ push_finish_outbox হুবহু, শুধু guardian_call-এ
-- retry নয়: কিছু গেলে partial, একটাও না গেলে failed
-- (দেরি করে আবার পাঠালে মৃত কল বাজবে)।
create or replace function public.push_finish_outbox(p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_total int; v_sent int; v_failed int; v_attempts int;
  v_status text; v_event_type text;
begin
  select attempts, event_type into v_attempts, v_event_type
    from public.push_outbox where id = p_id;
  if v_attempts is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  select count(*),
         count(*) filter (where status = 'sent'),
         count(*) filter (where status = 'failed')
    into v_total, v_sent, v_failed
    from public.push_deliveries where outbox_id = p_id;
  if v_total = 0 then
    v_status := 'no_devices';
  elsif v_failed = 0 then
    v_status := 'sent';
  elsif v_attempts < 3
        and coalesce(v_event_type, '') <> 'guardian_call' then
    update public.push_outbox
       set status = 'pending', locked_at = null,
           next_attempt_at = now() + case v_attempts
             when 1 then interval '1 minute'
             when 2 then interval '5 minutes'
             else interval '15 minutes' end,
           last_error = 'delivery_failed:' || v_failed::text
     where id = p_id;
    return jsonb_build_object('ok', true, 'status', 'pending',
      'sent', v_sent, 'failed', v_failed, 'retry', true);
  elsif v_sent > 0 then
    v_status := 'partial';
  else
    v_status := 'failed';
  end if;
  update public.push_outbox
     set status = v_status, sent_at = now(), locked_at = null,
         last_error = case when v_failed > 0
           then 'delivery_failed:' || v_failed::text else '' end
   where id = p_id;
  return jsonb_build_object('ok', true, 'status', v_status,
    'sent', v_sent, 'failed', v_failed, 'retry', false);
end $$;
revoke execute on function public.push_finish_outbox(uuid)
  from public, anon, authenticated;
grant execute on function public.push_finish_outbox(uuid)
  to service_role;

notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select
  'step60' as step,
  to_regclass('public.guardian_calls') is not null
    and to_regclass('public.guardian_call_signals') is not null
    as tables_ok,
  (select count(*) from pg_class c
     join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname in ('guardian_calls','guardian_call_signals')
      and c.relrowsecurity) = 2 as rls_ok,
  not has_table_privilege('anon', 'public.guardian_calls', 'select')
    and not has_table_privilege('anon', 'public.guardian_calls', 'insert')
    and not has_table_privilege('anon', 'public.guardian_calls', 'update')
    and not has_table_privilege('anon', 'public.guardian_calls', 'delete')
    and not has_table_privilege('anon',
          'public.guardian_call_signals', 'select')
    and not has_table_privilege('anon',
          'public.guardian_call_signals', 'insert')
    and not has_table_privilege('anon',
          'public.guardian_call_signals', 'update')
    and not has_table_privilege('anon',
          'public.guardian_call_signals', 'delete')
    as anon_blocked,
  not has_table_privilege('authenticated',
        'public.guardian_calls', 'select')
    and not has_table_privilege('authenticated',
          'public.guardian_call_signals', 'select')
    as authenticated_blocked,
  has_table_privilege('service_role', 'public.guardian_calls', 'select')
    and has_table_privilege('service_role',
          'public.guardian_calls', 'insert')
    and has_table_privilege('service_role',
          'public.guardian_calls', 'update')
    and has_table_privilege('service_role',
          'public.guardian_calls', 'delete')
    and has_table_privilege('service_role',
          'public.guardian_call_signals', 'select')
    and has_table_privilege('service_role',
          'public.guardian_call_signals', 'insert')
    and has_table_privilege('service_role',
          'public.guardian_call_signals', 'update')
    and has_table_privilege('service_role',
          'public.guardian_call_signals', 'delete')
    as service_ok,
  (select count(*) from pg_indexes
    where schemaname = 'public' and indexname in
      ('guardian_calls_active_caller_idx',
       'guardian_calls_active_guardian_idx',
       'guardian_calls_active_student_idx',
       'guardian_call_signals_call_id_idx')) = 4 as indexes_ok,
  exists (select 1 from pg_constraint con
            join pg_class t on t.oid = con.conrelid
            join pg_namespace n on n.oid = t.relnamespace
           where n.nspname = 'public'
             and t.relname = 'guardian_call_signals'
             and con.contype = 'f' and con.confdeltype = 'c')
    as signals_fk_cascade_ok,
  to_regprocedure('public.call_start(uuid,jsonb)') is not null
    and to_regprocedure('public.call_signal_send(uuid,jsonb)')
        is not null
    and to_regprocedure('public.call_signals(uuid,jsonb)') is not null
    and to_regprocedure('public.call_pending(uuid)') is not null
    and to_regprocedure('public.call_end(uuid,jsonb)') is not null
    and to_regprocedure('public.call_start(uuid,uuid)') is not null
    and to_regprocedure('public.call_incoming(uuid)') is not null
    and to_regprocedure('public.call_get(uuid,uuid)') is not null
    and to_regprocedure('public.call_answer(uuid,uuid)') is not null
    and to_regprocedure('public.call_decline(uuid,uuid)') is not null
    and to_regprocedure('public.call_cancel(uuid,uuid)') is not null
    and to_regprocedure('public.call_end(uuid,uuid)') is not null
    and to_regprocedure(
          'public.call_signal_send(uuid,uuid,text,jsonb)') is not null
    and to_regprocedure(
          'public.call_signal_poll(uuid,uuid,bigint)') is not null
    and to_regprocedure('public.call_ice_authorize(uuid,uuid)')
        is not null
    as rpc_functions_ok,
  has_function_privilege('anon',
    'public.call_start(uuid,jsonb)', 'execute')
    and has_function_privilege('anon',
          'public.call_signal_send(uuid,jsonb)', 'execute')
    and has_function_privilege('anon',
          'public.call_signals(uuid,jsonb)', 'execute')
    and has_function_privilege('anon',
          'public.call_pending(uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_end(uuid,jsonb)', 'execute')
    and has_function_privilege('anon',
          'public.call_start(uuid,uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_incoming(uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_get(uuid,uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_answer(uuid,uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_decline(uuid,uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_cancel(uuid,uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_end(uuid,uuid)', 'execute')
    and has_function_privilege('anon',
          'public.call_signal_send(uuid,uuid,text,jsonb)', 'execute')
    and has_function_privilege('anon',
          'public.call_signal_poll(uuid,uuid,bigint)', 'execute')
    and has_function_privilege('anon',
          'public.call_ice_authorize(uuid,uuid)', 'execute')
    as rpc_anon_ok,
  not has_function_privilege('anon',
        'public.guardian_call_expire()', 'execute')
    and not has_function_privilege('anon',
          'public.guardian_call_error(text,text)', 'execute')
    and not has_function_privilege('anon',
          'public.guardian_call_guardian_session(uuid)', 'execute')
    and not has_function_privilege('anon',
          'public.guardian_call_session_ok(uuid)', 'execute')
    and not has_function_privilege('anon',
          'public.guardian_call_side(uuid,public.guardian_calls)',
          'execute')
    and not has_function_privilege('anon',
          'public.guardian_call_json(public.guardian_calls)',
          'execute')
    and not has_function_privilege('anon',
          'public.guardian_call_transition(uuid,uuid,text)',
          'execute')
    and not has_function_privilege('anon',
          'public.duty_catalog()', 'execute')
    as helper_blocked,
  exists (select 1 from pg_constraint
           where conname
                 = 'user_module_permissions_module_key_check'
             and pg_get_constraintdef(oid) like '%guardian_call%')
    as duty_constraint_ok,
  exists (select 1
            from jsonb_array_elements(public.duty_catalog()) d
           where d->>'key' = 'guardian_call'
             and d->>'name' = 'অভিভাবক কল') as duty_catalog_ok,
  jsonb_array_length(public.duty_catalog()) = 18
    and exists (select 1
                  from jsonb_array_elements(public.duty_catalog()) d
                 where d->>'key' = 'ai_scan')
    and exists (select 1
                  from jsonb_array_elements(public.duty_catalog()) d
                 where d->>'key' = 'jamaat_group')
    as duty_catalog_previous_ok,
  to_regprocedure('public.push_claim_batch(int)') is not null
    and to_regprocedure('public.push_finish_outbox(uuid)') is not null
    as push_functions_ok,
  has_function_privilege('service_role',
    'public.push_claim_batch(int)', 'execute')
    and has_function_privilege('service_role',
          'public.push_finish_outbox(uuid)', 'execute')
    as push_service_ok,
  not has_function_privilege('anon',
        'public.push_claim_batch(int)', 'execute')
    and not has_function_privilege('anon',
          'public.push_finish_outbox(uuid)', 'execute')
    as push_anon_blocked,
  exists (select 1 from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public'
             and p.proname = 'push_claim_batch'
             and pg_get_functiondef(p.oid) like '%guardian_call%'
             and pg_get_functiondef(p.oid) like '%expired_call%')
    as push_claim_guardian_expiry_ok,
  exists (select 1 from pg_proc p
            join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public'
             and p.proname = 'push_finish_outbox'
             and pg_get_functiondef(p.oid) like '%guardian_call%')
    as push_finish_no_retry_ok;
