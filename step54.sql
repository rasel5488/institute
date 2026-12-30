-- ============================================================
-- step54: push সম্পূর্ণ করা — register alias/সীমা + বাকি ঘটনা
-- তারিখ: ২০২৬-১২-৩০। নির্ভরতা: step50 (push) + step51 (group)।
--
-- আগে যা ছিল (step50/51): হাজিরা, নোটিশ, ডায়েরি, অভিযোগ,
-- ফলাফল প্রকাশ, ছুটি, জামাত গ্রুপ।
-- এই ধাপে নতুন:
--   ১) app_register_device: p-তে fcm_token ছাড়াও token /
--      device_token / push_token / registration_token ইত্যাদি
--      key চলবে; এক-আর্গুমেন্ট p-মোড়ক ও p_fcm_token আকারও।
--      সেশন যাচাই আগের মতোই — key বদলালে অনুমতি বদলায় না।
--   ২) register সীমা: এক পরিচয়ে সর্বোচ্চ ৫টি সক্রিয় ফোন
--      (বেশি হলে সবচেয়ে পুরোনোটা বন্ধ), ঘণ্টায় ১০টির বেশি
--      আলাদা token নয়, এক token-এর পরিচয় বদল ঘণ্টায় ৪ /
--      দিনে ১২ বারের বেশি নয় (অন্যের token ছিনিয়ে বারবার
--      বাঁধা ঠেকাতে)। একই ফোনে বৈধ user বদল আগের মতোই চলবে।
--      একই token+পরিচয় বারবার register করলে সীমায় আটকাবে না।
--   ৩) নতুন push: ফি রসিদ, ইভেন্ট ফি (দাবি/রসিদ/মওকুফ/আবার
--      খোলা), বিকাশ জমা (অ্যাডমিন) ও বাতিল (অভিভাবক),
--      ভর্তি আবেদন (অ্যাডমিন) ও সিদ্ধান্ত (অভিভাবক),
--      ডায়েরি মন্তব্য (মুহতামিম/দায়িত্ব/জামাতের শিক্ষক)।
--   ৪) পুরনো trigger-এ backup-restore পাহারা: ১ দিনের বেশি
--      পুরোনো created_at-এর সারি ঢুকলে push নয় (restore-এ
--      পুরোনো নোটিশ/ডায়েরি/রসিদের spam ঠেকাতে)। ডায়েরি ও
--      ফলাফলের data-তে student/class id যোগ।
--   ৫) Scheduler: outbox-এ নতুন সারি ঢুকলেই pg_net দিয়ে
--      সঙ্গে সঙ্গে https://pathangon.com/api/push-send ডাকা
--      (৫ সেকেন্ড throttle), আর pg_cron প্রতি মিনিটে একই
--      ডাক (retry/আটকে থাকা সারির জন্য)। অ্যাপের ping তখন
--      আর বাধ্যতামূলক নয়। Dispatch secret এই SQL run-এর
--      সময় DB-র ভেতরেই তৈরি হয়ে private store-এ থাকবে;
--      হাতে copy/Vercel env মেলানো লাগবে না, value এই
--      ফাইল/response/log-এ কখনো আসবে না।
--
-- সব trigger-ই ব্যর্থ হলে চুপচাপ বাদ — মূল সেভ আটকাবে না।
-- dedupe_key দিয়ে একই ঘটনা দুইবার যাবে না।
-- আবার চালালেও ক্ষতি নেই (idempotent)।
-- ============================================================

-- ---------- register হিসাবের খাতা (সীমা যাচাইয়ের জন্য) ----------
-- token নিজে রাখা হয় না, md5 ছাপ রাখা হয়।
create table if not exists public.app_device_register_log (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null,
  identity_key text not null,   -- 'guardian:<madrasa>:<mobile11>'
                                -- / 'admin:<admin_user_id>'
  identity_changed boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists app_device_register_log_token_idx
  on public.app_device_register_log (token_hash, created_at desc);
create index if not exists app_device_register_log_identity_idx
  on public.app_device_register_log (identity_key, created_at desc);
create index if not exists app_device_register_log_created_idx
  on public.app_device_register_log (created_at);
alter table public.app_device_register_log
  enable row level security;
revoke all on table public.app_device_register_log
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.app_device_register_log to service_role;

alter table public.app_devices
  add column if not exists register_count int not null default 1;

-- ---------- ভেতরের সাহায্যকারী: p থেকে FCM token বের করা ----------
-- চলবে: fcm_token / device_token / push_token /
-- registration_token / fcmToken / deviceToken / p_fcm_token /
-- p_device_token / token, আর p.device-এর ভেতরের একই key।
-- 'token' key-তে UUID আকারের লেখা এলে সেটা সেশন token ধরে
-- বাদ দেওয়া হয় (FCM token UUID হয় না) — যাতে অ্যাপ ভুল করে
-- সেশন token-টাই ফোনের token হিসেবে বেঁধে না ফেলে।
create or replace function public.push_extract_fcm_token(
  p jsonb, p_session uuid) returns text
language plpgsql immutable security definer
set search_path = public as $$
declare
  v_keys text[] := array['fcm_token','device_token','push_token',
    'registration_token','fcmToken','deviceToken','p_fcm_token',
    'p_device_token','token'];
  v_src jsonb; k text; v text;
begin
  foreach v_src in array array[coalesce(p, '{}'::jsonb),
                               coalesce(p->'device', '{}'::jsonb)]
  loop
    if jsonb_typeof(v_src) <> 'object' then continue; end if;
    foreach k in array v_keys loop
      v := trim(coalesce(v_src->>k, ''));
      if v = '' then continue; end if;
      if p_session is not null and v = p_session::text then
        continue;
      end if;
      if k = 'token' and v ~*
         '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then
        continue;
      end if;
      return v;
    end loop;
  end loop;
  return '';
end $$;
revoke execute on function
  public.push_extract_fcm_token(jsonb, uuid)
  from public, anon, authenticated;

-- p-মোড়কের ভেতর থেকে সেশন token বের করা
create or replace function public.push_extract_session_token(
  p jsonb) returns uuid
language plpgsql immutable security definer
set search_path = public as $$
declare k text; v text;
begin
  foreach k in array array['p_token','session_token','auth_token',
                           'access_token','token'] loop
    v := trim(coalesce(p->>k, ''));
    if v ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then
      return v::uuid;
    end if;
  end loop;
  return null;
end $$;
revoke execute on function
  public.push_extract_session_token(jsonb)
  from public, anon, authenticated;

-- ---------- অ্যাপ: ফোন register (alias + সীমাসহ) ----------
-- মূল আকার: app_register_device(p_token, p)
--   p = {"fcm_token":"...","platform":"android",
--        "app_version":"1.66"}
-- p-তে token/device_token/push_token/registration_token
-- key-তেও চলবে। উত্তর আগের মতোই:
--   {ok, device_id, role, madrasa_id, topics, channels}
create or replace function public.app_register_device(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  s sessions; a admin_users; v_fcm text; v_platform text;
  v_id uuid; v_role text; v_madrasa uuid; v_mobile text;
  v_channels jsonb := '[]'::jsonb;
  v_identity text; v_old_identity text; v_changed boolean := false;
  v_hash text; v_n int;
begin
  v_fcm := public.push_extract_fcm_token(p, p_token);
  if length(v_fcm) < 20 or length(v_fcm) > 4096
     or v_fcm ~ '[[:space:][:cntrl:]''"<>]' then
    raise exception 'ফোনের token ঠিক নয়।';
  end if;
  v_platform := lower(trim(coalesce(
    p->>'platform', p->>'os', 'android')));
  if v_platform not in ('android','ios','web') then
    v_platform := 'android';
  end if;

  select * into s from sessions
   where token = p_token and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;

  -- পরিচয় আগে ঠিক করা (সীমা যাচাই ও বাঁধন দুটোতেই লাগবে)
  if s.kind = 'guardian' then
    v_role := 'guardian';
    v_madrasa := s.madrasa_id;
    v_mobile := right(normalize_mobile(s.guardian_mobile), 11);
    if v_madrasa is null or length(v_mobile) <> 11
       or not exists (select 1 from madrasas
                       where id = v_madrasa and is_active) then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    v_identity := 'guardian:' || v_madrasa::text || ':' || v_mobile;
  else
    a := session_admin(p_token);
    if a.id is null then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    v_role := a.role;
    v_madrasa := a.madrasa_id;   -- super_admin হলে null
    v_identity := 'admin:' || a.id::text;
  end if;

  -- ----- সীমা যাচাই -----
  v_hash := md5(v_fcm);
  select case when role = 'guardian'
              then 'guardian:' || madrasa_id::text || ':'
                   || guardian_mobile
              else 'admin:' || admin_user_id::text end
    into v_old_identity
    from public.app_devices where fcm_token = v_fcm;
  v_changed := v_old_identity is not null
               and v_old_identity <> v_identity;
  if v_changed then
    -- একই ফোনে user বদল বৈধ, কিন্তু বারবার পরিচয় বদল নয়
    select count(*) into v_n
      from public.app_device_register_log
     where token_hash = v_hash and identity_changed
       and created_at > now() - interval '1 hour';
    if v_n >= 4 then
      raise exception 'এই ফোনে অনেকবার হিসাব বদল হয়েছে। একটু পরে আবার চেষ্টা করুন।';
    end if;
    select count(*) into v_n
      from public.app_device_register_log
     where token_hash = v_hash and identity_changed
       and created_at > now() - interval '24 hours';
    if v_n >= 12 then
      raise exception 'এই ফোনে আজ অনেকবার হিসাব বদল হয়েছে। কাল আবার চেষ্টা করুন।';
    end if;
  end if;
  if v_old_identity is distinct from v_identity then
    -- এক পরিচয়ে ঘণ্টায় ১০টির বেশি আলাদা token নয়
    select count(distinct token_hash) into v_n
      from public.app_device_register_log
     where identity_key = v_identity
       and token_hash <> v_hash
       and created_at > now() - interval '1 hour';
    if v_n >= 10 then
      raise exception 'অনেকগুলো ফোন যোগ করার চেষ্টা হয়েছে। একটু পরে আবার চেষ্টা করুন।';
    end if;
  end if;

  -- ----- বাঁধন বসানো -----
  insert into public.app_devices
    (fcm_token, madrasa_id, role, admin_user_id, guardian_mobile,
     platform, app_version)
  values (v_fcm, v_madrasa, v_role,
          case when v_role = 'guardian' then null else a.id end,
          case when v_role = 'guardian' then v_mobile end,
          v_platform,
          left(coalesce(p->>'app_version', p->>'appVersion',
                        p->>'version', ''), 40))
  on conflict (fcm_token) do update
     set madrasa_id = excluded.madrasa_id, role = excluded.role,
         admin_user_id = excluded.admin_user_id,
         guardian_mobile = excluded.guardian_mobile,
         platform = excluded.platform,
         app_version = excluded.app_version,
         is_active = true, invalid_reason = '',
         register_count = public.app_devices.register_count + 1,
         last_seen_at = now(), updated_at = now()
  returning id into v_id;

  -- এক পরিচয়ে সর্বোচ্চ ৫টি সক্রিয় ফোন; বেশি হলে পুরোনোটা বন্ধ
  if v_role = 'guardian' then
    update public.app_devices set is_active = false,
           invalid_reason = 'device_limit', updated_at = now()
     where id in (
       select id from public.app_devices
        where is_active and role = 'guardian'
          and madrasa_id = v_madrasa
          and guardian_mobile = v_mobile
        order by last_seen_at desc, created_at desc
        offset 5);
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
    update public.app_devices set is_active = false,
           invalid_reason = 'device_limit', updated_at = now()
     where id in (
       select id from public.app_devices
        where is_active and admin_user_id = a.id
        order by last_seen_at desc, created_at desc
        offset 5);
    v_channels := jsonb_build_array(v_role);
    if v_role = 'teacher' then
      v_channels := v_channels || '["teachers"]'::jsonb;
    end if;
  end if;

  insert into public.app_device_register_log
    (token_hash, identity_key, identity_changed)
  values (v_hash, v_identity, v_changed);
  delete from public.app_device_register_log
   where created_at < now() - interval '7 days';

  return jsonb_build_object(
    'ok', true,
    'registered', true,
    'device_id', v_id,
    'role', v_role,
    'madrasa_id', v_madrasa,
    'topics', case when v_madrasa is null then '[]'::jsonb
                   else jsonb_build_array(
                     'pa_inst_' || v_madrasa::text || '_public')
              end,
    'channels', v_channels);
end $$;
grant execute on function public.app_register_device(uuid, jsonb)
  to anon, authenticated;

-- আকার ২: app_register_device(p_token, p_fcm_token)
create or replace function public.app_register_device(
  p_token uuid, p_fcm_token text) returns jsonb
language sql security definer set search_path = public as $$
  select public.app_register_device(
    p_token, jsonb_build_object('fcm_token', p_fcm_token))
$$;
grant execute on function public.app_register_device(uuid, text)
  to anon, authenticated;

-- আকার ৩: app_register_device(p) — সব এক মোড়কে
-- p = {"p_token":"<সেশন>","fcm_token":"..."} অথবা
--     {"token":"<সেশন>","device_token":"..."} ইত্যাদি
create or replace function public.app_register_device(p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_session uuid;
begin
  v_session := public.push_extract_session_token(p);
  if v_session is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  return public.app_register_device(v_session, p);
end $$;
grant execute on function public.app_register_device(jsonb)
  to anon, authenticated;

-- ---------- অ্যাপ: লগআউটে ফোন বাদ (aliasসহ) ----------
-- শুধু নিজের বাঁধনই বাদ যাবে (আগের নিয়মই আছে)।
create or replace function public.app_unregister_device(
  p_token uuid, p_fcm_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s sessions; a admin_users; v_n int := 0; v_fcm text;
begin
  v_fcm := trim(coalesce(p_fcm_token, ''));
  select * into s from sessions
   where token = p_token and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if s.kind = 'guardian' then
    update public.app_devices set is_active = false,
           updated_at = now()
     where fcm_token = v_fcm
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
     where fcm_token = v_fcm and admin_user_id = a.id;
  end if;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'removed', v_n);
end $$;
grant execute on function public.app_unregister_device(uuid, text)
  to anon, authenticated;

create or replace function public.app_unregister_device(
  p_token uuid, p jsonb) returns jsonb
language sql security definer set search_path = public as $$
  select public.app_unregister_device(
    p_token, public.push_extract_fcm_token(p, p_token))
$$;
grant execute on function public.app_unregister_device(uuid, jsonb)
  to anon, authenticated;

create or replace function public.app_unregister_device(p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_session uuid;
begin
  v_session := public.push_extract_session_token(p);
  if v_session is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  return public.app_unregister_device(
    v_session, public.push_extract_fcm_token(p, v_session));
end $$;
grant execute on function public.app_unregister_device(jsonb)
  to anon, authenticated;

-- ============================================================
-- audience -> ফোন (step51-এর সব kind রেখে নতুন ৩টি যোগ):
--   guardian_mobile        — মোবাইল নম্বর ধরে অভিভাবক
--                            (ভর্তি সিদ্ধান্তে ছাত্র নাও থাকতে পারে)
--   diary_comment          — ডায়েরি মন্তব্য পড়তে পারবেন যাঁরা
--   event_fee_due_guardians— ইভেন্টের বাকি দাবির অভিভাবক
-- ============================================================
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
             right(public.normalize_mobile(st.guardian_mobile), 11);
  elsif v_kind = 'guardian_mobile' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'guardian'
        and d.madrasa_id = p_madrasa_id
        and d.guardian_mobile = right(public.normalize_mobile(
              coalesce(p_audience->>'guardian_mobile','')), 11)
        and length(d.guardian_mobile) = 11;
  elsif v_kind = 'guardian_class' then
    return query
      select distinct d.* from public.app_devices d
       join public.students st
         on st.madrasa_id = p_madrasa_id and st.is_active
        and st.class_id = nullif(p_audience->>'class_id','')::uuid
        and right(public.normalize_mobile(st.guardian_mobile), 11)
            = d.guardian_mobile
       where d.is_active and d.role = 'guardian'
         and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'jamaat_group' then
    return query
      select distinct d.* from public.app_devices d
       where d.is_active and d.madrasa_id = p_madrasa_id
         and (nullif(p_audience->>'exclude_admin_user_id','')
                is null
              or d.admin_user_id is distinct from
                 nullif(p_audience->>'exclude_admin_user_id',
                        '')::uuid)
         and (nullif(p_audience->>'exclude_guardian_mobile','')
                is null
              or d.role <> 'guardian'
              or d.guardian_mobile is distinct from
                 nullif(p_audience->>'exclude_guardian_mobile',''))
         and (
           (d.role = 'guardian' and exists (
              select 1 from public.students st
               where st.madrasa_id = p_madrasa_id and st.is_active
                 and st.class_id
                     = nullif(p_audience->>'class_id','')::uuid
                 and right(public.normalize_mobile(
                             st.guardian_mobile), 11)
                     = d.guardian_mobile))
           or (d.role = 'teacher' and exists (
              select 1 from public.teacher_classes tc
               where tc.admin_user_id = d.admin_user_id
                 and tc.class_id
                     = nullif(p_audience->>'class_id','')::uuid
                 and tc.madrasa_id = p_madrasa_id))
           or d.role = 'muhtamim'
           or exists (select 1
                        from public.user_module_permissions ump
                       where ump.admin_user_id = d.admin_user_id
                         and ump.module_key = 'jamaat_group'));
  elsif v_kind = 'diary_comment' then
    -- admin_diary_comments-এর একই অনুমতি: মুহতামিম, 'diary'
    -- দায়িত্বপ্রাপ্ত, ডায়েরি যিনি দিয়েছেন, জামাতের শিক্ষক
    return query
      select distinct d.* from public.app_devices d
       join public.admin_users a
         on a.id = d.admin_user_id and a.is_active
        and a.madrasa_id = p_madrasa_id
       where d.is_active and d.madrasa_id = p_madrasa_id
         and (a.role = 'muhtamim'
              or public.has_duty(a, 'diary')
              or a.id = nullif(p_audience->>'created_by','')::uuid
              or (a.role = 'teacher' and exists (
                    select 1 from public.teacher_classes tc
                     where tc.admin_user_id = a.id
                       and tc.madrasa_id = p_madrasa_id
                       and tc.class_id =
                           nullif(p_audience->>'class_id',
                                  '')::uuid)));
  elsif v_kind = 'event_fee_due_guardians' then
    return query
      select distinct d.* from public.app_devices d
       join public.event_fee_claims cl
         on cl.event_fee_id =
              nullif(p_audience->>'event_fee_id','')::uuid
        and cl.madrasa_id = p_madrasa_id
        and cl.status in ('due','pending')
       join public.students st
         on st.id = cl.student_id and st.is_active
        and right(public.normalize_mobile(st.guardian_mobile), 11)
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
    return query
      select d.* from public.app_devices d
       join public.admin_users a on a.id = d.admin_user_id
        and a.is_active
       where d.is_active and d.madrasa_id = p_madrasa_id
         and (a.role = any (select jsonb_array_elements_text(
                coalesce(p_audience->'roles','[]'::jsonb)))
              or (nullif(p_audience->>'duty','') is not null
                  and public.has_duty(a, p_audience->>'duty')));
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

-- ============================================================
-- নতুন trigger-গুলো। কোনোটাই মূল সেভ আটকাবে না।
-- ============================================================

-- ---------- ফি রসিদ (সাধারণ + ইভেন্ট) -> অভিভাবক ----------
-- বিকাশ মঞ্জুর হলেও fee_payments-এই রসিদ বসে, তাই এক
-- trigger-এই সব রসিদ; আলাদা করে বিকাশ-মঞ্জুর push নেই
-- (দুইবার যেত)।
create or replace function public.push_on_fee_payment()
returns trigger language plpgsql security definer
set search_path = public as $$
declare st students; v_event uuid;
begin
  begin
    if new.created_at < now() - interval '1 day' then
      return new;   -- backup restore-এর পুরোনো রসিদ
    end if;
    select * into st from students where id = new.student_id;
    if st.id is null then return new; end if;
    select event_fee_id into v_event
      from event_fee_claims where id = new.event_claim_id;
    perform public.push_enqueue(
      new.madrasa_id,
      case when new.event_claim_id is not null
           then 'event_fee_receipt' else 'fee_receipt' end,
      'fee_receipt:' || new.id::text,
      case when new.event_claim_id is not null
           then 'ইভেন্ট ফি পরিশোধের রসিদ'
           else 'ফি পরিশোধের রসিদ' end,
      left(st.name || ' — ' || new.title || ' ৳'
           || trim_scale(new.amount)::text
           || case when coalesce(new.receipt_no,'') <> ''
                   then ' (রসিদ ' || new.receipt_no || ')'
                   else '' end, 300),
      jsonb_build_object(
        'type', case when new.event_claim_id is not null
                     then 'event_fee' else 'fee_receipt' end,
        'payment_id', new.id, 'receipt_no', new.receipt_no,
        'student_id', new.student_id, 'amount', new.amount,
        'event_claim_id', new.event_claim_id,
        'event_fee_id', v_event, 'status', 'paid'),
      jsonb_build_object('kind', 'guardian_student',
                         'student_id', new.student_id));
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_fee_payment()
  from public, anon, authenticated;
drop trigger if exists fee_payments_push on public.fee_payments;
create trigger fee_payments_push
  after insert on public.fee_payments
  for each row execute function public.push_on_fee_payment();

-- ---------- ইভেন্ট ফি দাবি/মওকুফ -> অভিভাবক ----------
-- পরিশোধের খবর fee_payments trigger-এ যায়, এখানে নয়।
create or replace function public.push_on_event_fee_claim()
returns trigger language plpgsql security definer
set search_path = public as $$
declare e event_fees; st students;
begin
  begin
    select * into e from event_fees where id = new.event_fee_id;
    select * into st from students where id = new.student_id;
    if e.id is null or st.id is null then return new; end if;
    if tg_op = 'INSERT' then
      if new.status <> 'due'
         or new.created_at < now() - interval '1 day' then
        return new;
      end if;
      perform public.push_enqueue(
        new.madrasa_id, 'event_fee_due',
        'event_fee_due:' || new.id::text,
        'নতুন ইভেন্ট ফি: ' || left(e.title, 120),
        left(st.name || ' — ৳' || trim_scale(new.amount)::text
             || case when e.due_date is not null
                     then ' (শেষ তারিখ ' || e.due_date::text || ')'
                     else '' end, 300),
        jsonb_build_object('type', 'event_fee',
                           'event_fee_id', e.id,
                           'event_claim_id', new.id,
                           'student_id', new.student_id,
                           'amount', new.amount, 'status', 'due'),
        jsonb_build_object('kind', 'guardian_student',
                           'student_id', new.student_id));
    elsif old.status <> 'waived' and new.status = 'waived' then
      perform public.push_enqueue(
        new.madrasa_id, 'event_fee_waived',
        'event_fee_waived:' || new.id::text || ':'
          || (select count(*) + 1 from public.push_outbox
               where dedupe_key like
                     'event_fee_waived:' || new.id::text || ':%')::text,
        'ইভেন্ট ফি মওকুফ হয়েছে',
        left(st.name || ' — ' || e.title, 300),
        jsonb_build_object('type', 'event_fee',
                           'event_fee_id', e.id,
                           'event_claim_id', new.id,
                           'student_id', new.student_id,
                           'status', 'waived'),
        jsonb_build_object('kind', 'guardian_student',
                           'student_id', new.student_id));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_event_fee_claim()
  from public, anon, authenticated;
drop trigger if exists event_fee_claims_push
  on public.event_fee_claims;
create trigger event_fee_claims_push
  after insert or update of status on public.event_fee_claims
  for each row execute function public.push_on_event_fee_claim();

-- ---------- ইভেন্ট আবার খুললে -> বাকি থাকা অভিভাবক ----------
create or replace function public.push_on_event_fee_reopen()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  begin
    if coalesce(old.is_open, false) = false
       and coalesce(new.is_open, false) = true then
      perform public.push_enqueue(
        new.madrasa_id, 'event_fee_reopen',
        'event_fee_reopen:' || new.id::text || ':'
          || (select count(*) + 1 from public.push_outbox
               where dedupe_key like
                     'event_fee_reopen:' || new.id::text || ':%')::text,
        'ইভেন্ট ফি আবার চালু: ' || left(new.title, 120),
        left('৳' || trim_scale(new.amount)::text
             || case when new.due_date is not null
                     then ' (শেষ তারিখ ' || new.due_date::text || ')'
                     else '' end, 300),
        jsonb_build_object('type', 'event_fee',
                           'event_fee_id', new.id,
                           'amount', new.amount, 'status', 'due'),
        jsonb_build_object('kind', 'event_fee_due_guardians',
                           'event_fee_id', new.id));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_event_fee_reopen()
  from public, anon, authenticated;
drop trigger if exists event_fees_push on public.event_fees;
create trigger event_fees_push
  after update of is_open on public.event_fees
  for each row execute function public.push_on_event_fee_reopen();

-- ---------- বিকাশ জমা -> অ্যাডমিন; বাতিল -> অভিভাবক ----------
-- মঞ্জুরের খবর রসিদ trigger-এ যায়। TrxID push-এ যায় না।
create or replace function public.push_on_bkash_submission()
returns trigger language plpgsql security definer
set search_path = public as $$
declare st students;
begin
  begin
    select * into st from students where id = new.student_id;
    if st.id is null then return new; end if;
    if tg_op = 'INSERT' then
      if new.status <> 'pending'
         or new.created_at < now() - interval '1 day' then
        return new;
      end if;
      perform public.push_enqueue(
        new.madrasa_id, 'bkash_submission',
        'bkash_submission:' || new.id::text,
        'নতুন বিকাশ জমা যাচাই বাকি',
        left(st.name || ' — '
             || coalesce(nullif(new.fee_title,''), 'ফি')
             || ' ৳' || trim_scale(new.amount)::text, 300),
        jsonb_build_object('type', 'bkash_submission',
                           'bkash_submission_id', new.id,
                           'student_id', new.student_id,
                           'event_claim_id', new.event_claim_id,
                           'status', 'pending'),
        jsonb_build_object('kind', 'admins',
          'roles', jsonb_build_array('muhtamim','accountant'),
          'duty', 'bkash'));
    elsif old.status = 'pending' and new.status = 'rejected' then
      perform public.push_enqueue(
        new.madrasa_id, 'bkash_rejected',
        'bkash_rejected:' || new.id::text,
        'বিকাশ জমা বাতিল হয়েছে',
        left(st.name || ' — '
             || coalesce(nullif(new.fee_title,''), 'ফি')
             || case when coalesce(new.decision_note,'') <> ''
                     then ': ' || new.decision_note
                     else '। প্রতিষ্ঠানে যোগাযোগ করুন।' end, 300),
        jsonb_build_object('type', 'bkash_rejected',
                           'bkash_submission_id', new.id,
                           'student_id', new.student_id,
                           'event_claim_id', new.event_claim_id,
                           'status', 'rejected'),
        jsonb_build_object('kind', 'guardian_student',
                           'student_id', new.student_id));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_bkash_submission()
  from public, anon, authenticated;
drop trigger if exists bkash_submissions_push
  on public.bkash_submissions;
create trigger bkash_submissions_push
  after insert or update of status on public.bkash_submissions
  for each row execute function public.push_on_bkash_submission();

-- ---------- ভর্তি: আবেদন -> অ্যাডমিন; সিদ্ধান্ত -> অভিভাবক ----------
-- সিদ্ধান্তের push মোবাইল নম্বর ধরে যায়: বাতিল হলে ছাত্রই
-- নেই, মঞ্জুর হলে অভিভাবক আগে থেকে অন্য সন্তানের জন্য
-- register করে থাকলে পাবেন (নতুন অভিভাবকের ফোন তখনো বাঁধা
-- থাকে না — সেটা অ্যাপে লগইনের পর register হলেই ঠিক হবে)।
create or replace function public.push_on_admission()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  begin
    if tg_op = 'INSERT' then
      if new.status <> 'pending'
         or new.created_at < now() - interval '1 day' then
        return new;
      end if;
      perform public.push_enqueue(
        new.madrasa_id, 'admission_application',
        'admission_application:' || new.id::text,
        'নতুন ভর্তির আবেদন এসেছে',
        left(new.student_name
             || case when coalesce(new.class_name,'') <> ''
                     then ' — ' || new.class_name else '' end, 300),
        jsonb_build_object('type', 'admission',
                           'application_id', new.id,
                           'status', 'pending'),
        jsonb_build_object('kind', 'admins',
          'roles', jsonb_build_array('muhtamim','accountant'),
          'duty', 'students'));
    elsif old.status = 'pending'
          and new.status in ('approved','rejected') then
      perform public.push_enqueue(
        new.madrasa_id, 'admission_decision',
        'admission_decision:' || new.id::text || ':' || new.status,
        case when new.status = 'approved'
             then 'ভর্তি মঞ্জুর হয়েছে'
             else 'ভর্তির আবেদনের সিদ্ধান্ত' end,
        left(new.student_name
             || case when new.status = 'approved'
                     then ' — ভর্তি মঞ্জুর হয়েছে।'
                     else ' — আবেদনটি মঞ্জুর হয়নি।'
                          || ' প্রতিষ্ঠানে যোগাযোগ করুন।' end, 300),
        jsonb_build_object('type', 'admission_decision',
                           'application_id', new.id,
                           'student_id', new.created_student_id,
                           'status', new.status),
        jsonb_build_object('kind', 'guardian_mobile',
                           'guardian_mobile', new.guardian_mobile));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_admission()
  from public, anon, authenticated;
drop trigger if exists admission_applications_push
  on public.admission_applications;
create trigger admission_applications_push
  after insert or update of status
  on public.admission_applications
  for each row execute function public.push_on_admission();

-- ---------- ডায়েরি মন্তব্য (অভিভাবকের) -> শিক্ষক/অ্যাডমিন ----------
-- মন্তব্য শুধু অভিভাবকই দেন (শিক্ষকের উত্তর দেওয়ার ব্যবস্থা
-- DB-তে নেই), তাই push যায় যাঁরা মন্তব্য পড়তে পারেন তাঁদের
-- কাছে। মন্তব্য বদলালে আবার push নয়।
create or replace function public.push_on_diary_comment()
returns trigger language plpgsql security definer
set search_path = public as $$
declare d diary_entries; st students; v_class uuid;
begin
  begin
    if new.created_at < now() - interval '1 day' then
      return new;
    end if;
    select * into d from diary_entries
     where id = new.diary_entry_id;
    select * into st from students where id = new.student_id;
    if d.id is null or st.id is null then return new; end if;
    v_class := coalesce(d.class_id, st.class_id);
    perform public.push_enqueue(
      new.madrasa_id, 'diary_comment',
      'diary_comment:' || new.id::text,
      'ডায়েরিতে নতুন মন্তব্য',
      left(st.name || ': ' || new.body, 300),
      jsonb_build_object('type', 'diary_comment',
                         'diary_id', d.id,
                         'diary_entry_id', d.id,
                         'comment_id', new.id,
                         'student_id', new.student_id,
                         'class_id', v_class),
      jsonb_build_object('kind', 'diary_comment',
                         'diary_entry_id', d.id,
                         'class_id', v_class,
                         'created_by', d.created_by));
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_diary_comment()
  from public, anon, authenticated;
drop trigger if exists diary_comments_push
  on public.diary_comments;
create trigger diary_comments_push
  after insert on public.diary_comments
  for each row execute function public.push_on_diary_comment();

-- ============================================================
-- পুরনো trigger হালনাগাদ: restore-এর পুরোনো সারিতে push নয়
-- + data-তে related id। আচরণ অন্যথায় step50/51-এর মতোই।
-- ============================================================

create or replace function public.push_on_notice()
returns trigger language plpgsql security definer
set search_path = public as $$
declare v_audience jsonb;
begin
  begin
    if new.created_at < now() - interval '1 day' then
      return new;
    end if;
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
                         'audience', new.audience,
                         'class_id', new.audience_class_id,
                         'student_id', new.audience_student_id,
                         'teacher_id', new.audience_teacher_id),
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

create or replace function public.push_on_diary()
returns trigger language plpgsql security definer
set search_path = public as $$
declare v_audience jsonb; v_what text;
begin
  begin
    if new.created_at < now() - interval '1 day' then
      return new;
    end if;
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
                         'diary_entry_id', new.id,
                         'student_id', new.student_id,
                         'class_id', new.class_id,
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

create or replace function public.push_on_complaint()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  begin
    if tg_op = 'INSERT' then
      if new.created_at < now() - interval '1 day' then
        return new;
      end if;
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
          || (select count(*) + 1 from public.push_outbox
               where dedupe_key like
                     'result:' || new.id::text || ':%')::text,
        'ফলাফল প্রকাশ হয়েছে',
        left(new.name, 200),
        jsonb_build_object('type', 'result', 'exam_id', new.id,
                           'class_id', new.class_id),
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

create or replace function public.push_on_leave()
returns trigger language plpgsql security definer
set search_path = public as $$
declare st students;
begin
  begin
    select * into st from students where id = new.student_id;
    if tg_op = 'INSERT' then
      if new.created_at < now() - interval '1 day' then
        return new;
      end if;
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

create or replace function public.push_on_jamaat_group()
returns trigger language plpgsql security definer
set search_path = public as $$
declare v_class text;
begin
  begin
    if to_regclass('public.push_outbox') is null then
      return new;
    end if;
    if new.created_at < now() - interval '1 day' then
      return new;
    end if;
    select name || case when coalesce(section,'') = ''
                        then '' else ' ' || section end
      into v_class
      from public.classes where id = new.class_id;
    perform public.push_enqueue(
      new.madrasa_id, 'jamaat_group',
      'jamaat_group:' || new.id::text,
      coalesce(v_class, 'জামাত') || ' গ্রুপ',
      left(new.sender_name || ': ' || new.body, 300),
      jsonb_build_object('type', 'jamaat_group',
                         'class_id', new.class_id,
                         'message_id', new.id),
      jsonb_build_object(
        'kind', 'jamaat_group', 'class_id', new.class_id,
        'exclude_admin_user_id', new.sender_admin_user_id,
        'exclude_guardian_mobile', new.sender_guardian_mobile));
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_jamaat_group()
  from public, anon, authenticated;
drop trigger if exists jamaat_group_messages_push
  on public.jamaat_group_messages;
create trigger jamaat_group_messages_push
  after insert on public.jamaat_group_messages
  for each row execute function public.push_on_jamaat_group();

-- ============================================================
-- Scheduler: push নিজে নিজে যাবে, অ্যাপের ping লাগবে না
--   ক) outbox insert -> push_wake_dispatch() -> pg_net POST
--      https://pathangon.com/api/push-send
--      header x-push-secret (Vault থেকে পড়া, ৫ সেকেন্ড throttle)
--   খ) pg_cron প্রতি মিনিটে push_wake_dispatch(true)
--      (retry-এর সময় হলে / processing আটকে থাকলে ধরবে;
--       পাঠানোর মতো সারি না থাকলে ডাকই যাবে না)
--
-- ★ Secret হাতে copy করতে হবে না: নিচে DB নিজে শক্ত
--   secret তৈরি করে private.push_dispatch_secret-এ রাখে
--   (শুধু security-definer function পড়তে পারে; anon/
--   authenticated/service_role-এরও সরাসরি table access
--   নেই)। push-send service-role RPC
--   push_dispatch_secret_verify(p_secret) দিয়ে hash মিলিয়ে
--   যাচাই করে। আগের Vault/env পথ থাকলে backward-compatible
--   হিসেবে চলবে, কিন্তু বাধ্যতামূলক নয়। এই ফাইল আবার
--   চালালে বিদ্যমান secret বদলাবে না। Rotation দরকার হলে
--   service-role/DB owner push_dispatch_secret_rotate()
--   চালাবেন—নতুন secret DB-তেই তৈরি হবে, value দেখা যাবে
--   না; পুরোনো DB secret তখনই বাতিল।
--
-- Extension (pg_cron/pg_net) চালু করতে না পারলে এই ধাপ
-- fail হবে না: notice দিয়ে বাকিটা বসে যাবে। তখন Dashboard
-- -> Database -> Extensions থেকে pg_cron ও pg_net চালু করে
-- এই ফাইল আবার চালালেই cron job বসে যাবে (idempotent)।
-- ============================================================

-- ---------- extension (না পারলে notice, fail নয়) ----------
do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then
    raise notice 'pg_cron চালু হয়নি (%): Dashboard থেকে চালু করে step54 আবার চালান', sqlerrm;
  end;
  begin
    create extension if not exists pg_net;
  exception when others then
    raise notice 'pg_net চালু হয়নি (%): Dashboard থেকে চালু করে step54 আবার চালান', sqlerrm;
  end;
end $$;


-- ---------- DB-তৈরি dispatch secret (private store) ----------
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create table if not exists private.push_dispatch_secret (
  id int primary key check (id = 1),
  secret_value text not null,
  secret_hash text not null,
  created_at timestamptz not null default now(),
  rotated_at timestamptz
);
alter table private.push_dispatch_secret enable row level security;
revoke all on table private.push_dispatch_secret
  from public, anon, authenticated, service_role;
-- প্রথম run-এই তৈরি; rerun-এ on conflict do nothing বলে
-- বিদ্যমান secret অকারণে বদলায় না। Value select করা হয় না।
do $$
declare v_secret text;
begin
  v_secret := 'pa_push_' || encode(
    extensions.gen_random_bytes(32), 'hex');
  insert into private.push_dispatch_secret
    (id, secret_value, secret_hash)
  values (1, v_secret,
    encode(extensions.digest(v_secret, 'sha256'), 'hex'))
  on conflict (id) do nothing;
end $$;

-- push-send-এর যাচাই: শুধু service_role; hash মিললেই true।
-- পুরোনো Vault secret থাকলে সেটাও গ্রহণযোগ্য (backward compat)।
create or replace function public.push_dispatch_secret_verify(
  p_secret text) returns boolean
language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_hash text; v_vault text;
begin
  if coalesce(p_secret, '') = '' then return false; end if;
  v_hash := encode(extensions.digest(p_secret, 'sha256'), 'hex');
  if exists (select 1 from private.push_dispatch_secret
              where id = 1 and secret_hash = v_hash) then
    return true;
  end if;
  begin
    execute 'select decrypted_secret from vault.decrypted_secrets'
         || ' where name = $1 limit 1'
      into v_vault using 'pathangon_push_dispatch_secret';
  exception when others then v_vault := null;
  end;
  return coalesce(v_vault, '') <> ''
     and encode(extensions.digest(v_vault, 'sha256'), 'hex') = v_hash;
end $$;
revoke execute on function
  public.push_dispatch_secret_verify(text)
  from public, anon, authenticated;
grant execute on function
  public.push_dispatch_secret_verify(text) to service_role;

-- নিরাপদ rotation: নতুন secret DB-তেই তৈরি, value ফেরত নয়।
create or replace function public.push_dispatch_secret_rotate()
returns boolean
language plpgsql security definer
set search_path = public, extensions as $$
declare v_secret text;
begin
  v_secret := 'pa_push_' || encode(
    extensions.gen_random_bytes(32), 'hex');
  insert into private.push_dispatch_secret
    (id, secret_value, secret_hash, rotated_at)
  values (1, v_secret,
    encode(extensions.digest(v_secret, 'sha256'), 'hex'), now())
  on conflict (id) do update
     set secret_value = excluded.secret_value,
         secret_hash = excluded.secret_hash,
         rotated_at = excluded.rotated_at;
  return true;
end $$;
revoke execute on function public.push_dispatch_secret_rotate()
  from public, anon, authenticated;
grant execute on function public.push_dispatch_secret_rotate()
  to service_role;

-- ---------- throttle-এর হিসাব (একটাই সারি) ----------
create table if not exists public.push_dispatch_state (
  id int primary key check (id = 1),
  last_wake_at timestamptz,
  last_wake_source text not null default '',
  wake_count bigint not null default 0,
  updated_at timestamptz not null default now()
);
insert into public.push_dispatch_state (id) values (1)
on conflict (id) do nothing;
alter table public.push_dispatch_state
  enable row level security;
revoke all on table public.push_dispatch_state
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.push_dispatch_state to service_role;

-- ---------- wake: secret পড়ে push-send ডাকা ----------
-- p_force=true শুধু cron-এর জন্য (throttle বাদ, কিন্তু
-- পাঠানোর মতো সারি ও secret — দুটোই লাগবে)।
-- যেকোনো ব্যর্থতায় false ফেরত, মূল সেভ কখনো আটকাবে না।
create or replace function public.push_wake_dispatch(
  p_force boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_secret text; v_claimed int;
  v_source text := case when p_force then 'cron' else 'wake' end;
begin
  -- পাঠানোর মতো সারি না থাকলে ডাক নয় (cron প্রতি মিনিটে
  -- এলেও খালি outbox-এ endpoint ডাকা হবে না)
  if not exists (
    select 1 from public.push_outbox
     where (status = 'pending' and next_attempt_at <= now())
        or (status = 'processing'
            and locked_at < now() - interval '10 minutes'))
  then
    return false;
  end if;

  -- একই সময়ে আরেকটা wake চললে অপেক্ষা না করে বাদ
  -- (মূল সেভ যেন তালায় আটকে না থাকে; ওই wake-ই সব
  -- pending নেবে, বাকিটা পরের মিনিটের cron ধরবে)
  if not pg_try_advisory_xact_lock(727272, 54) then
    return false;
  end if;

  -- secret DB-র private store থেকে; না থাকলে পুরোনো Vault
  select secret_value into v_secret
    from private.push_dispatch_secret where id = 1;
  if coalesce(v_secret, '') = '' then
    begin
      execute 'select decrypted_secret from vault.decrypted_secrets'
           || ' where name = $1 limit 1'
        into v_secret using 'pathangon_push_dispatch_secret';
    exception when others then
      return false;
    end;
  end if;
  if coalesce(v_secret, '') = '' then
    return false;
  end if;

  -- throttle: ৫ সেকেন্ডে একবারের বেশি wake নয় (cron বাদে)
  insert into public.push_dispatch_state
    (id, last_wake_at, last_wake_source, wake_count, updated_at)
  values (1, clock_timestamp(), v_source, 1, clock_timestamp())
  on conflict (id) do update
     set last_wake_at = excluded.last_wake_at,
         last_wake_source = excluded.last_wake_source,
         wake_count = public.push_dispatch_state.wake_count + 1,
         updated_at = excluded.updated_at
   where p_force
      or public.push_dispatch_state.last_wake_at is null
      or public.push_dispatch_state.last_wake_at
         <= clock_timestamp() - interval '5 seconds'
  returning id into v_claimed;
  if v_claimed is null then
    return false;   -- throttle-এ আটকেছে
  end if;

  -- pg_net: অনুরোধ queue-তে যায়, মূল transaction commit
  -- হলেই পাঠানো হয়; ব্যর্থ হলেও মূল সেভ আটকাবে না
  begin
    execute 'select net.http_post(url := $1, body := $2,'
         || ' headers := $3, timeout_milliseconds := $4)'
      using 'https://pathangon.com/api/push-send',
            jsonb_build_object('source', 'db_' || v_source),
            jsonb_build_object(
              'Content-Type', 'application/json',
              'x-push-secret', v_secret),
            10000;
  exception when others then
    return false;
  end;
  return true;
end $$;
revoke execute on function public.push_wake_dispatch(boolean)
  from public, anon, authenticated;
grant execute on function public.push_wake_dispatch(boolean)
  to service_role;

-- ---------- outbox insert হলেই wake (statement-এ একবার) ----------
create or replace function public.push_wake_on_outbox()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  begin
    perform public.push_wake_dispatch(false);
  exception when others then null;
  end;
  return null;
end $$;
revoke execute on function public.push_wake_on_outbox()
  from public, anon, authenticated;
drop trigger if exists push_outbox_wake on public.push_outbox;
create trigger push_outbox_wake
  after insert on public.push_outbox
  for each statement
  execute function public.push_wake_on_outbox();

-- ---------- প্রতি মিনিটের cron job (idempotent) ----------
-- আগের একই নামের job থাকলে সরিয়ে নতুন করে বসায়, তাই
-- বারবার চালালেও job একটাই থাকে। pg_cron না থাকলে বাদ।
do $$
begin
  if to_regclass('cron.job') is null then
    raise notice 'pg_cron নেই: cron job বসেনি, extension চালু করে step54 আবার চালান';
    return;
  end if;
  begin
    execute 'select cron.unschedule(jobid) from cron.job'
         || ' where jobname = $1'
      using 'pathangon_push_dispatch';
    execute 'select cron.schedule($1, $2, $3)'
      using 'pathangon_push_dispatch', '* * * * *',
            'select public.push_wake_dispatch(true)';
  exception when others then
    raise notice 'cron job বসেনি (%): pg_cron চালু আছে কিনা দেখে step54 আবার চালান', sqlerrm;
  end;
end $$;

-- ---------- scheduler অবস্থা (যাচাই/diagnostic-এর জন্য) ----------
-- dispatch_secret_set true মানে DB secret তৈরি। পুরোনো
-- vault_secret_set নামটাও একই অর্থে রাখা (backward compat)।
-- Secret-এর value এখানে কখনো আসে না।
create or replace function public.push_scheduler_status()
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  v jsonb := jsonb_build_object(
    'pg_cron_ext', exists (select 1 from pg_extension
                            where extname = 'pg_cron'),
    'pg_net_ext', exists (select 1 from pg_extension
                           where extname = 'pg_net'),
    'cron_job', false,
    'vault_secret_set', false,
    'dispatch_secret_set', false);
  v_bool boolean;
begin
  begin
    execute 'select exists (select 1 from cron.job'
         || ' where jobname = $1 and schedule = $2 and active)'
      into v_bool using 'pathangon_push_dispatch', '* * * * *';
    v := v || jsonb_build_object(
      'cron_job', coalesce(v_bool, false));
  exception when others then null;
  end;
  v_bool := exists (select 1 from private.push_dispatch_secret
                     where id = 1 and secret_value <> '');
  if not coalesce(v_bool, false) then
    begin
      execute 'select exists (select 1 from vault.secrets'
           || ' where name = $1)'
        into v_bool using 'pathangon_push_dispatch_secret';
    exception when others then v_bool := false;
    end;
  end if;
  v := v || jsonb_build_object(
    'vault_secret_set', coalesce(v_bool, false),
    'dispatch_secret_set', coalesce(v_bool, false));
  return v;
end $$;
revoke execute on function public.push_scheduler_status()
  from public, anon, authenticated;
grant execute on function public.push_scheduler_status()
  to service_role;

-- PostgREST schema cache নতুন function আকার চিনুক
notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select 'step54' as step,
  to_regclass('public.app_device_register_log') is not null
    as register_log_tbl,
  (select relrowsecurity from pg_class
    where oid = 'public.app_device_register_log'::regclass)
    as register_log_rls,
  not has_table_privilege('anon',
    'public.app_device_register_log', 'select')
    as register_log_anon_blocked,
  to_regprocedure('public.app_register_device(uuid,jsonb)')
    is not null as register_fn,
  to_regprocedure('public.app_register_device(uuid,text)')
    is not null as register_text_fn,
  to_regprocedure('public.app_register_device(jsonb)')
    is not null as register_p_fn,
  to_regprocedure('public.app_unregister_device(uuid,jsonb)')
    is not null as unregister_p_fn,
  to_regprocedure('public.app_unregister_device(jsonb)')
    is not null as unregister_one_fn,
  has_function_privilege('anon',
    'public.app_register_device(uuid,jsonb)', 'execute')
    as register_anon_ok,
  not has_function_privilege('anon',
    'public.push_extract_fcm_token(jsonb,uuid)', 'execute')
    as extract_anon_blocked,
  not has_function_privilege('anon',
    'public.push_resolve_devices(uuid,jsonb)', 'execute')
    as resolve_anon_blocked,
  (select count(*) from pg_trigger
    where tgname in ('attendance_push','notices_push',
                     'diary_entries_push','complaints_push',
                     'exams_push','leave_applications_push',
                     'jamaat_group_messages_push',
                     'fee_payments_push','event_fee_claims_push',
                     'event_fees_push','bkash_submissions_push',
                     'admission_applications_push',
                     'diary_comments_push')
      and not tgisinternal) = 13 as triggers_ok,
  -- scheduler: সব ঘর true হতে হবে। dispatch_secret_set
  -- এই SQL-ই তৈরি করে—হাতে copy লাগে না। pg_cron/pg_net/
  -- cron_job false হলে extension চালু করে ফাইল আবার চালান।
  to_regclass('public.push_dispatch_state') is not null
    as dispatch_state_tbl,
  (select relrowsecurity from pg_class
    where oid = 'public.push_dispatch_state'::regclass)
    as dispatch_state_rls,
  not has_table_privilege('anon',
    'public.push_dispatch_state', 'select')
    as dispatch_state_anon_blocked,
  to_regprocedure('public.push_wake_dispatch(boolean)')
    is not null as wake_fn,
  not has_function_privilege('anon',
    'public.push_wake_dispatch(boolean)', 'execute')
    as wake_anon_blocked,
  exists (select 1 from pg_trigger
           where tgname = 'push_outbox_wake'
             and not tgisinternal) as outbox_wake_trigger,
  (public.push_scheduler_status()->>'pg_cron_ext')::boolean
    as pg_cron_ext,
  (public.push_scheduler_status()->>'pg_net_ext')::boolean
    as pg_net_ext,
  (public.push_scheduler_status()->>'cron_job')::boolean
    as cron_job_ok,
  (public.push_scheduler_status()->>'dispatch_secret_set')::boolean
    as dispatch_secret_set,
  to_regprocedure('public.push_dispatch_secret_verify(text)')
    is not null as dispatch_verify_fn,
  not has_function_privilege('anon',
    'public.push_dispatch_secret_verify(text)', 'execute')
    as dispatch_verify_anon_blocked,
  has_function_privilege('service_role',
    'public.push_dispatch_secret_verify(text)', 'execute')
    as dispatch_verify_service_ok;
