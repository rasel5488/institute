-- ============================================================
-- step44: সব অ্যাডমিনের লগইনে ইমেইল কোড (2FA)
-- সুপার অ্যাডমিন + প্রতিষ্ঠান অ্যাডমিন (মুহতামিম/হিসাবরক্ষক/শিক্ষক)।
-- অভিভাবকের জন্য নয়। প্রত্যেকে নিজের ইমেইল নিজে বসিয়ে চালু
-- করবেন; কোড শুধু তার নিজের ওই ইমেইলেই যাবে, অন্য কারো
-- ইমেইলে নয়। যিনি নিয়োগ দিয়েছেন তিনিও অন্যের হয়ে চালু
-- করতে পারবেন না।
-- রাসেলের নির্দেশ ২০২৬-১২-২৯: প্রথমে নম্বর/নাম + পাসওয়ার্ড,
-- ঠিক থাকলে ইমেইল চাইবে, ইমেইল দিলে ওই ইমেইলে কোড যাবে,
-- কোড মিললেই প্যানেল খুলবে।
--
-- নিরাপত্তার নকশা (লকআউট এড়াতে):
--  * সুপার অ্যাডমিন রাসেলের ইমেইল কোডেই বসানো (নিচে seed),
--    তার enroll লাগবে না। বাকি কারো জন্য নিজে থেকে চালু
--    হয় না। প্রত্যেকে নিজের প্যানেল
--    থেকে (সুপার: "অ্যাকাউন্ট ও রেকর্ড", প্রতিষ্ঠান অ্যাডমিন/
--    শিক্ষক: হোম পেজের কার্ড) নিজের ইমেইল বসিয়ে কোড মিলিয়ে
--    চালু করতে হয় (enroll)। তখনই two_factor_enabled=true।
--  * চালু হওয়ার পর থেকে app_login ও login_admin — দুই
--    রাস্তাতেই ওই অ্যাডমিনের সেশন কোড ছাড়া মিলবে না
--    (অ্যাপ দিয়েও নয়)। অভিভাবক লগইনে এই গেট নেই।
--  * ফাংশনের নাম super_2fa_* আগের মতোই রাখা (ওয়েব/অ্যাপের
--    চেনা নাম), কাজ এখন সব অ্যাডমিনের জন্য।
--  * লগইনে দেওয়া ইমেইল সংরক্ষিত ইমেইলের সঙ্গে মিলতে হবে;
--    অন্যের ইমেইলে কোড যাবে না।
--  * কোড বানায় super_2fa_issue — শুধু service_role ডাকতে
--    পারে (দোকানের api/super-2fa.js endpoint)। anon ডাকলে
--    কোড পাবে না। কোড DB-তে হ্যাশ হয়ে থাকে, মেয়াদ ১০ মিনিট,
--    ভুলের সীমা ৫, পাঠানোর সীমা ৩, দুই পাঠানোর মাঝে ১ মিনিট।
--  * ইমেইল পাঠানোর রাস্তা আগে ছিল না; endpoint-এ
--    RESEND_API_KEY অথবা BREVO_API_KEY + MAIL_FROM env
--    বসাতে হবে। env না থাকলে endpoint কোড বানানোর আগেই
--    "ইমেইল পাঠানো এখনো চালু হয়নি" বলবে — enroll-ই হবে না,
--    তাই কেউ আটকে যাবে না।
--  * ইমেইলে ঢুকতে না পারলে সুপার অ্যাডমিন প্যানেলের অ্যাডমিন
--    তালিকা থেকে ওই অ্যাডমিনের ইমেইল কোড বন্ধ করে দিতে
--    পারবেন (super_2fa_admin_disable, রেকর্ড থাকে)।
-- ডিপ্লয়ের ক্রম: এই SQL -> institute js/app.js ->
-- niche-campus api/super-2fa.js + env -> প্যানেল থেকে enroll।
-- idempotent: আবার চালালেও ক্ষতি নেই (চালু থাকা 2FA বন্ধ হয় না)।
-- ============================================================

alter table admin_users add column if not exists email text;
alter table admin_users
  add column if not exists two_factor_enabled boolean not null default false;

create table if not exists super_2fa_challenges (
  id uuid primary key default gen_random_uuid(),
  admin_user_id uuid not null references admin_users(id) on delete cascade,
  purpose text not null check (purpose in ('login', 'enroll')),
  email text,
  code_hash text,
  code_expires_at timestamptz,
  attempts int not null default 0,
  send_count int not null default 0,
  last_sent_at timestamptz,
  used_at timestamptz,
  created_at timestamptz not null default now()
);
alter table super_2fa_challenges enable row level security;

create or replace function mask_email(p_email text) returns text
language sql immutable as $$
  select case
    when p_email is null or position('@' in p_email) < 2 then ''
    else left(split_part(p_email, '@', 1), 1) || '***@'
         || split_part(p_email, '@', 2)
  end
$$;

-- পাসওয়ার্ড মেলার পর ডাকা হয়। 2FA চালু না থাকলে null
-- (আগের মতোই সরাসরি সেশন), চালু থাকলে challenge ফেরত।
create or replace function super_2fa_begin(p_admin uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_id uuid;
begin
  select * into a from admin_users
   where id = p_admin and is_active;
  if a.id is null or not coalesce(a.two_factor_enabled, false)
     or coalesce(a.email, '') = '' then
    return null;
  end if;
  delete from super_2fa_challenges
   where admin_user_id = a.id and created_at < now() - interval '1 day';
  insert into super_2fa_challenges (admin_user_id, purpose, email)
  values (a.id, 'login', lower(a.email))
  returning id into v_id;
  return jsonb_build_object(
    'ok', false, 'code', 'super_2fa',
    'error', 'ইমেইলে পাঠানো কোড দিয়ে লগইন শেষ করুন।',
    'challenge_id', v_id,
    'role', case when a.role = 'super_admin' then 'super' else a.role end,
    'masked_email', mask_email(a.email));
end $$;
revoke execute on function super_2fa_begin(uuid) from public, anon, authenticated;

-- app_login (step29-এর হুবহু, শুধু 2FA গেট যোগ)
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
  v_token uuid; v_expires timestamptz; v_2fa jsonb;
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

  -- step44: যেকোনো অ্যাডমিনের ইমেইল কোড (2FA) চালু থাকলে
  -- সেশন এখনই নয়; আগে ইমেইল + কোড মেলাতে হবে।
  -- অভিভাবক (kind='guardian') এই গেটের বাইরে।
  if v_choice->>'kind' = 'admin' then
    v_2fa := super_2fa_begin((v_choice->>'admin_user_id')::uuid);
    if v_2fa is not null then return v_2fa; end if;
  end if;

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
    'duties', case when v_choice->>'kind' = 'admin'
      then user_duties_json((v_choice->>'admin_user_id')::uuid)
      else '[]'::jsonb end,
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

-- login_admin (step29-এর হুবহু, শুধু 2FA গেট যোগ)
create or replace function login_admin(p_slug text, p_username text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid; v_2fa jsonb;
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
  -- step44: যেকোনো অ্যাডমিনের ইমেইল কোড (2FA) চালু থাকলে সেশন পরে
  if true then
    v_2fa := super_2fa_begin(a.id);
    if v_2fa is not null then return v_2fa; end if;
  end if;
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token, 'role', a.role,
                            'display_name', a.display_name,
                            'madrasa_id', a.madrasa_id,
                            'duties', user_duties_json(a.id));
end $$;

-- কোড বানানো + ফেরত: শুধু দোকানের endpoint (service_role)।
-- ব্রাউজার/anon এই ফাংশন ডাকতে পারবে না, তাই কোড ফাঁসের রাস্তা নেই।
create or replace function super_2fa_issue(
  p_challenge_id uuid, p_email text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  c super_2fa_challenges;
  a admin_users;
  v_email text := lower(trim(coalesce(p_email, '')));
  v_code text;
begin
  select * into c from super_2fa_challenges
   where id = p_challenge_id for update;
  if c.id is null or c.used_at is not null
     or c.created_at < now() - interval '15 minutes' then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'সময় শেষ। আবার লগইন করুন।');
  end if;
  select * into a from admin_users
   where id = c.admin_user_id and is_active;
  if a.id is null then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'সময় শেষ। আবার লগইন করুন।');
  end if;
  -- দেওয়া ইমেইল সংরক্ষিত/বসানো ইমেইলের সঙ্গে মিলতেই হবে;
  -- কোড শুধু ওই অ্যাডমিনের নিজের ইমেইলেই যাবে
  if v_email = '' or v_email <> lower(coalesce(c.email, '')) then
    return jsonb_build_object('ok', false, 'code', 'email_mismatch',
      'error', 'ইমেইল মেলেনি। নিজের ইমেইলটি দিন।');
  end if;
  if c.send_count >= 3 then
    return jsonb_build_object('ok', false, 'code', 'send_limit',
      'error', 'কোড পাঠানোর সীমা শেষ। আবার লগইন করুন।');
  end if;
  if c.last_sent_at is not null
     and c.last_sent_at > now() - interval '1 minute' then
    return jsonb_build_object('ok', false, 'code', 'cooldown',
      'error', 'এক মিনিট পর আবার কোড পাঠান।');
  end if;
  v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
  update super_2fa_challenges
     set code_hash = crypt(v_code, gen_salt('bf')),
         code_expires_at = now() + interval '10 minutes',
         attempts = 0, send_count = send_count + 1,
         last_sent_at = now()
   where id = c.id;
  return jsonb_build_object('ok', true, 'email', v_email,
    'code', v_code, 'display_name', a.display_name,
    'role', a.role, 'purpose', c.purpose);
end $$;
revoke execute on function super_2fa_issue(uuid, text)
  from public, anon, authenticated;
grant execute on function super_2fa_issue(uuid, text) to service_role;

-- কোড মেলানো: login হলে সেশন, enroll হলে 2FA চালু।
create or replace function super_2fa_verify(
  p_challenge_id uuid, p_code text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  c super_2fa_challenges;
  a admin_users;
  m madrasas;
  v_role text;
  v_code text := normalize_pin(trim(coalesce(p_code, '')));
  v_token uuid; v_expires timestamptz;
begin
  select * into c from super_2fa_challenges
   where id = p_challenge_id for update;
  if c.id is null or c.used_at is not null or c.code_hash is null then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'আগে ইমেইলে কোড পাঠান।');
  end if;
  if c.code_expires_at < now() then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'কোডের মেয়াদ শেষ। আবার কোড পাঠান।');
  end if;
  if c.attempts >= 5 then
    update super_2fa_challenges set used_at = now() where id = c.id;
    return jsonb_build_object('ok', false, 'code', 'too_many',
      'error', 'অনেকবার ভুল কোড দেওয়া হয়েছে। আবার লগইন করুন।');
  end if;
  if c.code_hash <> crypt(v_code, c.code_hash) then
    update super_2fa_challenges
       set attempts = attempts + 1 where id = c.id;
    return jsonb_build_object('ok', false, 'code', 'wrong_code',
      'error', 'কোড ভুল হয়েছে।');
  end if;
  select * into a from admin_users
   where id = c.admin_user_id and is_active;
  if a.id is null then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'সময় শেষ। আবার লগইন করুন।');
  end if;
  -- প্রতিষ্ঠান বন্ধ/ট্রায়াল শেষ হলে কোড মিললেও সেশন নয়
  -- (কোড খরচ হয় না, app_login-এর একই নিয়ম)
  if c.purpose = 'login' and a.madrasa_id is not null then
    select * into m from madrasas where id = a.madrasa_id;
    if m.id is null or not m.is_active then
      return jsonb_build_object('ok', false,
        'code', 'institution_inactive',
        'error', 'এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।');
    end if;
    if institution_trial_expired(m) then
      return jsonb_build_object('ok', false, 'code', 'trial_expired',
        'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।',
        'payment_url', 'https://pathangon.com/payment',
        'show_payment_button', (a.role = 'muhtamim'));
    end if;
  end if;
  update super_2fa_challenges
     set used_at = now(), code_hash = null where id = c.id;
  if c.purpose = 'enroll' then
    update admin_users
       set email = lower(c.email), two_factor_enabled = true
     where id = a.id;
    return jsonb_build_object('ok', true, 'enrolled', true,
      'masked_email', mask_email(c.email));
  end if;
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token, expires_at into v_token, v_expires;
  -- app_login-এর হুবহু আকার, যাতে ওয়েব ও অ্যাপ দুটোই
  -- কোড মেলার পর একইভাবে প্যানেল খুলতে পারে
  v_role := case when a.role = 'super_admin' then 'super' else a.role end;
  return jsonb_build_object(
    'ok', true, 'token', v_token, 'token_expires_at', v_expires,
    'role', v_role, 'display_name', a.display_name,
    'user', jsonb_build_object('id', a.id,
      'display_name', a.display_name, 'role', v_role),
    'madrasa_id', a.madrasa_id,
    'slug', case when m.id is null then null else m.slug end,
    'institution_type',
      case when m.id is null then null else m.institution_type end,
    'institution', case when m.id is null then null
      else jsonb_build_object(
        'id', m.id, 'name', m.name, 'slug', m.slug,
        'type', m.institution_type,
        'institution_type', m.institution_type,
        'public_code', m.public_code) end,
    'modules', case when m.id is null then null
      else institution_modules_json(m.id) end,
    'duties', user_duties_json(a.id),
    'subscription', case
      when a.role = 'muhtamim' and m.id is not null
      then jsonb_build_object(
        'is_trial', coalesce(m.is_trial, false),
        'subscription_until', m.subscription_until,
        'days_left', case when m.subscription_until is null then null
          else m.subscription_until
               - (now() at time zone 'Asia/Dhaka')::date end,
        'status', case
          when m.subscription_status = 'expired'
               or (m.subscription_until is not null
                   and m.subscription_until
                       < (now() at time zone 'Asia/Dhaka')::date)
          then 'expired' else 'active' end)
      else null end);
end $$;
revoke execute on function super_2fa_verify(uuid, text) from public;
grant execute on function super_2fa_verify(uuid, text)
  to anon, authenticated;

-- প্যানেল থেকে: নিজের অবস্থা দেখা
create or replace function super_2fa_status(p_token uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  return jsonb_build_object('ok', true, 'role', a.role,
    'enabled', coalesce(a.two_factor_enabled, false),
    'email', coalesce(a.email, ''),
    'masked_email', mask_email(a.email));
end $$;
revoke execute on function super_2fa_status(uuid) from public;
grant execute on function super_2fa_status(uuid) to anon, authenticated;

-- প্যানেল থেকে: ইমেইল বসিয়ে চালু করা শুরু (কোড মিললে চালু হবে)
create or replace function super_2fa_enroll_start(
  p_token uuid, p_email text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_email text := lower(trim(coalesce(p_email, '')));
  v_id uuid;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return jsonb_build_object('ok', false,
      'error', 'ঠিক ইমেইল ঠিকানা দিন।');
  end if;
  delete from super_2fa_challenges
   where admin_user_id = a.id and purpose = 'enroll'
     and used_at is null;
  insert into super_2fa_challenges (admin_user_id, purpose, email)
  values (a.id, 'enroll', v_email)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'challenge_id', v_id,
    'masked_email', mask_email(v_email));
end $$;
revoke execute on function super_2fa_enroll_start(uuid, text) from public;
grant execute on function super_2fa_enroll_start(uuid, text)
  to anon, authenticated;

-- প্যানেল থেকে বন্ধ করা: নিজের PIN আবার দিতে হবে
create or replace function super_2fa_disable(
  p_token uuid, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if a.pin_hash <> crypt(normalize_pin(coalesce(p_pin, '')), a.pin_hash) then
    return jsonb_build_object('ok', false, 'error', 'PIN মেলেনি।');
  end if;
  update admin_users set two_factor_enabled = false where id = a.id;
  return jsonb_build_object('ok', true, 'enabled', false);
end $$;
revoke execute on function super_2fa_disable(uuid, text) from public;
grant execute on function super_2fa_disable(uuid, text)
  to anon, authenticated;

-- সুপার অ্যাডমিনের উদ্ধার: কোনো অ্যাডমিন নিজের ইমেইলে ঢুকতে
-- না পারলে সুপার অ্যাডমিন তার ইমেইল কোড বন্ধ করে দিতে
-- পারবেন (PIN রিসেটের মতোই, রেকর্ড থাকে)। অন্য কেউ পারবে না,
-- আর কেউ অন্যের হয়ে চালুও করতে পারবে না — চালু শুধু নিজে।
create or replace function super_2fa_admin_disable(
  p_token uuid, p_admin uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; t admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  select * into t from admin_users where id = p_admin;
  if t.id is null then
    return jsonb_build_object('ok', false,
      'error', 'অ্যাকাউন্ট পাওয়া যায়নি।');
  end if;
  update admin_users set two_factor_enabled = false where id = t.id;
  delete from super_2fa_challenges
   where admin_user_id = t.id and used_at is null;
  perform super_audit(a, 'admin_2fa_disable', jsonb_build_object(
    'admin_id', t.id, 'username', t.username, 'role', t.role,
    'madrasa_id', t.madrasa_id));
  return jsonb_build_object('ok', true, 'enabled', false);
end $$;
revoke execute on function super_2fa_admin_disable(uuid, uuid) from public;
grant execute on function super_2fa_admin_disable(uuid, uuid)
  to anon, authenticated;

-- সুপার প্যানেলের অ্যাডমিন তালিকায় ইমেইল কোডের অবস্থা
create or replace function super_list_admins(
  p_token uuid, p_madrasa uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', au.id, 'madrasa_id', au.madrasa_id, 'username', au.username,
      'display_name', au.display_name, 'role', au.role,
      'is_active', au.is_active, 'created_at', au.created_at,
      'two_factor_enabled', coalesce(au.two_factor_enabled, false))
      order by au.created_at)
    from admin_users au
    where (p_madrasa is null and au.madrasa_id is null)
       or au.madrasa_id = p_madrasa), '[]'::jsonb);
end $$;


-- রাসেলের নির্দেশ ২০২৬-১২-২৯: সুপার অ্যাডমিনের (রাসেল) ইমেইল
-- কোডের ভেতরেই বসানো থাকবে, enroll করতে হবে না — লগইনে
-- নম্বর + পাসওয়ার্ডের পর এই ইমেইল দিলেই কোড এই মেইলেই যাবে।
-- শুধু ইমেইল খালি থাকলেই বসে: পরে নিজে ইমেইল বদলালে বা
-- প্যানেল থেকে বন্ধ করলে এই SQL আবার চালালেও আগেরটা ফিরবে না।
-- একাধিক সুপার অ্যাডমিন থাকলে শুধু রাসেলের অ্যাকাউন্টে বসে
-- (নামে rasel/রাসেল), অন্য সুপারের কোড এই মেইলে যাবে না;
-- সুপার অ্যাডমিন একটাই থাকলে সেটাতেই বসে।
-- সাবধান: ইমেইল পাঠানোর env (RESEND_API_KEY + MAIL_FROM)
-- বসানোর আগেই এই SQL চালালে কোড আসবে না, লগইন আটকে যাবে।
-- তখন উদ্ধার: update admin_users set two_factor_enabled=false
-- where role='super_admin'; (ইমেইল থেকে যাবে, আবার চালালে
-- নিজে থেকে চালু হবে না — প্যানেল থেকে চালু করতে হবে।)
update admin_users au
set email = 'rm.rasel.hossain24@gmail.com',
    two_factor_enabled = true
where au.role = 'super_admin' and au.madrasa_id is null
  and coalesce(trim(au.email), '') = ''
  and (au.username ilike '%rasel%'
       or au.display_name ilike '%rasel%'
       or au.display_name like '%রাসেল%'
       or (select count(*) from admin_users s
           where s.role = 'super_admin' and s.madrasa_id is null) = 1);

-- যাচাই
select 'step44' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'admin_users'
             and column_name = 'two_factor_enabled') as enabled_col,
  to_regprocedure('public.super_2fa_issue(uuid,text)') is not null
    as issue_fn,
  to_regprocedure('public.super_2fa_verify(uuid,text)') is not null
    as verify_fn,
  to_regprocedure('public.super_2fa_enroll_start(uuid,text)') is not null
    as enroll_fn,
  not has_function_privilege('anon',
    'public.super_2fa_issue(uuid,text)', 'execute') as issue_anon_blocked,
  has_function_privilege('service_role',
    'public.super_2fa_issue(uuid,text)', 'execute') as issue_service_ok,
  to_regprocedure('public.super_2fa_admin_disable(uuid,uuid)') is not null
    as recovery_fn,
  exists (select 1 from admin_users
          where role = 'super_admin' and madrasa_id is null
            and lower(coalesce(email, '')) = 'rm.rasel.hossain24@gmail.com'
            and two_factor_enabled) as super_preset_email;
