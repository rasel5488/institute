-- ============================================================
-- ধাপ ২৬: পাসওয়ার্ড ভুলে গেলে আগে কোড কনফার্ম, তারপর নতুন PIN
-- (রাসেলের নির্দেশ ২০২৬-১২-২৮ সকাল)
--
-- আগের ধাপ: কোড + নতুন PIN একই পর্দায়, একবারেই বদল।
-- নতুন ধাপ:
--   ১) password_reset_verify_code: শুধু কোড মেলানো।
--      ঠিক হলে কোড সঙ্গে সঙ্গে বাতিল (আবার ব্যবহার নয়),
--      বদলে একবার-ব্যবহারের verify token দেওয়া হয় (মেয়াদ ১০ মিনিট)।
--      ভুল হলে attempts বাড়ে (সীমা ৫, আগের মতোই),
--      মেয়াদ শেষ হলে আটকায়। ভুল/মেয়াদে exception নয়,
--      {ok:false,error} ফেরত — নইলে attempts-এর হিসাব
--      rollback হয়ে যেত।
--   ২) password_reset_set_pin: token মিললে নতুন PIN বসে,
--      token ও reset দুটোই শেষ (used_at), পুরনো সেশন কাটে।
-- কোড পাঠানো (password_reset_send) আবার হলে আগের
-- কনফার্ম/token বাতিল হয়ে যায়।
-- পুরনো password_reset_confirm রাখা আছে (অ্যাপের পুরনো
-- সংস্করণের জন্য); ওয়েব এখন verify + set_pin ব্যবহার করে।
--
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js।
-- idempotent: আবার চালালেও ক্ষতি নেই।
-- ============================================================

alter table password_resets add column if not exists verified_at timestamptz;
alter table password_resets add column if not exists verify_token_hash text;
alter table password_resets add column if not exists verify_expires_at timestamptz;

-- ধাপ ২ (আবার): কোড পাঠালে আগের কনফার্ম/token বাতিল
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
  insert into pathangon_sms_outbox (institution_id, to_number, body, purpose)
  values (r.madrasa_id, r.mobile,
          'পাঠাঙ্গন: আপনার পাসওয়ার্ড বদলের কোড ' || v_code ||
          '। মেয়াদ ১০ মিনিট। কোডটি কাউকে বলবেন না।',
          'password_reset');
  return jsonb_build_object('sent', true,
                            'masked_mobile', mask_mobile(r.mobile));
end $$;

-- ধাপ ৩ক: শুধু কোড কনফার্ম। ঠিক হলে কোড বাতিল + একবারের token।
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
    return jsonb_build_object('ok', false,
      'error', 'কোডের মেয়াদ শেষ। আবার কোড পাঠান।');
  end if;
  if r.attempts >= 5 then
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
  return jsonb_build_object('ok', true, 'verify_token', v_token);
end $$;

-- ধাপ ৩খ: token মিললে নতুন PIN। token একবারই চলবে।
create or replace function password_reset_set_pin(
  p_reset_id uuid, p_verify_token text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r password_resets;
  v_pin text := normalize_pin(coalesce(p_new_pin, ''));
begin
  select * into r from password_resets where id = p_reset_id for update;
  if r.id is null or r.used_at is not null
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

revoke execute on function password_reset_verify_code(uuid, text) from public;
revoke execute on function password_reset_set_pin(uuid, text, text) from public;
grant execute on function password_reset_verify_code(uuid, text)
  to anon, authenticated;
grant execute on function password_reset_set_pin(uuid, text, text)
  to anon, authenticated;

-- যাচাই
select 'step26' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'password_resets'
             and column_name = 'verified_at') as verified_at,
  to_regprocedure('public.password_reset_verify_code(uuid,text)')
    is not null as verify_code,
  to_regprocedure('public.password_reset_set_pin(uuid,text,text)')
    is not null as set_pin,
  to_regprocedure('public.password_reset_send(uuid)')
    is not null as send_code;
