-- ============================================================
-- step47: মাঝারি SQL বাগ ঠিক (২০২৬-১২-২৯ লাইন-অডিটের বাকি
-- SQL অংশ; step45/46 live, এখানে আবার করা হয়নি)
-- idempotent: আবার চালালেও ক্ষতি নেই। ডিপ্লয় এই ফাইলে নয়।
--
-- যা ঠিক হলো:
--  ১) লগইন rate-limit key এক: app/ওয়েব/অভিভাবক, username/
--     মোবাইল — সব পথে একই অ্যাকাউন্ট-ভিত্তিক key (acct:...) ও
--     একই পরিচয় key (id:...), তাই পথ বদলে কয়েক গুণ চেষ্টা নয়।
--     একই username একাধিক প্রতিষ্ঠানে থাকলে অ্যাপে শুধু পরিচয়
--     key গোনা হয় (অন্য প্রতিষ্ঠানের অ্যাকাউন্ট আটকে না যায়)।
--  ২) ওয়েব পাসওয়ার্ড রিসেট enumeration বন্ধ: অ্যাকাউন্ট থাকুক
--     বা না থাকুক উত্তর একই আকারের (dummy reset, SMS যায় না);
--     username দিয়ে শুরু করলে মোবাইলের অংশও দেখানো হয় না।
--  ৩) রিসেট কোডের plaintext SMS outbox-এ থাকে না: পাঠানো/
--     ব্যর্থ হলে, কোড ব্যবহার/মেয়াদ শেষ হলে body মুছে যায়;
--     মেয়াদ-পেরোনো queued কোড পাঠানো হয় না।
--  ৪) ফি দ্বিগুণ পরিশোধ আটকানো: pending বিকাশ থাকলে একই
--     খাতে নগদ রেকর্ড/ইভেন্ট আদায় নয়; দাবি পরিশোধ/মওকুফ
--     হয়ে গেলে বিকাশ মঞ্জুরে আবার টাকা বসে না; একই TrxID/
--     একই খাতের pending জমা race-এও দ্বিগুণ নয়। রসিদের
--     তারিখ ঢাকার তারিখ (UTC ভোররাতে আগের দিন নয়)।
--  ৫) cross-tenant class_id: ১০ টেবিলে (class_id, madrasa_id)
--     composite FK (NOT VALID — পুরনো সারি আটকাবে না, নতুন
--     সারিতে অন্য প্রতিষ্ঠানের জামাত বসবেই না)। শিক্ষকের
--     রুটিন/নোটিশ গার্ড step46-এই ছিল; নোটিশের দায়িত্বধারী
--     শিক্ষক এখন যেকোনো জামাতে নোটিশ দিতে পারবেন (আগে
--     দায়িত্ব থাকলেও নিজের জামাত ছাড়া আটকে যেতেন)।
--  ৬) race: একই ছাত্র double-click/একসঙ্গে দুবার নয় (২
--     মিনিটের মধ্যে হুবহু একই ছাত্র আবার নয়), একই ভর্তি
--     আবেদন একসঙ্গে দুবার নয়, আবেদন মঞ্জুর একসঙ্গে দুজনে
--     করলে ছাত্র একজনই। ছাত্র কোডের unique + advisory lock
--     step46-এই ছিল।
--  ৭) ট্রায়াল ঠিক ৭ দিন: শেষ তারিখ আজ+৬ (আগে আজ+৭ হয়ে
--     কার্যত ৮ ক্যালেন্ডার দিন চলত)। চলতি ট্রায়াল বদলায়নি।
--  ৮) নতুন প্রতিষ্ঠানে CORE মডিউল (হাজিরা/ফি/নোটিশ/শিক্ষক/
--     ডায়েরি/অভিযোগ) default চালু — ফর্ম থেকে fees বাদ
--     গেলেও ফি বন্ধ হয়ে তৈরি হবে না। diary/complaints এখন
--     all_module_keys-এ (সুপার অ্যাডমিন বন্ধও করতে পারবেন;
--     পুরনো প্রতিষ্ঠানে সারি না থাকায় আগের মতোই চালু)।
--  ৯) index/constraint: অভিভাবক মোবাইল, outbox quota, সেশন,
--     ফি খোঁজার index; টাকার পরিমাণ ঋণাত্মক নয় এমন check
--     (NOT VALID); TrxID ও রসিদ নম্বরের unique (পুরনো
--     দ্বিগুণ ডাটা থাকলে ওই index বাদ যাবে, যাচাইয়ে দেখা যাবে)।
--
-- যা এখানে হয়নি (সিদ্ধান্ত/আলাদা কাজ লাগবে):
--  * মোবাইল বদলে OTP: নতুন পর্দা (কোড পাঠানো/মেলানো) ছাড়া
--    চালু করলে বর্তমান মোবাইল বদলের পর্দা ভেঙে যাবে — JS/অ্যাপ
--    পর্দাসহ আলাদা ধাপে করতে হবে। এখনো OTP ছাড়াই বদলায়।
--  * প্রথম ১০ প্রতিষ্ঠানের সেটআপ ফ্রি গোনা: স্কিমায় সেটআপ
--    ফির কোনো কলাম/অর্ডারই নেই, গোনার জায়গা নেই। ফি চালু
--    হলে (পরিমাণও অনির্ধারিত) তখন কলামসহ বানাতে হবে।
--  * মাসিক ফি মাসে মাসে বাড়া: সিদ্ধান্ত লাগবে (কবে থেকে,
--    বকেয়া হিসাব কেমন) — আচরণ বদলানো হয়নি।
-- ============================================================

-- ---------- স্কিমা: dummy reset + outbox-reset যোগ ----------
alter table password_resets
  add column if not exists is_dummy boolean not null default false;
alter table pathangon_sms_outbox
  add column if not exists reset_id uuid
    references password_resets(id) on delete set null;
create index if not exists sms_outbox_reset_idx
  on pathangon_sms_outbox (reset_id) where reset_id is not null;

-- ---------- ১) লগইন key সাহায্যকারী ----------
create or replace function login_lock_retry_after_keys(p_keys text[])
returns int language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_max int := 0; k text; v int;
begin
  foreach k in array coalesce(p_keys, '{}'::text[]) loop
    v := login_lock_retry_after(k);
    if v > v_max then v_max := v; end if;
  end loop;
  return v_max;
end $$;
revoke execute on function login_lock_retry_after_keys(text[])
  from public, anon, authenticated;

create or replace function login_record_failure_keys(p_keys text[])
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare k text;
begin
  foreach k in array coalesce(p_keys, '{}'::text[]) loop
    perform login_record_failure(k);
  end loop;
end $$;
revoke execute on function login_record_failure_keys(text[])
  from public, anon, authenticated;

create or replace function login_clear_failures_keys(p_keys text[])
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare k text;
begin
  foreach k in array coalesce(p_keys, '{}'::text[]) loop
    perform login_clear_failures(k);
  end loop;
end $$;
revoke execute on function login_clear_failures_keys(text[])
  from public, anon, authenticated;

-- ---------- ৩) outbox থেকে কোড মোছা ----------
create or replace function sms_outbox_redact_reset(p_reset uuid)
returns void language sql security definer
set search_path = public, extensions as $$
  update pathangon_sms_outbox
     set body = '[মুছে ফেলা হয়েছে]',
         status = case when status in ('queued', 'sending')
                       then 'failed' else status end,
         error = case when status in ('queued', 'sending')
                      then 'কোড ব্যবহার/মেয়াদ শেষ, পাঠানো হয়নি।'
                      else error end
   where reset_id = p_reset and purpose = 'password_reset'
$$;
revoke execute on function sms_outbox_redact_reset(uuid)
  from public, anon, authenticated;

-- পুরনো plaintext কোড এখনই মোছা (পাঠানো/ব্যর্থ/মেয়াদ-পেরোনো)
update pathangon_sms_outbox
   set body = '[মুছে ফেলা হয়েছে]'
 where purpose = 'password_reset'
   and body <> '[মুছে ফেলা হয়েছে]'
   and (status in ('sent', 'failed')
        or created_at < now() - interval '15 minutes');
update pathangon_sms_outbox
   set status = 'failed',
       error = 'কোডের মেয়াদ শেষ, পাঠানো হয়নি।'
 where purpose = 'password_reset' and status = 'queued'
   and created_at < now() - interval '15 minutes';


-- অ্যাপ লগইন: একই অ্যাকাউন্ট key (step47)
create or replace function app_login(
  p_identifier text, p_pin text, p_choice text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_id text := lower(trim(coalesce(p_identifier, '')));
  v_mobile text := payment_normalize_number(p_identifier);
  v_keys text[] := array['id:' || coalesce(v_mobile, v_id)];
  v_acct_keys text[];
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
  -- step47: অ্যাকাউন্ট-ভিত্তিক key। মোবাইল দিয়ে এলে প্রার্থী
  -- নির্দিষ্ট (অ্যাডমিন মোবাইল unique, অভিভাবক একই নম্বর);
  -- username একাধিক প্রতিষ্ঠানে থাকলে শুধু পরিচয় key, যাতে
  -- এক প্রতিষ্ঠানের আক্রমণে অন্যের অ্যাকাউন্ট আটকে না যায়।
  select coalesce(array_agg(k), '{}'::text[]) into v_acct_keys
    from (
      select 'acct:admin:' || a.id::text as k
        from admin_users a
       where a.is_active
         and (a.username = v_id
              or (v_mobile is not null and a.mobile = v_mobile))
      union all
      select 'acct:guardian:' || m.id::text || ':' || v_mobile
        from madrasas m
       where v_mobile is not null
         and exists (select 1 from students st
                      where st.madrasa_id = m.id and st.is_active
                        and right(normalize_mobile(st.guardian_mobile), 11)
                            = v_mobile
                        and st.guardian_pin_hash is not null)
    ) s;
  if v_mobile is not null or coalesce(array_length(v_acct_keys, 1), 0) <= 1 then
    v_keys := v_keys || v_acct_keys;
  end if;
  v_retry := login_lock_retry_after_keys(v_keys);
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
    perform login_record_failure_keys(v_keys);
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

  perform login_clear_failures_keys(v_keys || array[
    case when v_choice->>'kind' = 'admin'
         then 'acct:admin:' || (v_choice->>'admin_user_id')
         else 'acct:guardian:' || (v_choice->>'madrasa_id')
              || ':' || coalesce(v_mobile, '') end]);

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


-- ওয়েব অ্যাডমিন লগইন: একই অ্যাকাউন্ট key (step47)
create or replace function login_admin(p_slug text, p_username text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid; v_2fa jsonb;
  v_id text := lower(trim(coalesce(p_username, '')));
  v_mobile text := payment_normalize_number(p_username);
  v_keys text[];
  v_retry int;
begin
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
  -- step47: username/মোবাইল/অ্যাপ — একই অ্যাকাউন্ট key।
  -- অ্যাকাউন্ট না থাকলে slug-ঘেরা unknown key, যাতে ভুল
  -- প্রতিষ্ঠানে চেষ্টা করে আসল অ্যাকাউন্ট আটকানো না যায়।
  v_keys := case when a.id is not null
    then array['id:' || coalesce(v_mobile, v_id),
               'acct:admin:' || a.id::text]
    else array['id:unknown:' ||
               coalesce(nullif(trim(coalesce(p_slug, '')), ''), 'super')
               || ':' || coalesce(v_mobile, v_id)] end;
  v_retry := login_lock_retry_after_keys(v_keys);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  if a.id is null or a.pin_hash <> crypt(normalize_pin(p_pin), a.pin_hash) then
    perform login_record_failure_keys(v_keys);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম বা পিন ভুল হয়েছে।');
  end if;
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures_keys(v_keys);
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


-- অভিভাবক লগইন: একই অ্যাকাউন্ট key (step47)
create or replace function login_guardian(p_slug text, p_mobile text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; v_mobile text; v_token uuid; v_ok boolean;
  v_keys text[]; v_retry int; v_exists boolean;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'মাদ্রাসা পাওয়া যায়নি।');
  end if;
  v_mobile := normalize_mobile(p_mobile);
  if right(v_mobile, 11) <> v_mobile then v_mobile := right(v_mobile, 11); end if;
  -- step47: অ্যাপের সঙ্গে একই key (id:মোবাইল + অ্যাকাউন্ট)।
  -- এই প্রতিষ্ঠানে অভিভাবক না থাকলে slug-ঘেরা unknown key।
  select exists (select 1 from students
                  where madrasa_id = m.id and is_active
                    and right(normalize_mobile(guardian_mobile), 11)
                        = v_mobile
                    and guardian_pin_hash is not null)
    into v_exists;
  v_keys := case when v_exists
    then array['id:' || v_mobile,
               'acct:guardian:' || m.id::text || ':' || v_mobile]
    else array['id:unknown:' || m.slug || ':' || v_mobile] end;
  v_retry := login_lock_retry_after_keys(v_keys);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  select exists (
    select 1 from students
     where madrasa_id = m.id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = v_mobile
       and guardian_pin_hash is not null
       and guardian_pin_hash = crypt(normalize_pin(p_pin), guardian_pin_hash)
  ) into v_ok;
  if not v_ok then
    perform login_record_failure_keys(v_keys);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'মোবাইল নম্বর বা পিন ভুল হয়েছে।');
  end if;
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures_keys(v_keys);
  insert into sessions (kind, madrasa_id, guardian_mobile)
  values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token);
end $$;


-- ---------- ২) ওয়েব রিসেট: enumeration বন্ধ ----------
-- অ্যাকাউন্ট থাকুক বা না থাকুক একই আকারের উত্তর; না থাকলে
-- dummy reset (SMS যায় না, কোড কখনো মেলে না)। username দিয়ে
-- শুরু করলে মোবাইলের অংশ দেখানো হয় না (আগে যে কেউ username
-- দিয়ে মোবাইলের প্রথম/শেষ সংখ্যা জেনে যেত)।
create or replace function password_reset_lookup(
  p_slug text, p_kind text, p_identifier text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users;
  v_id text := lower(trim(coalesce(p_identifier, '')));
  v_mobile text := payment_normalize_number(p_identifier);
  v_target text; v_recent int; v_reset uuid; v_dummy boolean := false;
begin
  if p_kind not in ('admin', 'guardian') then
    raise exception 'তথ্য ঠিক নেই।';
  end if;
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  if institution_trial_expired(m) then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।';
  end if;

  if p_kind = 'admin' then
    select * into a from admin_users
     where madrasa_id = m.id and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
    if a.id is null or coalesce(a.mobile, '') = '' then
      v_dummy := true;
      v_target := coalesce(v_mobile, v_id);
    else
      v_target := a.mobile;
    end if;
  else
    if v_mobile is null then
      raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
    end if;
    v_target := v_mobile;
    if not exists (select 1 from students
                    where madrasa_id = m.id and is_active
                      and payment_normalize_number(guardian_mobile)
                          = v_mobile) then
      v_dummy := true;
    end if;
  end if;

  select count(*) into v_recent from password_resets
   where mobile = v_target and created_at > now() - interval '1 hour';
  if v_recent >= 5 then
    raise exception 'অনেকবার চেষ্টা হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন।';
  end if;

  insert into password_resets (kind, admin_user_id, madrasa_id, mobile,
                               is_dummy)
  values (p_kind, case when v_dummy then null else a.id end,
          m.id, v_target, v_dummy)
  returning id into v_reset;
  return jsonb_build_object(
    'reset_id', v_reset,
    -- নিজে দেওয়া নম্বর হলে তারই আংশিক রূপ; username হলে কিছুই নয়
    'masked_mobile', case when v_mobile is not null
                          then mask_mobile(v_mobile)
                          else '***********' end,
    'message', 'এই তথ্যে অ্যাকাউন্ট থাকলে কোড পাঠানো হবে।');
end $$;


-- রিসেট কোড পাঠানো: dummy-তে SMS নয়, outbox-এ reset_id
create or replace function password_reset_send(p_reset_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_code text;
  v_today int;
begin
  select * into r from password_resets where id = p_reset_id for update;
  if r.id is null or r.used_at is not null
     or r.created_at < now() - interval '30 minutes' then
    raise exception 'সময় শেষ। আবার শুরু করুন।';
  end if;
  if r.send_count >= 3 then
    raise exception 'কোড পাঠানোর সীমা শেষ। পরে আবার চেষ্টা করুন।';
  end if;
  if r.last_sent_at is not null
     and r.last_sent_at > now() - interval '1 minute' then
    raise exception 'এক মিনিট পর আবার কোড পাঠান।';
  end if;
  -- step46 quota: একই নম্বরে দিনে ৯, প্রতিষ্ঠানে দিনে ৫০,
  -- সারা সিস্টেমে দিনে ৩০০ রিসেট SMS-এর বেশি নয় (নিজের SIM)।
  perform pg_advisory_xact_lock(hashtext('sms_quota'));
  select count(*) into v_today from pathangon_sms_outbox
   where purpose = 'password_reset' and to_number = r.mobile
     and (created_at at time zone 'Asia/Dhaka')::date
         = (now() at time zone 'Asia/Dhaka')::date;
  if v_today >= 9 then
    raise exception 'আজ এই নম্বরে অনেকবার কোড পাঠানো হয়েছে। কাল আবার চেষ্টা করুন।';
  end if;
  if r.madrasa_id is not null then
    select count(*) into v_today from pathangon_sms_outbox
     where purpose = 'password_reset' and institution_id = r.madrasa_id
       and (created_at at time zone 'Asia/Dhaka')::date
           = (now() at time zone 'Asia/Dhaka')::date;
    if v_today >= 50 then
      raise exception 'আজকের SMS সীমা শেষ। পরে আবার চেষ্টা করুন বা প্রতিষ্ঠানে যোগাযোগ করুন।';
    end if;
  end if;
  select count(*) into v_today from pathangon_sms_outbox
   where purpose = 'password_reset'
     and (created_at at time zone 'Asia/Dhaka')::date
         = (now() at time zone 'Asia/Dhaka')::date;
  if v_today >= 300 then
    raise exception 'আজকের SMS সীমা শেষ। পরে আবার চেষ্টা করুন।';
  end if;
  v_code := secure_6digit_code();
  update password_resets
     set code_hash = crypt(v_code, gen_salt('bf')),
         code_expires_at = now() + interval '10 minutes',
         attempts = 0, send_count = send_count + 1, last_sent_at = now(),
         verified_at = null, verify_token_hash = null,
         verify_expires_at = null
   where id = r.id;
  -- অ্যাপের reset-এ লক্ষ্য অ্যাকাউন্ট না থাকলে SMS পাঠানো হয় না
  -- (উত্তর একই থাকে, অ্যাকাউন্ট আছে কিনা ফাঁস হয় না)
  -- step47: dummy reset-এ SMS নয় (উত্তর একই); আসল SMS-এ
  -- reset_id থাকে যাতে ব্যবহার/মেয়াদ শেষে body মোছা যায়।
  if not coalesce(r.is_dummy, false)
     and (r.kind <> 'app'
          or exists (select 1 from password_reset_targets
                      where reset_id = r.id)) then
    insert into pathangon_sms_outbox
      (institution_id, to_number, body, purpose, reset_id)
    values (r.madrasa_id, r.mobile,
            'পাঠাঙ্গন: আপনার পাসওয়ার্ড বদলের কোড ' || v_code ||
            '। মেয়াদ ১০ মিনিট। কোডটি কাউকে বলবেন না।',
            'password_reset', r.id);
  end if;
  return jsonb_build_object('sent', true,
    'masked_mobile', case when r.kind in ('guardian', 'app')
                          then mask_mobile(r.mobile)
                          else '***********' end);
end $$;


-- SMS claim: মেয়াদ-পেরোনো কোড নয়, পুরনো body মোছা
create or replace function sms_claim(
  p_secret text, p_limit int default 20)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_items jsonb;
begin
  d := sms_device_by_secret(p_secret);

  -- step47: মেয়াদ-পেরোনো রিসেট কোড পাঠানো হবে না, body মুছে
  -- যাবে; পাঠানো/ব্যর্থ পুরনো কোডের body-ও থাকে না।
  update pathangon_sms_outbox
     set status = 'failed', body = '[মুছে ফেলা হয়েছে]',
         error = 'কোডের মেয়াদ শেষ, পাঠানো হয়নি।'
   where purpose = 'password_reset'
     and status in ('queued', 'sending')
     and created_at < now() - interval '15 minutes';
  update pathangon_sms_outbox
     set body = '[মুছে ফেলা হয়েছে]'
   where purpose = 'password_reset'
     and status in ('sent', 'failed')
     and body <> '[মুছে ফেলা হয়েছে]';

  update pathangon_sms_outbox
     set status = 'queued', claimed_at = null, device_id = null
   where status = 'sending'
     and claimed_at < now() - interval '5 minutes';

  with picked as (
    select id from pathangon_sms_outbox
     where status = 'queued'
       and purpose in ('password_reset', 'test')  -- step46 reset-only
     order by created_at
     limit v_limit
     for update skip locked
  ), claimed as (
    update pathangon_sms_outbox o
       set status = 'sending', claimed_at = now(),
           device_id = d.id, attempts = o.attempts + 1
      from picked p
     where o.id = p.id
    returning o.id, o.to_number, o.body, o.created_at
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id, 'to_number', to_number, 'body', body)
           order by created_at), '[]'::jsonb)
    into v_items
    from claimed;

  return jsonb_build_object('items', v_items);
end $$;


-- SMS report: শেষ হলে plaintext কোড মোছা
create or replace function sms_report(
  p_secret text, p_id uuid, p_ok boolean, p_error text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  o pathangon_sms_outbox;
begin
  d := sms_device_by_secret(p_secret);
  select * into o from pathangon_sms_outbox where id = p_id;
  if o.id is null then
    raise exception 'SMS পাওয়া যায়নি।';
  end if;
  if o.status in ('sent', 'failed') then
    -- আগেই ফল জানানো হয়েছে; আবার জানালে আগেরটাই থাকবে
    return jsonb_build_object('id', o.id, 'status', o.status);
  end if;
  if coalesce(p_ok, false) then
    update pathangon_sms_outbox
       set status = 'sent', sent_at = now(), error = null,
           device_id = d.id,
           -- step47: পাঠানো শেষ, plaintext কোড আর থাকবে না
           body = case when purpose = 'password_reset'
                       then '[মুছে ফেলা হয়েছে]' else body end
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'sent');
  else
    update pathangon_sms_outbox
       set status = 'failed',
           error = left(coalesce(nullif(trim(coalesce(p_error, '')), ''),
                                 'পাঠানো যায়নি'), 500),
           device_id = d.id,
           body = case when purpose = 'password_reset'
                       then '[মুছে ফেলা হয়েছে]' else body end
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'failed');
  end if;
end $$;


-- কোড মেলা/মেয়াদ শেষ: outbox কোড মোছা
create or replace function password_reset_verify_code(
  p_reset_id uuid, p_code text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_code text := normalize_pin(trim(coalesce(p_code, '')));
  v_token text;
begin
  select * into r from password_resets where id = p_reset_id for update;
  if r.id is null or r.used_at is not null or r.code_hash is null then
    return jsonb_build_object('ok', false, 'error', 'আগে কোড পাঠান।');
  end if;
  if r.code_expires_at < now() then
    perform sms_outbox_redact_reset(r.id);
    return jsonb_build_object('ok', false,
      'error', 'কোডের মেয়াদ শেষ। আবার কোড পাঠান।');
  end if;
  if r.attempts >= 5 then
    perform sms_outbox_redact_reset(r.id);
    return jsonb_build_object('ok', false,
      'error', 'অনেকবার ভুল কোড দেওয়া হয়েছে। আবার শুরু করুন।');
  end if;
  if r.code_hash <> crypt(v_code, r.code_hash) then
    update password_resets set attempts = attempts + 1 where id = r.id;
    return jsonb_build_object('ok', false, 'error', 'কোড ভুল হয়েছে।');
  end if;
  v_token := encode(gen_random_bytes(32), 'hex');
  update password_resets
     set code_hash = null, code_expires_at = null,
         verified_at = now(),
         verify_token_hash = encode(digest(v_token, 'sha256'), 'hex'),
         verify_expires_at = now() + interval '10 minutes'
   where id = r.id;
  perform sms_outbox_redact_reset(r.id);
  return jsonb_build_object('ok', true, 'verify_token', v_token);
end $$;


-- PIN বদল শেষ: outbox কোড মোছা (password_reset_set_pin)
create or replace function password_reset_set_pin(
  p_reset_id uuid, p_verify_token text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_pin text := normalize_pin(coalesce(p_new_pin, ''));
begin
  select * into r from password_resets where id = p_reset_id for update;
  if r.id is null or r.kind = 'app' or r.used_at is not null
     or r.verify_token_hash is null then
    return jsonb_build_object('ok', false,
      'error', 'আগে কোড দিয়ে কনফার্ম করুন।');
  end if;
  if r.verify_expires_at < now() then
    update password_resets
       set verify_token_hash = null, verify_expires_at = null,
           verified_at = null
     where id = r.id;
    return jsonb_build_object('ok', false,
      'error', 'সময় শেষ। আবার কোড পাঠিয়ে কনফার্ম করুন।');
  end if;
  if v_pin !~ '^[0-9]{4,}$' then
    return jsonb_build_object('ok', false,
      'error', 'নতুন PIN কমপক্ষে ৪ সংখ্যার দিন।');
  end if;
  if r.verify_token_hash <>
       encode(digest(coalesce(p_verify_token, ''), 'sha256'), 'hex') then
    return jsonb_build_object('ok', false,
      'error', 'কনফার্ম মেলেনি। আবার শুরু করুন।');
  end if;

  if r.kind = 'admin' then
    update admin_users set pin_hash = crypt(v_pin, gen_salt('bf'))
     where id = r.admin_user_id;
    delete from sessions where admin_user_id = r.admin_user_id;
  else
    update students set guardian_pin_hash = crypt(v_pin, gen_salt('bf'))
     where madrasa_id = r.madrasa_id and is_active
       and payment_normalize_number(guardian_mobile) = r.mobile;
    delete from sessions
     where kind = 'guardian' and madrasa_id = r.madrasa_id
       and guardian_mobile = r.mobile;
  end if;
  update password_resets
     set used_at = now(), verify_token_hash = null,
         verify_expires_at = null, code_hash = null
   where id = r.id;
  perform sms_outbox_redact_reset(r.id);
  return jsonb_build_object('ok', true);
end $$;


-- PIN বদল শেষ: outbox কোড মোছা (app_password_reset_set_pin)
create or replace function app_password_reset_set_pin(
  p_reset_id uuid, p_verify_token text, p_new_pin text,
  p_choice text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  t password_reset_targets;
  v_pin text := normalize_pin(coalesce(p_new_pin, ''));
  v_count int;
  v_m madrasas;
begin
  select * into r from password_resets where id = p_reset_id for update;
  if r.id is null or r.kind <> 'app' or r.used_at is not null
     or r.verify_token_hash is null then
    return jsonb_build_object('ok', false,
      'error', 'আগে কোড দিয়ে কনফার্ম করুন।');
  end if;
  if r.verify_expires_at < now() then
    update password_resets
       set verify_token_hash = null, verify_expires_at = null,
           verified_at = null
     where id = r.id;
    return jsonb_build_object('ok', false,
      'error', 'সময় শেষ। আবার কোড পাঠিয়ে কনফার্ম করুন।');
  end if;
  if v_pin !~ '^[0-9]{4,}$' then
    return jsonb_build_object('ok', false,
      'error', 'নতুন PIN কমপক্ষে ৪ সংখ্যার দিন।');
  end if;
  if r.verify_token_hash <>
       encode(digest(coalesce(p_verify_token, ''), 'sha256'), 'hex') then
    return jsonb_build_object('ok', false,
      'error', 'কনফার্ম মেলেনি। আবার শুরু করুন।');
  end if;

  select count(*) into v_count
    from password_reset_targets where reset_id = r.id;
  if v_count = 0 then
    return jsonb_build_object('ok', false,
      'error', 'কনফার্ম মেলেনি। আবার শুরু করুন।');
  end if;
  if nullif(trim(coalesce(p_choice, '')), '') is not null then
    select * into t from password_reset_targets
     where reset_id = r.id and choice_id = trim(p_choice);
  elsif v_count = 1 then
    select * into t from password_reset_targets where reset_id = r.id;
  end if;
  if t.id is null then
    -- token খরচ হয়নি: প্রতিষ্ঠান বেছে আবার ডাকলেই হবে
    return jsonb_build_object(
      'ok', false, 'code', 'choose_institution',
      'error', 'একাধিক প্রতিষ্ঠানে আপনার অ্যাকাউন্ট আছে। প্রতিষ্ঠান বেছে নিন।',
      'choices', app_password_reset_choices_json(r.id));
  end if;

  -- বেছে নেওয়া প্রতিষ্ঠান মাঝখানে বন্ধ/ট্রায়াল-শেষ হলে আটকানো
  -- (কোড মেলার পরের কথা, তাই জানানো যায় — app_login-এর মতোই)
  if t.madrasa_id is not null then
    select * into v_m from madrasas where id = t.madrasa_id;
    if not v_m.is_active then
      return jsonb_build_object('ok', false, 'code', 'institution_inactive',
        'error', 'এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।');
    end if;
    if institution_trial_expired(v_m) then
      return jsonb_build_object('ok', false, 'code', 'trial_expired',
        'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
    end if;
  end if;

  if t.kind = 'admin' then
    update admin_users set pin_hash = crypt(v_pin, gen_salt('bf'))
     where id = t.admin_user_id;
    delete from sessions where admin_user_id = t.admin_user_id;
  else
    update students set guardian_pin_hash = crypt(v_pin, gen_salt('bf'))
     where madrasa_id = t.madrasa_id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = r.mobile;
    delete from sessions
     where kind = 'guardian' and madrasa_id = t.madrasa_id
       and guardian_mobile = r.mobile;
  end if;
  update password_resets
     set used_at = now(), verify_token_hash = null,
         verify_expires_at = null, code_hash = null
   where id = r.id;
  perform sms_outbox_redact_reset(r.id);
  return jsonb_build_object('ok', true, 'choice_id', t.choice_id);
end $$;


-- পুরনো confirm পথেও কোড মোছা
create or replace function password_reset_confirm(
  p_reset_id uuid, p_code text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_pin text := normalize_pin(coalesce(p_new_pin, ''));
  v_code text := normalize_pin(trim(coalesce(p_code, '')));
begin
  select * into r from password_resets where id = p_reset_id for update;
  if r.id is null or r.kind = 'app' or r.used_at is not null
     or r.code_hash is null then
    raise exception 'আগে কোড পাঠান।';
  end if;
  if r.code_expires_at < now() then
    raise exception 'কোডের মেয়াদ শেষ। আবার কোড পাঠান।';
  end if;
  if r.attempts >= 5 then
    raise exception 'অনেকবার ভুল কোড দেওয়া হয়েছে। আবার শুরু করুন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then
    raise exception 'নতুন PIN কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  if r.code_hash <> crypt(v_code, r.code_hash) then
    update password_resets set attempts = attempts + 1 where id = r.id;
    raise exception 'কোড ভুল হয়েছে।';
  end if;

  if r.kind = 'admin' then
    update admin_users set pin_hash = crypt(v_pin, gen_salt('bf'))
     where id = r.admin_user_id;
    delete from sessions where admin_user_id = r.admin_user_id;
  else
    update students set guardian_pin_hash = crypt(v_pin, gen_salt('bf'))
     where madrasa_id = r.madrasa_id and is_active
       and payment_normalize_number(guardian_mobile) = r.mobile;
    delete from sessions
     where kind = 'guardian' and madrasa_id = r.madrasa_id
       and guardian_mobile = r.mobile;
  end if;
  update password_resets set used_at = now(), code_hash = null where id = r.id;
  perform sms_outbox_redact_reset(r.id);
  return jsonb_build_object('ok', true);
end $$;
-- ফি রেকর্ড: pending বিকাশে দ্বিগুণ নয়, ঢাকার তারিখ
create or replace function admin_record_fee_payment(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text; v_amount numeric;
        v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'কোন খাতে টাকা নিচ্ছেন লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','nagad','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  -- step47: একই খাতে বিকাশ জমা যাচাই বাকি থাকলে নগদ রেকর্ড
  -- নয় — দুটোই বসলে দ্বিগুণ পরিশোধ। আগে বিকাশের সিদ্ধান্ত।
  perform pg_advisory_xact_lock(hashtext('fee_student:' || st.id::text));
  if exists (select 1 from bkash_submissions
              where madrasa_id = a.madrasa_id and student_id = st.id
                and status = 'pending'
                and lower(trim(coalesce(fee_title, '')))
                    = lower(trim(p->>'title'))) then
    raise exception 'এই খাতে বিকাশ জমা যাচাই বাকি আছে। আগে বিকাশ তালিকা থেকে সেটার সিদ্ধান্ত নিন, তারপর প্রয়োজনে এখানে রেকর্ড করুন।';
  end if;
  v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
  insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method,
                            receipt_no, received_by)
  values (a.madrasa_id, st.id, trim(p->>'title'), v_amount,
          coalesce(nullif(p->>'paid_on','')::date,
                    (now() at time zone 'Asia/Dhaka')::date),
          coalesce(p->>'method','cash'), v_receipt, a.id)
  returning id into v_id;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt,
    'student_name', st.name, 'student_code', st.student_code,
    'photo_data', st.photo_data,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date,
                    (now() at time zone 'Asia/Dhaka')::date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;


-- ইভেন্ট ফি আদায়: pending বিকাশে দ্বিগুণ নয়
create or replace function admin_event_fee_collect(
  p_token uuid, p_claim_id uuid, p_action text default 'paid',
  p_method text default 'cash')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; cl event_fee_claims; e event_fees;
        v_receipt text; v_method text;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  v_method := coalesce(nullif(trim(p_method),''), 'cash');
  if v_method not in ('cash','nagad','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  select * into cl from event_fee_claims
   where id = p_claim_id and madrasa_id = a.madrasa_id for update;
  if cl.id is null then raise exception 'দাবিটা পাওয়া যায়নি।'; end if;
  select * into e from event_fees where id = cl.event_fee_id;
  -- step47: বিকাশ জমা যাচাই বাকি থাকলে নগদ আদায়/মওকুফ নয়
  if cl.status = 'pending' or exists (
       select 1 from bkash_submissions
        where event_claim_id = cl.id and status = 'pending') then
    raise exception 'এই ফির বিকাশ জমা যাচাই বাকি আছে। আগে বিকাশ তালিকা থেকে সেটার সিদ্ধান্ত নিন।';
  end if;

  if p_action = 'paid' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no,
                                'method', cl.method);
    end if;
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount,
                              paid_on, method, receipt_no, received_by,
                              event_claim_id)
    values (a.madrasa_id, cl.student_id, e.title, cl.amount,
            (now() at time zone 'Asia/Dhaka')::date, v_method, v_receipt, a.id, cl.id);
    update event_fee_claims
       set status = 'paid', receipt_no = v_receipt,
           paid_on = (now() at time zone 'Asia/Dhaka')::date, method = v_method, decided_by = a.id
     where id = cl.id;
    return jsonb_build_object('status','paid','receipt_no',v_receipt,
                              'method', v_method);
  elsif p_action = 'waived' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no,
                                'method', cl.method);
    end if;
    update event_fee_claims set status = 'waived', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','waived');
  elsif p_action = 'due' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no,
                                'method', cl.method);
    end if;
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','due');
  end if;
  raise exception 'কাজটা বোঝা যায়নি।';
end $$;


-- বিকাশ মঞ্জুর: পরিশোধ হয়ে থাকলে আবার নয়
create or replace function admin_decide_bkash(p_token uuid, p_id uuid,
                                              p_approve boolean,
                                              p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; b bkash_submissions; v_receipt text;
begin
  a := require_user_module(p_token, 'bkash', array['muhtamim','accountant']);
  select * into b from bkash_submissions
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending'
   for update;
  if b.id is null then
    raise exception 'জমাটা পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।';
  end if;
  if p_approve then
    -- step47: দাবি আগেই পরিশোধ/মওকুফ হলে আবার টাকা বসবে না
    if b.event_claim_id is not null and exists (
         select 1 from event_fee_claims
          where id = b.event_claim_id
            and status in ('paid', 'waived') for update) then
      raise exception 'এই ফি আগেই পরিশোধ/মওকুফ হয়েছে। এই বিকাশ জমাটা বাতিল করে অভিভাবকের সঙ্গে হিসাব মেলান।';
    end if;
    -- একই খাতে জমার সময়ের কাছাকাছি নগদ রেকর্ড থাকলে দ্বিগুণ
    -- হতে পারে — থামিয়ে হিসাব মেলাতে বলা হয় (নগদটা ভুল হলে
    -- মুছে তারপর মঞ্জুর, বিকাশটা ভুল হলে জমা বাতিল)।
    if b.event_claim_id is null and exists (
         select 1 from fee_payments fp
          where fp.madrasa_id = a.madrasa_id
            and fp.student_id = b.student_id
            and lower(trim(fp.title))
                = lower(trim(coalesce(nullif(b.fee_title,''), 'বিকাশ ফি')))
            and fp.amount = b.amount
            and fp.method <> 'bkash'
            and fp.paid_on >= (b.created_at at time zone 'Asia/Dhaka')::date - 2) then
      raise exception 'একই খাতে একই পরিমাণ টাকা আগেই রেকর্ড হয়েছে। দ্বিগুণ যাতে না হয়, আগে হিসাব মেলান: নগদ রেকর্ডটা ভুল হলে সেটা মুছে তারপর মঞ্জুর করুন, বিকাশ জমাটা ভুল হলে বাতিল করুন।';
    end if;
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount, paid_on,
                              method, receipt_no, received_by, event_claim_id)
    values (a.madrasa_id, b.student_id,
            coalesce(nullif(b.fee_title,''), 'বিকাশ ফি'), b.amount,
            (now() at time zone 'Asia/Dhaka')::date, 'bkash', v_receipt, a.id, b.event_claim_id);
    update bkash_submissions set status = 'approved', decided_by = a.id,
           decided_at = now(), receipt_no = v_receipt,
           decision_note = coalesce(p_note,''), screenshot_data = null
     where id = b.id;
    if b.event_claim_id is not null then
      update event_fee_claims
         set status = 'paid', receipt_no = v_receipt,
             paid_on = (now() at time zone 'Asia/Dhaka')::date, method = 'bkash', decided_by = a.id
       where id = b.event_claim_id and status <> 'paid';
    end if;
    return jsonb_build_object('status','approved','receipt_no',v_receipt);
  else
    update bkash_submissions set status = 'rejected', decided_by = a.id,
           decided_at = now(), decision_note = coalesce(p_note,''),
           screenshot_data = null
     where id = b.id;
    if b.event_claim_id is not null then
      update event_fee_claims set status = 'due'
       where id = b.event_claim_id and status = 'pending';
    end if;
    return jsonb_build_object('status','rejected');
  end if;
end $$;


-- অভিভাবক বিকাশ জমা: race/দ্বিগুণ pending নয়
create or replace function guardian_submit_bkash(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st students; v_id uuid; v_amount numeric; v_trx text;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  perform require_module(st.madrasa_id, 'bkash');
  if coalesce(trim(p->>'fee_title'),'') = '' then
    raise exception 'কোন খাতের ফি দিচ্ছেন লিখুন।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  v_trx := upper(trim(coalesce(p->>'trx_id','')));
  if length(v_trx) < 6 then raise exception 'Transaction ID ঠিকমতো লিখুন।'; end if;
  if coalesce(p->>'screenshot_data','') not like 'data:image/%' then
    raise exception 'বিকাশের স্ক্রিনশটের ছবি দিন।';
  end if;
  if length(p->>'screenshot_data') > 500000 then
    raise exception 'স্ক্রিনশটটা অনেক বড়। আরেকবার ছোট করে দিন।';
  end if;
  -- step47: একসঙ্গে দুবার জমা (double-click/race) আটকানো
  perform pg_advisory_xact_lock(
    hashtext('bkash_trx:' || st.madrasa_id::text || ':' || v_trx));
  perform pg_advisory_xact_lock(hashtext('fee_student:' || st.id::text));
  if exists (select 1 from bkash_submissions
              where madrasa_id = st.madrasa_id and upper(trx_id) = v_trx
                and status in ('pending','approved')) then
    raise exception 'এই Transaction ID আগেই জমা হয়েছে।';
  end if;
  if exists (select 1 from bkash_submissions
              where madrasa_id = st.madrasa_id and student_id = st.id
                and status = 'pending' and event_claim_id is null
                and lower(trim(coalesce(fee_title, '')))
                    = lower(trim(p->>'fee_title'))
                and amount = v_amount) then
    raise exception 'এই খাতের বিকাশ জমা যাচাই হচ্ছে, অপেক্ষা করুন।';
  end if;
  insert into bkash_submissions (madrasa_id, student_id, amount, trx_id,
                                 screenshot_data, fee_title)
  values (st.madrasa_id, st.id, v_amount, v_trx,
          p->>'screenshot_data', trim(p->>'fee_title'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'status', 'pending');
end $$;


-- ইভেন্ট বিকাশ জমা: TrxID race নয়
create or replace function guardian_submit_event_bkash(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; cl event_fee_claims; e event_fees;
  v_id uuid; v_trx text;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  perform require_module(st.madrasa_id, 'bkash');
  select * into cl from event_fee_claims
   where id = nullif(p->>'claim_id','')::uuid
     and student_id = st.id for update;
  if cl.id is null then raise exception 'দাবিটা পাওয়া যায়নি।'; end if;
  if cl.status = 'paid' then
    raise exception 'এই ফি আগেই পরিশোধ হয়েছে।';
  end if;
  if cl.status = 'pending' then
    raise exception 'আপনার জমা যাচাই হচ্ছে, অপেক্ষা করুন।';
  end if;
  select * into e from event_fees where id = cl.event_fee_id;
  if not e.is_open then
    raise exception 'এই ইভেন্টের ফি নেওয়া বন্ধ আছে।';
  end if;
  v_trx := upper(trim(coalesce(p->>'trx_id','')));
  if length(v_trx) < 6 then
    raise exception 'Transaction ID ঠিকমতো লিখুন।';
  end if;
  if coalesce(p->>'screenshot_data','') not like 'data:image/%' then
    raise exception 'বিকাশের স্ক্রিনশটের ছবি দিন।';
  end if;
  if length(p->>'screenshot_data') > 500000 then
    raise exception 'স্ক্রিনশটটা অনেক বড়। আরেকবার ছোট করে দিন।';
  end if;
  perform pg_advisory_xact_lock(
    hashtext('bkash_trx:' || st.madrasa_id::text || ':' || v_trx));
  if exists (select 1 from bkash_submissions
              where madrasa_id = st.madrasa_id and upper(trx_id) = v_trx
                and status in ('pending','approved')) then
    raise exception 'এই Transaction ID আগেই জমা হয়েছে।';
  end if;
  insert into bkash_submissions (madrasa_id, student_id, amount, trx_id,
                                 screenshot_data, fee_title, event_claim_id)
  values (st.madrasa_id, st.id, cl.amount, v_trx,
          p->>'screenshot_data', e.title, cl.id)
  returning id into v_id;
  update event_fee_claims set status = 'pending' where id = cl.id;
  return jsonb_build_object('id', v_id, 'status', 'pending');
end $$;


-- ছাত্র যোগ: double-click দ্বিগুণ নয়
create or replace function admin_save_student(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_code text;
        v_mobile text; v_pin text; v_hash text;
        v_adm numeric; v_mon numeric;
begin
  a := require_user_module(p_token, 'students', array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  v_mobile := normalize_mobile(p->>'guardian_mobile');
  if length(v_mobile) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  v_pin := coalesce(p->>'guardian_pin','');
  if v_pin <> '' and length(normalize_pin(v_pin)) < 4 then
    raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  -- step46: অন্য প্রতিষ্ঠানের জামাতে ছাত্র বসানো যাবে না
  if nullif(p->>'class_id','') is not null and not exists (
       select 1 from classes
        where id = (p->>'class_id')::uuid
          and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if coalesce(p->>'gender','') not in ('','male','female') then
    raise exception 'ছেলে/মেয়ে ঠিক বেছে নিন।';
  end if;
  v_adm := coalesce(nullif(p->>'admission_fee','')::numeric, 0);
  v_mon := coalesce(nullif(p->>'monthly_fee','')::numeric, 0);
  if v_adm < 0 or v_mon < 0 then
    raise exception 'ভর্তি ফি ও মাসিক ফি ঋণাত্মক হতে পারে না।';
  end if;
  select guardian_pin_hash into v_hash from students
   where madrasa_id = a.madrasa_id and guardian_pin_hash is not null
     and right(normalize_mobile(guardian_mobile), 11) = right(v_mobile, 11)
     and id is distinct from nullif(p->>'id','')::uuid
   order by created_at limit 1;
  if v_pin = '' and v_hash is null
     and (nullif(p->>'id','') is null
          or not exists (select 1 from students
                          where id = (p->>'id')::uuid
                            and madrasa_id = a.madrasa_id
                            and guardian_pin_hash is not null)) then
    raise exception 'অভিভাবকের পিন দিন। মোবাইল নম্বরটাই অভিভাবকের username, পিনটা আপনি বসিয়ে দিন।';
  end if;
  v_code := nullif(trim(coalesce(p->>'student_code','')),'');
  if v_code is null then
    select student_code into v_code from students
     where id = nullif(p->>'id','')::uuid and madrasa_id = a.madrasa_id;
  end if;
  if v_code is null then
    v_code := next_student_code(a.madrasa_id);
  end if;
  if nullif(p->>'id','') is null then
    -- step47: double-click/একসঙ্গে দুবারে একই ছাত্র দুজন নয়।
    -- ২ মিনিটের মধ্যে হুবহু একই (নাম+অভিভাবক মোবাইল+জামাত+
    -- রোল) ছাত্র থাকলে থামানো হয়; পরে ইচ্ছে করে আবার যোগ
    -- করা যাবে।
    perform pg_advisory_xact_lock(hashtext(
      'student_dup:' || a.madrasa_id::text || ':' || right(v_mobile, 11)
      || ':' || lower(trim(p->>'name'))));
    if exists (select 1 from students
                where madrasa_id = a.madrasa_id and is_active
                  and lower(trim(name)) = lower(trim(p->>'name'))
                  and right(normalize_mobile(guardian_mobile), 11)
                      = right(v_mobile, 11)
                  and class_id is not distinct from
                      nullif(p->>'class_id','')::uuid
                  and coalesce(roll_no, '') = coalesce(p->>'roll_no', '')
                  and created_at > now() - interval '2 minutes') then
      raise exception 'এই ছাত্রটা এইমাত্র যোগ হয়েছে। তালিকায় দেখুন; সত্যিই আরেকজন হলে একটু পরে আবার চেষ্টা করুন।';
    end if;
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, card_expiry, admission_fee, monthly_fee, gender)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date, v_adm, v_mon,
        coalesce(p->>'gender',''))
    returning id into v_id;
  else
    update students set
        student_code = v_code, name = trim(p->>'name'),
        father_name = coalesce(p->>'father_name',''), mother_name = coalesce(p->>'mother_name',''),
        class_id = nullif(p->>'class_id','')::uuid, roll_no = coalesce(p->>'roll_no',''),
        date_of_birth = nullif(p->>'date_of_birth','')::date,
        blood_group = coalesce(p->>'blood_group',''),
        guardian_name = coalesce(p->>'guardian_name',''),
        guardian_mobile = v_mobile,
        guardian_pin_hash = case when v_pin <> ''
                                 then crypt(normalize_pin(v_pin), gen_salt('bf'))
                                 when guardian_pin_hash is null then v_hash
                                 else guardian_pin_hash end,
        address = coalesce(p->>'address',''),
        photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','') else photo_data end,
        card_expiry = nullif(p->>'card_expiry','')::date,
        admission_fee = case when p ? 'admission_fee' then v_adm else admission_fee end,
        monthly_fee = case when p ? 'monthly_fee' then v_mon else monthly_fee end,
        gender = case when p ? 'gender' then coalesce(p->>'gender','') else gender end,
        is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  end if;
  if v_pin <> '' then
    update students
       set guardian_pin_hash = (select guardian_pin_hash from students where id = v_id)
     where madrasa_id = a.madrasa_id
       and right(normalize_mobile(guardian_mobile), 11) = right(v_mobile, 11);
  end if;
  return jsonb_build_object('id', v_id, 'student_code', v_code);
exception when unique_violation then
  raise exception 'এই আইডি নম্বর আগেই আছে। অন্য আইডি নম্বর দিন।';
end $$;


-- ভর্তি আবেদন: race দ্বিগুণ নয়
create or replace function submit_admission(p_slug text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m madrasas; v_id uuid; v_class uuid;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'student_name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  if length(normalize_mobile(p->>'guardian_mobile')) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  -- step46: class_id এই প্রতিষ্ঠানেরই হতে হবে, নয়তো খালি
  v_class := nullif(p->>'class_id','')::uuid;
  if v_class is not null and not exists (
       select 1 from classes where id = v_class and madrasa_id = m.id) then
    v_class := null;
  end if;
  -- step47: একসঙ্গে দুবার এলে race-এও একটাই আবেদন
  perform pg_advisory_xact_lock(hashtext(
    'admission_dup:' || m.id::text || ':'
    || normalize_mobile(p->>'guardian_mobile') || ':'
    || lower(trim(p->>'student_name'))));
  -- একই নম্বর থেকে ১০ মিনিটের মধ্যে একই আবেদন আবার এলে পুরনোটাই ফেরত
  select id into v_id from admission_applications
   where madrasa_id = m.id and guardian_mobile = normalize_mobile(p->>'guardian_mobile')
     and student_name = trim(p->>'student_name') and status = 'pending'
     and created_at > now() - interval '10 minutes' limit 1;
  if v_id is not null then return jsonb_build_object('id', v_id, 'duplicate', true); end if;
  insert into admission_applications (madrasa_id, student_name, father_name, mother_name,
      class_id, class_name, date_of_birth, blood_group, guardian_name, guardian_mobile,
      address, photo_data)
  values (m.id, trim(p->>'student_name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), v_class,
      coalesce(p->>'class_name',''), nullif(p->>'date_of_birth','')::date,
      coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
      normalize_mobile(p->>'guardian_mobile'), coalesce(p->>'address',''),
      nullif(p->>'photo_data',''))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'duplicate', false);
end $$;


-- আবেদন সিদ্ধান্ত: একসঙ্গে দুবার নয়
create or replace function admin_decide_application(
  p_token uuid, p_id uuid, p_approve boolean, p_guardian_pin text default null,
  p_admission_fee numeric default 0, p_monthly_fee numeric default 0)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; ap admission_applications; v_student uuid; v_code text;
        v_hash text;
begin
  a := require_user_module(p_token, 'students', array['muhtamim','accountant']);
  if coalesce(p_admission_fee,0) < 0 or coalesce(p_monthly_fee,0) < 0 then
    raise exception 'ভর্তি ফি ও মাসিক ফি ঋণাত্মক হতে পারে না।';
  end if;
  -- step47: একসঙ্গে দুজন মঞ্জুর করলে ছাত্র একজনই (row lock)
  select * into ap from admission_applications
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending'
   for update;
  if ap.id is null then raise exception 'আবেদন পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।'; end if;
  if p_approve then
    if coalesce(p_guardian_pin,'') <> '' then
      if length(normalize_pin(p_guardian_pin)) < 4 then
        raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
      end if;
      v_hash := crypt(normalize_pin(p_guardian_pin), gen_salt('bf'));
    else
      select guardian_pin_hash into v_hash from students
       where madrasa_id = a.madrasa_id and guardian_pin_hash is not null
         and right(normalize_mobile(guardian_mobile), 11)
             = right(normalize_mobile(ap.guardian_mobile), 11)
       order by created_at limit 1;
      if v_hash is null then
        raise exception 'অভিভাবকের পিন দিন। মোবাইল নম্বরটাই অভিভাবকের username, পিনটা আপনি বসিয়ে দিন।';
      end if;
    end if;
    -- step46: আবেদনে অন্য প্রতিষ্ঠানের class_id থাকলে বাদ
    if ap.class_id is not null and not exists (
         select 1 from classes
          where id = ap.class_id and madrasa_id = a.madrasa_id) then
      ap.class_id := null;
    end if;
    v_code := next_student_code(a.madrasa_id);
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, admission_fee, monthly_fee)
    values (a.madrasa_id, v_code, ap.student_name, ap.father_name, ap.mother_name, ap.class_id,
        ap.date_of_birth, ap.blood_group, ap.guardian_name, ap.guardian_mobile, v_hash,
        ap.address, ap.photo_data,
        coalesce(p_admission_fee,0), coalesce(p_monthly_fee,0))
    returning id into v_student;
    if coalesce(p_guardian_pin,'') <> '' then
      update students set guardian_pin_hash = v_hash
       where madrasa_id = a.madrasa_id
         and right(normalize_mobile(guardian_mobile), 11)
             = right(normalize_mobile(ap.guardian_mobile), 11);
    end if;
    update admission_applications set status = 'approved', decided_by = a.id,
           decided_at = now(), created_student_id = v_student where id = p_id;
    return jsonb_build_object('status','approved','student_id',v_student,'student_code',v_code);
  else
    update admission_applications set status = 'rejected', decided_by = a.id,
           decided_at = now() where id = p_id;
    return jsonb_build_object('status','rejected');
  end if;
end $$;


-- নোটিশ: দায়িত্বধারী শিক্ষক যেকোনো জামাতে
create or replace function admin_save_notice(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users; v_id uuid; v_audience text;
  v_teacher uuid; v_class uuid; v_student uuid;
  v_old notices;
begin
  a := require_user_module(p_token, 'notices', array['muhtamim','teacher']);
  if coalesce(trim(p->>'title'),'') = '' then
    raise exception 'নোটিশের শিরোনাম দিন।';
  end if;

  -- audience না এলে পুরনো is_public হিসাব (আগের ফর্মের সঙ্গে মিল)
  v_audience := nullif(trim(coalesce(p->>'audience','')), '');
  if v_audience is null then
    v_audience := case when coalesce((p->>'is_public')::boolean, true)
      then 'public' else 'guardians' end;
  end if;
  if v_audience not in
      ('public','teachers','teacher','guardians','class','student') then
    raise exception 'নোটিশ কারা পাবে ঠিক করে বেছে দিন।';
  end if;

  -- step46: শিক্ষক দায়িত্ব ছাড়া সবার/শিক্ষকদের নোটিশ দিতে
  -- পারবেন না; শুধু নিজের জামাত বা ছাত্রের অভিভাবকদের।
  if a.role = 'teacher' and not has_duty(a, 'notices')
     and v_audience not in ('class', 'student') then
    raise exception 'শিক্ষক শুধু নিজের জামাত বা ছাত্রের অভিভাবকদের নোটিশ দিতে পারবেন।';
  end if;

  v_teacher := case when v_audience = 'teacher'
    then nullif(p->>'audience_teacher_id','')::uuid end;
  v_class := case when v_audience = 'class'
    then nullif(p->>'audience_class_id','')::uuid end;
  v_student := case when v_audience = 'student'
    then nullif(p->>'audience_student_id','')::uuid end;

  if v_audience = 'teacher' then
    if v_teacher is null or not exists (
      select 1 from teachers
       where id = v_teacher and madrasa_id = a.madrasa_id) then
      raise exception 'কোন শিক্ষক পাবেন বেছে দিন।';
    end if;
  elsif v_audience = 'class' then
    if v_class is null or not exists (
      select 1 from classes
       where id = v_class and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ক্লাস/জামাতের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' and not has_duty(a, 'notices') then
      perform require_teacher_class(a, v_class);
    end if;
  elsif v_audience = 'student' then
    if v_student is null or not exists (
      select 1 from students
       where id = v_student and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ছাত্রের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' and not has_duty(a, 'notices') then
      perform require_teacher_class(a,
        (select class_id from students where id = v_student));
    end if;
  end if;

  if nullif(p->>'id','') is null then
    insert into notices (madrasa_id, title, body, notice_date,
                         is_public, audience, audience_teacher_id,
                         audience_class_id, audience_student_id,
                         created_by)
    values (a.madrasa_id, trim(p->>'title'), coalesce(p->>'body',''),
            coalesce(nullif(p->>'notice_date','')::date, current_date),
            v_audience = 'public', v_audience,
            v_teacher, v_class, v_student, a.id)
    returning id into v_id;
  else
    select * into v_old from notices
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id;
    if v_old.id is null then raise exception 'নোটিশ পাওয়া যায়নি।'; end if;
    -- step46: শিক্ষক শুধু নিজের দেওয়া নোটিশ বদলাতে পারবেন
    -- (নোটিশের দায়িত্ব দেওয়া থাকলে সবই পারবেন)
    if a.role = 'teacher' and not has_duty(a, 'notices')
       and v_old.created_by is distinct from a.id then
      raise exception 'নোটিশ পাওয়া যায়নি।';
    end if;
    update notices
       set title = trim(p->>'title'),
           body = coalesce(p->>'body',''),
           notice_date = coalesce(nullif(p->>'notice_date','')::date,
                                  notice_date),
           is_public = v_audience = 'public',
           audience = v_audience,
           audience_teacher_id = v_teacher,
           audience_class_id = v_class,
           audience_student_id = v_student
     where id = v_old.id
    returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id, 'audience', v_audience);
end $$;


-- মডিউল তালিকায় diary/complaints (step47)
create or replace function all_module_keys() returns text[]
language sql immutable as $$
  select array['attendance','fees','donors','accounts','files','notices','gallery',
               'exams','routine','leave','library','bkash','sms','reports','id_card',
               'teachers','diary','complaints']
$$;
revoke execute on function all_module_keys() from public, anon, authenticated;


-- প্রতিষ্ঠান তৈরি: ট্রায়াল ৭ দিন, CORE ফিসহ চালু
create or replace function super_create_institution(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; k text;
  v_type text := coalesce(nullif(p->>'institution_type',''), 'madrasa');
  v_name text := trim(coalesce(p->>'name',''));
  v_slug text := lower(trim(coalesce(p->>'slug','')));
  v_tpl text := coalesce(nullif(p->>'site_template',''),
                         case when v_type = 'school' then 'school-1' else 'madrasa-1' end);
  v_user text := lower(trim(coalesce(p->>'admin_username','')));
  v_pin text := normalize_pin(coalesce(p->>'admin_pin',''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_type not in ('school', 'madrasa') then
    raise exception 'প্রতিষ্ঠানের ধরন ঠিক বেছে নিন (স্কুল/মাদ্রাসা)।';
  end if;
  if v_name = '' then raise exception 'প্রতিষ্ঠানের নাম দিন।'; end if;
  if v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
    raise exception 'slug ইংরেজি ছোট হাতের অক্ষর, সংখ্যা আর হাইফেন দিয়ে দিন (যেমন: darul-ulum)।';
  end if;
  if not valid_site_template(v_type, v_tpl) then
    raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  if v_user !~ '^[a-z0-9._-]{3,}$' then
    raise exception 'অ্যাডমিনের ব্যবহারকারীর নাম ইংরেজিতে কমপক্ষে ৩ অক্ষরের দিন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then
    raise exception 'অ্যাডমিনের PIN কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  insert into madrasas (slug, name, institution_type,
                        subscription_until, subscription_status, is_trial)
  values (v_slug, v_name, v_type,
          case when coalesce((p->>'is_trial')::boolean, false)
               then (now() at time zone 'Asia/Dhaka')::date + 6
               else nullif(p->>'subscription_until','')::date end,
          case when coalesce((p->>'is_trial')::boolean, false) then 'active'
               when p->>'subscription_status' in ('active','expired')
               then p->>'subscription_status' else 'active' end,
          coalesce((p->>'is_trial')::boolean, false))
  returning id into v_id;
  insert into institution_settings (madrasa_id, name, site_template)
  values (v_id, v_name, v_tpl);
  insert into sms_settings (madrasa_id) values (v_id)
  on conflict (madrasa_id) do nothing;
  foreach k in array all_module_keys() loop
    insert into madrasa_modules values (
      v_id, k,
      -- step47: CORE মডিউল সবসময় চালু (ফর্মে fees বাদ গেলেও
      -- নতুন প্রতিষ্ঠানে ফি বন্ধ হয়ে তৈরি হবে না)
      case when k in ('attendance','fees','notices','teachers',
                      'diary','complaints') then true
           when (p->'modules') ? k
             then coalesce((p->'modules'->>k)::boolean, false)
           else false end);
  end loop;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (v_id, v_user, coalesce(nullif(trim(p->>'admin_display_name'),''), v_name),
          'muhtamim', crypt(v_pin, gen_salt('bf')));
  perform super_audit(a, 'institution_create', jsonb_build_object(
    'madrasa_id', v_id, 'slug', v_slug, 'name', v_name,
    'institution_type', v_type, 'site_template', v_tpl, 'admin_username', v_user));
  return jsonb_build_object('id', v_id, 'slug', v_slug);
exception when unique_violation then
  raise exception 'এই slug বা ব্যবহারকারীর নাম আগেই আছে। অন্য slug/নাম দিন।';
end $$;


-- প্রতিষ্ঠান সংরক্ষণ: ট্রায়াল ৭ দিন, CORE চালু
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; k text; v_type text; v_tpl text; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  if nullif(p->>'id','') is null then
    -- পুরনো পথে তৈরি: মূল অংশ চালু, বাকি বন্ধ
    v_type := coalesce(nullif(p->>'institution_type',''), 'madrasa');
    if v_type not in ('school', 'madrasa') then
      raise exception 'প্রতিষ্ঠানের ধরন ঠিক বেছে নিন (স্কুল/মাদ্রাসা)।';
    end if;
    v_tpl := coalesce(nullif(p->>'site_template',''),
                      case when v_type = 'school' then 'school-1' else 'madrasa-1' end);
    if not valid_site_template(v_type, v_tpl) then
      raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
    end if;
    if trim(coalesce(p->>'name','')) = '' then raise exception 'প্রতিষ্ঠানের নাম দিন।'; end if;
    if lower(trim(coalesce(p->>'slug',''))) !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
      raise exception 'slug ইংরেজি ছোট হাতের অক্ষর, সংখ্যা আর হাইফেন দিয়ে দিন।';
    end if;
    insert into madrasas (slug, name, institution_type)
    values (lower(trim(p->>'slug')), trim(p->>'name'), v_type)
    returning id into v_id;
    insert into institution_settings (madrasa_id, name, site_template)
    values (v_id, trim(p->>'name'), v_tpl);
    insert into sms_settings (madrasa_id) values (v_id)
    on conflict (madrasa_id) do nothing;
    foreach k in array all_module_keys() loop
      insert into madrasa_modules values (v_id, k, k in ('attendance','fees','notices','teachers','diary','complaints'));
    end loop;
    perform super_audit(a, 'institution_create', jsonb_build_object(
      'madrasa_id', v_id, 'slug', lower(trim(p->>'slug')),
      'name', trim(p->>'name'), 'institution_type', v_type, 'site_template', v_tpl));
  else
    v_id := (p->>'id')::uuid;
    select * into m from madrasas where id = v_id;
    if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
    if (p ? 'institution_type') and coalesce(p->>'institution_type','') not in ('school','madrasa') then
      raise exception 'প্রতিষ্ঠানের ধরন ঠিক বেছে নিন (স্কুল/মাদ্রাসা)।';
    end if;
    if (p ? 'subscription_status')
       and coalesce(p->>'subscription_status','') not in ('active','expired') then
      raise exception 'সাবস্ক্রিপশনের অবস্থা ঠিক বেছে নিন।';
    end if;
    update madrasas set
      name = coalesce(nullif(trim(p->>'name'),''), name),
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      institution_type = coalesce(nullif(p->>'institution_type',''), institution_type),
      subscription_until = case
                                when coalesce((p->>'is_trial')::boolean, false)
                                then (now() at time zone 'Asia/Dhaka')::date + 6
                                when p ? 'subscription_until'
                                then nullif(p->>'subscription_until','')::date
                                else subscription_until end,
      subscription_status = case
                                when coalesce((p->>'is_trial')::boolean, false)
                                then 'active'
                                else coalesce(nullif(p->>'subscription_status',''), subscription_status) end,
      is_trial = case when p ? 'is_trial'
                      then coalesce((p->>'is_trial')::boolean, false)
                      when p ? 'subscription_until' then false
                      else is_trial end
     where id = v_id
     returning * into m;
    if nullif(trim(p->>'name'),'') is not null then
      update institution_settings set name = trim(p->>'name'), updated_at = now()
       where madrasa_id = v_id;
    end if;
    if p ? 'site_template' then
      if not valid_site_template(m.institution_type, p->>'site_template') then
        raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
      end if;
      insert into institution_settings (madrasa_id, site_template)
      values (v_id, p->>'site_template')
      on conflict (madrasa_id) do update
        set site_template = excluded.site_template, updated_at = now();
    elsif (p ? 'institution_type') then
      -- ধরন বদলালে আগের টেমপ্লেট না মিললে ওই ধরনের টেমপ্লেট ১ বসবে
      update institution_settings
         set site_template = case when m.institution_type = 'school'
                                  then 'school-1' else 'madrasa-1' end,
             updated_at = now()
       where madrasa_id = v_id
         and not valid_site_template(m.institution_type, site_template);
    end if;
    if not m.is_active then
      delete from sessions where madrasa_id = v_id;
    end if;
    perform super_audit(a, 'institution_update', jsonb_build_object(
      'madrasa_id', v_id, 'slug', m.slug, 'name', m.name,
      'institution_type', m.institution_type, 'is_active', m.is_active,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status));
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;


-- ট্রায়াল শুরু: ঠিক ৭ দিন (আজসহ)
create or replace function super_start_trial(p_token uuid, p_madrasa uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set is_trial = true,
         do_not_call = false,
         subscription_status = 'active',
         subscription_until = (now() at time zone 'Asia/Dhaka')::date + 6
   where id = p_madrasa
   returning * into m;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'trial_start', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'name', m.name,
    'subscription_until', m.subscription_until));
  return jsonb_build_object('id', m.id,
    'subscription_until', m.subscription_until, 'is_trial', true);
end $$;


-- ---------- ৫) cross-tenant composite FK (NOT VALID) ----------
-- পুরনো সারি যাচাই হবে না (deploy আটকাবে না), কিন্তু নতুন/
-- বদলানো সারিতে অন্য প্রতিষ্ঠানের জামাত বসানো যাবে না।
create unique index if not exists classes_id_madrasa_key
  on classes (id, madrasa_id);
do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('students', 'class_id', 'set null'),
      ('admission_applications', 'class_id', 'set null'),
      ('class_fees', 'class_id', 'cascade'),
      ('notices', 'audience_class_id', 'set null'),
      ('exams', 'class_id', 'set null'),
      ('exam_subjects', 'class_id', 'cascade'),
      ('routine_entries', 'class_id', 'cascade'),
      ('teacher_classes', 'class_id', 'cascade'),
      ('event_fees', 'class_id', 'set null'),
      ('diary_entries', 'class_id', 'cascade')
    ) as t(tbl, col, act)
  loop
    if not exists (select 1 from pg_constraint
                    where conname = r.tbl || '_' || r.col
                                    || '_tenant_fk') then
      execute format(
        'alter table %I add constraint %I foreign key (%I, madrasa_id)'
        || ' references classes (id, madrasa_id) on delete %s not valid',
        r.tbl, r.tbl || '_' || r.col || '_tenant_fk', r.col,
        case when r.act = 'cascade' then 'cascade'
             else 'set null (' || r.col || ')' end);
    end if;
  end loop;
end $$;

-- ---------- ৯) index ----------
create index if not exists students_guardian_mobile11_idx
  on students (madrasa_id,
               (right(normalize_mobile(guardian_mobile), 11)))
  where is_active;
create index if not exists bkash_student_status_idx
  on bkash_submissions (madrasa_id, student_id, status);
create index if not exists fee_payments_student_paid_idx
  on fee_payments (student_id, paid_on);
create index if not exists sms_outbox_quota_number_idx
  on pathangon_sms_outbox (purpose, to_number, created_at);
create index if not exists sms_outbox_quota_inst_idx
  on pathangon_sms_outbox (purpose, institution_id, created_at);
create index if not exists sessions_admin_idx
  on sessions (admin_user_id) where admin_user_id is not null;
create index if not exists sessions_guardian_idx
  on sessions (madrasa_id, guardian_mobile)
  where guardian_mobile is not null;
create index if not exists admission_pending_dup_idx
  on admission_applications (madrasa_id, guardian_mobile, created_at)
  where status = 'pending';

-- TrxID / রসিদ unique: পুরনো দ্বিগুণ ডাটা থাকলে index বাদ
-- যাবে (deploy আটকাবে না), যাচাইয়ের সারিতে false দেখা যাবে।
do $$
begin
  begin
    create unique index if not exists bkash_trx_unique_idx
      on bkash_submissions (madrasa_id, upper(trx_id))
      where status in ('pending', 'approved');
  exception when unique_violation then
    raise notice 'bkash_trx_unique_idx বাদ: পুরনো দ্বিগুণ TrxID আছে';
  end;
  begin
    create unique index if not exists fee_payments_receipt_unique_idx
      on fee_payments (madrasa_id, receipt_no)
      where coalesce(receipt_no, '') <> '';
  exception when unique_violation then
    raise notice 'fee_payments_receipt_unique_idx বাদ: পুরনো দ্বিগুণ রসিদ আছে';
  end;
end $$;

-- টাকার পরিমাণের check (NOT VALID: পুরনো সারি আটকাবে না)
do $$
declare r record;
begin
  for r in
    select * from (values
      ('fee_payments', 'amount > 0'),
      ('bkash_submissions', 'amount > 0'),
      ('class_fees', 'amount >= 0'),
      ('event_fees', 'amount > 0'),
      ('event_fee_claims', 'amount > 0'),
      ('students', 'coalesce(admission_fee, 0) >= 0'
                   || ' and coalesce(monthly_fee, 0) >= 0')
    ) as t(tbl, expr)
  loop
    if not exists (select 1 from pg_constraint
                    where conname = r.tbl || '_amount_sane_check') then
      execute format(
        'alter table %I add constraint %I check (%s) not valid',
        r.tbl, r.tbl || '_amount_sane_check', r.expr);
    end if;
  end loop;
end $$;

-- বদলানো RPC-গুলোর অনুমতি আগের মতোই (ভেতরে যাচাই হয়)
grant execute on function app_login(text, text, text) to anon, authenticated;
grant execute on function login_admin(text, text, text) to anon, authenticated;
grant execute on function login_guardian(text, text, text) to anon, authenticated;
grant execute on function password_reset_lookup(text, text, text) to anon, authenticated;
grant execute on function password_reset_send(uuid) to anon, authenticated;
grant execute on function password_reset_verify_code(uuid, text) to anon, authenticated;
grant execute on function password_reset_set_pin(uuid, text, text) to anon, authenticated;
grant execute on function app_password_reset_set_pin(uuid, text, text, text) to anon, authenticated;
grant execute on function password_reset_confirm(uuid, text, text) to anon, authenticated;
grant execute on function sms_claim(text, int) to anon, authenticated;
grant execute on function sms_report(text, uuid, boolean, text) to anon, authenticated;
grant execute on function admin_record_fee_payment(uuid, jsonb) to anon, authenticated;
grant execute on function admin_event_fee_collect(uuid, uuid, text, text) to anon, authenticated;
grant execute on function admin_decide_bkash(uuid, uuid, boolean, text) to anon, authenticated;
grant execute on function guardian_submit_bkash(uuid, jsonb) to anon, authenticated;
grant execute on function guardian_submit_event_bkash(uuid, jsonb) to anon, authenticated;
grant execute on function admin_save_student(uuid, jsonb) to anon, authenticated;
grant execute on function submit_admission(text, jsonb) to anon, authenticated;
grant execute on function admin_decide_application(uuid, uuid, boolean, text, numeric, numeric) to anon, authenticated;
grant execute on function admin_save_notice(uuid, jsonb) to anon, authenticated;
grant execute on function super_create_institution(uuid, jsonb) to anon, authenticated;
grant execute on function super_save_madrasa(uuid, jsonb) to anon, authenticated;
grant execute on function super_start_trial(uuid, uuid) to anon, authenticated;

-- যাচাই
select 'step47' as step,
  to_regprocedure('public.login_lock_retry_after_keys(text[])')
    is not null as login_keys_fn,
  not has_function_privilege('anon',
    'public.login_record_failure_keys(text[])', 'execute')
    as login_keys_helper_blocked,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'password_resets'
             and column_name = 'is_dummy') as reset_dummy_col,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'pathangon_sms_outbox'
             and column_name = 'reset_id') as outbox_reset_col,
  not exists (select 1 from pathangon_sms_outbox
               where purpose = 'password_reset'
                 and status in ('sent', 'failed')
                 and body <> '[মুছে ফেলা হয়েছে]')
    as old_reset_bodies_redacted,
  (select count(*) from pg_constraint
    where conname like '%\_tenant\_fk' escape '\') = 10
    as tenant_class_fks,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'students_guardian_mobile11_idx')
    as guardian_mobile_idx,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'bkash_trx_unique_idx')
    as bkash_trx_unique_idx,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'fee_payments_receipt_unique_idx')
    as receipt_unique_idx,
  (select count(*) from pg_constraint
    where conname like '%\_amount\_sane\_check' escape '\') = 6
    as amount_checks,
  'diary' = any(all_module_keys())
    and 'complaints' = any(all_module_keys())
    and 'fees' = any(all_module_keys()) as module_keys_ok,
  not exists (select 1 from information_schema.columns
               where table_schema = 'public'
                 and column_name like '%setup_fee%')
    as setup_fee_schema_absent;
