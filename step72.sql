-- step72: prepublish audit-এর code-doable fix batch
-- (সিদ্ধান্ত লাগে এমন বিষয় এই ধাপে নয়: monthly fee
-- recurrence, duty-delete, product/ID দাবি, lanyard,
-- TURN/push real test, shop super 2FA)
-- ১) Package student-limit enforcement অর্ডারেই: প্রতিষ্ঠান
--    জানা অর্ডারে (public renewal/admin renewal/pending
--    activation) ছাত্রসংখ্যার চেয়ে ছোট প্যাকেজের অর্ডার হবে না।
-- ২) Public renewal-এ website_enabled বদল বন্ধ: শুধু প্রথম
--    activation-এ (payment_pending থেকে live) product অনুযায়ী
--    বসবে; live প্রতিষ্ঠানের renewal-এ আগেরটাই থাকবে।
-- ৩) Guardian PIN: পুরনো PIN যেকোনো sibling-এর সঙ্গে মিললেই
--    বদল চলবে, বদল সব sibling-এ একসঙ্গে বসবে।
-- ৪) Password reset-এ নতুন PIN বসলে guardian_must_change_pin
--    পরিষ্কার হবে (তিন reset পথেই)।
-- ৫) admin_get_settings: opening balance শুধু muhtamim/
--    accountant পাবেন; শিক্ষকসহ অন্য role-এ ওই ঘর যাবে না।
-- ৬) Event amount বদলালে 'due' claim-এর amount-ও মিলবে
--    (paid/waived/pending অপরিবর্তিত)।
-- ৭) advance ঘর: admin_record_fee_payment, admin_fee_dues,
--    guardian_summary-র fees-এও advance আসবে।
-- ৮) Reserved slug: registration/privacy/terms যোগ
--    (login/payment/superadmin আগেই ছিল, আবার নিশ্চিত)।
-- ৯) Registration mail fail হলে code_send_count ফেরতের RPC
--    registration_mail_failed (শুধু service_role)।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।

-- ---------- ১) অর্ডারে package student-limit ----------
create or replace function payment_insert_order(
  p_institution_id uuid, p_institution_name text, p_contact text,
  p_phone text, p_package text, p_billing text, p_product text,
  p_order_type text, p_public_code text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_amount int := payment_package_amount(p_package, p_billing);
  v_code text;
  v_id uuid;
  v_alphabet text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  i int;
begin
  if v_amount is null then
    raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।';
  end if;
  -- step72: ছাত্রসংখ্যার সীমা অর্ডারেই যাচাই। প্রতিষ্ঠান জানা
  -- থাকলে আসল সক্রিয় ছাত্র ও ঘোষিত student_count-এর বড়টা
  -- ধরা হয়; তার চেয়ে ছোট প্যাকেজের অর্ডার তৈরি হবে না।
  if p_institution_id is not null then
    declare
      v_students int;
      v_needed text;
      v_rank int := case p_package
        when 'small' then 1 when 'medium' then 2 else 3 end;
      v_need_rank int;
    begin
      select greatest(
               (select count(*) from students st
                 where st.madrasa_id = p_institution_id
                   and st.is_active),
               coalesce(m.student_count, 0))
        into v_students
        from madrasas m where m.id = p_institution_id;
      v_needed := suggested_package(v_students);
      v_need_rank := case v_needed
        when 'small' then 1 when 'medium' then 2 else 3 end;
      if v_students is not null and v_rank < v_need_rank then
        raise exception
          'আপনার প্রতিষ্ঠানে ছাত্রসংখ্যা % জন — এই প্যাকেজে সর্বোচ্চ % জন পর্যন্ত চলবে। বড় প্যাকেজ বেছে নিন।',
          v_students,
          case p_package when 'small' then 200 else 700 end;
      end if;
    end;
  end if;
  for attempt in 1..20 loop
    v_code := 'PA-';
    for i in 1..6 loop
      v_code := v_code || substr(v_alphabet,
        1 + (get_byte(gen_random_bytes(1), 0) % length(v_alphabet)), 1);
    end loop;
    begin
      insert into pathangon_payment_orders
        (order_code, institution_id, institution_name, contact_name,
         phone, package, billing, product, order_type, amount)
      values (v_code, p_institution_id, p_institution_name, p_contact,
              p_phone, p_package, p_billing, p_product, p_order_type,
              v_amount)
      returning id into v_id;
      exit;
    exception when unique_violation then
      v_id := null;
    end;
  end loop;
  if v_id is null then
    raise exception 'অর্ডার তৈরি করা যায়নি। আবার চেষ্টা করুন।';
  end if;
  return jsonb_build_object(
    'order_id', v_id,
    'order_code', v_code,
    'amount', v_amount,
    'package', p_package,
    'billing', p_billing,
    'product', p_product,
    'order_type', p_order_type,
    'institution_id', p_institution_id,
    'public_code', p_public_code,
    'status', 'created',
    'message_bn', payment_status_message('created'));
end $$;

revoke execute on function payment_insert_order(
  uuid, text, text, text, text, text, text, text, text)
  from public, anon, authenticated;

-- ---------- ২) renewal-এ website_enabled বদল বন্ধ ----------
create or replace function payment_apply_subscription(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_until date;
begin
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null or o.order_type <> 'renewal'
     or o.institution_id is null
     or o.subscription_applied_at is not null
     or o.status not in ('matched', 'approved') then
    return;
  end if;
  if coalesce(o.is_test, false)
     or exists (select 1 from pathangon_payment_sms s
                 where s.id = o.matched_sms_id
                   and coalesce(s.is_test, false)) then
    return;
  end if;
  update madrasas
     set subscription_until =
           (greatest(v_today, coalesce(subscription_until, v_today))
            + case when o.billing = 'yearly'
                   then interval '1 year' else interval '1 month' end)::date,
         subscription_status = 'active',
         is_trial = false,
         activation_status = 'live',
         -- step72: website চালু/বন্ধ শুধু প্রথম activation-এ
         -- product অনুযায়ী বসবে; live প্রতিষ্ঠানের renewal
         -- (public হলেও) website_enabled বদলাতে পারবে না।
         website_enabled = case
           when coalesce(activation_status, 'live')
                  = 'payment_pending'
           then o.product in ('website', 'both')
           else website_enabled end
   where id = o.institution_id
   returning subscription_until into v_until;
  if v_until is null then
    return;
  end if;
  update pathangon_payment_orders
     set subscription_applied_at = now(),
         subscription_extended_until = v_until,
         updated_at = now()
   where id = o.id;
end $$;

revoke execute on function payment_apply_subscription(uuid)
  from public, anon, authenticated;

-- ---------- ৩) guardian PIN sibling/change ----------
create or replace function public.guardian_change_pin(
  p_token uuid, p_old_pin text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  s sessions;
  m madrasas;
  v_hash text;
  v_block text;
begin
  select * into s from sessions
   where token = p_token and kind = 'guardian'
     and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  select * into m from madrasas where id = s.madrasa_id;
  if m.id is null or not m.is_active then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  v_block := institution_block_code(m);
  if v_block = 'payment_pending' then
    raise exception 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।';
  elsif v_block = 'trial_expired' then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। প্যাকেজ কিনে আবার চালু করুন।';
  end if;
  if length(normalize_pin(coalesce(p_new_pin,''))) < 4 then
    raise exception 'নতুন পিন কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  -- step72: sibling-দের PIN আলাদা থাকলেও পুরনো PIN যেকোনো
  -- সক্রিয় sibling-এর সঙ্গে মিললেই বদল চলবে (আগে শুধু
  -- প্রথম sibling-এর hash মেলানো হতো)।
  select guardian_pin_hash into v_hash from students
   where madrasa_id = s.madrasa_id and is_active
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and guardian_pin_hash is not null
     and guardian_pin_hash
         = crypt(normalize_pin(coalesce(p_old_pin,'')),
                 guardian_pin_hash)
   order by created_at limit 1;
  if v_hash is null then
    raise exception 'আগের পিন ঠিক হয়নি।';
  end if;
  if normalize_pin(coalesce(p_new_pin,''))
     = normalize_pin(coalesce(p_old_pin,'')) then
    raise exception 'নতুন পিন আগের পিনের সমান হতে পারবে না। অন্য পিন দিন।';
  end if;
  update students
     set guardian_pin_hash = crypt(normalize_pin(p_new_pin), gen_salt('bf')),
         guardian_must_change_pin = false
   where madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11);
  -- অন্য জায়গার লগইন বন্ধ, এই লগইনটা থাকবে
  delete from sessions
   where kind = 'guardian' and madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and token <> p_token;
  return jsonb_build_object('ok', true, 'must_change_pin', false);
end $$;

revoke execute on function
  public.guardian_change_pin(uuid, text, text) from public;
grant execute on function
  public.guardian_change_pin(uuid, text, text)
  to anon, authenticated;

-- ---------- ৪) reset-এ must_change clear: password_reset_set_pin ----------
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
    update students set guardian_pin_hash = crypt(v_pin, gen_salt('bf')),
         guardian_must_change_pin = false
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

revoke execute on function password_reset_set_pin(uuid, text, text) from public;
grant execute on function password_reset_set_pin(uuid, text, text) to anon, authenticated;

-- ---------- ৪) reset-এ must_change clear: app_password_reset_set_pin ----------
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
    update students set guardian_pin_hash = crypt(v_pin, gen_salt('bf')),
         guardian_must_change_pin = false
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

revoke execute on function app_password_reset_set_pin(uuid, text, text, text) from public;
grant execute on function app_password_reset_set_pin(uuid, text, text, text) to anon, authenticated;

-- ---------- ৪) reset-এ must_change clear: password_reset_confirm ----------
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
    update students set guardian_pin_hash = crypt(v_pin, gen_salt('bf')),
         guardian_must_change_pin = false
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

revoke execute on function password_reset_confirm(uuid, text, text) from public;
grant execute on function password_reset_confirm(uuid, text, text) to anon, authenticated;

-- ---------- ৫) admin_get_settings role ----------
-- আগের মতোই settings ফেরত, শুধু opening_balance ও
-- opening_zakat_balance শিক্ষকসহ অন্য role-এ যাবে না
-- (muhtamim/accountant আগের মতোই পাবেন)।
create or replace function admin_get_settings(p_token uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public as $$
declare a admin_users; s institution_settings; v jsonb;
begin
  a := require_admin(p_token);
  select * into s from institution_settings
   where madrasa_id = a.madrasa_id;
  v := to_jsonb(s);
  if a.role not in ('muhtamim', 'accountant') then
    v := v - 'opening_balance' - 'opening_zakat_balance';
  end if;
  return v;
end $$;
grant execute on function admin_get_settings(uuid)
  to anon, authenticated;

-- ---------- ৬) event amount claim sync ----------
create or replace function admin_event_fee_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; v_title text; v_amount numeric;
  v_class uuid; v_claims int := 0; e event_fees; v_open boolean;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  v_title := trim(coalesce(p->>'title',''));
  if v_title = '' then raise exception 'ইভেন্টের নাম লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  v_class := nullif(p->>'class_id','')::uuid;
  if v_class is not null and not exists (
       select 1 from classes
        where id = v_class and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;

  if nullif(p->>'id','') is not null then
    select * into e from event_fees
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
     for update;
    if e.id is null then raise exception 'ইভেন্ট পাওয়া যায়নি।'; end if;
    v_open := coalesce((p->>'is_open')::boolean, e.is_open);
    update event_fees
       set title = v_title, amount = v_amount,
           due_date = nullif(p->>'due_date','')::date,
           note = coalesce(p->>'note',''),
           is_open = v_open,
           opened_at = case when v_open and not e.is_open then now()
                            else opened_at end,
           closed_at = case when not v_open and e.is_open then now()
                            when v_open then null
                            else closed_at end
     where id = e.id
    returning * into e;
    -- step72: amount বদলালে বাকি ('due') claim-গুলোর
    -- amount-ও নতুন amount-এর সঙ্গে মিলবে। paid/waived
    -- ইতিহাস বদলাবে না, pending (বিকাশ জমা যাচাই বাকি)
    -- claim-ও নয় — ওটার সিদ্ধান্ত আগের amount-এই হবে।
    update event_fee_claims
       set amount = v_amount
     where event_fee_id = e.id and status = 'due'
       and amount <> v_amount;
    get diagnostics v_claims = row_count;
    return jsonb_build_object(
      'id', e.id, 'claims', v_claims,
      'claims_synced', v_claims, 'is_open', e.is_open,
      'due_date', e.due_date,
      'opened_at', e.opened_at, 'closed_at', e.closed_at);
  end if;

  insert into event_fees (madrasa_id, title, amount, due_date,
                          class_id, note, created_by, opened_at)
  values (a.madrasa_id, v_title, v_amount,
          nullif(p->>'due_date','')::date, v_class,
          coalesce(p->>'note',''), a.id, now())
  returning * into e;
  v_id := e.id;

  if p ? 'student_ids'
     and jsonb_typeof(p->'student_ids') = 'array'
     and jsonb_array_length(p->'student_ids') > 0 then
    insert into event_fee_claims
      (madrasa_id, event_fee_id, student_id, amount)
    select a.madrasa_id, v_id, st.id, v_amount
      from students st
     where st.madrasa_id = a.madrasa_id and st.is_active
       and st.id in (select (x)::uuid
                       from jsonb_array_elements_text(p->'student_ids') x)
    on conflict (event_fee_id, student_id) do nothing;
  else
    insert into event_fee_claims
      (madrasa_id, event_fee_id, student_id, amount)
    select a.madrasa_id, v_id, st.id, v_amount
      from students st
     where st.madrasa_id = a.madrasa_id and st.is_active
       and (v_class is null or st.class_id = v_class)
    on conflict (event_fee_id, student_id) do nothing;
  end if;
  get diagnostics v_claims = row_count;
  return jsonb_build_object(
    'id', e.id, 'claims', v_claims, 'is_open', e.is_open,
    'due_date', e.due_date,
    'opened_at', e.opened_at, 'closed_at', e.closed_at);
end $$;

grant execute on function admin_event_fee_save(uuid, jsonb)
  to anon, authenticated;

-- ---------- ৭ক) advance: fee payment রসিদ ----------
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
    'balance', greatest(v_total - v_paid, 0),
    'advance', greatest(v_paid - v_total, 0));
end $$;

grant execute on function admin_record_fee_payment(uuid, jsonb)
  to anon, authenticated;

-- ---------- ৭খ) advance: বকেয়া তালিকা ----------
create or replace function admin_fee_dues(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(t.x order by t.class_sort, t.roll_sort nulls last, t.name)
    from (
      select jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'guardian_mobile', st.guardian_mobile,
        'photo_data', st.photo_data,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'total_due', student_fee_total(st),
        'total_paid', student_fee_paid(st.id),
        'balance', greatest(student_fee_total(st) - student_fee_paid(st.id), 0),
        'advance', greatest(student_fee_paid(st.id) - student_fee_total(st), 0)) as x,
        coalesce(c.sort_order, 9999) as class_sort,
        (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) as roll_sort, st.name as name
      from students st left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
    ) t
  ), '[]'::jsonb);
end $$;

grant execute on function admin_fee_dues(uuid, uuid)
  to anon, authenticated;

-- ---------- ৭গ) advance: guardian summary ----------
create or replace function guardian_summary(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  st students; v_month date; v_today date; v_exam jsonb;
  v_att boolean; v_fees boolean; v_exams boolean;
  v_today_status text;
begin
  st := guardian_student(p_token, p_student_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_month := date_trunc('month', v_today)::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_fees := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'fees'
      and not is_enabled);
  v_exams := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'exams'
      and not is_enabled);

  if v_att then
    select status into v_today_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;

  if v_exams then
    select jsonb_build_object(
      'name', e.name, 'exam_date', e.exam_date,
      'obtained', coalesce((select sum(m.obtained) from marks m
                             join exam_subjects es
                               on es.id = m.exam_subject_id
                            where es.exam_id = e.id
                              and m.student_id = st.id), 0),
      'full_total', coalesce((select sum(es.full_marks)
                                from exam_subjects es
                               where es.exam_id = e.id), 0),
      'subjects', (select count(*) from exam_subjects es
                    where es.exam_id = e.id))
      into v_exam
      from exams e
     where e.madrasa_id = st.madrasa_id and e.is_published
       and (e.class_id = st.class_id or e.class_id is null)
     order by coalesce(e.exam_date, e.created_at::date) desc,
              e.created_at desc
     limit 1;
  end if;

  return jsonb_build_object(
    'month', to_char(v_month, 'YYYY-MM'),
    'today', case when v_att then jsonb_build_object(
      'date', v_today,
      'status', coalesce(v_today_status, 'not_marked'),
      'label', case coalesce(v_today_status, 'not_marked')
                 when 'present' then 'আজ উপস্থিত'
                 when 'absent' then 'আজ অনুপস্থিত'
                 when 'leave' then 'আজ ছুটিতে'
                 else 'আজ এখনো হাজিরা হয়নি' end)
      end,
    'attendance', case when v_att then jsonb_build_object(
      'present', (select count(*) from attendance
                   where student_id = st.id and status = 'present'
                     and att_date >= v_month
                     and att_date < v_month + interval '1 month'),
      'absent', (select count(*) from attendance
                  where student_id = st.id and status = 'absent'
                    and att_date >= v_month
                    and att_date < v_month + interval '1 month'),
      'leave', (select count(*) from attendance
                 where student_id = st.id and status = 'leave'
                   and att_date >= v_month
                   and att_date < v_month + interval '1 month'))
      end,
    'fees', case when v_fees then jsonb_build_object(
      'total_due', student_fee_total(st),
      'total_paid', student_fee_paid(st.id),
      'balance', greatest(student_fee_total(st)
                           - student_fee_paid(st.id), 0),
      'advance', greatest(student_fee_paid(st.id)
                           - student_fee_total(st), 0))
      end,
    'latest_exam', v_exam);
end $$;

grant execute on function guardian_summary(uuid, uuid)
  to anon, authenticated;

-- ---------- ৮) reserved slug ----------
-- registration/privacy/terms যোগ; login/payment/superadmin
-- আগেই ছিল। কোনো প্রতিষ্ঠানের slug এরই মধ্যে সংরক্ষিত নামে
-- থাকলে constraint বসবে না (আগে slug বদলাতে হবে) — তখন
-- notice আসবে, বাকি step আটকাবে না।
do $$
begin
  if exists (select 1 from madrasas
              where slug in ('registration', 'privacy', 'terms',
                             'login', 'payment', 'superadmin')) then
    raise notice
      'step72: সংরক্ষিত slug-এ প্রতিষ্ঠান আছে, constraint বসেনি';
    return;
  end if;
  alter table madrasas
    drop constraint if exists madrasas_slug_not_reserved;
  alter table madrasas add constraint madrasas_slug_not_reserved
    check (slug not in ('school', 'madrasa', 'id-card', 'payment', 'preview', 'super-admin', 'api', 'images', 'css', 'js', 'fonts', 'img', 'assets', 'admin', 'superadmin', 'porichalona', 'index', 'robots', 'sitemap', 'favicon', 'config', 'app', 'style', 'voice', 'lang', 'lang-dict', 'id-cards', 'login', 'register', 'about', 'contact', 'help', 'support', 'www', 'mail', 'ftp', 'blog', 'news', 'shop', 'store', 'pricing', 'packages', 'features', 'templates', 'template', 'demo', 'sample', 'namuna', 'test', 'pathangon', 'institute', 'account', 'accounts', 'dashboard', 'super', 'guardian', 'teacher', 'student', 'students', 'admission', 'notice', 'notices', 'gallery', 'routine', 'result', 'results', 'exam', 'exams', 'library', 'donation', 'zakat', 'fee', 'fees', 'attendance', 'settings', 'profile', 'home', 'main', 'public', 'private', 'static', 'media', 'files', 'file', 'upload', 'uploads', 'download', 'downloads', 'vercel', 'registration', 'privacy', 'terms'));
end $$;

-- ---------- ৯) registration mail fail: count ফেরত ----------
-- Code তৈরি হলে code_send_count আগেই বাড়ে; email পাঠানো
-- ব্যর্থ হলে shop API এই RPC ডেকে count এক ফেরত দেবে, যাতে
-- mail-এর ব্যর্থতায় আবেদনকারীর ৩ বারের সীমা না পোড়ে।
-- Cooldown-ও পরিষ্কার হয়, সঙ্গে সঙ্গে আবার পাঠানো যাবে।
-- একই code-এর জন্য দুবার ডাকলে দ্বিতীয়বার কিছু হবে না
-- (last_code_sent_at পরিষ্কার থাকলেই বোঝা যায় ফেরত হয়েছে)।
create or replace function public.registration_mail_failed(
  p_registration_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare r institution_registrations;
begin
  select * into r from institution_registrations
   where id = p_registration_id for update;
  if r.id is null or r.status <> 'code_pending'
     or r.last_code_sent_at is null
     or r.last_code_sent_at < now() - interval '15 minutes' then
    return jsonb_build_object('ok', false,
      'code_send_count', case when r.id is null then null
                              else r.code_send_count end);
  end if;
  update institution_registrations set
    code_send_count = greatest(code_send_count - 1, 0),
    last_code_sent_at = null, updated_at = now()
   where id = r.id
  returning * into r;
  return jsonb_build_object('ok', true,
    'code_send_count', r.code_send_count);
end $$;
revoke execute on function
  public.registration_mail_failed(uuid)
  from public, anon, authenticated;
grant execute on function
  public.registration_mail_failed(uuid) to service_role;

notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select
  'step72' as step,
  pg_get_functiondef(
    'public.payment_insert_order(uuid,text,text,text,text,text,text,text,text)'
    ::regprocedure) like '%suggested_package(v_students)%'
    as order_student_limit,
  pg_get_functiondef('public.payment_apply_subscription(uuid)'
    ::regprocedure) like '%payment_pending%'
    as renewal_website_guard,
  pg_get_functiondef(
    'public.guardian_change_pin(uuid,text,text)'::regprocedure)
    like '%guardian_pin_hash%' as guardian_sibling_change,
  pg_get_functiondef(
    'public.password_reset_set_pin(uuid,text,text)'::regprocedure)
    like '%guardian_must_change_pin = false%'
    as reset_must_change_clear,
  pg_get_functiondef(
    'public.app_password_reset_set_pin(uuid,text,text,text)'
    ::regprocedure) like '%guardian_must_change_pin = false%'
    as app_reset_must_change_clear,
  pg_get_functiondef(
    'public.password_reset_confirm(uuid,text,text)'::regprocedure)
    like '%guardian_must_change_pin = false%'
    as confirm_must_change_clear,
  pg_get_functiondef('public.admin_get_settings(uuid)'
    ::regprocedure) like '%opening_zakat_balance%'
    as settings_role_guard,
  pg_get_functiondef('public.admin_event_fee_save(uuid,jsonb)'
    ::regprocedure) like '%claims_synced%'
    as event_claim_sync,
  pg_get_functiondef(
    'public.admin_record_fee_payment(uuid,jsonb)'::regprocedure)
    like '%''advance''%' as record_advance_field,
  pg_get_functiondef('public.admin_fee_dues(uuid,uuid)'
    ::regprocedure) like '%''advance''%' as dues_advance_field,
  pg_get_functiondef('public.guardian_summary(uuid,uuid)'
    ::regprocedure) like '%''advance''%'
    as summary_advance_field,
  exists (select 1 from pg_constraint
           where conname = 'madrasas_slug_not_reserved'
             and pg_get_constraintdef(oid) like '%registration%'
             and pg_get_constraintdef(oid) like '%privacy%'
             and pg_get_constraintdef(oid) like '%terms%'
             and pg_get_constraintdef(oid) like '%login%'
             and pg_get_constraintdef(oid) like '%payment%'
             and pg_get_constraintdef(oid) like '%superadmin%')
    as reserved_slugs,
  to_regprocedure('public.registration_mail_failed(uuid)')
    is not null as mail_failed_fn,
  not has_function_privilege('anon',
    'public.registration_mail_failed(uuid)', 'execute')
    as mail_failed_anon_blocked,
  has_function_privilege('service_role',
    'public.registration_mail_failed(uuid)', 'execute')
    as mail_failed_service_ok;
