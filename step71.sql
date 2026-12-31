-- step71: audit ১,২,৪,৫,৭,৮,১০-এর SQL অংশ
-- (৩১ ডিসেম্বর ২০২৬-এর full audit; monthly fee এই ধাপে নয়)
-- ১) payment_pending প্রতিষ্ঠানের public website + assistant
--    বন্ধ, write-block তালিকা পূর্ণ (institution_settings সহ),
--    approve-এ website_enabled=false।
-- ২) is_test লেনদেনে subscription apply নয় (matched হলেও নয়)।
-- ৪) public_site হালকা: teacher photo inline নয় (lazy RPC),
--    gallery প্রথম ৮টির photo inline, বাকি lazy, files limit ৫০।
--    teachers/gallery আইটেমে id + has_photo; আসল ছবি
--    public_site_photos(p_slug, p_kind, p_ids) RPC-তে
--    (JS contract; পুরনো public_teacher_photos/
--    public_gallery_photos-ও থাকল)।
-- ৫) public_site/site_core settings allowlist (denylist নয়) —
--    ভবিষ্যতে নতুন column নিজে থেকে public হবে না।
-- ৭) subscription apply হয়ে যাওয়া অর্ডার reject/সিদ্ধান্ত বদল
--    আটকানো (মেয়াদ ফেরতের হিসাব অস্পষ্ট বলে block-ই পথ)।
-- ৮) পুরনো session-এও login-এর gate: trial শেষ হলে সবার
--    session বন্ধ (মুহতামিম payment করবেন public payment
--    পেজ থেকে, login-এর আগের নিয়মই), payment_pending হলে
--    শুধু মুহতামিমের session চলবে (payment-এর জন্য), শিক্ষক/
--    হিসাবরক্ষক/অভিভাবক নয়। অভিভাবকের অস্থায়ী PIN বদল
--    backend-এ বাধ্যতামূলক (guardian_change_pin ছাড়া নয়)।
-- ১০) registration: email যাচাইয়ের আগে PIN/তথ্য overwrite
--    নয় (অসমাপ্ত আবেদনে শুধু code আবার যাবে), code
--    cryptographic random (gen_random_bytes)।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না
-- (শুধু payment_pending প্রতিষ্ঠানের website_enabled=false
-- বসবে — পেমেন্ট মিললে product অনুযায়ী আবার বসে)।

-- ---------- সাহায্যকারী: প্রতিষ্ঠান আটকানো কিনা ----------
-- ফেরত: 'payment_pending' / 'trial_expired' / null (চলবে)।
-- login-এর নিয়মই: pending আগে, তারপর trial শেষ।
create or replace function public.institution_block_code(
  m public.madrasas)
returns text language sql stable security definer
set search_path = public, extensions as $$
  select case
    when m.id is null then null
    when coalesce(m.activation_status, 'live')
         = 'payment_pending' then 'payment_pending'
    when institution_trial_expired(m) then 'trial_expired'
    else null end
$$;
revoke execute on function
  public.institution_block_code(public.madrasas)
  from public, anon, authenticated;

-- ---------- সাহায্যকারী: settings allowlist ----------
-- public_site/site_core-এ যাবে শুধু এই ঘরগুলোই। আগের
-- denylist-এ যা যেত হুবহু তাই (আকার বদলায়নি), শুধু তালিকা
-- এখন স্পষ্ট: madrasa_id/opening_balance/
-- opening_zakat_balance কখনো নয়, নতুন column নিজে থেকে নয়।
-- p_include_logo=false হলে logo_data ঘরটাই থাকবে না
-- (site_core-এর আগের আকার: logo_hash আলাদা যোগ হয়)।
create or replace function public.public_settings_json(
  s public.institution_settings,
  p_include_logo boolean default true)
returns jsonb language sql stable security definer
set search_path = public, extensions as $$
  select jsonb_build_object(
    'name', s.name,
    'slogan', s.slogan,
    'address', s.address,
    'phone', s.phone,
    'email', s.email,
    'website', s.website,
    'about', s.about,
    'departments', s.departments,
    'admission_info', s.admission_info,
    'bkash_number', s.bkash_number,
    'id_card_template', s.id_card_template,
    'site_template', s.site_template,
    'hero_title', s.hero_title,
    'hero_text', s.hero_text,
    'hero_photo_data', s.hero_photo_data,
    'principal_name', s.principal_name,
    'principal_designation', s.principal_designation,
    'principal_message', s.principal_message,
    'principal_photo_data', s.principal_photo_data,
    'office_hours', s.office_hours,
    'map_url', s.map_url,
    'facebook_url', s.facebook_url,
    'youtube_url', s.youtube_url,
    'site_sections', s.site_sections,
    'updated_at', s.updated_at)
  || case when coalesce(p_include_logo, true)
          then jsonb_build_object('logo_data', s.logo_data)
          else '{}'::jsonb end
$$;
revoke execute on function
  public.public_settings_json(public.institution_settings, boolean)
  from public, anon, authenticated;

-- ---------- সাহায্যকারী: নিরাপদ ৬ সংখ্যার code ----------
-- gen_random_bytes (cryptographic); modulo পক্ষপাত এড়াতে
-- 4294000000-এর বেশি মান ফেলে আবার নেওয়া হয়।
create or replace function public.registration_new_code()
returns text language plpgsql volatile security definer
set search_path = public, extensions as $$
declare
  b bytea;
  v bigint;
begin
  loop
    b := gen_random_bytes(4);
    v := get_byte(b, 0)::bigint * 16777216
       + get_byte(b, 1)::bigint * 65536
       + get_byte(b, 2)::bigint * 256
       + get_byte(b, 3)::bigint;
    if v < 4294000000 then
      return lpad((v % 1000000)::text, 6, '0');
    end if;
  end loop;
end $$;
revoke execute on function public.registration_new_code()
  from public, anon, authenticated;

-- ---------- সাহায্যকারী: অভিভাবকের PIN বদল বাধ্যতামূলক কিনা ----------
create or replace function public.guardian_pin_change_required(
  p_madrasa_id uuid, p_mobile text)
returns boolean language sql stable security definer
set search_path = public, extensions as $$
  select exists (
    select 1 from students st
     where st.madrasa_id = p_madrasa_id and st.is_active
       and right(normalize_mobile(st.guardian_mobile), 11)
           = right(normalize_mobile(coalesce(p_mobile, '')), 11)
       and coalesce(st.guardian_must_change_pin, false))
$$;
revoke execute on function
  public.guardian_pin_change_required(uuid, text)
  from public, anon, authenticated;

-- ---------- session gate: অ্যাডমিন ----------
-- আগের session_admin হুবহু, শুধু gate যোগ: প্রতিষ্ঠান বন্ধ
-- হলে নয় (আগের নিয়ম), trial শেষ হলে কারো session নয়,
-- payment_pending হলে শুধু মুহতামিম (payment-এর জন্য)।
-- সুপার অ্যাডমিনের madrasa_id null, আগের মতোই চলবে।
create or replace function session_admin(p_token uuid)
returns admin_users language sql stable security definer
set search_path = public as $$
  select a.* from sessions s
    join admin_users a on a.id = s.admin_user_id
    left join madrasas m on m.id = a.madrasa_id
   where s.token = p_token and s.kind = 'admin'
     and s.expires_at > now() and a.is_active
     and (a.madrasa_id is null
          or (m.is_active
              and (institution_block_code(m) is null
                   or (institution_block_code(m)
                         = 'payment_pending'
                       and a.role = 'muhtamim'))))
$$;
revoke execute on function session_admin(uuid)
  from public, anon, authenticated;

-- require_admin: gate-এ আটকালে কারণসহ বার্তা (শুধু
-- 'লগইন মেয়াদ শেষ' নয়), বাকি আগের মতোই।
create or replace function require_admin(
  p_token uuid, p_roles text[] default null)
returns admin_users language plpgsql stable security definer
set search_path = public as $$
declare
  a admin_users;
  v_block text;
  v_role text;
begin
  a := session_admin(p_token);
  if a.id is null then
    select institution_block_code(m), a2.role
      into v_block, v_role
      from sessions s
      join admin_users a2 on a2.id = s.admin_user_id
      left join madrasas m on m.id = a2.madrasa_id
     where s.token = p_token and s.kind = 'admin'
       and s.expires_at > now() and a2.is_active;
    if v_block = 'payment_pending' and v_role <> 'muhtamim' then
      raise exception 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।';
    elsif v_block = 'trial_expired' then
      raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। প্যাকেজ কিনে আবার চালু করুন।';
    end if;
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if p_roles is not null and not (a.role = any(p_roles)) then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  return a;
end $$;
revoke execute on function require_admin(uuid, text[])
  from public, anon, authenticated;

-- ---------- session gate: অভিভাবক ----------
-- আগের require_guardian হুবহু, শুধু gate যোগ:
-- payment_pending / trial শেষ হলে নয়, অস্থায়ী PIN বদল
-- বাকি থাকলে guardian_change_pin ছাড়া কোনো কাজ নয়।
create or replace function require_guardian(p_token uuid)
returns sessions language plpgsql stable security definer
set search_path = public as $$
declare
  v_s sessions;
  m madrasas;
  v_block text;
begin
  select s.* into v_s from sessions s
    join madrasas mm on mm.id = s.madrasa_id
   where s.token = p_token and s.kind = 'guardian'
     and s.expires_at > now() and mm.is_active;
  if v_s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  select * into m from madrasas where id = v_s.madrasa_id;
  v_block := institution_block_code(m);
  if v_block = 'payment_pending' then
    raise exception 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।';
  elsif v_block = 'trial_expired' then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। প্যাকেজ কিনে আবার চালু করুন।';
  end if;
  if guardian_pin_change_required(v_s.madrasa_id,
                                  v_s.guardian_mobile) then
    raise exception 'আগে অস্থায়ী PIN বদলে নতুন PIN বসান, তারপর আবার চেষ্টা করুন।';
  end if;
  return v_s;
end $$;
revoke execute on function require_guardian(uuid)
  from public, anon, authenticated;

-- অভিভাবক PIN বদল: আগের guardian_change_pin (step55)
-- হুবহু, শুধু session যাচাই require_guardian দিয়ে নয়
-- (must-change gate-এ নিজেই আটকে যেত) — pending/trial/
-- বন্ধ প্রতিষ্ঠানে এখানেও আটকাবে, must-change অবস্থায়
-- শুধু এই কাজটাই চলবে।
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
  select guardian_pin_hash into v_hash from students
   where madrasa_id = s.madrasa_id and is_active
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and guardian_pin_hash is not null
   order by created_at limit 1;
  if v_hash is null
     or v_hash <> crypt(normalize_pin(coalesce(p_old_pin,'')), v_hash) then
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

-- জামাত গ্রুপ পরিচয়: আগের jamaat_group_identity হুবহু,
-- শুধু অভিভাবক পথে require_guardian gate যোগ (আগে সরাসরি
-- sessions পড়ত, pending/trial/must-change পেরিয়ে যেত)।
create or replace function public.jamaat_group_identity(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare s public.sessions; a public.admin_users; v_name text;
begin
  select * into s from public.sessions
   where token = p_token and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if s.kind = 'guardian' then
    perform public.require_guardian(p_token);
    select coalesce(nullif(trim(st.guardian_name),''), 'অভিভাবক')
      into v_name
      from public.students st
     where st.madrasa_id = s.madrasa_id and st.is_active
       and right(public.normalize_mobile(st.guardian_mobile), 11)
           = right(public.normalize_mobile(s.guardian_mobile), 11)
     order by st.created_at limit 1;
    if v_name is null then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    return jsonb_build_object(
      'kind', 'guardian', 'madrasa_id', s.madrasa_id,
      'guardian_mobile',
        right(public.normalize_mobile(s.guardian_mobile), 11),
      'name', v_name,
      'reader_key', 'guardian:'
        || right(public.normalize_mobile(s.guardian_mobile), 11));
  end if;
  a := public.session_admin(p_token);
  if a.id is null or a.madrasa_id is null
     or a.role not in ('muhtamim','teacher','accountant') then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  return jsonb_build_object(
    'kind', a.role, 'madrasa_id', a.madrasa_id,
    'admin_user_id', a.id,
    'name', coalesce(nullif(trim(a.display_name),''), a.username),
    'reader_key', 'admin:' || a.id::text);
end $$;
revoke execute on function public.jamaat_group_identity(uuid)
  from public, anon, authenticated;

-- অ্যাপ ফোন register: অভিভাবক পথ সরাসরি sessions পড়ে
-- (app_register_device), তাই app_devices-এ trigger gate।
-- বন্ধ করা (is_active=false, logout/মরা token) সবসময় চলবে;
-- চালু register pending/trial/must-change-এ আটকাবে।
create or replace function public.block_app_device_guardian()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare m madrasas; v_block text;
begin
  if new.role = 'guardian' and coalesce(new.is_active, false) then
    select * into m from madrasas where id = new.madrasa_id;
    if m.id is null or not m.is_active then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    v_block := institution_block_code(m);
    if v_block = 'payment_pending' then
      raise exception 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।';
    elsif v_block = 'trial_expired' then
      raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। প্যাকেজ কিনে আবার চালু করুন।';
    end if;
    if guardian_pin_change_required(new.madrasa_id,
                                    new.guardian_mobile) then
      raise exception 'আগে অস্থায়ী PIN বদলে নতুন PIN বসান, তারপর আবার চেষ্টা করুন।';
    end if;
  end if;
  return new;
end $$;
revoke execute on function public.block_app_device_guardian()
  from public, anon, authenticated;
drop trigger if exists trg_block_app_device_guardian
  on public.app_devices;
create trigger trg_block_app_device_guardian
  before insert or update on public.app_devices
  for each row execute function public.block_app_device_guardian();

-- ---------- payment_pending: write-block পূর্ণ তালিকা ----------
-- আগের block_pending_write (step58) হুবহু; তালিকায় যোগ:
-- institution_settings, sms_settings, sms_log, exam_subjects,
-- marks, user_module_permissions, hajira_call_settings,
-- hajira_voice_files, jamaat_group_settings/messages/reads,
-- ai_scan_usage/batches, guardian_calls, assistant_usage।
-- তালিকার বাইরে ইচ্ছে করে: madrasas/admin_users/sessions
-- (login, PIN, payment live করা), madrasa_modules (শুধু
-- সুপার), payment orders/sms/devices, registrations,
-- push/app_devices (system; অভিভাবক register উপরের
-- trigger-এ), sms outbox (forgot code), password/login
-- হিসাব, guardian_call_signals (madrasa_id নেই; কল শুরুই
-- guardian_calls-এ আটকায়)।
-- সুপার কাজে ছাড়: একই transaction-এ
--   select set_config('pathangon.allow_pending_write','1',true);
-- (approve/super_save/super_set_template নিজেরাই বসায়)।
create or replace function public.block_pending_write()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare v_madrasa uuid;
begin
  if coalesce(current_setting(
       'pathangon.allow_pending_write', true), '') = '1' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  v_madrasa := nullif(case when tg_op = 'DELETE'
                           then to_jsonb(old)->>'madrasa_id'
                           else to_jsonb(new)->>'madrasa_id'
                      end, '')::uuid;
  -- update-এ প্রতিষ্ঠান বদলে pending-তে ঢোকানোও আটকাবে
  if tg_op = 'UPDATE'
     and nullif(to_jsonb(old)->>'madrasa_id', '')::uuid
         is distinct from v_madrasa
     and exists (select 1 from madrasas
                  where id = nullif(
                          to_jsonb(old)->>'madrasa_id', '')::uuid
                    and activation_status = 'payment_pending') then
    raise exception 'পেমেন্ট সম্পন্ন না হলে এই কাজ করা যাবে না। আগে প্যাকেজের পেমেন্ট সম্পন্ন করুন।';
  end if;
  if v_madrasa is not null
     and exists (select 1 from madrasas
                  where id = v_madrasa
                    and activation_status = 'payment_pending') then
    raise exception 'পেমেন্ট সম্পন্ন না হলে এই কাজ করা যাবে না। আগে প্যাকেজের পেমেন্ট সম্পন্ন করুন।';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke execute on function public.block_pending_write()
  from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array[
    'students', 'classes', 'attendance',
    'admission_applications', 'notices', 'teachers',
    'teacher_classes', 'class_fees', 'fee_payments',
    'event_fees', 'event_fee_claims', 'bkash_submissions',
    'donors', 'donations', 'ledger_entries', 'exams',
    'routine_entries', 'leave_applications', 'diary_entries',
    'diary_comments', 'complaints', 'files', 'gallery_photos',
    'library_books', 'book_loans', 'salary_payments',
    'categories', 'assistant_notes',
    -- step71 যোগ
    'institution_settings', 'sms_settings', 'sms_log',
    'exam_subjects', 'marks', 'user_module_permissions',
    'hajira_call_settings', 'hajira_voice_files',
    'jamaat_group_settings', 'jamaat_group_messages',
    'jamaat_group_reads', 'ai_scan_usage', 'ai_scan_batches',
    'guardian_calls', 'assistant_usage']
  loop
    if to_regclass('public.' || t) is not null
       and exists (select 1 from information_schema.columns
                    where table_schema = 'public'
                      and table_name = t
                      and column_name = 'madrasa_id') then
      execute format(
        'drop trigger if exists trg_block_pending_write on public.%I', t);
      execute format(
        'create trigger trg_block_pending_write '
        || 'before insert or update or delete on public.%I '
        || 'for each row execute function public.block_pending_write()', t);
    end if;
  end loop;
end $$;

-- আগে approve হওয়া pending প্রতিষ্ঠানের website চালু থাকলে
-- বন্ধ (পেমেন্ট মিললে product অনুযায়ী আবার বসবে)।
update public.madrasas
   set website_enabled = false
 where activation_status = 'payment_pending'
   and coalesce(website_enabled, true);

-- ---------- super-admin: আবেদন approve ----------
-- আগের super_registration_approve (step58) হুবহু, শুধু:
-- website_enabled=false বসে, আর settings/modules লেখার
-- জন্য write-block ছাড় (set_config)।
create or replace function public.super_registration_approve(
  p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  r institution_registrations;
  v_slug text;
  v_id uuid;
  v_tpl text;
  k text;
  v_tries int := 0;
begin
  a := require_admin(p_token, array['super_admin']);
  perform set_config('pathangon.allow_pending_write', '1', true);
  select * into r from institution_registrations
   where id = p_id for update;
  if r.id is null then
    raise exception 'আবেদনটি পাওয়া যায়নি।';
  end if;
  if r.status <> 'pending' then
    raise exception 'এই আবেদনের সিদ্ধান্ত আগেই হয়ে গেছে।';
  end if;
  if exists (select 1 from admin_users
              where mobile = r.mobile
                 or username = r.mobile) then
    raise exception 'এই মোবাইল নম্বরে আগেই account আছে। আবেদনটি approve করা যাবে না।';
  end if;
  if exists (select 1 from admin_users
              where lower(coalesce(email, '')) = lower(r.email)) then
    raise exception 'এই Email-এ আগেই account আছে। আবেদনটি approve করা যাবে না।';
  end if;

  v_tpl := r.institution_type || '-' || r.template_choice;
  if not valid_site_template(r.institution_type, v_tpl) then
    raise exception 'আবেদনের Template ঠিক নেই।';
  end if;

  -- slug auto: pa-xxxxxx, unique, reserved নামের ধাঁচ নয়
  loop
    v_tries := v_tries + 1;
    if v_tries > 50 then
      raise exception 'প্রতিষ্ঠানের ঠিকানা তৈরি করা যাচ্ছে না। আবার চেষ্টা করুন।';
    end if;
    v_slug := 'pa-' || substr(md5(gen_random_uuid()::text), 1, 6);
    continue when exists (select 1 from madrasas
                           where slug = v_slug);
    begin
      insert into madrasas (
        slug, name, institution_type, is_active,
        subscription_until, subscription_status, is_trial,
        activation_status, website_enabled,
        student_count, registration_id)
      values (
        v_slug, r.institution_name, r.institution_type, true,
        null, 'active', false,
        'payment_pending', false, r.student_count, r.id)
      returning id into v_id;
      exit;
    exception when unique_violation then
      -- slug মিলে গেলে নতুন slug; অন্য unique সমস্যা হলে থামো
      if exists (select 1 from madrasas where slug = v_slug) then
        continue;
      end if;
      raise;
    end;
  end loop;

  insert into institution_settings (
    madrasa_id, name, site_template, address, phone, email,
    principal_name)
  values (
    v_id, r.institution_name, v_tpl,
    r.address || ', ' || r.upazila || ', ' || r.district,
    r.mobile, lower(r.email), r.head_name);
  insert into sms_settings (madrasa_id) values (v_id)
  on conflict (madrasa_id) do nothing;

  foreach k in array all_module_keys() loop
    insert into madrasa_modules values (
      v_id, k,
      k in ('attendance', 'fees', 'notices', 'teachers',
            'diary', 'complaints'));
  end loop;

  insert into admin_users (
    madrasa_id, username, display_name, role, pin_hash,
    mobile, email, two_factor_enabled, is_active)
  values (
    v_id, lower(trim(r.head_name)), trim(r.head_name),
    'muhtamim', r.pin_hash,
    r.mobile, lower(r.email), true, true);

  update institution_registrations set
    status = 'approved', madrasa_id = v_id,
    decided_by = a.id, decided_at = now(),
    reject_reason = null, updated_at = now()
   where id = r.id;

  perform super_audit(a, 'registration_approve',
    jsonb_build_object(
      'registration_id', r.id, 'madrasa_id', v_id,
      'slug', v_slug, 'name', r.institution_name,
      'institution_type', r.institution_type,
      'student_count', r.student_count,
      'suggested_package', suggested_package(r.student_count)));

  return jsonb_build_object(
    'ok', true, 'status', 'approved',
    'registration_id', r.id,
    'institution_id', v_id, 'madrasa_id', v_id,
    'slug', v_slug,
    'activation_status', 'payment_pending',
    'payment_pending', true,
    'website_enabled', false,
    'student_count', r.student_count,
    'suggested_package', suggested_package(r.student_count));
exception when unique_violation then
  raise exception 'এই মোবাইল নম্বর বা Email-এ আগেই account আছে। আবেদনটি approve করা যাবে না।';
end $$;
revoke execute on function
  public.super_registration_approve(uuid, uuid) from public;
grant execute on function
  public.super_registration_approve(uuid, uuid)
  to anon, authenticated;

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠান সংরক্ষণ ----------
-- আগের super_save_madrasa হুবহু, শুধু write-block ছাড়
-- (pending প্রতিষ্ঠানের নাম/template সুপার বদলাতে পারবেন)।
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; k text; v_type text; v_tpl text; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  perform set_config('pathangon.allow_pending_write', '1', true);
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
revoke execute on function super_save_madrasa(uuid, jsonb) from public;
grant execute on function super_save_madrasa(uuid, jsonb)
  to anon, authenticated;

-- ---------- সুপার অ্যাডমিন: টেমপ্লেট বাছাই ----------
-- আগের super_set_template হুবহু, শুধু write-block ছাড়।
create or replace function super_set_template(p_token uuid, p_madrasa uuid, p_template text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  perform set_config('pathangon.allow_pending_write', '1', true);
  select * into m from madrasas where id = p_madrasa;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  if not valid_site_template(m.institution_type, p_template) then
    raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  insert into institution_settings (madrasa_id, site_template)
  values (p_madrasa, p_template)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template, updated_at = now();
  perform super_audit(a, 'template_set', jsonb_build_object(
    'madrasa_id', p_madrasa, 'slug', m.slug, 'site_template', p_template));
end $$;
revoke execute on function super_set_template(uuid, uuid, text) from public;
grant execute on function super_set_template(uuid, uuid, text)
  to anon, authenticated;

-- ---------- মোহতামিম: ওয়েবসাইট চালু/বন্ধ + টেমপ্লেট ----------
-- আগের admin_set_website (step59) হুবহু, শুধু
-- payment_pending অবস্থায় আটক (আগে পেমেন্টের আগে বেছে
-- রাখা যেত; এখন সাজান/চালু পেমেন্টের পরেই)।
create or replace function admin_set_website(
  p_token uuid, p_enabled boolean, p_template text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  v_tpl text := nullif(lower(trim(coalesce(p_template, ''))), '');
  v_current text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id for update;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  if coalesce(m.activation_status, 'live') = 'payment_pending' then
    raise exception 'পেমেন্ট সম্পন্ন না হলে ওয়েবসাইট চালু বা টেমপ্লেট বদল করা যাবে না। আগে প্যাকেজের পেমেন্ট সম্পন্ন করুন।';
  end if;
  if v_tpl is not null
     and not valid_site_template(m.institution_type, v_tpl) then
    raise exception 'ওয়েবসাইটের টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  select site_template into v_current
    from institution_settings where madrasa_id = m.id;
  v_tpl := coalesce(v_tpl, v_current,
                    case when m.institution_type = 'school'
                         then 'school-1' else 'madrasa-1' end);
  insert into institution_settings (madrasa_id, name, site_template)
  values (m.id, m.name, v_tpl)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template,
        updated_at = now();
  update madrasas
     set website_enabled = coalesce(p_enabled, website_enabled)
   where id = m.id
   returning * into m;
  return jsonb_build_object(
    'ok', true,
    'website_enabled', coalesce(m.website_enabled, true),
    'template', v_tpl,
    'site_template', v_tpl,
    'slug', m.slug,
    'website_url', 'https://pathangon.com/' || m.slug,
    'activation_status', coalesce(m.activation_status, 'live'),
    'payment_pending',
      coalesce(m.activation_status, 'live') = 'payment_pending',
    'message_bn', case when coalesce(m.website_enabled, true)
      then 'ওয়েবসাইট চালু করা হয়েছে।'
      else 'ওয়েবসাইট বন্ধ করা হয়েছে। অ্যাপ আগের মতোই চলবে।' end);
end $$;
revoke execute on function admin_set_website(uuid, boolean, text)
  from public;
grant execute on function admin_set_website(uuid, boolean, text)
  to anon, authenticated;

-- ---------- পাবলিক ওয়েবসাইট ----------
-- আগের public_site (step67) আকার হুবহু, বদল:
--  * payment_pending হলে বন্ধ-বার্তা, তথ্য নয়।
--  * settings allowlist (public_settings_json)।
--  * teachers[].photo_data খালি ('') + id + has_photo; আসল
--    ছবি public_site_photos(p_slug,'teachers',p_ids) RPC-তে
--    (lazy; public_teacher_photos-ও আছে)।
--  * gallery প্রথম ৮টির photo_data inline (homepage/hero),
--    বাকিগুলো '' + id + has_photo; ছবি
--    public_site_photos(p_slug,'gallery',p_ids) RPC-তে
--    (lazy; public_gallery_photos pagination-ও আছে)।
--  * files limit ৫০ (আগে limit ছিল না)।
-- পুরনো website/app ভাঙবে না: সব key আগের মতোই, শুধু
-- কিছু photo_data খালি — ছবি দেখাতে lazy RPC ডাকতে হবে।
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then
    return jsonb_build_object('found', false,
                              'payment_pending', false);
  end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type,
                              'website_enabled',
                                coalesce(m.website_enabled, true),
                              'activation_status',
                                coalesce(m.activation_status, 'live'),
                              'payment_pending',
                                coalesce(m.activation_status, 'live')
                                  = 'payment_pending');
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  if coalesce(m.activation_status, 'live') = 'payment_pending'
     or not coalesce(m.website_enabled, true) then
    return jsonb_build_object(
      'found', true, 'active', false,
      'website_enabled', coalesce(m.website_enabled, true),
      'website_closed', true,
      'payment_pending',
        coalesce(m.activation_status, 'live') = 'payment_pending',
      'message_bn', case
        when coalesce(m.activation_status, 'live')
             = 'payment_pending'
        then 'এই প্রতিষ্ঠানের ওয়েবসাইট এখনো চালু হয়নি।'
        else 'এই প্রতিষ্ঠানের ওয়েবসাইট এখন বন্ধ আছে।' end,
      'name', m.name,
      'slug', m.slug, 'institution_type', m.institution_type,
      'activation_status', coalesce(m.activation_status, 'live'),
      'settings', jsonb_build_object(
        'name', coalesce(s.name, m.name),
        'site_template', coalesce(s.site_template,
          case when m.institution_type = 'school'
               then 'school-1' else 'madrasa-1' end)),
      'modules', '{}'::jsonb,
      'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
      'notices', '[]'::jsonb, 'files', '[]'::jsonb,
      'gallery', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'found', true, 'active', true,
    'website_enabled', true, 'website_closed', false,
    'payment_pending', false,
    'activation_status', coalesce(m.activation_status, 'live'),
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', public_settings_json(s, true),
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id,
               'name', name, 'designation', designation,
               'photo_data', '',
               'has_photo', coalesce(photo_data, '') <> '')
                       order by sort_order, created_at)
        from (select * from teachers where madrasa_id = m.id and is_active
               order by sort_order, created_at limit 40) t), '[]'::jsonb)
      else '[]'::jsonb end,
    'notices', case when module_enabled(m.id, 'notices') then coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'body', body,
                                          'notice_date', notice_date, 'created_at', created_at)
                       order by notice_date desc, created_at desc)
        from (select * from notices where madrasa_id = m.id and is_public
              order by notice_date desc, created_at desc limit 20) n), '[]'::jsonb)
      else '[]'::jsonb end,
    'files', case when module_enabled(m.id, 'files') then coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'file_url', file_url,
                                          'file_name', file_name,
                                          'category_name', coalesce(category_name, ''))
                       order by sort_order, created_at)
        from (select f.title, f.file_url, f.file_name,
                     c.name as category_name,
                     f.sort_order, f.created_at
                from files f
                left join categories c on c.id = f.category_id
               where f.madrasa_id = m.id and f.is_public
               order by f.sort_order, f.created_at limit 50) x),
      '[]'::jsonb)
      else '[]'::jsonb end,
    'gallery', case when module_enabled(m.id, 'gallery') then coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id,
               'photo_data', case when rn <= 8
                                  then coalesce(photo_data, '')
                                  else '' end,
               'has_photo', coalesce(photo_data, '') <> '',
               'caption', caption)
                       order by sort_order, created_at)
        from (select id, photo_data, caption, sort_order, created_at,
                     row_number() over (
                       order by sort_order, created_at) as rn
                from gallery_photos where madrasa_id = m.id
               order by sort_order, created_at limit 24) g), '[]'::jsonb)
      else '[]'::jsonb end
  );
end $$;
revoke execute on function public_site(text) from public;
grant execute on function public_site(text)
  to anon, authenticated;

-- ---------- হালকা সাইট তথ্য (প্যানেল/login) ----------
-- আগের site_core (step67) আকার হুবহু, বদল: settings
-- allowlist, আর payment_pending হলে settings শুধু
-- name/site_template/logo_hash (login পেজের জন্য যতটুকু
-- লাগে; active=true-ই থাকবে যাতে মুহতামিম login করে
-- payment করতে পারেন, payment_pending=true আলাদা করে
-- জানানো হবে)। ওয়েবসাইট বন্ধ (app-only) হলে আগের মতোই
-- পুরো settings, প্যানেল বন্ধ হবে না।
create or replace function site_core(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then
    return jsonb_build_object('found', false,
                              'payment_pending', false);
  end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type,
                              'website_enabled',
                                coalesce(m.website_enabled, true),
                              'activation_status',
                                coalesce(m.activation_status, 'live'),
                              'payment_pending',
                                coalesce(m.activation_status, 'live')
                                  = 'payment_pending');
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  if coalesce(m.activation_status, 'live') = 'payment_pending' then
    return jsonb_build_object(
      'found', true, 'active', true, 'core', true,
      'website_enabled', coalesce(m.website_enabled, true),
      'website_closed', true,
      'payment_pending', true,
      'activation_status', 'payment_pending',
      'slug', m.slug, 'institution_type', m.institution_type,
      'settings', jsonb_build_object(
        'name', coalesce(s.name, m.name),
        'site_template', coalesce(s.site_template,
          case when m.institution_type = 'school'
               then 'school-1' else 'madrasa-1' end),
        'logo_hash', ''),
      'modules', '{}'::jsonb,
      'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
      'notices', '[]'::jsonb, 'files', '[]'::jsonb,
      'gallery', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'found', true, 'active', true, 'core', true,
    'website_enabled', coalesce(m.website_enabled, true),
    'website_closed', not coalesce(m.website_enabled, true),
    'payment_pending', false,
    'activation_status', coalesce(m.activation_status, 'live'),
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', public_settings_json(s, false)
                || jsonb_build_object('logo_hash',
                     case when coalesce(s.logo_data,'') = '' then ''
                          else md5(s.logo_data) end),
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
    'notices', '[]'::jsonb, 'files', '[]'::jsonb, 'gallery', '[]'::jsonb);
end $$;
revoke execute on function site_core(text) from public;
grant execute on function site_core(text)
  to anon, authenticated;

-- ---------- Logo আলাদা ----------
-- আগের site_logo হুবহু, শুধু বন্ধ/payment_pending
-- প্রতিষ্ঠানের logo যাবে না।
create or replace function public.site_logo(p_slug text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active
     or coalesce(m.activation_status, 'live')
        = 'payment_pending' then
    return jsonb_build_object(
      'found', true, 'active', false,
      'payment_pending',
        coalesce(m.activation_status, 'live') = 'payment_pending',
      'logo_data', '', 'logo_hash', '');
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object('found', true, 'active', true,
    'payment_pending', false,
    'logo_data', coalesce(s.logo_data, ''),
    'logo_hash', case when coalesce(s.logo_data,'') = '' then ''
                      else md5(s.logo_data) end);
end $$;
revoke execute on function public.site_logo(text) from public;
grant execute on function public.site_logo(text)
  to anon, authenticated;

-- ---------- Lazy: শিক্ষকের ছবি ----------
-- public_teacher_photos(p_slug) ->
-- {found, active, payment_pending, website_closed,
--  teachers:[{name, designation, photo_data}]} (সর্বোচ্চ ৪০,
--  public_site-এর একই ক্রম; নাম/পদবি মিলিয়ে বসাতে হবে)।
-- বন্ধ/payment_pending/ওয়েবসাইট বন্ধ/module বন্ধ হলে
-- teachers খালি।
create or replace function public.public_teacher_photos(
  p_slug text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare m madrasas;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then
    return jsonb_build_object('found', false, 'active', false,
                              'payment_pending', false,
                              'website_closed', true,
                              'teachers', '[]'::jsonb);
  end if;
  if not m.is_active
     or coalesce(m.activation_status, 'live')
        = 'payment_pending'
     or not coalesce(m.website_enabled, true)
     or not module_enabled(m.id, 'teachers') then
    return jsonb_build_object(
      'found', true,
      'active', m.is_active
        and coalesce(m.activation_status, 'live')
            <> 'payment_pending'
        and coalesce(m.website_enabled, true),
      'payment_pending',
        coalesce(m.activation_status, 'live') = 'payment_pending',
      'website_closed',
        coalesce(m.activation_status, 'live') = 'payment_pending'
        or not coalesce(m.website_enabled, true),
      'teachers', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'found', true, 'active', true,
    'payment_pending', false, 'website_closed', false,
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
               'name', name, 'designation', designation,
               'photo_data', coalesce(photo_data, ''))
                       order by sort_order, created_at)
        from (select * from teachers
               where madrasa_id = m.id and is_active
               order by sort_order, created_at limit 40) t),
      '[]'::jsonb));
end $$;
revoke execute on function public.public_teacher_photos(text)
  from public;
grant execute on function public.public_teacher_photos(text)
  to anon, authenticated;

-- ---------- Lazy: গ্যালারির ছবি ----------
-- public_gallery_photos(p_slug, p_limit=24, p_offset=0) ->
-- {found, active, payment_pending, website_closed, total,
--  limit, offset, gallery:[{photo_data, caption}]}
-- (public_site-এর একই ক্রম; limit সর্বোচ্চ ৬০)।
create or replace function public.public_gallery_photos(
  p_slug text, p_limit int default 24, p_offset int default 0)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  m madrasas;
  v_limit int := least(greatest(coalesce(p_limit, 24), 1), 60);
  v_offset int := greatest(coalesce(p_offset, 0), 0);
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then
    return jsonb_build_object('found', false, 'active', false,
                              'payment_pending', false,
                              'website_closed', true,
                              'total', 0, 'limit', v_limit,
                              'offset', v_offset,
                              'gallery', '[]'::jsonb);
  end if;
  if not m.is_active
     or coalesce(m.activation_status, 'live')
        = 'payment_pending'
     or not coalesce(m.website_enabled, true)
     or not module_enabled(m.id, 'gallery') then
    return jsonb_build_object(
      'found', true,
      'active', m.is_active
        and coalesce(m.activation_status, 'live')
            <> 'payment_pending'
        and coalesce(m.website_enabled, true),
      'payment_pending',
        coalesce(m.activation_status, 'live') = 'payment_pending',
      'website_closed',
        coalesce(m.activation_status, 'live') = 'payment_pending'
        or not coalesce(m.website_enabled, true),
      'total', 0, 'limit', v_limit, 'offset', v_offset,
      'gallery', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'found', true, 'active', true,
    'payment_pending', false, 'website_closed', false,
    'total', (select count(*) from gallery_photos
               where madrasa_id = m.id),
    'limit', v_limit, 'offset', v_offset,
    'gallery', coalesce((
      select jsonb_agg(jsonb_build_object(
               'photo_data', coalesce(photo_data, ''),
               'caption', caption)
                       order by sort_order, created_at)
        from (select * from gallery_photos
               where madrasa_id = m.id
               order by sort_order, created_at
               limit v_limit offset v_offset) g),
      '[]'::jsonb));
end $$;
revoke execute on function
  public.public_gallery_photos(text, int, int) from public;
grant execute on function
  public.public_gallery_photos(text, int, int)
  to anon, authenticated;

-- ---------- Lazy: id ধরে ছবি (JS contract) ----------
-- public_site_photos(p_slug, p_kind, p_ids uuid[]) ->
-- [{id, photo_data}, ...] (jsonb array; JS সরাসরি array
-- হিসেবে পড়ে)। p_kind: 'teachers' / 'gallery'।
-- public_site-এর teachers/gallery আইটেমের id + has_photo
-- দেখে ছবি পর্দায় এলে JS এই RPC ডাকে।
-- বন্ধ/payment_pending/ওয়েবসাইট বন্ধ/module বন্ধ/ভুল kind
-- হলে খালি array। শুধু ওই slug-এর প্রতিষ্ঠানের id-ই
-- ফিরবে (অন্য প্রতিষ্ঠানের id দিলেও নয়); শিক্ষক শুধু
-- is_active। একবারে সর্বোচ্চ ৬০টি id।
create or replace function public.public_site_photos(
  p_slug text, p_kind text, p_ids uuid[])
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  m madrasas;
  v_ids uuid[];
begin
  if p_kind not in ('teachers', 'gallery') then
    return '[]'::jsonb;
  end if;
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null
     or not m.is_active
     or coalesce(m.activation_status, 'live')
        = 'payment_pending'
     or not coalesce(m.website_enabled, true)
     or not module_enabled(m.id, p_kind) then
    return '[]'::jsonb;
  end if;
  select coalesce(array_agg(x), '{}'::uuid[]) into v_ids
    from (select distinct unnest(coalesce(p_ids, '{}'::uuid[])) as x
           limit 60) s
   where x is not null;
  if coalesce(array_length(v_ids, 1), 0) = 0 then
    return '[]'::jsonb;
  end if;
  if p_kind = 'teachers' then
    return coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id,
               'photo_data', coalesce(photo_data, '')))
        from teachers
       where madrasa_id = m.id and is_active
         and id = any(v_ids)
         and coalesce(photo_data, '') <> ''),
      '[]'::jsonb);
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', id,
             'photo_data', coalesce(photo_data, '')))
      from gallery_photos
     where madrasa_id = m.id
       and id = any(v_ids)
       and coalesce(photo_data, '') <> ''),
    '[]'::jsonb);
end $$;
revoke execute on function
  public.public_site_photos(text, text, uuid[]) from public;
grant execute on function
  public.public_site_photos(text, text, uuid[])
  to anon, authenticated;

-- ---------- সহকারী: payment_pending/trial শেষে বন্ধ ----------
-- আগের assistant_context হুবহু, শুধু gate যোগ (তথ্য নয়,
-- বন্ধ অবস্থা ফেরত; Gemini খরচও হবে না কারণ API এই
-- উত্তর দেখেই থামবে)।
create or replace function assistant_context(p_slug text) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  m madrasas;
  s institution_settings;
  v_block text;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false,
                              'name', m.name, 'slug', m.slug,
                              'institution_type', m.institution_type,
                              'activation_status',
                                coalesce(m.activation_status, 'live'),
                              'payment_pending',
                                coalesce(m.activation_status, 'live')
                                  = 'payment_pending');
  end if;
  v_block := institution_block_code(m);
  if v_block is not null then
    return jsonb_build_object(
      'found', true, 'active', false,
      'name', m.name, 'slug', m.slug,
      'institution_type', m.institution_type,
      'activation_status', coalesce(m.activation_status, 'live'),
      'payment_pending', v_block = 'payment_pending',
      'code', v_block,
      'message_bn', case when v_block = 'payment_pending'
        then 'এই প্রতিষ্ঠানের সহকারী এখনো চালু হয়নি।'
        else 'এই প্রতিষ্ঠানের সহকারী এখন বন্ধ আছে।' end);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'payment_pending', false,
    'slug', m.slug, 'institution_type', m.institution_type,
    'name', coalesce(nullif(trim(s.name), ''), m.name),
    'slogan', coalesce(s.slogan, ''),
    'address', coalesce(s.address, ''),
    'phone', coalesce(s.phone, ''),
    'email', coalesce(s.email, ''),
    'about', coalesce(s.about, ''),
    'departments', coalesce(s.departments, ''),
    'admission_info', coalesce(s.admission_info, ''),
    'principal_name', coalesce(s.principal_name, ''),
    'principal_designation', coalesce(s.principal_designation, ''),
    'principal_message', coalesce(s.principal_message, ''),
    'office_hours', coalesce(s.office_hours, ''),
    'classes', coalesce((select jsonb_agg(
        c.name || case when coalesce(c.section, '') <> ''
          then ' (' || c.section || ')' else '' end
        order by c.sort_order, c.created_at)
      from classes c where c.madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object(
          'name', t.name, 'designation', t.designation)
        order by t.sort_order, t.created_at)
      from teachers t where t.madrasa_id = m.id and t.is_active),
      '[]'::jsonb) else '[]'::jsonb end,
    'notices', case when module_enabled(m.id, 'notices') then coalesce((
      select jsonb_agg(jsonb_build_object(
          'title', n.title, 'body', n.body, 'date', n.notice_date)
        order by n.notice_date desc, n.created_at desc)
      from (select * from notices
             where madrasa_id = m.id and audience = 'public'
             order by notice_date desc, created_at desc limit 10) n),
      '[]'::jsonb) else '[]'::jsonb end,
    'fees', coalesce((select jsonb_agg(jsonb_build_object(
          'class', coalesce(c.name, ''), 'title', f.title,
          'amount', f.amount)
        order by c.sort_order, f.sort_order, f.title)
      from class_fees f
      left join classes c on c.id = f.class_id
      where f.madrasa_id = m.id), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(n.body order by n.created_at)
      from assistant_notes n where n.madrasa_id = m.id), '[]'::jsonb)
  );
end $$;
revoke execute on function assistant_context(text)
  from public, anon, authenticated;
grant execute on function assistant_context(text)
  to service_role;

-- আগের assistant_use হুবহু, শুধু gate যোগ: pending/trial
-- শেষ হলে quota না পুড়িয়েই ok=false (code সহ)।
create or replace function assistant_use(p_slug text, p_kind text)
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas;
  v_used int;
  v_limit int;
  v_block text;
begin
  if p_kind not in ('chat', 'voice', 'teach') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  v_block := institution_block_code(m);
  if v_block is not null then
    return jsonb_build_object(
      'ok', false, 'error', v_block, 'code', v_block,
      'payment_pending', v_block = 'payment_pending',
      'message_bn', case when v_block = 'payment_pending'
        then 'এই প্রতিষ্ঠানের সহকারী এখনো চালু হয়নি।'
        else 'এই প্রতিষ্ঠানের সহকারী এখন বন্ধ আছে।' end);
  end if;
  v_limit := case p_kind when 'chat' then 500
                         when 'voice' then 60
                         else 200 end;
  insert into assistant_usage (madrasa_id, usage_date, kind, used)
  values (m.id, current_date, p_kind, 1)
  on conflict (madrasa_id, usage_date, kind)
  do update set used = assistant_usage.used + 1
  returning used into v_used;
  if v_used > v_limit then
    return jsonb_build_object('ok', false, 'error', 'daily_limit',
                              'used', v_used, 'limit', v_limit);
  end if;
  return jsonb_build_object('ok', true, 'used', v_used,
                            'limit', v_limit);
end $$;
revoke execute on function assistant_use(text, text)
  from public, anon, authenticated;
grant execute on function assistant_use(text, text)
  to service_role;

-- ---------- পেমেন্ট মিললে: is_test হলে apply নয় ----------
-- আগের payment_apply_subscription (step59) হুবহু, শুধু
-- guard যোগ: অর্ডার বা বাঁধা SMS is_test হলে মেয়াদ/live/
-- website কিছুই বসবে না, subscription_applied_at-ও নয়
-- (test matched অবস্থাতেই থাকবে, আসল পেমেন্টে নতুন
-- অর্ডার লাগবে)।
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
         website_enabled = o.product in ('website', 'both')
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

-- ---------- অর্ডারের বার্তা: test হলে সফল/live দাবি নয় ----------
-- আগের payment_order_message (step59) হুবহু, শুধু test
-- matched/approved হলে আলাদা বার্তা যোগ।
create or replace function payment_order_message(p_order_id uuid)
returns text language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  m madrasas;
  v_sent int;
  v_until date;
  v_test boolean;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    return payment_status_message(null);
  end if;
  v_test := coalesce(o.is_test, false)
    or exists (select 1 from pathangon_payment_sms s
                where s.id = o.matched_sms_id
                  and coalesce(s.is_test, false));
  if v_test and o.status in ('matched', 'approved') then
    return 'টেস্ট লেনদেন মিলেছে। এটি আসল পেমেন্ট নয় — '
      || 'সাবস্ক্রিপশনের মেয়াদ বাড়েনি, প্রতিষ্ঠানও চালু হয়নি। '
      || 'আসল পেমেন্টের জন্য নতুন অর্ডার করে আসল TrxID দিন।';
  end if;
  if o.status in ('matched', 'approved')
     and o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
    v_until := coalesce(o.subscription_extended_until,
                        m.subscription_until);
    return 'পেমেন্ট সফল হয়েছে। আপনার প্রতিষ্ঠান চালু হয়ে গেছে।'
      || case when v_until is not null
              then ' সাবস্ক্রিপশনের মেয়াদ '
                   || translate(to_char(v_until, 'DD-MM-YYYY'),
                                '0123456789', '০১২৩৪৫৬৭৮৯')
                   || ' পর্যন্ত।'
              else '' end
      || case when coalesce(m.website_enabled, true)
              then ' ওয়েবসাইটও চালু আছে।'
              else ' ওয়েবসাইট বন্ধ আছে — শুধু অ্যাপ চালু।'
                   || ' ওয়েবসাইট চালু করতে চাইলে সাবস্ক্রিপশন'
                   || ' পেজের ওয়েবসাইট অংশ থেকে চালু করুন।' end;
  end if;
  if o.status <> 'amount_mismatch' then
    return payment_status_message(o.status);
  end if;
  -- পাঠানো পরিমাণ: বাঁধা SMS থেকে; না থাকলে TrxID + নম্বর মিলিয়ে
  select s.parsed_amount into v_sent
    from pathangon_payment_sms s
   where s.id = o.matched_sms_id;
  if v_sent is null and o.trx_id is not null then
    select s.parsed_amount into v_sent
      from pathangon_payment_sms s
     where s.is_official and s.parsed_trx_id = o.trx_id
       and s.parsed_sender_number = o.sender_number;
  end if;
  if v_sent is null then
    return 'পাঠানো টাকার পরিমাণ অর্ডারের পরিমাণের সঙ্গে মেলেনি। '
      || 'অর্ডারের পরিমাণ ৳' || o.amount || '। আমাদের সঙ্গে যোগাযোগ করুন।';
  end if;
  if v_sent < o.amount then
    return 'পাঠানো টাকার পরিমাণ মেলেনি। অর্ডারের পরিমাণ ৳' || o.amount
      || ', আপনি পাঠিয়েছেন ৳' || v_sent
      || ' — ৳' || (o.amount - v_sent) || ' কম পাঠানো হয়েছে। '
      || 'বাকি টাকা পাঠিয়ে নতুন TrxID জমা দিন, অথবা আমাদের সঙ্গে যোগাযোগ করুন।';
  elsif v_sent > o.amount then
    return 'পাঠানো টাকার পরিমাণ মেলেনি। অর্ডারের পরিমাণ ৳' || o.amount
      || ', আপনি পাঠিয়েছেন ৳' || v_sent
      || ' — ৳' || (v_sent - o.amount) || ' বেশি পাঠানো হয়েছে। '
      || 'আমাদের সঙ্গে যোগাযোগ করুন, আমরা চালু করে দেব।';
  else
    return payment_status_message(o.status);
  end if;
end $$;
revoke execute on function payment_order_message(uuid)
  from public, anon, authenticated;

-- ---------- সুপার অ্যাডমিন: পেমেন্ট সিদ্ধান্ত ----------
-- আগের super_payment_decide (step59) হুবহু, বদল:
--  * subscription apply হয়ে গেলে reject নয় (মেয়াদ
--    ফেরত/দ্বিতীয়বার match-এর পথ বন্ধ; ভুল হলে সুপার
--    subscription হাতে ঠিক করবেন, অর্ডার final থাকবে)।
--  * approved অর্ডার reject নয়, rejected অর্ডার approve
--    নয় (final সিদ্ধান্ত বদল নয়; নতুন অর্ডার লাগবে)।
--  * approve-এ SMS বাঁধলে অর্ডারের is_test-ও SMS থেকে
--    বসবে (test approve হলেও apply হবে না)।
create or replace function super_payment_decide(
  p_token uuid, p_order_id uuid, p_decision text,
  p_note text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  o pathangon_payment_orders;
  m madrasas;
  v_decision text := lower(trim(coalesce(p_decision, '')));
  v_status text;
begin
  a := require_admin(p_token, array['super_admin']);
  if v_decision not in ('approve', 'reject') then
    raise exception 'সিদ্ধান্ত ঠিক বেছে নিন (approve/reject)।';
  end if;
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;
  if v_decision = 'reject'
     and o.subscription_applied_at is not null then
    raise exception 'এই পেমেন্টে সাবস্ক্রিপশনের মেয়াদ ইতিমধ্যে যোগ হয়ে গেছে, তাই reject করা যাবে না। ভুল হয়ে থাকলে সাবস্ক্রিপশনের মেয়াদ হাতে ঠিক করুন।';
  end if;
  if v_decision = 'reject' and o.status = 'approved' then
    raise exception 'এই অর্ডার আগেই অনুমোদন করা হয়েছে, এখন reject করা যাবে না।';
  end if;
  if v_decision = 'reject' and o.status = 'rejected' then
    raise exception 'এই অর্ডার আগেই বাতিল করা হয়েছে।';
  end if;
  if v_decision = 'approve' and o.status = 'rejected' then
    raise exception 'বাতিল করা অর্ডার অনুমোদন করা যাবে না। নতুন অর্ডার করতে বলুন।';
  end if;

  v_status := case when v_decision = 'approve'
                   then 'approved' else 'rejected' end;

  if v_decision = 'reject' then
    if o.matched_sms_id is not null then
      update pathangon_payment_sms set matched_order_id = null
       where id = o.matched_sms_id and matched_order_id = o.id;
    end if;
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           decided_by = a.id, decided_at = now(),
           note = coalesce(nullif(trim(coalesce(p_note, '')), ''), note),
           updated_at = now()
     where id = o.id;
  else
    update pathangon_payment_orders
       set status = v_status,
           decided_by = a.id, decided_at = now(),
           note = coalesce(nullif(trim(coalesce(p_note, '')), ''), note),
           updated_at = now()
     where id = o.id;
    if o.trx_id is not null and o.matched_sms_id is null then
      update pathangon_payment_sms s
         set matched_order_id = o.id
       where s.is_official and s.parsed_trx_id = o.trx_id
         and s.matched_order_id is null;
      update pathangon_payment_orders x
         set matched_sms_id = s.id,
             is_test = coalesce(s.is_test, false)
        from pathangon_payment_sms s
       where x.id = o.id and s.is_official
         and s.parsed_trx_id = o.trx_id and s.matched_order_id = o.id;
    end if;
    -- renewal হলে মেয়াদ + live (আগে matched-এ হয়ে থাকলে
    -- আর নয়; test হলে কখনোই নয়)
    perform payment_apply_subscription(o.id);
  end if;

  perform payment_audit(a,
    case when v_decision = 'approve'
         then 'payment_approve' else 'payment_reject' end,
    jsonb_build_object(
      'order_id', o.id, 'order_code', o.order_code,
      'institution_name', o.institution_name, 'phone', o.phone,
      'package', o.package, 'billing', o.billing,
      'product', o.product, 'order_type', o.order_type,
      'institution_id', o.institution_id,
      'amount', o.amount, 'trx_id', o.trx_id,
      'sender_number', o.sender_number,
      'from_status', o.status, 'to_status', v_status,
      'matched_sms_id', o.matched_sms_id,
      'note', nullif(trim(coalesce(p_note, '')), '')));

  select * into o from pathangon_payment_orders where id = o.id;
  if o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
  end if;
  return jsonb_build_object(
    'ok', true, 'order_id', o.id, 'status', v_status,
    'is_test', coalesce(o.is_test, false),
    'activation_status', case when m.id is null then null
      else coalesce(m.activation_status, 'live') end,
    'payment_pending', m.id is not null
      and coalesce(m.activation_status, 'live')
          = 'payment_pending',
    'website_enabled', case when m.id is null then null
      else coalesce(m.website_enabled, true) end,
    'subscription_until', case when m.id is null then null
      else m.subscription_until end,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;
revoke execute on function
  super_payment_decide(uuid, uuid, text, text) from public;
grant execute on function
  super_payment_decide(uuid, uuid, text, text)
  to anon, authenticated;

-- ---------- registration: যাচাইয়ের আগে overwrite নয় ----------
-- আগের registration_request_code (step57) হুবহু, বদল:
-- অসমাপ্ত (code_pending) আবেদনে একই mobile+email দিয়ে
-- আবার request এলে PIN/নাম/তথ্য কিছুই বদলাবে না, শুধু
-- নতুন code যাবে (আগের আবেদনটাই চলবে, resumed=true)।
-- তথ্য/PIN বদলাতে হলে আবেদন শেষ/বাতিলের পর নতুন করে
-- করতে হবে। Code এখন registration_new_code (নিরাপদ)।
create or replace function public.registration_request_code(p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r institution_registrations;
  v_name text := trim(coalesce(p->>'institution_name', ''));
  v_type text := trim(coalesce(p->>'institution_type', ''));
  v_district text := trim(coalesce(p->>'district', ''));
  v_upazila text := trim(coalesce(p->>'upazila', ''));
  v_address text := trim(coalesce(p->>'address', ''));
  v_students int;
  v_head text := trim(coalesce(p->>'head_name', ''));
  v_mobile text := normalize_mobile(p->>'mobile');
  v_email text := lower(trim(coalesce(p->>'email', '')));
  v_template text := trim(coalesce(p->>'template', ''));
  v_pin text := normalize_pin(trim(coalesce(p->>'pin', '')));
  v_code text;
begin
  -- মোবাইল +880/880 আকারে এলেও 01 আকারে নেওয়া
  if v_mobile like '8801%' and length(v_mobile) = 13 then
    v_mobile := '0' || substr(v_mobile, 4);
  end if;
  begin
    v_students := nullif(regexp_replace(
      translate(coalesce(p->>'student_count', ''), '০১২৩৪৫৬৭৮৯', '0123456789'),
      '[^0-9]', '', 'g'), '')::int;
  exception when others then
    v_students := null;
  end;

  if v_name = '' or length(v_name) > 200 then
    return jsonb_build_object('ok', false, 'code', 'bad_name',
      'error', 'প্রতিষ্ঠানের নাম দিন।');
  end if;
  if v_type not in ('madrasa', 'school') then
    return jsonb_build_object('ok', false, 'code', 'bad_type',
      'error', 'প্রতিষ্ঠানের ধরন বেছে নিন।');
  end if;
  if v_district = '' or v_upazila = '' or v_address = ''
     or length(v_district) > 100 or length(v_upazila) > 100
     or length(v_address) > 300 then
    return jsonb_build_object('ok', false, 'code', 'bad_address',
      'error', 'জেলা, উপজেলা ও ঠিকানা দিন।');
  end if;
  if v_students is null or v_students < 1 or v_students > 100000 then
    return jsonb_build_object('ok', false, 'code', 'bad_students',
      'error', 'মোট ছাত্রসংখ্যা সংখ্যায় দিন।');
  end if;
  if v_head = '' or length(v_head) > 120 then
    return jsonb_build_object('ok', false, 'code', 'bad_head',
      'error', 'মোহতামিম / প্রধান শিক্ষকের নাম দিন।');
  end if;
  if v_mobile !~ '^01[3-9][0-9]{8}$' then
    return jsonb_build_object('ok', false, 'code', 'bad_mobile',
      'error', 'সঠিক ১১ সংখ্যার মোবাইল নম্বর দিন (01 দিয়ে শুরু)।');
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]{2,}$' or length(v_email) > 160 then
    return jsonb_build_object('ok', false, 'code', 'bad_email',
      'error', 'সঠিক Email ঠিকানা দিন।');
  end if;
  if v_template not in ('1', '2', '3', '4', '5') then
    return jsonb_build_object('ok', false, 'code', 'bad_template',
      'error', 'একটি Template বেছে নিন।');
  end if;
  if v_pin !~ '^[0-9]{4,12}$' then
    return jsonb_build_object('ok', false, 'code', 'bad_pin',
      'error', 'PIN কমপক্ষে ৪ সংখ্যার হতে হবে।');
  end if;

  -- এক দিনের বেশি পুরনো অসমাপ্ত আবেদন (code বসানো হয়নি)
  -- আটকে রাখবে না; মুছে নতুন করে শুরু করা যাবে।
  delete from institution_registrations
   where status = 'code_pending'
     and created_at < now() - interval '1 day'
     and (mobile = v_mobile or lower(email) = v_email);

  -- আগেই account আছে এমন মোবাইল/email-এ নতুন আবেদন নয়
  if exists (select 1 from admin_users
              where is_active
                and (mobile = v_mobile or username = v_mobile)) then
    return jsonb_build_object('ok', false, 'code', 'duplicate_mobile',
      'error', 'এই মোবাইল নম্বরে আগেই account আছে। Login করে দেখুন, অথবা কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
  end if;
  if exists (select 1 from admin_users
              where is_active and lower(coalesce(email, '')) = v_email) then
    return jsonb_build_object('ok', false, 'code', 'duplicate_email',
      'error', 'এই Email-এ আগেই account আছে। Login করে দেখুন, অথবা কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
  end if;

  select * into r from institution_registrations
   where status in ('code_pending', 'pending', 'approved')
     and (mobile = v_mobile or lower(email) = v_email)
   order by created_at desc limit 1 for update;

  if r.id is not null and r.status <> 'code_pending' then
    return jsonb_build_object('ok', false, 'code', 'duplicate',
      'error', 'এই মোবাইল বা Email দিয়ে আগেই registration করা হয়েছে। কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
  end if;

  if r.id is not null then
    -- অসমাপ্ত আবেদন: একই মোবাইল+email হলে শুধু code আবার;
    -- PIN/তথ্য বদল নয় (email যাচাইয়ের আগে অন্যের আবেদনে
    -- নিজের PIN বসানো যাবে না)। আলাদা হলে duplicate।
    if r.mobile <> v_mobile or lower(r.email) <> v_email then
      return jsonb_build_object('ok', false, 'code', 'duplicate',
        'error', 'এই মোবাইল বা Email দিয়ে একটি আবেদন চলমান আছে। আগের আবেদনের তথ্য দিয়ে আবার চেষ্টা করুন, অথবা কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
    end if;
    if r.code_send_count >= 3 then
      return jsonb_build_object('ok', false, 'code', 'send_limit',
        'error', 'কোড পাঠানোর সীমা শেষ। কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
    end if;
    if r.last_code_sent_at is not null
       and r.last_code_sent_at > now() - interval '1 minute' then
      return jsonb_build_object('ok', false, 'code', 'cooldown',
        'error', 'এক মিনিট পর আবার কোড পাঠান।',
        'registration_id', r.id, 'email', r.email,
        'resumed', true);
    end if;
    v_code := registration_new_code();
    update institution_registrations set
      code_hash = crypt(v_code, gen_salt('bf')),
      code_expires_at = now() + interval '10 minutes',
      code_attempts = 0, code_send_count = code_send_count + 1,
      last_code_sent_at = now(), updated_at = now()
     where id = r.id;
    return jsonb_build_object('ok', true, 'registration_id', r.id,
      'email', r.email, 'code', v_code, 'resumed', true);
  end if;

  v_code := registration_new_code();
  insert into institution_registrations (
    institution_name, institution_type, district, upazila, address,
    student_count, head_name, mobile, email, template_choice, pin_hash,
    status, code_hash, code_expires_at, code_send_count, last_code_sent_at)
  values (
    v_name, v_type, v_district, v_upazila, v_address,
    v_students, v_head, v_mobile, v_email, v_template,
    crypt(v_pin, gen_salt('bf')),
    'code_pending', crypt(v_code, gen_salt('bf')),
    now() + interval '10 minutes', 1, now())
  returning * into r;
  return jsonb_build_object('ok', true, 'registration_id', r.id,
    'email', v_email, 'code', v_code, 'resumed', false);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'duplicate',
    'error', 'এই মোবাইল বা Email দিয়ে আগেই registration করা হয়েছে। কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
end $$;
revoke execute on function public.registration_request_code(jsonb)
  from public, anon, authenticated;
grant execute on function public.registration_request_code(jsonb)
  to service_role;

-- আবার code পাঠানো: আগের registration_resend_code
-- হুবহু, শুধু নিরাপদ code।
create or replace function public.registration_resend_code(
  p_registration_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r institution_registrations;
  v_code text;
begin
  select * into r from institution_registrations
   where id = p_registration_id for update;
  if r.id is null or r.status <> 'code_pending' then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'আবেদনটি পাওয়া যাচ্ছে না। আবার form পূরণ করুন।');
  end if;
  if r.code_send_count >= 3 then
    return jsonb_build_object('ok', false, 'code', 'send_limit',
      'error', 'কোড পাঠানোর সীমা শেষ। কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
  end if;
  if r.last_code_sent_at is not null
     and r.last_code_sent_at > now() - interval '1 minute' then
    return jsonb_build_object('ok', false, 'code', 'cooldown',
      'error', 'এক মিনিট পর আবার কোড পাঠান।');
  end if;
  v_code := registration_new_code();
  update institution_registrations set
    code_hash = crypt(v_code, gen_salt('bf')),
    code_expires_at = now() + interval '10 minutes',
    code_attempts = 0, code_send_count = code_send_count + 1,
    last_code_sent_at = now(), updated_at = now()
   where id = r.id;
  return jsonb_build_object('ok', true, 'registration_id', r.id,
    'email', r.email, 'code', v_code);
end $$;
revoke execute on function public.registration_resend_code(uuid)
  from public, anon, authenticated;
grant execute on function public.registration_resend_code(uuid)
  to service_role;

notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select
  'step71' as step,
  pg_get_functiondef('public.public_site(text)'::regprocedure)
    like '%payment_pending%' as public_site_pending_gate,
  pg_get_functiondef('public.public_site(text)'::regprocedure)
    like '%public_settings_json%' as public_site_allowlist,
  pg_get_functiondef('public.public_site(text)'::regprocedure)
    like '%limit 50%' as public_site_files_limit,
  pg_get_functiondef('public.public_site(text)'::regprocedure)
    like '%has_photo%' as public_site_photo_lazy_shape,
  pg_get_functiondef('public.site_core(text)'::regprocedure)
    like '%public_settings_json%' as site_core_allowlist,
  pg_get_functiondef(
    'public.public_settings_json(public.institution_settings,boolean)'
    ::regprocedure)
    not like '%opening_balance%' as settings_no_balance,
  to_regprocedure('public.public_teacher_photos(text)')
    is not null as teacher_photos_fn,
  to_regprocedure('public.public_gallery_photos(text,int,int)')
    is not null as gallery_photos_fn,
  has_function_privilege('anon',
    'public.public_teacher_photos(text)', 'execute')
    as teacher_photos_anon_ok,
  has_function_privilege('anon',
    'public.public_gallery_photos(text,int,int)', 'execute')
    as gallery_photos_anon_ok,
  to_regprocedure('public.public_site_photos(text,text,uuid[])')
    is not null as site_photos_fn,
  has_function_privilege('anon',
    'public.public_site_photos(text,text,uuid[])', 'execute')
    as site_photos_anon_ok,
  pg_get_functiondef('public.public_site(text)'::regprocedure)
    like '%''id'', id%' as public_site_photo_ids,
  pg_get_functiondef(
    'public.public_site_photos(text,text,uuid[])'::regprocedure)
    like '%payment_pending%' as site_photos_pending_gate,
  pg_get_functiondef(
    'public.public_site_photos(text,text,uuid[])'::regprocedure)
    like '%module_enabled%' as site_photos_module_gate,
  pg_get_functiondef(
    'public.public_site_photos(text,text,uuid[])'::regprocedure)
    like '%limit 60%' as site_photos_limit_60,
  pg_get_functiondef(
    'public.public_site_photos(text,text,uuid[])'::regprocedure)
    like '%madrasa_id = m.id%' as site_photos_own_slug_only,
  pg_get_functiondef('public.assistant_context(text)'::regprocedure)
    like '%institution_block_code%' as assistant_context_gate,
  pg_get_functiondef('public.assistant_use(text,text)'::regprocedure)
    like '%institution_block_code%' as assistant_use_gate,
  not has_function_privilege('anon',
    'public.assistant_context(text)', 'execute')
    as assistant_context_anon_blocked,
  has_function_privilege('service_role',
    'public.assistant_use(text,text)', 'execute')
    as assistant_use_service_ok,
  (select count(*) from pg_trigger
    where tgname = 'trg_block_pending_write'
      and not tgisinternal) = 43 as write_block_triggers_43,
  exists (select 1 from pg_trigger
           where tgname = 'trg_block_pending_write'
             and tgrelid = 'public.institution_settings'::regclass
             and not tgisinternal) as write_block_settings,
  exists (select 1 from pg_trigger
           where tgname = 'trg_block_app_device_guardian'
             and not tgisinternal) as app_device_guardian_gate,
  not exists (select 1 from madrasas
               where activation_status = 'payment_pending'
                 and coalesce(website_enabled, true))
    as pending_website_off,
  pg_get_functiondef(
    'public.super_registration_approve(uuid,uuid)'::regprocedure)
    like '%allow_pending_write%' as approve_bypass,
  pg_get_functiondef('public.admin_set_website(uuid,boolean,text)'
    ::regprocedure)
    like '%payment_pending%' as set_website_pending_gate,
  pg_get_functiondef('public.payment_apply_subscription(uuid)'
    ::regprocedure)
    like '%is_test%' as apply_is_test_guard,
  pg_get_functiondef('public.payment_order_message(uuid)'
    ::regprocedure)
    like '%টেস্ট লেনদেন%' as message_test_no_live_claim,
  pg_get_functiondef(
    'public.super_payment_decide(uuid,uuid,text,text)'::regprocedure)
    like '%subscription_applied_at is not null%'
    as decide_applied_reject_block,
  pg_get_functiondef('public.session_admin(uuid)'::regprocedure)
    like '%institution_block_code%' as session_admin_gate,
  pg_get_functiondef('public.require_guardian(uuid)'::regprocedure)
    like '%guardian_pin_change_required%'
    as guardian_must_change_gate,
  pg_get_functiondef('public.guardian_change_pin(uuid,text,text)'
    ::regprocedure)
    like '%institution_block_code%' as guardian_change_pin_gate,
  pg_get_functiondef('public.jamaat_group_identity(uuid)'
    ::regprocedure)
    like '%require_guardian%' as group_guardian_gate,
  pg_get_functiondef('public.registration_request_code(jsonb)'
    ::regprocedure)
    like '%registration_new_code%' as registration_secure_code,
  pg_get_functiondef('public.registration_request_code(jsonb)'
    ::regprocedure)
    not like '%random()%' as registration_no_random,
  pg_get_functiondef('public.registration_request_code(jsonb)'
    ::regprocedure)
    not like '%pin_hash = crypt%' as registration_no_pin_overwrite,
  pg_get_functiondef('public.registration_resend_code(uuid)'
    ::regprocedure)
    like '%registration_new_code%' as resend_secure_code,
  not has_function_privilege('anon',
    'public.registration_new_code()', 'execute')
    as new_code_anon_blocked,
  not has_function_privilege('anon',
    'public.institution_block_code(public.madrasas)', 'execute')
    as block_code_anon_blocked;
