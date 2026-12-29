-- ============================================================
-- step50: Firebase push (FCM) ব্যাকএন্ড — ২০২৬-১২-২৯
-- অ্যাপ বন্ধ থাকলেও হাজিরা কল/নোটিশ/ডায়েরি পৌঁছানোর জন্য।
--
-- কী কী আছে:
--   ১) app_devices      — ফোনের FCM token, কার ফোন (অ্যাডমিন/
--                         শিক্ষক/অভিভাবক) সেশন থেকে বাঁধা
--   ২) push_outbox      — পাঠানোর অপেক্ষায় ঘটনা (trigger বসায়)
--   ৩) push_deliveries  — কোন ফোনে গেল/গেল না তার হিসাব
--   ৪) app_register_device / app_unregister_device RPC (অ্যাপ)
--   ৫) push_claim_batch / push_mark_delivery /
--      push_finish_outbox RPC (শুধু service_role — shop API)
--   ৬) trigger: হাজিরা, নোটিশ, ডায়েরি, অভিযোগ, ফলাফল প্রকাশ,
--      ছুটির আবেদন/সিদ্ধান্ত
--
-- পাঠানোর কাজটা DB করে না: shop-এর POST /api/push-send
-- outbox থেকে নিয়ে Firebase-এ পাঠায়। Firebase service
-- account key (Vercel env FIREBASE_SERVICE_ACCOUNT_JSON)
-- না বসানো পর্যন্ত API 503 দেবে, outbox-এ জমে থাকবে —
-- হাজিরার পুরোনো ১৫ সেকেন্ড polling আগের মতোই চলবে।
--
-- Topic নিয়ে সতর্কতা: FCM topic-এ যে কেউ subscribe করতে
-- পারে নাম জানলেই, তাই ব্যক্তিগত খবর (হাজিরা/ডায়েরি/
-- অভিযোগ) topic-এ যায় না — সরাসরি ওই ফোনের token-এ যায়।
-- Topic শুধু একটা: pa_inst_<madrasa_id>_public (সবার জন্য
-- নোটিশ)। বাকিগুলো "channel" — সার্ভার token বেছে পাঠায়,
-- অ্যাপকে subscribe করতে হয় না। তালিকা app_register_device
-- উত্তরে ফেরত দেয়।
--
-- আবার চালালেও ক্ষতি নেই (idempotent)।
-- ============================================================

-- ---------- ১) ফোনের তালিকা ----------
create table if not exists public.app_devices (
  id uuid primary key default gen_random_uuid(),
  fcm_token text not null unique,
  madrasa_id uuid references public.madrasas(id) on delete cascade,
  role text not null check (role in
    ('super_admin','muhtamim','accountant','teacher','guardian')),
  admin_user_id uuid references public.admin_users(id)
    on delete cascade,
  guardian_mobile text,          -- ১১ অঙ্কের স্বাভাবিক রূপ
  platform text not null default 'android'
    check (platform in ('android','ios','web')),
  app_version text not null default '',
  is_active boolean not null default true,
  invalid_reason text not null default '',
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((role = 'guardian' and guardian_mobile is not null
            and admin_user_id is null)
         or (role <> 'guardian' and admin_user_id is not null
            and guardian_mobile is null))
);
create index if not exists app_devices_madrasa_role_idx
  on public.app_devices (madrasa_id, role) where is_active;
create index if not exists app_devices_guardian_idx
  on public.app_devices (madrasa_id, guardian_mobile)
  where is_active and role = 'guardian';
create index if not exists app_devices_admin_idx
  on public.app_devices (admin_user_id) where is_active;
alter table public.app_devices enable row level security;
revoke all on table public.app_devices
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.app_devices to service_role;

-- ---------- ২) পাঠানোর অপেক্ষায় ঘটনা ----------
create table if not exists public.push_outbox (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid references public.madrasas(id) on delete cascade,
  event_type text not null,
  dedupe_key text not null unique,
  title text not null default '',
  body text not null default '',
  data jsonb not null default '{}'::jsonb,
  -- কারা পাবে: {"kind":"guardian_student","student_id":...} ইত্যাদি
  audience jsonb not null,
  status text not null default 'pending' check (status in
    ('pending','processing','sent','partial','failed','no_devices')),
  attempts int not null default 0,
  next_attempt_at timestamptz not null default now(),
  locked_at timestamptz,
  last_error text not null default '',
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
create index if not exists push_outbox_pending_idx
  on public.push_outbox (next_attempt_at, created_at)
  where status in ('pending','processing');
alter table public.push_outbox enable row level security;
revoke all on table public.push_outbox
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.push_outbox to service_role;

-- ---------- ৩) কোন ফোনে গেল তার হিসাব ----------
create table if not exists public.push_deliveries (
  id uuid primary key default gen_random_uuid(),
  outbox_id uuid not null references public.push_outbox(id)
    on delete cascade,
  device_id uuid not null references public.app_devices(id)
    on delete cascade,
  status text not null default 'pending' check (status in
    ('pending','sent','failed')),
  attempts int not null default 0,
  fcm_message_id text not null default '',
  error_code text not null default '',
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique (outbox_id, device_id)
);
create index if not exists push_deliveries_outbox_idx
  on public.push_deliveries (outbox_id, status);
alter table public.push_deliveries enable row level security;
revoke all on table public.push_deliveries
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.push_deliveries to service_role;

-- ---------- ভেতরের সাহায্যকারী: outbox-এ বসানো ----------
-- একই dedupe_key আবার এলে দ্বিতীয়টা বাদ (দুইবার যাবে না)।
create or replace function public.push_enqueue(
  p_madrasa_id uuid, p_event_type text, p_dedupe_key text,
  p_title text, p_body text, p_data jsonb, p_audience jsonb)
returns uuid language plpgsql security definer
set search_path = public as $$
declare v_id uuid;
begin
  insert into public.push_outbox
    (madrasa_id, event_type, dedupe_key, title, body, data, audience)
  values (p_madrasa_id, p_event_type, p_dedupe_key,
          coalesce(p_title,''), coalesce(p_body,''),
          coalesce(p_data,'{}'::jsonb), p_audience)
  on conflict (dedupe_key) do nothing
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.push_enqueue(
  uuid, text, text, text, text, jsonb, jsonb)
  from public, anon, authenticated;

-- ---------- ভেতরের সাহায্যকারী: audience -> ফোন ----------
-- পাঠানোর সময় (claim-এ) বাছা হয়, যাতে এর মধ্যে নতুন ফোন
-- register হলে সেটাও পায়, আর বাতিল token বাদ যায়।
create or replace function public.push_resolve_devices(
  p_madrasa_id uuid, p_audience jsonb)
returns setof public.app_devices
language plpgsql stable security definer
set search_path = public as $$
declare v_kind text := coalesce(p_audience->>'kind','');
begin
  if v_kind = 'guardian_student' then
    return query
      select d.* from public.app_devices d
       join public.students st
         on st.id = nullif(p_audience->>'student_id','')::uuid
        and st.madrasa_id = p_madrasa_id and st.is_active
       where d.is_active and d.role = 'guardian'
         and d.madrasa_id = p_madrasa_id
         and d.guardian_mobile =
             right(normalize_mobile(st.guardian_mobile), 11);
  elsif v_kind = 'guardian_class' then
    return query
      select distinct d.* from public.app_devices d
       join public.students st
         on st.madrasa_id = p_madrasa_id and st.is_active
        and st.class_id = nullif(p_audience->>'class_id','')::uuid
        and right(normalize_mobile(st.guardian_mobile), 11)
            = d.guardian_mobile
       where d.is_active and d.role = 'guardian'
         and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'guardians_all' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'guardian'
        and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'teachers_all' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'teacher'
        and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'teacher' then
    return query
      select d.* from public.app_devices d
       join public.teachers t
         on t.id = nullif(p_audience->>'teacher_id','')::uuid
        and t.madrasa_id = p_madrasa_id
        and t.admin_user_id = d.admin_user_id
       where d.is_active and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'admins' then
    -- roles তালিকা + ঐচ্ছিক duty (muhtamim সবসময় পাবেন)
    return query
      select d.* from public.app_devices d
       join public.admin_users a on a.id = d.admin_user_id
        and a.is_active
       where d.is_active and d.madrasa_id = p_madrasa_id
         and (a.role = any (select jsonb_array_elements_text(
                coalesce(p_audience->'roles','[]'::jsonb)))
              or (nullif(p_audience->>'duty','') is not null
                  and has_duty(a, p_audience->>'duty')));
  elsif v_kind = 'admin_user' then
    return query select d.* from public.app_devices d
      where d.is_active
        and d.admin_user_id =
            nullif(p_audience->>'admin_user_id','')::uuid;
  elsif v_kind = 'institution_all' then
    return query select d.* from public.app_devices d
      where d.is_active and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'super_admins' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'super_admin';
  end if;
  return;
end $$;
revoke execute on function public.push_resolve_devices(uuid, jsonb)
  from public, anon, authenticated;

-- ---------- অ্যাপ: ফোন register ----------
-- p: {fcm_token, platform?, app_version?}
-- লগইনের পর অ্যাপ ডাকবে; token বদলালে (onNewToken) আবার ডাকবে।
-- একই ফোনে অন্য কেউ লগইন করলে বাঁধন বদলে যাবে — আগের জনের
-- খবর এই ফোনে আর যাবে না।
create or replace function public.app_register_device(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  s sessions; a admin_users; v_fcm text; v_platform text;
  v_id uuid; v_role text; v_madrasa uuid; v_mobile text;
  v_channels jsonb := '[]'::jsonb;
begin
  v_fcm := trim(coalesce(p->>'fcm_token',''));
  if length(v_fcm) < 20 or length(v_fcm) > 4096 then
    raise exception 'ফোনের token ঠিক নয়।';
  end if;
  v_platform := lower(trim(coalesce(p->>'platform','android')));
  if v_platform not in ('android','ios','web') then
    v_platform := 'android';
  end if;

  select * into s from sessions
   where token = p_token and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;

  if s.kind = 'guardian' then
    v_role := 'guardian';
    v_madrasa := s.madrasa_id;
    v_mobile := right(normalize_mobile(s.guardian_mobile), 11);
    if v_madrasa is null or length(v_mobile) <> 11 then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    insert into public.app_devices
      (fcm_token, madrasa_id, role, admin_user_id, guardian_mobile,
       platform, app_version)
    values (v_fcm, v_madrasa, v_role, null, v_mobile,
            v_platform, left(coalesce(p->>'app_version',''), 40))
    on conflict (fcm_token) do update
       set madrasa_id = excluded.madrasa_id, role = excluded.role,
           admin_user_id = null,
           guardian_mobile = excluded.guardian_mobile,
           platform = excluded.platform,
           app_version = excluded.app_version,
           is_active = true, invalid_reason = '',
           last_seen_at = now(), updated_at = now()
    returning id into v_id;
    -- channel তালিকা (সার্ভার token বেছে পাঠায়; subscribe নয়)
    select coalesce(jsonb_agg(ch order by ch), '[]'::jsonb)
      into v_channels
      from (
        select 'guardians' as ch
        union
        select 'class_' || st.class_id::text
          from students st
         where st.madrasa_id = v_madrasa and st.is_active
           and st.class_id is not null
           and right(normalize_mobile(st.guardian_mobile), 11)
               = v_mobile
        union
        select 'student_' || st.id::text
          from students st
         where st.madrasa_id = v_madrasa and st.is_active
           and right(normalize_mobile(st.guardian_mobile), 11)
               = v_mobile
      ) c;
  else
    a := session_admin(p_token);
    if a.id is null then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    v_role := a.role;
    v_madrasa := a.madrasa_id;   -- super_admin হলে null
    insert into public.app_devices
      (fcm_token, madrasa_id, role, admin_user_id, guardian_mobile,
       platform, app_version)
    values (v_fcm, v_madrasa, v_role, a.id, null,
            v_platform, left(coalesce(p->>'app_version',''), 40))
    on conflict (fcm_token) do update
       set madrasa_id = excluded.madrasa_id, role = excluded.role,
           admin_user_id = excluded.admin_user_id,
           guardian_mobile = null,
           platform = excluded.platform,
           app_version = excluded.app_version,
           is_active = true, invalid_reason = '',
           last_seen_at = now(), updated_at = now()
    returning id into v_id;
    v_channels := jsonb_build_array(v_role);
    if v_role = 'teacher' then
      v_channels := v_channels || '["teachers"]'::jsonb;
    end if;
  end if;

  return jsonb_build_object(
    'ok', true,
    'device_id', v_id,
    'role', v_role,
    'madrasa_id', v_madrasa,
    -- একমাত্র FCM topic (সবার জন্য নোটিশ); অ্যাপ subscribe করবে
    'topics', case when v_madrasa is null then '[]'::jsonb
                   else jsonb_build_array(
                     'pa_inst_' || v_madrasa::text || '_public')
              end,
    'channels', v_channels);
end $$;
grant execute on function public.app_register_device(uuid, jsonb)
  to anon, authenticated;

-- ---------- অ্যাপ: লগআউটে ফোন বাদ ----------
create or replace function public.app_unregister_device(
  p_token uuid, p_fcm_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s sessions; a admin_users; v_n int := 0;
begin
  select * into s from sessions
   where token = p_token and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if s.kind = 'guardian' then
    update public.app_devices set is_active = false,
           updated_at = now()
     where fcm_token = trim(coalesce(p_fcm_token,''))
       and role = 'guardian' and madrasa_id = s.madrasa_id
       and guardian_mobile =
           right(normalize_mobile(s.guardian_mobile), 11);
  else
    a := session_admin(p_token);
    if a.id is null then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    update public.app_devices set is_active = false,
           updated_at = now()
     where fcm_token = trim(coalesce(p_fcm_token,''))
       and admin_user_id = a.id;
  end if;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'removed', v_n);
end $$;
grant execute on function public.app_unregister_device(uuid, text)
  to anon, authenticated;

-- ---------- shop API: পাঠানোর ব্যাচ নেওয়া (service_role) ----------
-- pending (বা ১০ মিনিটের বেশি আটকে থাকা processing) সারি
-- তালা দিয়ে নেয়, ফোন বেছে delivery সারি বানায়, সব ফেরত দেয়।
create or replace function public.push_claim_batch(
  p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_out jsonb := '[]'::jsonb; r record; v_devices jsonb;
begin
  -- পুরোনো হাজিরা-কল দেরিতে বাজানো যাবে না: ৩০ মিনিট পেরোলে বাদ
  update public.push_outbox
     set status = 'failed', last_error = 'expired_hajira'
   where event_type = 'hajira_call' and status = 'pending'
     and created_at < now() - interval '30 minutes';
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

-- ---------- shop API: এক ফোনের ফল লেখা (service_role) ----------
create or replace function public.push_mark_delivery(
  p_delivery_id uuid, p_ok boolean,
  p_message_id text default '', p_error_code text default '')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_device uuid;
begin
  update public.push_deliveries
     set status = case when p_ok then 'sent' else 'failed' end,
         fcm_message_id = left(coalesce(p_message_id,''), 300),
         error_code = left(coalesce(p_error_code,''), 120),
         sent_at = case when p_ok then now() else sent_at end
   where id = p_delivery_id
  returning device_id into v_device;
  if v_device is null then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  -- token মরে গেছে (অ্যাপ মুছে ফেলা/নতুন token) — ফোন বাদ,
  -- নইলে প্রতিবার ব্যর্থ চেষ্টা চলতেই থাকবে
  if not p_ok and coalesce(p_error_code,'') in
       ('UNREGISTERED', 'registration-token-not-registered',
        'invalid-registration-token') then
    update public.app_devices
       set is_active = false,
           invalid_reason = left(p_error_code, 120),
           updated_at = now()
     where id = v_device;
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.push_mark_delivery(
  uuid, boolean, text, text) from public, anon, authenticated;
grant execute on function public.push_mark_delivery(
  uuid, boolean, text, text) to service_role;

-- ---------- shop API: ব্যাচ শেষের হিসাব (service_role) ----------
-- সব গেলে sent; কিছু গেলে partial; ব্যর্থগুলো সর্বোচ্চ ৩ বার
-- আবার চেষ্টা (১/৫/১৫ মিনিট পরে), তারপর থামে।
create or replace function public.push_finish_outbox(p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v_total int; v_sent int; v_failed int; v_attempts int;
  v_status text;
begin
  select attempts into v_attempts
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
  elsif v_attempts < 3 then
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

-- ============================================================
-- trigger-গুলো। কোনোটাই মূল কাজ (হাজিরা/নোটিশ সেভ) আটকাবে
-- না — push বসাতে ব্যর্থ হলে চুপচাপ বাদ, polling তো আছেই।
-- ============================================================

-- ---------- হাজিরা -> অভিভাবকের ফোনে কল-খবর ----------
-- data-only high priority: অ্যাপ ঘুমিয়ে থাকলেও জেগে রিং
-- বাজাবে ও ভয়েস বাজাবে (guardian_hajira_call-এর একই তথ্য)।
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
    -- একই অবস্থা আবার সেভ হলে আবার রিং নয়; অবস্থা বদলে
    -- ফিরে এলে (present->absent->present) আবার যাবে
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
        'call_key', st.id::text || ':' || v_today::text
                    || ':' || new.status,
        'institution_name', m.name,
        'bucket', 'hajira-voice',
        'storage_path', 'shared/v2/' || v_variant || '.wav'),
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

-- ---------- নোটিশ -> audience অনুযায়ী ----------
create or replace function public.push_on_notice()
returns trigger language plpgsql security definer
set search_path = public as $$
declare v_audience jsonb;
begin
  begin
    v_audience := case new.audience
      when 'public' then jsonb_build_object(
        'kind', 'institution_all')
      when 'guardians' then jsonb_build_object(
        'kind', 'guardians_all')
      when 'class' then jsonb_build_object(
        'kind', 'guardian_class', 'class_id', new.audience_class_id)
      when 'student' then jsonb_build_object(
        'kind', 'guardian_student',
        'student_id', new.audience_student_id)
      when 'teachers' then jsonb_build_object(
        'kind', 'teachers_all')
      when 'teacher' then jsonb_build_object(
        'kind', 'teacher', 'teacher_id', new.audience_teacher_id)
      else jsonb_build_object('kind', 'institution_all')
    end;
    perform public.push_enqueue(
      new.madrasa_id, 'notice', 'notice:' || new.id::text,
      'নতুন নোটিশ: ' || left(new.title, 120),
      left(coalesce(new.body,''), 300),
      jsonb_build_object('type', 'notice', 'notice_id', new.id,
                         'audience', new.audience),
      v_audience);
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_notice()
  from public, anon, authenticated;
drop trigger if exists notices_push on public.notices;
create trigger notices_push
  after insert on public.notices
  for each row execute function public.push_on_notice();

-- ---------- ডায়েরি -> অভিভাবক ----------
create or replace function public.push_on_diary()
returns trigger language plpgsql security definer
set search_path = public as $$
declare v_audience jsonb; v_what text;
begin
  begin
    v_audience := case
      when new.student_id is not null then jsonb_build_object(
        'kind', 'guardian_student', 'student_id', new.student_id)
      when new.class_id is not null then jsonb_build_object(
        'kind', 'guardian_class', 'class_id', new.class_id)
      else jsonb_build_object('kind', 'guardians_all')
    end;
    v_what := trim(coalesce(new.subject,'') || ' ' ||
                   coalesce(new.homework,''));
    perform public.push_enqueue(
      new.madrasa_id, 'diary', 'diary:' || new.id::text,
      'আজকের ডায়েরি ও হোমওয়ার্ক',
      left(case when v_what = '' then coalesce(new.note,'')
                else v_what end, 300),
      jsonb_build_object('type', 'diary', 'diary_id', new.id,
                         'date', new.diary_date),
      v_audience);
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_diary()
  from public, anon, authenticated;
drop trigger if exists diary_entries_push on public.diary_entries;
create trigger diary_entries_push
  after insert on public.diary_entries
  for each row execute function public.push_on_diary();

-- ---------- অভিযোগ: নতুন -> মুহতামিম/দায়িত্ব; উত্তর -> অভিভাবক ----------
create or replace function public.push_on_complaint()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  begin
    if tg_op = 'INSERT' then
      perform public.push_enqueue(
        new.madrasa_id, 'complaint_new',
        'complaint_new:' || new.id::text,
        'নতুন অভিযোগ এসেছে',
        left(coalesce(nullif(new.subject,''), new.body), 300),
        jsonb_build_object('type', 'complaint',
                           'complaint_id', new.id,
                           'student_id', new.student_id),
        jsonb_build_object('kind', 'admins',
          'roles', jsonb_build_array('muhtamim'),
          'duty', 'complaints'));
    elsif coalesce(new.reply,'') <> coalesce(old.reply,'')
          and coalesce(new.reply,'') <> '' then
      perform public.push_enqueue(
        new.madrasa_id, 'complaint_reply',
        'complaint_reply:' || new.id::text || ':'
          || coalesce(new.replied_at::text, now()::text),
        'আপনার অভিযোগের উত্তর এসেছে',
        left(new.reply, 300),
        jsonb_build_object('type', 'complaint_reply',
                           'complaint_id', new.id,
                           'student_id', new.student_id,
                           'status', new.status),
        jsonb_build_object('kind', 'guardian_student',
                           'student_id', new.student_id));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_complaint()
  from public, anon, authenticated;
drop trigger if exists complaints_push on public.complaints;
create trigger complaints_push
  after insert or update of reply, status on public.complaints
  for each row execute function public.push_on_complaint();

-- ---------- ফলাফল প্রকাশ -> অভিভাবক ----------
create or replace function public.push_on_exam_publish()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  begin
    if coalesce(old.is_published, false) = false
       and coalesce(new.is_published, false) = true then
      perform public.push_enqueue(
        new.madrasa_id, 'result_published',
        'result:' || new.id::text || ':'
          || extract(epoch from clock_timestamp())::bigint::text,
        'ফলাফল প্রকাশ হয়েছে',
        left(new.name, 200),
        jsonb_build_object('type', 'result', 'exam_id', new.id),
        case when new.class_id is not null
             then jsonb_build_object('kind', 'guardian_class',
                                     'class_id', new.class_id)
             else jsonb_build_object('kind', 'guardians_all')
        end);
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_exam_publish()
  from public, anon, authenticated;
drop trigger if exists exams_push on public.exams;
create trigger exams_push
  after update of is_published on public.exams
  for each row execute function public.push_on_exam_publish();

-- ---------- ছুটি: আবেদন -> মুহতামিম; সিদ্ধান্ত -> অভিভাবক ----------
create or replace function public.push_on_leave()
returns trigger language plpgsql security definer
set search_path = public as $$
declare st students;
begin
  begin
    select * into st from students where id = new.student_id;
    if tg_op = 'INSERT' then
      perform public.push_enqueue(
        new.madrasa_id, 'leave_application',
        'leave_new:' || new.id::text,
        'ছুটির আবেদন এসেছে',
        left(coalesce(st.name,'') || ' — ' ||
             new.from_date::text || ' থেকে ' ||
             new.to_date::text, 300),
        jsonb_build_object('type', 'leave', 'leave_id', new.id,
                           'student_id', new.student_id),
        jsonb_build_object('kind', 'admins',
          'roles', jsonb_build_array('muhtamim')));
    elsif old.status = 'pending' and new.status <> 'pending' then
      perform public.push_enqueue(
        new.madrasa_id, 'leave_decision',
        'leave_decision:' || new.id::text || ':' || new.status,
        case when new.status = 'approved'
             then 'ছুটি মঞ্জুর হয়েছে' else 'ছুটির আবেদনের সিদ্ধান্ত' end,
        left(coalesce(st.name,'') || ' — ' ||
             new.from_date::text || ' থেকে ' ||
             new.to_date::text, 300),
        jsonb_build_object('type', 'leave_decision',
                           'leave_id', new.id,
                           'student_id', new.student_id,
                           'status', new.status),
        jsonb_build_object('kind', 'guardian_student',
                           'student_id', new.student_id));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_leave()
  from public, anon, authenticated;
drop trigger if exists leave_applications_push
  on public.leave_applications;
create trigger leave_applications_push
  after insert or update of status on public.leave_applications
  for each row execute function public.push_on_leave();

-- ---------- যাচাই: সব true হতে হবে ----------
select 'step50' as step,
  to_regclass('public.app_devices') is not null as devices_tbl,
  to_regclass('public.push_outbox') is not null as outbox_tbl,
  to_regclass('public.push_deliveries') is not null
    as deliveries_tbl,
  (select relrowsecurity from pg_class
    where oid = 'public.app_devices'::regclass) as devices_rls,
  not has_table_privilege('anon', 'public.app_devices', 'select')
    as devices_anon_blocked,
  not has_table_privilege('anon', 'public.push_outbox', 'select')
    as outbox_anon_blocked,
  to_regprocedure('public.app_register_device(uuid,jsonb)')
    is not null as register_fn,
  to_regprocedure('public.app_unregister_device(uuid,text)')
    is not null as unregister_fn,
  has_function_privilege('service_role',
    'public.push_claim_batch(int)', 'execute') as claim_service,
  not has_function_privilege('anon',
    'public.push_claim_batch(int)', 'execute') as claim_anon_blocked,
  not has_function_privilege('anon',
    'public.push_enqueue(uuid,text,text,text,text,jsonb,jsonb)',
    'execute') as enqueue_anon_blocked,
  (select count(*) from pg_trigger
    where tgname in ('attendance_push','notices_push',
                     'diary_entries_push','complaints_push',
                     'exams_push','leave_applications_push')
      and not tgisinternal) = 6 as triggers_ok;
