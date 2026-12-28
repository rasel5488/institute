-- ============================================================
-- ধাপ ২৭: অ্যাপের জন্য slug ছাড়া পাসওয়ার্ড reset
-- (HM-এর নির্দেশ ২০২৬-১২-২৮: reset ওয়েবসাইট ও অ্যাপ দুই
--  জায়গাতেই থাকবে; ওয়েবসাইটে আছে step26 + আলাদা পেজ)
--
-- আগের অবস্থা: password_reset_lookup-এ p_slug লাগত, তাই
-- অ্যাপ (slug ছাড়া এক ঘর) থেকে reset শুরু করা যেত না।
--
-- নতুন পথ (অ্যাপ):
--   ১) app_password_reset_start(p_mobile):
--      শুধু মোবাইল নম্বর। ওই নম্বরের সব অ্যাকাউন্ট খোঁজা হয়
--      (অ্যাডমিন/শিক্ষক/হিসাবরক্ষক/সুপার — মোবাইল সারা
--      সিস্টেমে unique; অভিভাবক — একই নম্বর একাধিক
--      প্রতিষ্ঠানে থাকতে পারে)। কোড একটাই, SMS নিজের সিমের
--      outbox দিয়ে (gateway নেই)।
--      নিরাপত্তা: উত্তর সবসময় একই আকারের — অ্যাকাউন্ট আছে
--      কিনা, কোন প্রতিষ্ঠানে আছে, কিছুই ফাঁস হয় না।
--      অ্যাকাউন্ট না থাকলে SMS যায় না, কিন্তু উত্তর হুবহু একই।
--   ২) আবার কোড: password_reset_send(reset_id) আগেরটাই
--      (সর্বোচ্চ ৩ বার, মাঝে ১ মিনিট; অ্যাকাউন্ট না থাকলে
--      SMS না পাঠিয়েই "পাঠানো হয়েছে" উত্তর, যাতে ফাঁস না হয়)।
--   ৩) কোড যাচাই: password_reset_verify_code আগেরটাই
--      (মেয়াদ ১০ মিনিট, ভুল চেষ্টা সর্বোচ্চ ৫, ঠিক হলে কোড
--      বাতিল + একবারের verify token, মেয়াদ ১০ মিনিট)।
--   ৪) app_password_reset_choices(reset_id, verify_token):
--      কোড মেলার পরেই কেবল প্রতিষ্ঠানের তালিকা আসে
--      (app_login-এর choose_institution-এর মতোই)।
--      একটাই অ্যাকাউন্ট হলে needs_choice = false।
--   ৫) app_password_reset_set_pin(reset_id, verify_token,
--      new_pin, choice): বেছে নেওয়া অ্যাকাউন্টেরই PIN বদলায়,
--      অন্য প্রতিষ্ঠানেরটা আগের মতোই থাকে। token একবারই
--      চলে, পুরনো সেশন কাটে।
--
-- পুরনো slug-ওয়ালা পথ (ওয়েবসাইট) আগের মতোই চলবে;
-- password_reset_set_pin / password_reset_confirm এখন
-- kind='app' সারিতে কাজ করবে না (ভুল পথে PIN বদল আটকাতে)।
--
-- ডিপ্লয়ের ক্রম: শুধু এই SQL; js বদলায়নি।
-- idempotent: আবার চালালেও ক্ষতি নেই।
-- ============================================================

-- kind='app' সারি রাখার অনুমতি (অ্যাপের group reset)
alter table password_resets
  drop constraint if exists password_resets_kind_check;
alter table password_resets
  add constraint password_resets_kind_check
  check (kind in ('admin', 'guardian', 'app'));

-- এক reset-এর সব লক্ষ্য অ্যাকাউন্ট (কোড একটাই, বাছাই পরে)
create table if not exists password_reset_targets (
  id uuid primary key default gen_random_uuid(),
  reset_id uuid not null references password_resets(id)
    on delete cascade,
  kind text not null check (kind in ('admin', 'guardian')),
  admin_user_id uuid references admin_users(id) on delete cascade,
  madrasa_id uuid references madrasas(id) on delete cascade,
  choice_id text not null,
  created_at timestamptz not null default now(),
  unique (reset_id, choice_id)
);
create index if not exists password_reset_targets_reset_idx
  on password_reset_targets (reset_id);
alter table password_reset_targets enable row level security;
revoke all on password_reset_targets from public, anon, authenticated;

-- বাছাইয়ের তালিকার আকার এক জায়গায় (choices + set_pin দুটোতেই)
create or replace function app_password_reset_choices_json(p_reset uuid)
returns jsonb language sql stable security definer
set search_path = public, extensions as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'choice_id', t.choice_id,
           'kind', t.kind,
           'role', case when t.kind = 'guardian' then 'guardian'
                        when a.role = 'super_admin' then 'super'
                        else a.role end,
           'display_name', case when t.kind = 'guardian' then
                             coalesce((select st.guardian_name
                                         from students st
                                        where st.madrasa_id = t.madrasa_id
                                          and st.is_active
                                          and right(normalize_mobile(
                                                st.guardian_mobile), 11)
                                              = r.mobile
                                        order by st.created_at limit 1), '')
                           else coalesce(a.display_name, '') end,
           'institution_name', m.name,
           'institution_type', m.institution_type,
           'slug', m.slug)
         order by m.name nulls first, t.kind), '[]'::jsonb)
    from password_reset_targets t
    join password_resets r on r.id = t.reset_id
    left join admin_users a on a.id = t.admin_user_id
    left join madrasas m on m.id = t.madrasa_id
   where t.reset_id = p_reset
$$;
revoke execute on function app_password_reset_choices_json(uuid)
  from public, anon, authenticated;

-- ধাপ ১ (অ্যাপ): slug ছাড়া, শুধু মোবাইল দিয়ে শুরু + কোড পাঠানো
create or replace function app_password_reset_start(p_mobile text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_mobile text := payment_normalize_number(p_mobile);
  v_recent int; v_reset uuid; v_targets int;
begin
  if v_mobile is null then
    return jsonb_build_object('ok', false, 'code', 'invalid_mobile',
      'error', 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।');
  end if;

  select count(*) into v_recent from password_resets
   where mobile = v_mobile and created_at > now() - interval '1 hour';
  if v_recent >= 5 then
    return jsonb_build_object('ok', false, 'code', 'too_many',
      'error', 'অনেকবার চেষ্টা হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন।');
  end if;

  insert into password_resets (kind, admin_user_id, madrasa_id, mobile)
  values ('app', null, null, v_mobile)
  returning id into v_reset;

  -- অ্যাডমিন/শিক্ষক/হিসাবরক্ষক/সুপার: মোবাইল unique, সর্বোচ্চ একজন।
  -- বন্ধ প্রতিষ্ঠান / ট্রায়াল শেষ প্রতিষ্ঠানের অ্যাকাউন্ট বাদ
  -- (ওয়েবসাইটের slug পথের নিয়মই); সুপার অ্যাডমিনের প্রতিষ্ঠান নেই।
  insert into password_reset_targets
    (reset_id, kind, admin_user_id, madrasa_id, choice_id)
  select v_reset, 'admin', a.id, a.madrasa_id,
         'admin:' || coalesce(a.madrasa_id::text, 'super')
    from admin_users a
    left join madrasas m on m.id = a.madrasa_id
   where a.is_active and a.mobile = v_mobile
     and (a.madrasa_id is null
          or (m.is_active and not institution_trial_expired(m)));

  -- অভিভাবক: একই নম্বর একাধিক প্রতিষ্ঠানে থাকতে পারে,
  -- প্রতিটা আলাদা লক্ষ্য। বন্ধ/ট্রায়াল-শেষ প্রতিষ্ঠান বাদ।
  insert into password_reset_targets
    (reset_id, kind, admin_user_id, madrasa_id, choice_id)
  select v_reset, 'guardian', null, m.id, 'guardian:' || m.id::text
    from madrasas m
   where m.is_active and not institution_trial_expired(m)
     and exists (select 1 from students st
                  where st.madrasa_id = m.id and st.is_active
                    and right(normalize_mobile(st.guardian_mobile), 11)
                        = v_mobile);

  select count(*) into v_targets
    from password_reset_targets where reset_id = v_reset;

  if v_targets > 0 then
    -- কোড পাঠানো আগের RPC দিয়েই (outbox, নিজের সিম)
    perform password_reset_send(v_reset);
  else
    -- অ্যাকাউন্ট নেই: SMS যাবে না, কিন্তু ভিতরের হিসাব হুবহু
    -- একই রাখা হয় যাতে উত্তর/আচরণে কিছু বোঝা না যায়।
    -- এই কোড কেউ জানে না, তাই যাচাই কখনো মিলবে না।
    update password_resets
       set code_hash = crypt(
             lpad((floor(random() * 1000000))::int::text, 6, '0'),
             gen_salt('bf')),
           code_expires_at = now() + interval '10 minutes',
           attempts = 0, send_count = 1, last_sent_at = now()
     where id = v_reset;
  end if;

  return jsonb_build_object(
    'ok', true,
    'reset_id', v_reset,
    'masked_mobile', mask_mobile(v_mobile),
    'sent', true,
    'message', 'এই নম্বরে অ্যাকাউন্ট থাকলে কোড পাঠানো হয়েছে।');
end $$;

-- ধাপ ২ (আবার): অ্যাকাউন্ট না থাকলে SMS না পাঠিয়েই একই উত্তর।
-- বাকি হিসাব (৩ বার, ১ মিনিট বিরতি, আগের token বাতিল) আগের মতোই।
create or replace function password_reset_send(p_reset_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_code text;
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
  v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
  update password_resets
     set code_hash = crypt(v_code, gen_salt('bf')),
         code_expires_at = now() + interval '10 minutes',
         attempts = 0, send_count = send_count + 1, last_sent_at = now(),
         verified_at = null, verify_token_hash = null,
         verify_expires_at = null
   where id = r.id;
  -- অ্যাপের reset-এ লক্ষ্য অ্যাকাউন্ট না থাকলে SMS পাঠানো হয় না
  -- (উত্তর একই থাকে, অ্যাকাউন্ট আছে কিনা ফাঁস হয় না)
  if r.kind <> 'app'
     or exists (select 1 from password_reset_targets
                 where reset_id = r.id) then
    insert into pathangon_sms_outbox (institution_id, to_number, body, purpose)
    values (r.madrasa_id, r.mobile,
            'পাঠাঙ্গন: আপনার পাসওয়ার্ড বদলের কোড ' || v_code ||
            '। মেয়াদ ১০ মিনিট। কোডটি কাউকে বলবেন না।',
            'password_reset');
  end if;
  return jsonb_build_object('sent', true,
                            'masked_mobile', mask_mobile(r.mobile));
end $$;

-- ধাপ ৪ (অ্যাপ): কোড মেলার পরেই প্রতিষ্ঠানের তালিকা
create or replace function app_password_reset_choices(
  p_reset_id uuid, p_verify_token text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_choices jsonb;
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
  if r.verify_token_hash <>
       encode(digest(coalesce(p_verify_token, ''), 'sha256'), 'hex') then
    return jsonb_build_object('ok', false,
      'error', 'কনফার্ম মেলেনি। আবার শুরু করুন।');
  end if;
  v_choices := app_password_reset_choices_json(r.id);
  return jsonb_build_object(
    'ok', true,
    'needs_choice', jsonb_array_length(v_choices) > 1,
    'choices', v_choices);
end $$;

-- ধাপ ৫ (অ্যাপ): বেছে নেওয়া অ্যাকাউন্টের নতুন PIN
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
  return jsonb_build_object('ok', true, 'choice_id', t.choice_id);
end $$;

-- পুরনো পথে অ্যাপের সারি চলবে না (ভুল করে PIN বদল/শেষ হওয়া আটকাতে)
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
  return jsonb_build_object('ok', true);
end $$;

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
  update password_resets set used_at = now() where id = r.id;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- অনুমতি ----------
revoke execute on function app_password_reset_start(text) from public;
revoke execute on function app_password_reset_choices(uuid, text)
  from public;
revoke execute on function
  app_password_reset_set_pin(uuid, text, text, text) from public;
grant execute on function app_password_reset_start(text)
  to anon, authenticated;
grant execute on function app_password_reset_choices(uuid, text)
  to anon, authenticated;
grant execute on function
  app_password_reset_set_pin(uuid, text, text, text)
  to anon, authenticated;

-- যাচাই
select 'step27' as step,
  to_regprocedure('public.app_password_reset_start(text)')
    is not null as app_start,
  to_regprocedure('public.app_password_reset_choices(uuid,text)')
    is not null as app_choices,
  to_regprocedure(
    'public.app_password_reset_set_pin(uuid,text,text,text)')
    is not null as app_set_pin,
  exists (select 1 from information_schema.tables
           where table_schema = 'public'
             and table_name = 'password_reset_targets') as targets;
