-- ============================================================
-- ধাপ ২১: অ্যাপ লগইন (slug ছাড়া এক ঘরে), লগইনে rate limit,
-- শিক্ষকের ক্লাসভিত্তিক অনুমতি
--
-- ১) app_login(p_identifier, p_pin, p_choice):
--    অ্যাপের একটাই ঘর — username অথবা মোবাইল + PIN।
--    অ্যাডমিন (muhtamim/accountant/teacher/super) ও অভিভাবক
--    দুটোই এই এক RPC দিয়ে ঢুকবে। ফেরতে টোকেন, ভূমিকা,
--    প্রতিষ্ঠান ও ধরন, slug, চালু মডিউল, সেশনের মেয়াদ।
--    একই username/মোবাইল একাধিক প্রতিষ্ঠানে PINসহ মিললে
--    আগে প্রতিষ্ঠান বেছে নেওয়ার তালিকা ফেরত আসবে
--    (code = 'choose_institution'); অ্যাপ choice_id বসিয়ে
--    আবার একই RPC ডাকবে, PIN আবার যাচাই হবে।
--    ট্রায়াল শেষ হলে code = 'trial_expired' + বার্তা +
--    payment_url; মেয়াদের তথ্য (subscription) শুধু
--    muhtamim-এর ফেরতে থাকবে, অন্য কারো নয়।
--    ভুল PIN-এ সাধারণ বার্তা — কোন প্রতিষ্ঠান/অ্যাকাউন্ট
--    আছে তা ফাঁস হয় না (তালিকা আসে PIN মেলার পরেই)।
--
-- ২) Rate limit: একই পরিচয়ে ১৫ মিনিটে ৫ বার ভুল হলে
--    কিছুক্ষণ লগইন বন্ধ (code = 'locked')। app_login,
--    login_admin, login_guardian — তিনটাতেই প্রযোজ্য।
--    এজন্য login_admin/login_guardian এখন ভুল হলে exception
--    না দিয়ে {ok:false, error:...} ফেরত দেয় (exception
--    দিলে ভুল চেষ্টার রেকর্ডটাই rollback হয়ে যেত)।
--    ওয়েবসাইটের js/api.js এই ok:false দেখে আগের মতোই
--    error দেখায়। ডিপ্লয়ের ক্রম: আগে js/api.js, তারপর
--    এই SQL — উল্টো করলে পুরনো ওয়েব লগইন ভাঙবে।
--
-- ৩) শিক্ষক অনুমতি: teacher_classes টেবিলে মুহতামিম ঠিক
--    করে দেবেন কোন শিক্ষক কোন ক্লাস/জামাতের। শিক্ষক শুধু
--    নিজের ক্লাসের হাজিরা ও নম্বর দেখতে/বসাতে পারবেন;
--    ফি/হিসাব আগের মতোই শিক্ষকের জন্য বন্ধ। মুহতামিম ও
--    হিসাবরক্ষকের কাজ আগের মতোই, কিছু বদলায়নি।
--    খেয়াল: ক্লাস বসানো না থাকলে শিক্ষক কোনো ক্লাসের
--    হাজিরা/নম্বরেই ঢুকতে পারবেন না — আগে মুহতামিমকে
--    admin_set_teacher_classes দিয়ে ক্লাস বসাতে হবে।
--
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই
-- অংশ আছে, তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
-- ============================================================

-- ---------- লগইন ভুল চেষ্টার রেকর্ড ----------
create table if not exists login_attempts (
  id bigint generated always as identity primary key,
  identifier_key text not null,
  failed_at timestamptz not null default now()
);
create index if not exists login_attempts_key_idx
  on login_attempts (identifier_key, failed_at);
alter table login_attempts enable row level security;
revoke all on login_attempts from public, anon, authenticated;

-- ১৫ মিনিটে ৫ বার ভুল হলে বাকি অপেক্ষার সেকেন্ড, নইলে ০
create or replace function login_lock_retry_after(p_key text)
returns int language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_count int; v_oldest timestamptz;
begin
  select count(*), min(failed_at) into v_count, v_oldest
    from login_attempts
   where identifier_key = p_key
     and failed_at > now() - interval '15 minutes';
  if v_count >= 5 then
    return greatest(1,
      ceil(extract(epoch from (v_oldest + interval '15 minutes' - now())))::int);
  end if;
  return 0;
end $$;
revoke execute on function login_lock_retry_after(text)
  from public, anon, authenticated;

create or replace function login_record_failure(p_key text)
returns void language plpgsql security definer
set search_path = public, extensions as $$
begin
  insert into login_attempts (identifier_key) values (p_key);
  -- পুরনো রেকর্ড জমতে দেওয়া হবে না
  delete from login_attempts
   where identifier_key = p_key
     and failed_at < now() - interval '1 day';
end $$;
revoke execute on function login_record_failure(text)
  from public, anon, authenticated;

create or replace function login_clear_failures(p_key text)
returns void language sql security definer
set search_path = public, extensions as $$
  delete from login_attempts where identifier_key = p_key
$$;
revoke execute on function login_clear_failures(text)
  from public, anon, authenticated;

-- বন্ধ থাকলে ফেরতের আকার একটাই
create or replace function login_locked_json(p_retry int)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'ok', false, 'code', 'locked', 'retry_after_seconds', p_retry,
    'error', 'অনেকবার ভুল চেষ্টা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।')
$$;
revoke execute on function login_locked_json(int)
  from public, anon, authenticated;

-- ---------- ট্রায়াল শেষ কিনা (আগের নিয়ম হুবহু) ----------
create or replace function institution_trial_expired(m madrasas)
returns boolean language sql stable as $$
  select m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date))
$$;
revoke execute on function institution_trial_expired(madrasas)
  from public, anon, authenticated;

-- ---------- প্রতিষ্ঠানের সব মডিউলের অবস্থা ----------
-- madrasa_modules-এ সারি না থাকলে চালু ধরা হয় (require_module-এর নিয়ম)
create or replace function institution_modules_json(p_madrasa uuid)
returns jsonb language sql stable security definer
set search_path = public, extensions as $$
  select coalesce(jsonb_object_agg(k, coalesce(mm.is_enabled, true)), '{}'::jsonb)
    from unnest(all_module_keys()) as k
    left join madrasa_modules mm
      on mm.madrasa_id = p_madrasa and mm.module_key = k
$$;
revoke execute on function institution_modules_json(uuid)
  from public, anon, authenticated;

-- ============================================================
-- অ্যাপ লগইন: username অথবা মোবাইল + PIN, slug লাগবে না
-- ============================================================
create or replace function app_login(
  p_identifier text, p_pin text, p_choice text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_id text := lower(trim(coalesce(p_identifier, '')));
  v_mobile text := payment_normalize_number(p_identifier);
  v_key text := 'app:' || coalesce(v_mobile, v_id);
  v_retry int;
  v_matches jsonb := '[]'::jsonb;
  v_choice jsonb;
  r record; g record; v_m madrasas;
  v_token uuid; v_expires timestamptz;
begin
  if v_id = '' or coalesce(p_pin, '') = '' then
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম/মোবাইল বা পিন ভুল হয়েছে।');
  end if;
  v_retry := login_lock_retry_after(v_key);
  if v_retry > 0 then return login_locked_json(v_retry); end if;

  -- অ্যাডমিন প্রার্থী: username (প্রতিষ্ঠানভেদে একই হতে পারে)
  -- অথবা মোবাইল (সারা সিস্টেমে unique)। সুপার অ্যাডমিনসহ।
  for r in
    select a.id, a.madrasa_id, a.display_name, a.role, a.pin_hash,
           m.slug as m_slug, m.name as m_name,
           m.institution_type as m_type, m.public_code as m_code
      from admin_users a
      left join madrasas m on m.id = a.madrasa_id
     where a.is_active
       and (a.username = v_id
            or (v_mobile is not null and a.mobile = v_mobile))
  loop
    if r.pin_hash = crypt(normalize_pin(p_pin), r.pin_hash) then
      v_matches := v_matches || jsonb_build_object(
        'kind', 'admin',
        'admin_user_id', r.id,
        'role', case when r.role = 'super_admin' then 'super' else r.role end,
        'display_name', r.display_name,
        'madrasa_id', r.madrasa_id,
        'choice_id', 'admin:' || coalesce(r.madrasa_id::text, 'super'),
        'institution_name', r.m_name,
        'slug', r.m_slug,
        'institution_type', r.m_type,
        'public_code', r.m_code);
    end if;
  end loop;

  -- অভিভাবক প্রার্থী: শুধু মোবাইল দিয়ে; একই মোবাইল একাধিক
  -- প্রতিষ্ঠানে থাকতে পারে, প্রতিটায় আলাদা PIN।
  if v_mobile is not null then
    for g in
      select m.id as madrasa_id, m.slug, m.name, m.institution_type,
             m.public_code,
             (select coalesce(st.guardian_name, '')
                from students st
               where st.madrasa_id = m.id and st.is_active
                 and right(normalize_mobile(st.guardian_mobile), 11) = v_mobile
                 and st.guardian_pin_hash is not null
                 and st.guardian_pin_hash
                     = crypt(normalize_pin(p_pin), st.guardian_pin_hash)
               order by st.created_at limit 1) as guardian_name
        from madrasas m
       where exists (select 1 from students st
                      where st.madrasa_id = m.id and st.is_active
                        and right(normalize_mobile(st.guardian_mobile), 11) = v_mobile
                        and st.guardian_pin_hash is not null)
    loop
      if g.guardian_name is not null then
        v_matches := v_matches || jsonb_build_object(
          'kind', 'guardian',
          'admin_user_id', null,
          'role', 'guardian',
          'display_name', g.guardian_name,
          'madrasa_id', g.madrasa_id,
          'choice_id', 'guardian:' || g.madrasa_id::text,
          'institution_name', g.name,
          'slug', g.slug,
          'institution_type', g.institution_type,
          'public_code', g.public_code);
      end if;
    end loop;
  end if;

  -- একটাও PIN মেলেনি: সাধারণ বার্তা, ভুল চেষ্টা গোনা হবে
  if jsonb_array_length(v_matches) = 0 then
    perform login_record_failure(v_key);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম/মোবাইল বা পিন ভুল হয়েছে।');
  end if;

  -- কোনটা নেওয়া হবে: choice দেওয়া থাকলে সেটা, একটাই মিললে সেটা
  if nullif(trim(coalesce(p_choice, '')), '') is not null then
    select e into v_choice
      from jsonb_array_elements(v_matches) e
     where e->>'choice_id' = trim(p_choice)
     limit 1;
  elsif jsonb_array_length(v_matches) = 1 then
    v_choice := v_matches -> 0;
  end if;

  if v_choice is null then
    return jsonb_build_object(
      'ok', false, 'code', 'choose_institution',
      'error', 'একাধিক প্রতিষ্ঠানে আপনার অ্যাকাউন্ট আছে। প্রতিষ্ঠান বেছে নিন।',
      'choices', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'choice_id', e->>'choice_id',
                 'institution_name', e->'institution_name',
                 'institution_type', e->'institution_type',
                 'slug', e->'slug',
                 'role', e->'role',
                 'display_name', e->'display_name')
               order by e->>'institution_name', e->>'role')
          from jsonb_array_elements(v_matches) e), '[]'::jsonb));
  end if;

  -- প্রতিষ্ঠান বন্ধ / ট্রায়াল শেষ (PIN মেলার পরেই জানানো হয়)
  if (v_choice->>'madrasa_id') is not null then
    select * into v_m from madrasas
     where id = (v_choice->>'madrasa_id')::uuid;
    if not v_m.is_active then
      return jsonb_build_object('ok', false, 'code', 'institution_inactive',
        'error', 'এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।');
    end if;
    if institution_trial_expired(v_m) then
      return jsonb_build_object(
        'ok', false, 'code', 'trial_expired',
        'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।',
        'payment_url', 'https://pathangon.com/payment',
        'show_payment_button', (v_choice->>'role' = 'muhtamim'));
    end if;
  end if;

  perform login_clear_failures(v_key);

  if v_choice->>'kind' = 'admin' then
    insert into sessions (kind, admin_user_id, madrasa_id)
    values ('admin', (v_choice->>'admin_user_id')::uuid,
            nullif(v_choice->>'madrasa_id', '')::uuid)
    returning token, expires_at into v_token, v_expires;
  else
    insert into sessions (kind, madrasa_id, guardian_mobile)
    values ('guardian', (v_choice->>'madrasa_id')::uuid, v_mobile)
    returning token, expires_at into v_token, v_expires;
  end if;

  return jsonb_build_object(
    'ok', true,
    'token', v_token,
    'token_expires_at', v_expires,
    'role', v_choice->>'role',
    'display_name', v_choice->>'display_name',
    'user', jsonb_build_object(
      'id', v_choice->'admin_user_id',
      'display_name', v_choice->'display_name',
      'role', v_choice->'role'),
    'madrasa_id', v_choice->'madrasa_id',
    'slug', v_choice->'slug',
    'institution_type', v_choice->'institution_type',
    'institution', case when v_m.id is null then null
      else jsonb_build_object(
        'id', v_m.id, 'name', v_m.name, 'slug', v_m.slug,
        'type', v_m.institution_type,
        'institution_type', v_m.institution_type,
        'public_code', v_m.public_code) end,
    'modules', case when v_m.id is null then null
      else institution_modules_json(v_m.id) end,
    -- মেয়াদের তথ্য শুধু প্রতিষ্ঠান অ্যাডমিনের জন্য
    'subscription', case
      when v_choice->>'role' = 'muhtamim' and v_m.id is not null
      then jsonb_build_object(
        'is_trial', coalesce(v_m.is_trial, false),
        'subscription_until', v_m.subscription_until,
        'days_left', case when v_m.subscription_until is null then null
          else v_m.subscription_until
               - (now() at time zone 'Asia/Dhaka')::date end,
        'status', case
          when v_m.subscription_status = 'expired'
               or (v_m.subscription_until is not null
                   and v_m.subscription_until
                       < (now() at time zone 'Asia/Dhaka')::date)
          then 'expired' else 'active' end)
      else null end);
end $$;
grant execute on function app_login(text, text, text) to anon, authenticated;

-- ============================================================
-- ওয়েব লগইন: আগের নিয়ম হুবহু, সঙ্গে rate limit।
-- ভুল হলে exception-এর বদলে {ok:false, error:...} ফেরত
-- (js/api.js এটা দেখে আগের মতোই error দেখাবে)।
-- ============================================================
create or replace function login_admin(p_slug text, p_username text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid;
  v_id text := lower(trim(coalesce(p_username, '')));
  v_mobile text := payment_normalize_number(p_username);
  v_key text := 'admin:' || coalesce(nullif(trim(coalesce(p_slug, '')), ''), 'super')
                || ':' || coalesce(v_mobile, v_id);
  v_retry int;
begin
  v_retry := login_lock_retry_after(v_key);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  if p_slug is null or p_slug = '' then
    select * into a from admin_users
     where madrasa_id is null and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
  else
    m := madrasa_by_slug(p_slug);
    if m.id is null then
      return jsonb_build_object('ok', false, 'code', 'not_found',
        'error', 'মাদ্রাসা পাওয়া যায়নি।');
    end if;
    if not m.is_active then
      return jsonb_build_object('ok', false, 'code', 'institution_inactive',
        'error', 'এই মাদ্রাসার সাইট এখন বন্ধ আছে।');
    end if;
    select * into a from admin_users
     where madrasa_id = m.id and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
  end if;
  if a.id is null or a.pin_hash <> crypt(normalize_pin(p_pin), a.pin_hash) then
    perform login_record_failure(v_key);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম বা পিন ভুল হয়েছে।');
  end if;
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures(v_key);
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token, 'role', a.role,
                            'display_name', a.display_name,
                            'madrasa_id', a.madrasa_id);
end $$;
grant execute on function login_admin(text, text, text) to anon, authenticated;

create or replace function login_guardian(p_slug text, p_mobile text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; v_mobile text; v_token uuid; v_ok boolean;
  v_key text; v_retry int;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'মাদ্রাসা পাওয়া যায়নি।');
  end if;
  v_mobile := normalize_mobile(p_mobile);
  if right(v_mobile, 11) <> v_mobile then v_mobile := right(v_mobile, 11); end if;
  v_key := 'guardian:' || m.slug || ':' || v_mobile;
  v_retry := login_lock_retry_after(v_key);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  select exists (
    select 1 from students
     where madrasa_id = m.id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = v_mobile
       and guardian_pin_hash is not null
       and guardian_pin_hash = crypt(normalize_pin(p_pin), guardian_pin_hash)
  ) into v_ok;
  if not v_ok then
    perform login_record_failure(v_key);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'মোবাইল নম্বর বা পিন ভুল হয়েছে।');
  end if;
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures(v_key);
  insert into sessions (kind, madrasa_id, guardian_mobile)
  values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token);
end $$;
grant execute on function login_guardian(text, text, text) to anon, authenticated;

-- ============================================================
-- শিক্ষকের ক্লাসভিত্তিক অনুমতি
-- ============================================================
create table if not exists teacher_classes (
  admin_user_id uuid not null references admin_users(id) on delete cascade,
  class_id uuid not null references classes(id) on delete cascade,
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (admin_user_id, class_id)
);
create index if not exists teacher_classes_class_idx
  on teacher_classes (class_id);
alter table teacher_classes enable row level security;
revoke all on teacher_classes from public, anon, authenticated;

-- শিক্ষক হলে ওই ক্লাস তার দায়িত্বে থাকতে হবে; অন্য ভূমিকায় বাধা নেই
create or replace function require_teacher_class(a admin_users, p_class_id uuid)
returns void language plpgsql stable security definer
set search_path = public, extensions as $$
begin
  if a.role = 'teacher' and not exists (
    select 1 from teacher_classes
     where admin_user_id = a.id and class_id = p_class_id
       and madrasa_id = a.madrasa_id
  ) then
    raise exception 'এই ক্লাস/জামাতের অনুমতি আপনার নেই।';
  end if;
end $$;
revoke execute on function require_teacher_class(admin_users, uuid)
  from public, anon, authenticated;

-- মুহতামিম শিক্ষকের ক্লাস বসাবেন/বদলাবেন (পুরো তালিকা একবারে)
create or replace function admin_set_teacher_classes(
  p_token uuid, p_admin_user_id uuid, p_class_ids uuid[])
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; t admin_users; v_bad int;
begin
  a := require_admin(p_token, array['muhtamim']);
  select * into t from admin_users
   where id = p_admin_user_id and madrasa_id = a.madrasa_id
     and role = 'teacher';
  if t.id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  select count(*) into v_bad
    from unnest(coalesce(p_class_ids, '{}'::uuid[])) as cid
   where not exists (select 1 from classes
                      where id = cid and madrasa_id = a.madrasa_id);
  if v_bad > 0 then raise exception 'ক্লাস/জামাত পাওয়া যায়নি।'; end if;
  delete from teacher_classes where admin_user_id = t.id;
  insert into teacher_classes (admin_user_id, class_id, madrasa_id)
  select t.id, cid, a.madrasa_id
    from unnest(coalesce(p_class_ids, '{}'::uuid[])) as cid
  on conflict do nothing;
  return jsonb_build_object('admin_user_id', t.id,
    'class_ids', coalesce((
      select jsonb_agg(class_id) from teacher_classes
       where admin_user_id = t.id), '[]'::jsonb));
end $$;
grant execute on function admin_set_teacher_classes(uuid, uuid, uuid[])
  to anon, authenticated;

-- শিক্ষকের ক্লাসের তালিকা: মুহতামিম যেকোনো শিক্ষকেরটা,
-- শিক্ষক নিজেরটা (p_admin_user_id খালি দিলে নিজের)
create or replace function admin_teacher_classes(
  p_token uuid, p_admin_user_id uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_target uuid;
begin
  a := require_admin(p_token, array['muhtamim', 'teacher']);
  v_target := coalesce(p_admin_user_id, a.id);
  if a.role = 'teacher' and v_target <> a.id then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'name', c.name, 'section', c.section)
           order by c.sort_order, c.created_at)
      from teacher_classes tc
      join classes c on c.id = tc.class_id
     where tc.admin_user_id = v_target
       and tc.madrasa_id = a.madrasa_id), '[]'::jsonb);
end $$;
grant execute on function admin_teacher_classes(uuid, uuid)
  to anon, authenticated;

-- ---------- হাজিরা ও নম্বর: শিক্ষক শুধু নিজের ক্লাস ----------
-- নিচের ফাংশনগুলো আগেরটাই, শুধু require_teacher_class যাচাই
-- আর শিক্ষকের জন্য তালিকা ছাঁকনি যোগ হয়েছে। ফি/হিসাবের RPC
-- আগের মতোই muhtamim+accountant — শিক্ষকের জন্য বন্ধই ছিল।

create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
  return jsonb_build_object(
    'date', p_date,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'photo_data', st.photo_data,
        'status', at.status)
        order by (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) nulls last, st.name)
      from students st
      left join attendance at on at.student_id = st.id and at.att_date = p_date
      where st.madrasa_id = a.madrasa_id and st.is_active and st.class_id = p_class_id
    ), '[]'::jsonb));
end $$;

-- একবারে পুরো জামাতের হাজিরা সেভ; status 'none' হলে ওই দিনের হাজিরা মুছে যাবে


create or replace function admin_save_attendance(p_token uuid, p_class_id uuid, p_date date, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
  if p_date is null then raise exception 'তারিখ দিন।'; end if;
  if p_date > current_date then raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।'; end if;
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    -- ছাত্র এই মাদ্রাসার ও এই জামাতেরই হতে হবে
    if not exists (select 1 from students
                    where id = (m->>'student_id')::uuid
                      and madrasa_id = a.madrasa_id and class_id = p_class_id) then
      continue;
    end if;
    if coalesce(m->>'status','') in ('present','absent','leave') then
      insert into attendance (madrasa_id, student_id, att_date, status, marked_by)
      values (a.madrasa_id, (m->>'student_id')::uuid, p_date, m->>'status', a.id)
      on conflict (student_id, att_date)
      do update set status = excluded.status, marked_by = excluded.marked_by;
      v_saved := v_saved + 1;
    elsif coalesce(m->>'status','') = 'none' then
      delete from attendance
       where student_id = (m->>'student_id')::uuid and att_date = p_date
         and madrasa_id = a.madrasa_id;
    end if;
  end loop;
  return jsonb_build_object('saved', v_saved);
end $$;

-- মাসিক হাজিরা রিপোর্ট: ছাত্রপ্রতি উপস্থিত/অনুপস্থিত/ছুটি


create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'days_marked', (select count(distinct att_date) from attendance
                     where madrasa_id = a.madrasa_id
                       and att_date >= v_from and att_date < v_to
                       and student_id in (select id from students
                                           where madrasa_id = a.madrasa_id
                                             and class_id = p_class_id)),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code, 'roll_no', x.roll_no,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active and st.class_id = p_class_id
        group by st.id, st.name, st.student_code, st.roll_no
      ) x
    ), '[]'::jsonb));
end $$;

-- ---------- অ্যাডমিন: ফি খাত (জামাতভিত্তিক) ----------


create or replace function admin_list_classes(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((select jsonb_agg(to_jsonb(c) order by c.sort_order, c.created_at)
                    from classes c where c.madrasa_id = a.madrasa_id
                      and (a.role <> 'teacher' or exists (
                        select 1 from teacher_classes tc
                         where tc.admin_user_id = a.id and tc.class_id = c.id))),
                  '[]'::jsonb);
end $$;



create or replace function admin_list_students(p_token uuid, p_search text default '') returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', st.id, 'student_code', st.student_code, 'name', st.name,
      'father_name', st.father_name, 'mother_name', st.mother_name,
      'class_id', st.class_id, 'roll_no', st.roll_no,
      'date_of_birth', st.date_of_birth, 'blood_group', st.blood_group,
      'guardian_name', st.guardian_name, 'guardian_mobile', st.guardian_mobile,
      'address', st.address, 'photo_data', st.photo_data,
      'card_expiry', st.card_expiry, 'is_active', st.is_active,
      'has_pin', st.guardian_pin_hash is not null,
      'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      order by c.sort_order, st.roll_no, st.name)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = st.class_id))
      and (coalesce(p_search,'') = '' or st.name ilike '%'||p_search||'%'
           or st.student_code ilike '%'||p_search||'%'
           or st.guardian_mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;



create or replace function admin_list_exams(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  return coalesce((
    select jsonb_agg(exam_json(e) || jsonb_build_object(
      'subject_count', (select count(*) from exam_subjects es where es.exam_id = e.id),
      'full_total', coalesce((select sum(full_marks) from exam_subjects es
                               where es.exam_id = e.id), 0))
      order by e.exam_date desc nulls last, e.created_at desc)
    from exams e
    where e.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = e.class_id))
      and (p_class_id is null or e.class_id = p_class_id)
  ), '[]'::jsonb);
end $$;



create or replace function admin_save_exam(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_date date;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'পরীক্ষার নাম দিন।'; end if;
  if nullif(p->>'class_id','') is null then raise exception 'জামাত বেছে নিন।'; end if;
  if not exists (select 1 from classes
                  where id = (p->>'class_id')::uuid and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  perform require_teacher_class(a, (p->>'class_id')::uuid);
  if nullif(p->>'id','') is not null and a.role = 'teacher' then
    perform require_teacher_class(a,
      (select class_id from exams
        where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id));
  end if;
  v_date := nullif(p->>'exam_date','')::date;
  if nullif(p->>'id','') is null then
    insert into exams (madrasa_id, name, class_id, exam_date, exam_year)
    values (a.madrasa_id, trim(p->>'name'), (p->>'class_id')::uuid, v_date,
            coalesce(extract(year from v_date)::int, extract(year from current_date)::int))
    returning id into v_id;
  else
    update exams set name = trim(p->>'name'), class_id = (p->>'class_id')::uuid,
           exam_date = v_date,
           exam_year = coalesce(extract(year from v_date)::int, exam_year)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
    -- বিষয়গুলোর জামাতও পরীক্ষার জামাতের সঙ্গে মিলিয়ে রাখা
    update exam_subjects set class_id = (p->>'class_id')::uuid where exam_id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- পরীক্ষা মোছা: শুধু মুহতামিম (বিষয় ও নম্বরও সঙ্গে মুছে যাবে)


create or replace function admin_save_exam_subject(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; v_id uuid; v_full numeric;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams
   where id = nullif(p->>'exam_id','')::uuid and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  if coalesce(trim(p->>'subject'),'') = '' then raise exception 'বিষয়ের নাম দিন।'; end if;
  v_full := coalesce(nullif(p->>'full_marks','')::numeric, 0);
  if v_full <= 0 then raise exception 'পূর্ণমান ঠিক দিন।'; end if;
  if exists (select 1 from exam_subjects
              where exam_id = e.id and lower(subject) = lower(trim(p->>'subject'))
                and id is distinct from nullif(p->>'id','')::uuid) then
    raise exception 'এই বিষয় আগেই আছে।';
  end if;
  if nullif(p->>'id','') is null then
    insert into exam_subjects (madrasa_id, exam_id, class_id, subject, full_marks, sort_order)
    values (a.madrasa_id, e.id, e.class_id, trim(p->>'subject'), v_full,
            coalesce((select max(sort_order)+1 from exam_subjects where exam_id = e.id), 0))
    returning id into v_id;
  else
    if exists (select 1 from marks
                where exam_subject_id = (p->>'id')::uuid and obtained > v_full) then
      raise exception 'কোনো ছাত্রের নম্বর নতুন পূর্ণমানের চেয়ে বেশি আছে। আগে নম্বর ঠিক করুন।';
    end if;
    update exam_subjects set subject = trim(p->>'subject'), full_marks = v_full
     where id = (p->>'id')::uuid and exam_id = e.id and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'বিষয় পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- বিষয় মোছা: শুধু মুহতামিম (ওই বিষয়ের নম্বরও মুছে যাবে)


create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  perform require_teacher_class(a, e.class_id);
  return jsonb_build_object('exam', exam_json(e)) || exam_result_rows(e);
end $$;

-- একবারে অনেক নম্বর সেভ: পুরো জামাতের এক বিষয় হোক বা এক ছাত্রের
-- সব বিষয় — একই ফাংশন। obtained খালি (null) দিলে ওই নম্বর মুছে যাবে।
-- একটা ভুল থাকলে পুরোটাই বাতিল হবে, আংশিক সেভ হবে না।


create or replace function admin_save_marks(p_token uuid, p_exam_id uuid, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; m jsonb; es exam_subjects; v_obt numeric; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    select * into es from exam_subjects
     where id = nullif(m->>'exam_subject_id','')::uuid
       and exam_id = e.id and madrasa_id = a.madrasa_id;
    if es.id is null then raise exception 'বিষয় পাওয়া যায়নি।'; end if;
    if not exists (select 1 from students
                    where id = nullif(m->>'student_id','')::uuid
                      and madrasa_id = a.madrasa_id and class_id = e.class_id) then
      raise exception 'ছাত্র এই জামাতের নয়।';
    end if;
    if m->'obtained' is null or m->>'obtained' is null or m->>'obtained' = '' then
      delete from marks
       where exam_subject_id = es.id and student_id = (m->>'student_id')::uuid;
    else
      v_obt := (m->>'obtained')::numeric;
      if v_obt < 0 or v_obt > es.full_marks then
        raise exception 'নম্বর পূর্ণমানের মধ্যে দিন (% বিষয়ে পূর্ণমান % )।', es.subject, es.full_marks;
      end if;
      insert into marks (madrasa_id, exam_subject_id, student_id, obtained, entered_by)
      values (a.madrasa_id, es.id, (m->>'student_id')::uuid, v_obt, a.id)
      on conflict (exam_subject_id, student_id)
      do update set obtained = excluded.obtained, entered_by = excluded.entered_by;
      v_saved := v_saved + 1;
    end if;
  end loop;
  return jsonb_build_object('saved', v_saved);
end $$;



create or replace function admin_marksheet(p_token uuid, p_exam_id uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams; st students;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id and class_id = e.class_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return marksheet_json(e, st);
end $$;

-- ---------- অ্যাডমিন: ক্লাস রুটিন ----------


create or replace function admin_list_applications(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (select ap.*, coalesce(c.name,'') as class_label
            from admission_applications ap left join classes c on c.id = ap.class_id
           where ap.madrasa_id = a.madrasa_id
             and (coalesce(p_status,'') = '' or ap.status = p_status)) x
  ), '[]'::jsonb);
end $$;



-- যাচাই: নতুন টেবিল/ফাংশন আছে কিনা
select 'step21' as step,
       to_regclass('public.login_attempts') is not null as login_attempts,
       to_regclass('public.teacher_classes') is not null as teacher_classes,
       to_regprocedure('public.app_login(text,text,text)') is not null as app_login;
