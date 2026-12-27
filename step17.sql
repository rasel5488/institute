-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৭: অ্যাডমিন প্যানেল থেকে SMS + পাসওয়ার্ড কোড
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step16.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * অ্যাডমিনের মোবাইল নম্বর (admin_users.mobile) — একজনের একটাই
--    username, লগইন username অথবা মোবাইল নম্বর + PIN দুটোতেই।
--  * অভিভাবকদের SMS: sms_recipient_count (আগে সংখ্যা দেখা) ও
--    sms_enqueue_bulk (সবাই / শ্রেণি-জামাত অনুযায়ী, একই নম্বরে
--    একবারই)। শুধু প্রতিষ্ঠান অ্যাডমিন (muhtamim), নিজের প্রতিষ্ঠান।
--  * পাসওয়ার্ড ভুলে গেলে: username বা মোবাইল দিলে নম্বর আংশিক
--    ঢাকা দেখায় (017*****548), তারপর ওই নম্বরে ৬ সংখ্যার কোড
--    SMS যায় (নিজের সিমের আউটবক্স দিয়ে), কোড মিললে নতুন PIN।
--    কোডের মেয়াদ ১০ মিনিট, ভুল চেষ্টা সর্বোচ্চ ৫ বার, কোড
--    পাঠানো সর্বোচ্চ ৩ বার (মাঝে ১ মিনিট বিরতি), একই নম্বরে
--    ঘণ্টায় সর্বোচ্চ ৫ বার শুরু করা যাবে।
--  * একই মোবাইল একাধিক প্রতিষ্ঠানে থাকলে: লগইন/রিসেট সবসময়
--    ওই প্রতিষ্ঠানের সাইট (slug) অনুযায়ী হয়, তাই গুলিয়ে যায় না।
--    অ্যাডমিনের মোবাইল সারা সিস্টেমে একটাই (unique), যাতে
--    মোবাইল দিয়ে লগইনে দ্বিধা না থাকে।
--  * ট্রায়াল শেষ প্রতিষ্ঠানে রিসেট পথও বন্ধ (step13-এর নিয়ম)।
-- ============================================================

-- ---------- অ্যাডমিনের মোবাইল নম্বর ----------
alter table admin_users add column if not exists mobile text;
create unique index if not exists admin_users_mobile_unique
  on admin_users (mobile) where mobile is not null and mobile <> '';

-- নিজের মোবাইল দেখা/বসানো (লগইন সেশন দিয়ে)
create or replace function admin_my_mobile(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  return jsonb_build_object('mobile', coalesce(a.mobile, ''),
                            'username', a.username);
end $$;

create or replace function admin_set_own_mobile(p_token uuid, p_mobile text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_mobile text := payment_normalize_number(p_mobile);
begin
  a := session_admin(p_token);
  if a.id is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  if v_mobile is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  update admin_users set mobile = v_mobile where id = a.id;
  return jsonb_build_object('mobile', v_mobile);
exception when unique_violation then
  raise exception 'এই মোবাইল নম্বর অন্য অ্যাকাউন্টে বসানো আছে।';
end $$;

-- ---------- লগইন: username অথবা মোবাইল + PIN ----------
-- step13-এর ট্রায়াল নিয়ম হুবহু রাখা হয়েছে।
create or replace function login_admin(p_slug text, p_username text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid;
  v_id text := lower(trim(coalesce(p_username, '')));
  v_mobile text := payment_normalize_number(p_username);
begin
  if p_slug is null or p_slug = '' then
    select * into a from admin_users
     where madrasa_id is null and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
  else
    m := madrasa_by_slug(p_slug);
    if m.id is null then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
    if not m.is_active then raise exception 'এই মাদ্রাসার সাইট এখন বন্ধ আছে।'; end if;
    select * into a from admin_users
     where madrasa_id = m.id and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
  end if;
  if a.id is null or a.pin_hash <> crypt(normalize_pin(p_pin), a.pin_hash) then
    raise exception 'নাম বা পিন ভুল হয়েছে।';
  end if;
  if m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।';
  end if;
  insert into sessions (kind, admin_user_id, madrasa_id) values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('token', v_token, 'role', a.role,
                            'display_name', a.display_name, 'madrasa_id', a.madrasa_id);
end $$;

-- ---------- অভিভাবকদের SMS: আগে সংখ্যা, তারপর পাঠানো ----------
create or replace function sms_recipient_count(
  p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a admin_users; v_count int; v_bad int;
begin
  a := session_admin(p_token);
  if a.id is null or a.role <> 'muhtamim' then
    raise exception 'SMS পাঠানোর অনুমতি নেই।';
  end if;
  select count(distinct payment_normalize_number(guardian_mobile)),
         count(distinct guardian_mobile)
           - count(distinct payment_normalize_number(guardian_mobile))
    into v_count, v_bad
    from students
   where madrasa_id = a.madrasa_id and is_active
     and (p_class_id is null or class_id = p_class_id);
  return jsonb_build_object('recipients', v_count, 'invalid', v_bad);
end $$;

create or replace function sms_enqueue_bulk(
  p_token uuid, p_body text, p_class_id uuid default null,
  p_purpose text default 'guardian_notice')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_body text := trim(coalesce(p_body, ''));
  v_count int;
begin
  a := session_admin(p_token);
  if a.id is null or a.role <> 'muhtamim' then
    raise exception 'SMS পাঠানোর অনুমতি নেই।';
  end if;
  if v_body = '' or length(v_body) > 1000 then
    raise exception 'SMS-এর লেখা ঠিক নেই।';
  end if;
  insert into pathangon_sms_outbox (institution_id, to_number, body, purpose)
  select a.madrasa_id, n, v_body,
         coalesce(nullif(trim(coalesce(p_purpose, '')), ''), 'guardian_notice')
    from (select distinct payment_normalize_number(guardian_mobile) as n
            from students
           where madrasa_id = a.madrasa_id and is_active
             and (p_class_id is null or class_id = p_class_id)) s
   where n is not null;
  get diagnostics v_count = row_count;
  if v_count = 0 then
    raise exception 'পাঠানোর মতো কোনো সঠিক মোবাইল নম্বর পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('queued', v_count);
end $$;

-- ---------- পাসওয়ার্ড রিসেট কোড ----------
create table if not exists password_resets (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('admin', 'guardian')),
  admin_user_id uuid references admin_users(id) on delete cascade,
  madrasa_id uuid references madrasas(id) on delete cascade,
  mobile text not null,
  code_hash text,
  code_expires_at timestamptz,
  attempts int not null default 0,
  send_count int not null default 0,
  last_sent_at timestamptz,
  used_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists password_resets_mobile_idx
  on password_resets (mobile, created_at);
alter table password_resets enable row level security;
revoke all on password_resets from public, anon, authenticated;

-- নম্বর আংশিক ঢাকা: 017*****548
create or replace function mask_mobile(p text) returns text
language sql immutable as $$
  select case when p ~ '^01[0-9]{9}$'
              then left(p, 3) || '*****' || right(p, 3) else '***********' end
$$;
revoke execute on function mask_mobile(text) from public, anon, authenticated;

-- ধাপ ১: username/মোবাইল দিয়ে খোঁজা, ঢাকা নম্বর দেখানো
create or replace function password_reset_lookup(
  p_slug text, p_kind text, p_identifier text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users;
  v_id text := lower(trim(coalesce(p_identifier, '')));
  v_mobile text := payment_normalize_number(p_identifier);
  v_target text; v_recent int; v_reset uuid;
begin
  if p_kind not in ('admin', 'guardian') then
    raise exception 'তথ্য ঠিক নেই।';
  end if;
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  if coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।';
  end if;

  if p_kind = 'admin' then
    select * into a from admin_users
     where madrasa_id = m.id and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
    if a.id is null then
      raise exception 'এই নাম বা নম্বরে কোনো অ্যাকাউন্ট পাওয়া যায়নি।';
    end if;
    if a.mobile is null or a.mobile = '' then
      raise exception 'এই অ্যাকাউন্টে মোবাইল নম্বর বসানো নেই। প্রতিষ্ঠানের অ্যাডমিন বা পাঠাঙ্গনের সঙ্গে যোগাযোগ করুন।';
    end if;
    v_target := a.mobile;
  else
    if v_mobile is null then
      raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
    end if;
    if not exists (select 1 from students
                    where madrasa_id = m.id and is_active
                      and payment_normalize_number(guardian_mobile) = v_mobile) then
      raise exception 'এই নম্বরে কোনো অভিভাবক পাওয়া যায়নি।';
    end if;
    v_target := v_mobile;
  end if;

  select count(*) into v_recent from password_resets
   where mobile = v_target and created_at > now() - interval '1 hour';
  if v_recent >= 5 then
    raise exception 'অনেকবার চেষ্টা হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন।';
  end if;

  insert into password_resets (kind, admin_user_id, madrasa_id, mobile)
  values (p_kind, a.id, m.id, v_target)
  returning id into v_reset;
  return jsonb_build_object('reset_id', v_reset,
                            'masked_mobile', mask_mobile(v_target));
end $$;

-- ধাপ ২: ওই নম্বরে কোড SMS পাঠানো (আউটবক্স দিয়ে)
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
         attempts = 0, send_count = send_count + 1, last_sent_at = now()
   where id = r.id;
  insert into pathangon_sms_outbox (institution_id, to_number, body, purpose)
  values (r.madrasa_id, r.mobile,
          'পাঠাঙ্গন: আপনার পাসওয়ার্ড বদলের কোড ' || v_code ||
          '। মেয়াদ ১০ মিনিট। কোডটি কাউকে বলবেন না।',
          'password_reset');
  return jsonb_build_object('sent', true,
                            'masked_mobile', mask_mobile(r.mobile));
end $$;

-- ধাপ ৩: কোড মিলিয়ে নতুন PIN বসানো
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
  if r.id is null or r.used_at is not null or r.code_hash is null then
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
revoke execute on function admin_my_mobile(uuid) from public;
revoke execute on function admin_set_own_mobile(uuid, text) from public;
revoke execute on function sms_recipient_count(uuid, uuid) from public;
revoke execute on function sms_enqueue_bulk(uuid, text, uuid, text) from public;
revoke execute on function password_reset_lookup(text, text, text) from public;
revoke execute on function password_reset_send(uuid) from public;
revoke execute on function password_reset_confirm(uuid, text, text) from public;

grant execute on function admin_my_mobile(uuid) to anon, authenticated;
grant execute on function admin_set_own_mobile(uuid, text) to anon, authenticated;
grant execute on function sms_recipient_count(uuid, uuid) to anon, authenticated;
grant execute on function sms_enqueue_bulk(uuid, text, uuid, text) to anon, authenticated;
grant execute on function password_reset_lookup(text, text, text) to anon, authenticated;
grant execute on function password_reset_send(uuid) to anon, authenticated;
grant execute on function password_reset_confirm(uuid, text, text) to anon, authenticated;
