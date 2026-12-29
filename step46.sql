-- ============================================================
-- step46: নিরাপত্তা ঠিক (২০২৬-১২-২৯ লাইন-অডিটের SQL অংশ)
-- idempotent: আবার চালালেও ক্ষতি নেই। ডিপ্লয় এই ফাইলে নয় —
-- চালানোর আগে সঙ্গের বদলগুলো মিলিয়ে নিতে হবে:
--  * দোকানের api/_institute.js: assistant_context/assistant_use
--    এখন শুধু service_role ডাকতে পারে; anon key দিয়ে ডাকলে
--    সহকারী বন্ধ হয়ে যাবে। INSTITUTE_SUPABASE_SERVICE_ROLE_KEY
--    দিয়ে ডাকতে হবে (super-2fa endpoint-এর মতোই)।
--  * পেমেন্ট পেজ চাইলে payment_submit_trx-এর ৪-আর্গুমেন্ট রূপে
--    মাধ্যম (bkash/nagad) পাঠাতে পারবে; পুরনো ৩-আর্গুমেন্ট ডাকও
--    চলবে, তখন মাধ্যম SMS-এর sender থেকেই যাচাই হবে।
--  * SMS এখন HM-এর সিদ্ধান্তে শুধু পাসওয়ার্ড রিসেট (+ ডিভাইস
--    টেস্ট): sms_enqueue/sms_enqueue_bulk বন্ধ, কিউতে পড়ে থাকা
--    অন্য SMS failed হবে। আবার চালু করতে হলে এই ফাংশন দুটো
--    ফিরিয়ে আনতে হবে।
-- যা ঠিক হলো:
--  ১) helper ফাংশন anon/public/authenticated থেকে revoke
--     (session_admin/require_admin/guardian_student/exam_* ইত্যাদি
--     দিয়ে PIN hash ও অপ্রকাশিত ফলাফল ফাঁস বন্ধ)।
--  ২) assistant_notes/assistant_usage/user_module_permissions/
--     event_fees/event_fee_claims (+ hajira টেবিল ও 2FA challenge)
--     RLS + revoke।
--  ৩) QR হাজিরায় প্রতিষ্ঠান মেলানো।
--  ৪) পেমেন্ট: received পতাকা + মাধ্যম + সময়ের জানালা ছাড়া
--     matched নয় (send-money/পুরনো SMS দিয়ে সাবস্ক্রিপশন নয়)।
--  ৫) backup/restore: মডিউল বদলানো যাবে না, qr_token ব্যাকআপে
--     নয়, diary/complaints/event/teacher_classes/assistant_notes
--     নীরবে মুছবে না (ব্যাকআপে আসবে; পুরনো ব্যাকআপে না থাকলে
--     বর্তমানগুলোই নতুন আইডিতে মিলিয়ে থেকে যাবে)।
--  ৬) 2FA: নতুন challenge এলে পুরনো বাতিল, ঘণ্টায় সীমা,
--     resend-এ attempts reset নয়, কোড gen_random_bytes দিয়ে।
--     পাসওয়ার্ড রিসেট কোডও একইভাবে।
--  ৭) পুরনো overload drop।
--  ৮) duty-null: p_roles null মানে মুহতামিম+শিক্ষক বা দায়িত্বধারী;
--     হিসাবরক্ষক দায়িত্ব ছাড়া হাজিরা/ফলাফল তালিকা পাবেন না।
--  ৯) SMS quota: রিসেট SMS প্রতিষ্ঠানপ্রতি দিনে ৫০, নম্বরপ্রতি
--     দিনে ৯, সারা সিস্টেমে দিনে ৩০০।
-- ১০) cross-tenant: ছাত্র/ভর্তিতে অন্য প্রতিষ্ঠানের class_id নয়;
--     শিক্ষক অন্য জামাতের রুটিন বদলাতে/মুছতে পারবেন না, অন্যের
--     নোটিশ বদলাতে/মুছতে পারবেন না, সবার নোটিশ দায়িত্ব ছাড়া নয়।
-- ============================================================

-- ---------- ১) helper revoke + assistant service_role-only ----------
-- ভেতরের ডাক security-definer ফাংশন থেকে হয় (মালিকের অধিকারে),
-- তাই RPC ভাঙবে না; সরাসরি anon ডাকই বন্ধ।
revoke execute on function normalize_mobile(text) from public, anon, authenticated;
revoke execute on function normalize_pin(text) from public, anon, authenticated;
revoke execute on function session_admin(uuid) from public, anon, authenticated;
revoke execute on function require_admin(uuid, text[]) from public, anon, authenticated;
revoke execute on function madrasa_by_slug(text) from public, anon, authenticated;
revoke execute on function require_module(uuid, text) from public, anon, authenticated;
revoke execute on function require_guardian(uuid) from public, anon, authenticated;
revoke execute on function guardian_student(uuid, uuid) from public, anon, authenticated;
revoke execute on function student_fee_total(students) from public, anon, authenticated;
revoke execute on function student_fee_paid(uuid) from public, anon, authenticated;
revoke execute on function grade_of(numeric) from public, anon, authenticated;
revoke execute on function exam_result_rows(exams) from public, anon, authenticated;
revoke execute on function exam_json(exams) from public, anon, authenticated;
revoke execute on function marksheet_json(exams, students) from public, anon, authenticated;
revoke execute on function module_enabled(uuid, text) from public, anon, authenticated;
revoke execute on function all_module_keys() from public, anon, authenticated;
revoke execute on function valid_site_template(text, text) from public, anon, authenticated;
revoke execute on function super_audit(admin_users, text, jsonb) from public, anon, authenticated;
revoke execute on function mask_email(text) from public, anon, authenticated;
revoke execute on function mask_mobile(text) from public, anon, authenticated;
revoke execute on function hajira_voice_on_madrasa() from public, anon, authenticated;
revoke execute on function require_user_module(uuid, text, text[]) from public, anon, authenticated;
revoke execute on function has_duty(admin_users, text) from public, anon, authenticated;
revoke execute on function user_duties_json(uuid) from public, anon, authenticated;
revoke execute on function duty_catalog() from public, anon, authenticated;
revoke execute on function diary_teacher_class(admin_users, uuid) from public, anon, authenticated;
revoke execute on function diary_visible_to_student(diary_entries, students) from public, anon, authenticated;
revoke execute on function require_teacher_class(admin_users, uuid) from public, anon, authenticated;
revoke execute on function require_teacher_subject(admin_users, uuid, text) from public, anon, authenticated;
revoke execute on function teacher_can_enter_subject(admin_users, uuid, text) from public, anon, authenticated;
revoke execute on function subject_key(text) from public, anon, authenticated;
revoke execute on function institution_modules_json(uuid) from public, anon, authenticated;
revoke execute on function institution_trial_expired(madrasas) from public, anon, authenticated;
revoke execute on function login_lock_retry_after(text) from public, anon, authenticated;
revoke execute on function login_record_failure(text) from public, anon, authenticated;
revoke execute on function login_clear_failures(text) from public, anon, authenticated;
revoke execute on function login_locked_json(int) from public, anon, authenticated;
revoke execute on function payment_normalize_number(text) from public, anon, authenticated;
revoke execute on function payment_package_amount(text, text) from public, anon, authenticated;
revoke execute on function payment_status_message(text) from public, anon, authenticated;
revoke execute on function payment_order_message(uuid) from public, anon, authenticated;
revoke execute on function payment_try_match(uuid) from public, anon, authenticated;
revoke execute on function payment_audit(admin_users, text, jsonb) from public, anon, authenticated;
revoke execute on function payment_apply_subscription(uuid) from public, anon, authenticated;
revoke execute on function payment_insert_order(uuid, text, text, text, text, text, text, text, text) from public, anon, authenticated;
revoke execute on function institution_public_code_assign() from public, anon, authenticated;
revoke execute on function sms_device_by_secret(text) from public, anon, authenticated;
revoke execute on function app_password_reset_choices_json(uuid) from public, anon, authenticated;
revoke execute on function hajira_call_text(text, text, text, text) from public, anon, authenticated;
revoke execute on function hajira_voice_ensure(uuid) from public, anon, authenticated;
revoke execute on function super_2fa_begin(uuid) from public, anon, authenticated;

-- সহকারীর তথ্য/খরচ: slug জানলেই নোট পড়া ও quota শেষ করা যেত।
-- এখন শুধু দোকানের সার্ভার (service_role) ডাকতে পারবে।
revoke execute on function assistant_context(text) from public, anon, authenticated;
revoke execute on function assistant_use(text, text) from public, anon, authenticated;
grant execute on function assistant_context(text) to service_role;
grant execute on function assistant_use(text, text) to service_role;

-- ---------- ২) টেবিল RLS + revoke ----------
do $$
declare t text;
begin
  foreach t in array array['assistant_notes','assistant_usage',
    'user_module_permissions','event_fees','event_fee_claims',
    'hajira_call_settings','hajira_voice_files','super_2fa_challenges']
  loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from public, anon, authenticated', t);
  end loop;
end $$;

-- ---------- ৭) পুরনো overload ----------
-- live-এ কোনো ধাপ বাদ গিয়ে থাকলে পুরনো রূপ বেঁচে থাকতে পারে;
-- নতুন রূপের default থাকায় ৩-আর্গুমেন্ট ডাক নতুনটাতেই যাবে।
drop function if exists admin_event_fee_collect(uuid, uuid, text);
drop function if exists admin_decide_application(uuid, uuid, boolean);
drop function if exists admin_decide_application(uuid, uuid, boolean, text);
drop function if exists admin_list_students(uuid, text);
drop function if exists payment_submit_trx(uuid, text);
drop function if exists payment_create_order(text, text, text, text, text);


-- ---------- ৮) duty-null ----------
create or replace function require_user_module(
  p_token uuid, p_key text, p_roles text[] default null)
returns admin_users language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  -- step46 duty-null: p_roles null মানে "সবাই" নয় — মুহতামিম ও
  -- শিক্ষক (আগের list আচরণ), নয়তো ওই দায়িত্ব দেওয়া থাকতে হবে।
  -- হিসাবরক্ষক/সুপার দায়িত্ব ছাড়া এই তালিকাগুলো পাবেন না।
  if a.role <> 'muhtamim'
     and not (a.role = any(coalesce(p_roles, array['teacher'])))
     and not has_duty(a, p_key) then
    raise exception 'এই দায়িত্ব আপনার দেওয়া হয়নি।';
  end if;
  if p_key <> 'students' then
    perform require_module(a.madrasa_id, p_key);
  end if;
  return a;
end $$;


-- ---------- ৩) QR প্রতিষ্ঠান মেলানো ----------
create or replace function admin_qr_attendance(
  p_token uuid, p_code text, p_date date default null)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  a admin_users; st students; v_token uuid; v_date date;
  v_old text; v_class_name text;
begin
  a := require_user_module(p_token, 'attendance',
         array['muhtamim','teacher']);
  v_date := coalesce(p_date, (now() at time zone 'Asia/Dhaka')::date);
  if v_date > (now() at time zone 'Asia/Dhaka')::date then
    raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।';
  end if;
  begin
    v_token := replace(trim(coalesce(p_code,'')), 'PAQR:', '')::uuid;
  exception when others then
    raise exception 'QR কোড ঠিক নয়। আবার স্ক্যান করুন।';
  end;
  select * into st from students
   where qr_token = v_token and madrasa_id = a.madrasa_id
     and madrasa_id = a.madrasa_id  -- step46: অন্য প্রতিষ্ঠানের QR নয়
     and is_active;
  if st.id is null then
    raise exception 'এই QR-এর ছাত্র পাওয়া যায়নি।';
  end if;
  if a.role = 'teacher' and not exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id
          and tc.madrasa_id = a.madrasa_id) then
    raise exception 'এই ছাত্র আপনার জামাতের নয়।';
  end if;
  select status into v_old from attendance
   where student_id = st.id and att_date = v_date;
  insert into attendance
    (madrasa_id, student_id, att_date, status, marked_by)
  values (a.madrasa_id, st.id, v_date, 'present', a.id)
  on conflict (student_id, att_date)
  do update set status = 'present', marked_by = excluded.marked_by;
  select coalesce(name,'') into v_class_name
    from classes where id = st.class_id;
  return jsonb_build_object(
    'ok', true,
    'student_id', st.id,
    'name', st.name,
    'student_code', st.student_code,
    'roll_no', coalesce(st.roll_no,''),
    'class_name', coalesce(v_class_name,''),
    'photo_data', st.photo_data,
    'date', v_date,
    'status', 'present',
    'already', coalesce(v_old = 'present', false),
    'previous_status', v_old);
end $$;

create or replace function admin_student_qr(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users; st students; v_class_name text;
begin
  a := require_user_module(p_token, 'attendance',
         array['muhtamim','teacher']);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id
     and is_active;
  if st.id is null then
    raise exception 'ছাত্র পাওয়া যায়নি।';
  end if;
  if a.role = 'teacher' and not exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id
          and tc.madrasa_id = a.madrasa_id) then
    raise exception 'এই ছাত্র আপনার জামাতের নয়।';
  end if;
  select coalesce(name,'') into v_class_name
    from classes where id = st.class_id and madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'student_id', st.id,
    'name', st.name,
    'student_code', st.student_code,
    'roll_no', coalesce(st.roll_no,''),
    'class_name', coalesce(v_class_name,''),
    'qr_text', 'PAQR:' || st.qr_token::text);
end $$;


-- ---------- ৬) নিরাপদ ৬-সংখ্যার কোড ----------
-- gen_random_bytes দিয়ে; ২০ বিটের মান ১০ লাখের নিচে এলেই নেওয়া
-- হয় (rejection sampling), তাই প্রতিটি কোড সমান সম্ভাবনার।
create or replace function secure_6digit_code() returns text
language plpgsql volatile security definer
set search_path = public, extensions as $$
declare v_bytes bytea; v_val int;
begin
  loop
    v_bytes := gen_random_bytes(3);
    v_val := (get_byte(v_bytes, 0) << 12)
           | (get_byte(v_bytes, 1) << 4)
           | (get_byte(v_bytes, 2) >> 4);
    exit when v_val < 1000000;
  end loop;
  return lpad(v_val::text, 6, '0');
end $$;
revoke execute on function secure_6digit_code() from public, anon, authenticated;


-- ---------- ৬) 2FA challenge বাতিল/সীমা ----------
create or replace function super_2fa_begin(p_admin uuid) returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_id uuid;
  v_recent int;
  v_attempts int;
begin
  select * into a from admin_users
   where id = p_admin and is_active;
  if a.id is null or not coalesce(a.two_factor_enabled, false)
     or coalesce(a.email, '') = '' then
    return null;
  end if;
  delete from super_2fa_challenges
   where admin_user_id = a.id and created_at < now() - interval '1 day';
  -- step46: মোট সীমা — ঘণ্টায় ৫টির বেশি login challenge নয়,
  -- আর সব challenge মিলিয়ে ভুল কোড ১৫ বার হলে ঘণ্টা অপেক্ষা।
  -- (PIN জানা থাকলেও সীমাহীন কোড-অনুমান চলবে না।)
  select count(*), coalesce(sum(attempts), 0)
    into v_recent, v_attempts
    from super_2fa_challenges
   where admin_user_id = a.id and purpose = 'login'
     and created_at > now() - interval '1 hour';
  if v_recent >= 5 or v_attempts >= 15 then
    return jsonb_build_object(
      'ok', false, 'code', 'too_many',
      'error', 'অনেকবার কোড চাওয়া হয়েছে। এক ঘণ্টা পর আবার লগইন করুন।');
  end if;
  -- step46: নতুন challenge এলে আগের অসমাপ্ত login challenge বাতিল
  update super_2fa_challenges set used_at = now(), code_hash = null
   where admin_user_id = a.id and purpose = 'login'
     and used_at is null;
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
  v_code := secure_6digit_code();
  update super_2fa_challenges
     set code_hash = crypt(v_code, gen_salt('bf')),
         code_expires_at = now() + interval '10 minutes',
         send_count = send_count + 1,  -- step46: resend-এ attempts reset নয়
         last_sent_at = now()
   where id = c.id;
  return jsonb_build_object('ok', true, 'email', v_email,
    'code', v_code, 'display_name', a.display_name,
    'role', a.role, 'purpose', c.purpose);
end $$;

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
    -- step46: ৫ম ভুলেই challenge বাতিল (পরের ডাক পর্যন্ত নয়)
    update super_2fa_challenges
       set attempts = attempts + 1,
           used_at = case when attempts + 1 >= 5 then now() else used_at end,
           code_hash = case when attempts + 1 >= 5 then null else code_hash end
     where id = c.id;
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


-- ---------- ৪) পেমেন্ট received/মাধ্যম/সময় ----------
alter table pathangon_payment_sms
  add column if not exists is_received boolean not null default false;
alter table pathangon_payment_sms
  add column if not exists method text
  check (method is null or method in ('bkash', 'nagad'));
alter table pathangon_payment_orders
  add column if not exists payment_method text
  check (payment_method is null
         or payment_method in ('bkash', 'nagad', 'rocket'));

-- পুরনো SMS পেছন থেকে চিহ্নিত: body-তে received/cash in থাকলেই
-- টাকা-পাওয়ার; মাধ্যম sender থেকে (অফিসিয়াল sender-ই শুধু)।
update pathangon_payment_sms
   set is_received = body ~* '(received|cash[[:space:]]*in)',
       method = case
         when lower(regexp_replace(sender, '[^a-zA-Z0-9]', '', 'g'))
              in ('bkash', '16247', '88016247') then 'bkash'
         when lower(regexp_replace(sender, '[^a-zA-Z0-9]', '', 'g'))
              in ('nagad', '16167', '88016167') then 'nagad'
       end
 where is_official;

create or replace function payment_try_match(p_order_id uuid)
returns text language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  s pathangon_payment_sms;
  v_status text;
begin
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null or o.trx_id is null then
    return o.status;
  end if;
  if o.status in ('matched', 'approved', 'rejected') then
    return o.status;
  end if;

  select * into s from pathangon_payment_sms
   where is_official and parsed_trx_id = o.trx_id
   for update;
  if s.id is null then
    v_status := 'submitted';
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           is_test = false, updated_at = now()
     where id = o.id;
    return v_status;
  end if;

  -- step46: টাকা-পাওয়ার SMS-ই শুধু মিলবে। send-money/payment
  -- SMS, মাধ্যম অজানা SMS, অর্ডারের অনেক আগের (৪৮ ঘণ্টার বেশি
  -- আগে পাওয়া) বা ৩০ দিনের পুরনো SMS দিয়ে matched হবে না;
  -- SMS বাঁধাও হবে না, অর্ডার submitted-ই থাকবে (সুপার অ্যাডমিন
  -- হাতে যাচাই করতে পারবেন)। মাধ্যম অর্ডারে বসানো থাকলে মিলতে হবে।
  if not s.is_received or s.method is null
     or (o.payment_method is not null and s.method <> o.payment_method)
     or s.received_at < o.created_at - interval '48 hours'
     or s.received_at < now() - interval '30 days'
     or s.received_at > now() + interval '10 minutes' then
    v_status := 'submitted';
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           is_test = false, updated_at = now()
     where id = o.id;
    return v_status;
  end if;

  -- এই SMS ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হলে আর মেলানো যাবে না
  if s.matched_order_id is not null and s.matched_order_id <> o.id then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;

  if o.sender_number is null or s.parsed_sender_number is null
     or s.parsed_sender_number <> o.sender_number then
    -- নম্বর মেলেনি: SMS বাঁধা হয় না, matched_sms_id-ও বসে না
    v_status := 'sender_mismatch';
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           is_test = false, updated_at = now()
     where id = o.id;
    return v_status;
  end if;

  if s.parsed_amount is not null and s.parsed_amount = o.amount then
    v_status := 'matched';
  else
    v_status := 'amount_mismatch';
  end if;
  update pathangon_payment_sms set matched_order_id = o.id where id = s.id;
  update pathangon_payment_orders
     set status = v_status, matched_sms_id = s.id,
         is_test = s.is_test, updated_at = now()
   where id = o.id;
  if v_status = 'matched' then
    perform payment_apply_subscription(o.id);
  end if;
  return v_status;
end $$;

revoke execute on function payment_try_match(uuid) from public, anon, authenticated;

create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text, p_method text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_trx text := upper(regexp_replace(coalesce(p_trx_id, ''),
                                     '[^A-Za-z0-9]', '', 'g'));
  v_sender text := payment_normalize_number(p_sender_number);
  v_method text := nullif(lower(trim(coalesce(p_method, ''))), '');
  v_status text;
begin
  if v_trx !~ '^[A-Z0-9]{6,20}$' then
    raise exception 'সঠিক TrxID দিন।';
  end if;
  if v_method is not null and v_method not in ('bkash', 'nagad') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন (বিকাশ/নগদ)।';
  end if;
  if v_sender is null then
    raise exception
      'যে নম্বর থেকে টাকা পাঠিয়েছেন সেই সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;

  -- একই নম্বর + একই TrxID আবার দিলে আগের অবস্থাই ফেরত
  -- (নতুন করে কিছু হয় না); নম্বর বদলে আবার জমা দেওয়া যায়
  if o.trx_id = v_trx and o.sender_number = v_sender
     and o.payment_method is not distinct from v_method
     and o.status in ('matched', 'approved',
                      'amount_mismatch', 'sender_mismatch') then
    return jsonb_build_object(
      'order_id', o.id, 'status', o.status, 'amount', o.amount,
      'sender_number', o.sender_number,
      'message_bn', payment_order_message(o.id));
  end if;
  if o.status in ('matched', 'approved') then
    raise exception 'এই অর্ডারের পেমেন্ট ইতিমধ্যে যাচাই হয়ে গেছে।';
  end if;
  if o.status = 'rejected' then
    raise exception 'এই অর্ডারটি বাতিল করা হয়েছে। নতুন অর্ডার করুন।';
  end if;

  -- একই TrxID অন্য অর্ডারে চলমান/মিলে যাওয়া/অনুমোদিত থাকলে নয়।
  -- sender_mismatch অর্ডার এই তালিকায় নেই: অন্যের TrxID ভুল নম্বরে
  -- বসানো অর্ডার আসল মালিকের জমা আটকাতে পারবে না।
  if exists (select 1 from pathangon_payment_orders
              where trx_id = v_trx and id <> o.id
                and status in ('submitted', 'matched',
                               'amount_mismatch', 'approved')) then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;
  -- অফিসিয়াল SMS-টা অন্য অর্ডারে বাঁধা থাকলেও নয়
  if exists (select 1 from pathangon_payment_sms
              where is_official and parsed_trx_id = v_trx
                and matched_order_id is not null
                and matched_order_id <> o.id) then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;

  -- আগের ভুল TrxID বদলে নতুনটা বসানো যায় (submitted/amount_mismatch
  -- অবস্থায়); আগের SMS-এর বাঁধন ছাড়িয়ে দেওয়া হয়
  if o.matched_sms_id is not null then
    update pathangon_payment_sms set matched_order_id = null
     where id = o.matched_sms_id and matched_order_id = o.id;
  end if;
  update pathangon_payment_orders
     set trx_id = v_trx, sender_number = v_sender,
         payment_method = v_method,
         status = 'submitted', matched_sms_id = null,
         updated_at = now()
   where id = o.id;

  v_status := payment_try_match(o.id);
  select subscription_extended_until into o.subscription_extended_until
    from pathangon_payment_orders where id = o.id;
  return jsonb_build_object(
    'order_id', o.id, 'status', v_status, 'amount', o.amount,
    'sender_number', v_sender,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;


-- পুরনো ৩-আর্গুমেন্ট ডাক: মাধ্যম দেওয়া হয়নি, SMS sender থেকেই
-- যাচাই হবে (payment_try_match-এ মাধ্যম বাধ্যতামূলকই আছে)।
create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text default null)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select payment_submit_trx(p_order_id, p_trx_id, p_sender_number, null::text)
$$;
revoke execute on function payment_submit_trx(uuid, text, text) from public;
revoke execute on function payment_submit_trx(uuid, text, text, text) from public;
grant execute on function payment_submit_trx(uuid, text, text) to anon, authenticated;
grant execute on function payment_submit_trx(uuid, text, text, text) to anon, authenticated;

create or replace function payment_ingest_sms(
  p_secret text, p_sender text, p_body text,
  p_received_at timestamptz default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_sender text := trim(coalesce(p_sender, ''));
  v_body text := coalesce(p_body, '');
  v_official boolean;
  v_amount_text text;
  v_amount numeric;
  v_parsed_amount int;
  v_trx text;
  v_sender_number text;
  v_sms_id uuid;
  o pathangon_payment_orders;
  v_status text;
  v_matched boolean := false;
  v_is_received boolean;
  v_method text;
begin
  -- ডিভাইস সিক্রেট যাচাই (hash মিলিয়ে; active ডিভাইসই শুধু)
  if coalesce(p_secret, '') = '' then
    raise exception 'ডিভাইস যাচাই ব্যর্থ।';
  end if;
  select * into d from pathangon_payment_devices
   where secret_hash = encode(digest(p_secret, 'sha256'), 'hex')
     and active;
  if d.id is null then
    raise exception 'ডিভাইস যাচাই ব্যর্থ।';
  end if;
  update pathangon_payment_devices set last_seen_at = now() where id = d.id;

  if v_sender = '' or trim(v_body) = '' or length(v_body) > 4000 then
    raise exception 'SMS ঠিকমতো পাওয়া যায়নি।';
  end if;

  -- অফিসিয়াল sender whitelist; ব্যক্তিগত নম্বর অফিসিয়াল নয়
  v_official := lower(regexp_replace(v_sender, '[^a-zA-Z0-9]', '', 'g'))
                in ('bkash', '16247', '88016247',
                    'nagad', '16167', '88016167');
  -- step46: মাধ্যম sender থেকে; টাকা-পাওয়ার কিনা body থেকে
  v_method := case
    when lower(regexp_replace(v_sender, '[^a-zA-Z0-9]', '', 'g'))
         in ('bkash', '16247', '88016247') then 'bkash'
    when lower(regexp_replace(v_sender, '[^a-zA-Z0-9]', '', 'g'))
         in ('nagad', '16167', '88016167') then 'nagad'
  end;
  v_is_received := v_body ~* '(received|cash[[:space:]]*in)';

  -- পরিমাণ parse (আগে নির্দিষ্ট ধাঁচ, শেষে প্রথম Tk পরিমাণ)
  v_amount_text := coalesce(
    substring(v_body from
      '(?i)received[[:space:]]+Tk\.?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)'),
    substring(v_body from
      '(?i)amount[[:space:]]*[:\-]?[[:space:]]*Tk\.?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)'),
    substring(v_body from
      '(?i)amount[[:space:]]*[:\-]?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)[[:space:]]*Tk'),
    substring(v_body from
      '(?i)Tk\.?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)'));
  if v_amount_text is not null then
    v_amount := replace(v_amount_text, ',', '')::numeric;
    -- পয়সাসহ পরিমাণ পুরো টাকায় না মিললে -1, যাতে ভুল করে matched না হয়
    v_parsed_amount := case when v_amount = trunc(v_amount)
                            then v_amount::int else -1 end;
  end if;

  -- TrxID / TxnID parse
  v_trx := upper(coalesce(
    substring(v_body from
      '(?i)TrxID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})'),
    substring(v_body from
      '(?i)TxnID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})'),
    substring(v_body from
      '(?i)Transaction[[:space:]]*ID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})'),
    substring(v_body from
      '(?i)Trx[[:space:]]*ID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})')));

  -- পাঠানো নম্বর parse
  v_sender_number := coalesce(
    substring(v_body from
      '(?i)from[[:space:]]*(\+?8801[0-9]{9}|01[0-9]{9})'),
    substring(v_body from
      '(?i)sender[[:space:]]*[:\-]?[[:space:]]*(\+?8801[0-9]{9}|01[0-9]{9})'),
    substring(v_body from '(01[0-9]{9})'));
  v_sender_number := payment_normalize_number(v_sender_number);

  -- SMS জমা; একই TrxID-র অফিসিয়াল SMS আবার এলে ডুপ্লিকেট,
  -- নতুন করে মেলানো হবে না
  insert into pathangon_payment_sms
    (sender, body, parsed_amount, parsed_trx_id, parsed_sender_number,
     is_official, is_received, method, received_at)
  values (v_sender, v_body, v_parsed_amount, v_trx, v_sender_number,
          v_official, v_is_received, v_method,
          coalesce(p_received_at, now()))
  on conflict (parsed_trx_id)
    where parsed_trx_id is not null and is_official
    do nothing
  returning id into v_sms_id;

  if v_sms_id is null then
    select id into v_sms_id from pathangon_payment_sms
     where is_official and parsed_trx_id = v_trx;
    return jsonb_build_object(
      'ok', true, 'duplicate', true, 'sms_id', v_sms_id,
      'is_official', v_official, 'parsed_amount', v_parsed_amount,
      'parsed_trx_id', v_trx, 'parsed_sender_number', v_sender_number,
      'matched', false, 'order_id', null, 'status', null,
      'message_bn', 'এই SMS আগেই জমা হয়েছে।');
  end if;

  -- শুধু অফিসিয়াল ও টাকা-পাওয়ার (received / cash in) SMS-ই মেলে;
  -- মালিকের নিজের পাঠানো টাকার (send money/payment) SMS দিয়ে
  -- যাতে কেউ পেমেন্ট দেখাতে না পারে
  if v_official and v_is_received and v_method is not null
     and v_trx is not null then
    select * into o from pathangon_payment_orders
     where trx_id = v_trx and status = 'submitted'
     order by created_at
     limit 1
     for update;
    if o.id is not null then
      v_status := payment_try_match(o.id);
      v_matched := v_status = 'matched';
    end if;
  end if;

  return jsonb_build_object(
    'ok', true, 'duplicate', false, 'sms_id', v_sms_id,
    'is_official', v_official, 'parsed_amount', v_parsed_amount,
    'parsed_trx_id', v_trx, 'parsed_sender_number', v_sender_number,
    'matched', v_matched,
    'order_id', o.id,
    'status', v_status,
    'message_bn', case
      when not v_official then 'অফিসিয়াল নম্বর থেকে আসেনি, মেলানো হয়নি।'
      when not v_is_received then 'টাকা পাওয়ার SMS নয়, মেলানো হয়নি।'
      when v_status is not null then payment_status_message(v_status)
      else 'SMS জমা হয়েছে।' end);
end $$;

create or replace function payment_create_test_transaction(
  p_secret text, p_sender_number text, p_amount int)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_number text := payment_normalize_number(p_sender_number);
  v_trx text;
  v_body text;
  v_sms_id uuid;
  o pathangon_payment_orders;
  v_status text;
  v_try int := 0;
begin
  if coalesce(p_secret, '') = '' then
    raise exception 'ডিভাইস যাচাই ব্যর্থ।';
  end if;
  select * into d from pathangon_payment_devices
   where secret_hash = encode(digest(p_secret, 'sha256'), 'hex')
     and active;
  if d.id is null then
    raise exception 'ডিভাইস যাচাই ব্যর্থ।';
  end if;
  update pathangon_payment_devices set last_seen_at = now() where id = d.id;

  if v_number is null then
    raise exception
      'যে নম্বর থেকে টাকা পাঠানো হবে সেই সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000 then
    raise exception 'সঠিক পরিমাণ দিন (টাকায়, ১ থেকে ১০,০০,০০০)।';
  end if;

  -- অনন্য TrxID: TEST + ৮টি অক্ষর/সংখ্যা (মোট ১২, আসল ধাঁচের মতো)
  loop
    v_try := v_try + 1;
    v_trx := 'TEST' || upper(substr(
      encode(gen_random_bytes(8), 'hex'), 1, 8));
    exit when not exists (select 1 from pathangon_payment_sms
                           where is_official and parsed_trx_id = v_trx)
          and not exists (select 1 from pathangon_payment_orders
                           where trx_id = v_trx);
    if v_try >= 20 then
      raise exception 'টেস্ট লেনদেন তৈরি করা যায়নি, আবার চেষ্টা করুন।';
    end if;
  end loop;

  v_body := '[TEST] You have received Tk '
    || to_char(p_amount, 'FM999,999,990') || '.00 from ' || v_number
    || '. Fee Tk 0.00. Balance Tk '
    || to_char(p_amount, 'FM999,999,990') || '.00. TrxID ' || v_trx
    || ' at ' || to_char(now() at time zone 'Asia/Dhaka',
                         'DD/MM/YYYY HH24:MI')
    || ' (PathAngon test transaction)';

  insert into pathangon_payment_sms
    (sender, body, parsed_amount, parsed_trx_id, parsed_sender_number,
     is_official, is_received, method, is_test, received_at)
  values ('bKash', v_body, p_amount, v_trx, v_number,
          true, true, 'bkash', true, now())
  returning id into v_sms_id;

  -- অর্ডার আগে জমা থাকলে এখনই মেলানোর চেষ্টা (আসল SMS-এর মতোই)
  select * into o from pathangon_payment_orders
   where trx_id = v_trx and status = 'submitted'
   order by created_at
   limit 1
   for update;
  if o.id is not null then
    v_status := payment_try_match(o.id);
  end if;

  return jsonb_build_object(
    'ok', true, 'is_test', true, 'sms_id', v_sms_id,
    'trx_id', v_trx, 'sender_number', v_number, 'amount', p_amount,
    'matched', coalesce(v_status = 'matched', false),
    'order_id', o.id, 'status', v_status,
    'message_bn',
      'টেস্ট লেনদেন তৈরি হয়েছে। পেমেন্ট পেজে এই নম্বর ও TrxID বসান; '
      || 'অর্ডারের পরিমাণ হুবহু মিললেই মিলবে।');
end $$;

-- ---------- ৫) backup/restore ----------
create or replace function admin_backup_data(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'reports');
  select * into m from madrasas where id = a.madrasa_id;
  return jsonb_build_object(
    'format', 'madrasa-backup',
    'version', 2,  -- step46
    'exported_at', now(),
    'madrasa', jsonb_build_object('slug', m.slug, 'name', m.name),
    'note', 'এই ব্যাকআপে PIN hash, QR কোড, session, মডিউল ও বিকাশের স্ক্রিনশট নেই। restore-এ মডিউল বদলায় না; অভিভাবকদের পিন আবার বসাতে হবে, QR কার্ড নতুন করে ছাপতে হবে।',
    'tables', jsonb_build_object(
      'institution_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from institution_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      -- step46: মডিউল ব্যাকআপে নয় — কেনা মডিউল restore দিয়ে
      -- চালু/বন্ধ করা যাবে না, ওটা সুপার অ্যাডমিনের হাতে।
      'sms_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from sms_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'classes', coalesce((select jsonb_agg(to_jsonb(x))
        from classes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'categories', coalesce((select jsonb_agg(to_jsonb(x))
        from categories x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'students', coalesce((select jsonb_agg(to_jsonb(x) - 'guardian_pin_hash' - 'qr_token')
        from students x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'admission_applications', coalesce((select jsonb_agg(to_jsonb(x))
        from admission_applications x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'attendance', coalesce((select jsonb_agg(to_jsonb(x))
        from attendance x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'class_fees', coalesce((select jsonb_agg(to_jsonb(x))
        from class_fees x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'fee_payments', coalesce((select jsonb_agg(to_jsonb(x))
        from fee_payments x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'donors', coalesce((select jsonb_agg(to_jsonb(x))
        from donors x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'donations', coalesce((select jsonb_agg(to_jsonb(x))
        from donations x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'ledger_entries', coalesce((select jsonb_agg(to_jsonb(x))
        from ledger_entries x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'files', coalesce((select jsonb_agg(to_jsonb(x))
        from files x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'notices', coalesce((select jsonb_agg(to_jsonb(x))
        from notices x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'gallery_photos', coalesce((select jsonb_agg(to_jsonb(x))
        from gallery_photos x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'teachers', coalesce((select jsonb_agg(to_jsonb(x))
        from teachers x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'salary_payments', coalesce((select jsonb_agg(to_jsonb(x))
        from salary_payments x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'exams', coalesce((select jsonb_agg(to_jsonb(x))
        from exams x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'exam_subjects', coalesce((select jsonb_agg(to_jsonb(x))
        from exam_subjects x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'marks', coalesce((select jsonb_agg(to_jsonb(x))
        from marks x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'routine_entries', coalesce((select jsonb_agg(to_jsonb(x))
        from routine_entries x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'leave_applications', coalesce((select jsonb_agg(to_jsonb(x))
        from leave_applications x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'library_books', coalesce((select jsonb_agg(to_jsonb(x))
        from library_books x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'book_loans', coalesce((select jsonb_agg(to_jsonb(x))
        from book_loans x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'bkash_submissions', coalesce((select jsonb_agg(to_jsonb(x) - 'screenshot_data')
        from bkash_submissions x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'sms_log', coalesce((select jsonb_agg(to_jsonb(x))
        from sms_log x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      -- step46: আগে এগুলো ব্যাকআপে ছিল না, restore-এ cascade-এ
      -- নীরবে মুছে যেত। এখন ব্যাকআপে আসে।
      'diary_entries', coalesce((select jsonb_agg(to_jsonb(x))
        from diary_entries x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'diary_comments', coalesce((select jsonb_agg(to_jsonb(x))
        from diary_comments x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'complaints', coalesce((select jsonb_agg(to_jsonb(x))
        from complaints x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'event_fees', coalesce((select jsonb_agg(to_jsonb(x))
        from event_fees x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'event_fee_claims', coalesce((select jsonb_agg(to_jsonb(x))
        from event_fee_claims x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'assistant_notes', coalesce((select jsonb_agg(to_jsonb(x))
        from assistant_notes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'teacher_classes', coalesce((select jsonb_agg(to_jsonb(x))
        from teacher_classes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb)
    ));
end $$;

create or replace function admin_restore_data(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; t text; row jsonb; fk text;
  v_old uuid; v_new uuid; v_counts jsonb := '{}'::jsonb; v_n int;
  v_rows jsonb; v_orig jsonb; v_template text; v_skip boolean;
  v_new_rows jsonb; v_old_text text;
  -- বাবা-টেবিল আগে (যাদের দিকে অন্য টেবিল তাকিয়ে থাকে)
  -- step46: event/diary/complaints/assistant_notes-ও restore হয়;
  -- teachers notices-এর আগে (audience_teacher_id মেলাতে)।
  v_tables text[] := array['classes','categories','students',
    'admission_applications','class_fees','event_fees','event_fee_claims',
    'fee_payments','donors','donations','ledger_entries','files','teachers',
    'notices','gallery_photos','salary_payments','exams','exam_subjects',
    'marks','routine_entries','leave_applications','library_books',
    'book_loans','bkash_submissions','attendance','sms_log',
    'diary_entries','diary_comments','complaints','assistant_notes'];
  -- পুরনো (version 1) ব্যাকআপে এই টেবিলগুলো নেই; তখন বর্তমান
  -- ডাটাই নতুন আইডিতে মিলিয়ে থেকে যাবে, নীরবে মুছবে না।
  v_preserve text[] := array['diary_entries','diary_comments',
    'complaints','event_fees','event_fee_claims','assistant_notes',
    'teacher_classes'];
  -- মোছার সময় উল্টো ক্রম (সন্তান-টেবিল আগে)
  v_delete text[] := array['diary_comments','complaints','diary_entries',
    'assistant_notes','event_fee_claims','event_fees','teacher_classes',
    'sms_log','attendance','bkash_submissions',
    'book_loans','library_books','leave_applications','routine_entries',
    'marks','exam_subjects','exams','salary_payments','teachers',
    'gallery_photos','notices','files','ledger_entries','donations','donors',
    'fee_payments','class_fees','admission_applications','students',
    'categories','classes'];
  v_fks text[] := array['class_id','category_id','student_id','donor_id',
    'exam_id','exam_subject_id','teacher_id','book_id','created_student_id',
    'diary_entry_id','event_fee_id','event_claim_id',
    'audience_teacher_id','audience_class_id','audience_student_id'];
  v_admin_refs text[] := array['decided_by','received_by','marked_by',
    'created_by','recorded_by','replied_by','entered_by'];
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'reports');
  if coalesce(p->>'format','') <> 'madrasa-backup'
     or coalesce((p->>'version')::int, 0) not in (1, 2)
     or jsonb_typeof(p->'tables') is distinct from 'object' then
    raise exception 'এই ফাইলটা এই সিস্টেমের ব্যাকআপ নয়।';
  end if;

  create temp table if not exists restore_id_map (
    old_id uuid primary key, new_id uuid not null) on commit drop;
  delete from restore_id_map;

  -- step46: পুরনো ব্যাকআপে না থাকা টেবিলের বর্তমান ডাটা তুলে রাখা
  create temp table if not exists restore_snapshot (
    tbl text primary key, rows jsonb not null) on commit drop;
  delete from restore_snapshot;
  foreach t in array v_preserve loop
    execute format(
      'insert into restore_snapshot select %L, coalesce('
      || '(select jsonb_agg(to_jsonb(x)) from %I x'
      || '  where x.madrasa_id = $1), ''[]''::jsonb)', t, t)
      using a.madrasa_id;
  end loop;
  -- সংরক্ষিত সারির student/class আইডি বর্তমান আইডি; ব্যাকআপের
  -- ছাত্র (student_code) ও জামাত (নাম+শাখা) মিলিয়ে ব্যাকআপের
  -- পুরনো আইডিতে বদলে দেওয়া হয়, যাতে নতুন আইডিতে মেলে।
  foreach t in array v_preserve loop
    select rows into v_rows from restore_snapshot where tbl = t;
    v_new_rows := '[]'::jsonb;
    for row in select value from jsonb_array_elements(v_rows) loop
      if nullif(row->>'student_id','') is not null then
        select x->>'id' into v_old_text
          from jsonb_array_elements(
                 coalesce(p->'tables'->'students','[]'::jsonb)) x
         where x->>'student_code' = (select student_code from students
                  where id = (row->>'student_id')::uuid
                    and madrasa_id = a.madrasa_id)
         limit 1;
        if v_old_text is not null then
          row := jsonb_set(row, array['student_id'], to_jsonb(v_old_text));
        end if;
      end if;
      if nullif(row->>'class_id','') is not null then
        select x->>'id' into v_old_text
          from jsonb_array_elements(
                 coalesce(p->'tables'->'classes','[]'::jsonb)) x
         where x->>'name' = (select name from classes
                  where id = (row->>'class_id')::uuid
                    and madrasa_id = a.madrasa_id)
           and coalesce(x->>'section','') = coalesce(
                 (select section from classes
                   where id = (row->>'class_id')::uuid
                     and madrasa_id = a.madrasa_id), '')
         limit 1;
        if v_old_text is not null then
          row := jsonb_set(row, array['class_id'], to_jsonb(v_old_text));
        end if;
      end if;
      v_new_rows := v_new_rows || row;
    end loop;
    update restore_snapshot set rows = v_new_rows where tbl = t;
  end loop;
  select site_template into v_template from institution_settings
   where madrasa_id = a.madrasa_id;

  -- নিজের মাদ্রাসার বর্তমান ডাটা মোছা (অন্য মাদ্রাসারটা ছোঁয়া হয় না)
  foreach t in array v_delete loop
    execute format('delete from %I where madrasa_id = $1', t)
      using a.madrasa_id;
  end loop;

  -- সেটিংস (থাকলে বদলে বসে)
  if jsonb_array_length(coalesce(p->'tables'->'institution_settings','[]'::jsonb)) > 0 then
    -- step46: টেমপ্লেট সুপার অ্যাডমিনের বাছাই, restore-এ বদলাবে না
    row := (p->'tables'->'institution_settings'->0)
           || jsonb_build_object('madrasa_id', a.madrasa_id)
           || case when v_template is not null
                   then jsonb_build_object('site_template', v_template)
                   else '{}'::jsonb end;
    delete from institution_settings where madrasa_id = a.madrasa_id;
    insert into institution_settings
      select * from jsonb_populate_record(null::institution_settings, row);
    update madrasas set name = coalesce(nullif(row->>'name',''), name)
     where id = a.madrasa_id;
  end if;
  if jsonb_array_length(coalesce(p->'tables'->'sms_settings','[]'::jsonb)) > 0 then
    row := (p->'tables'->'sms_settings'->0)
           || jsonb_build_object('madrasa_id', a.madrasa_id,
                                 'is_connected', false,
                                 'gateway_url', '', 'device_id', '');
    delete from sms_settings where madrasa_id = a.madrasa_id;
    insert into sms_settings
      select * from jsonb_populate_record(null::sms_settings, row);
  end if;
  -- step46: মডিউল restore-এ ছোঁয়া হয় না। বানানো ব্যাকআপে
  -- is_enabled বসিয়ে কেনা মডিউল চালু করা যাবে না; বর্তমান
  -- মডিউল অবস্থাই থাকবে (সুপার অ্যাডমিন বদলাবেন)।

  -- বাকি টেবিল: প্রতিটা সারির আইডি নতুন, সম্পর্কগুলো নতুন আইডিতে
  foreach t in array v_tables loop
    v_n := 0;
    v_rows := case
      when p->'tables' ? t then coalesce(p->'tables'->t, '[]'::jsonb)
      when t = any(v_preserve) then coalesce(
        (select rows from restore_snapshot where restore_snapshot.tbl = t),
        '[]'::jsonb)
      else '[]'::jsonb end;
    for row in select value from jsonb_array_elements(v_rows) loop
      v_orig := row;
      v_old := nullif(row->>'id','')::uuid;
      v_new := gen_random_uuid();
      if v_old is not null then
        insert into restore_id_map values (v_old, v_new)
        on conflict (old_id) do nothing;
        select new_id into v_new from restore_id_map where old_id = v_old;
      end if;
      row := row || jsonb_build_object('id', v_new,
                                       'madrasa_id', a.madrasa_id);
      foreach fk in array v_fks loop
        if row ? fk and nullif(row->>fk,'') is not null then
          row := jsonb_set(row, array[fk], coalesce(
            (select to_jsonb(new_id) from restore_id_map
              where old_id = (row->>fk)::uuid), 'null'::jsonb));
        end if;
      end loop;
      foreach fk in array v_admin_refs loop
        if row ? fk then
          row := jsonb_set(row, array[fk], 'null'::jsonb);
        end if;
      end loop;
      row := row - 'guardian_pin_hash' - 'pin_hash' - 'screenshot_data'
             - 'qr_token';
      if t = 'students' then
        -- step46: QR কোড ব্যাকআপ থেকে নয়, নতুন করে বসে
        row := row || jsonb_build_object('qr_token', gen_random_uuid());
      end if;
      if t = 'teachers' and nullif(row->>'admin_user_id','') is not null
         and not exists (select 1 from admin_users au
                          where au.id = (row->>'admin_user_id')::uuid
                            and au.madrasa_id = a.madrasa_id
                            and au.role = 'teacher') then
        -- বানানো ব্যাকআপে অন্যের/সুপারের অ্যাকাউন্টে শিক্ষক বাঁধা যাবে না
        row := jsonb_set(row, array['admin_user_id'], 'null'::jsonb);
      end if;
      -- সম্পর্ক মেলেনি এমন সারি বসালে অর্থ বদলে যাবে (ব্যক্তিগত
      -- ডায়েরি সবার হয়ে যাওয়া ইত্যাদি) — সেগুলো বাদ যাবে।
      v_skip := false;
      if t in ('diary_entries','diary_comments','complaints',
               'event_fee_claims','notices') then
        foreach fk in array v_fks loop
          if nullif(v_orig->>fk,'') is not null
             and nullif(row->>fk,'') is null then
            v_skip := true;
          end if;
        end loop;
      end if;
      if v_skip then continue; end if;
      execute format(
        'insert into %I select * from jsonb_populate_record(null::%I, $1)',
        t, t) using row;
      v_n := v_n + 1;
    end loop;
    v_counts := v_counts || jsonb_build_object(t, v_n);
  end loop;

  -- শিক্ষকের জামাত-দায়িত্ব: শুধু নিজের প্রতিষ্ঠানের শিক্ষক ও
  -- নতুন আইডিতে মেলা জামাতই বসবে।
  v_rows := case
    when p->'tables' ? 'teacher_classes'
      then coalesce(p->'tables'->'teacher_classes', '[]'::jsonb)
    else coalesce((select rows from restore_snapshot
                    where restore_snapshot.tbl = 'teacher_classes'),
                  '[]'::jsonb) end;
  insert into teacher_classes (admin_user_id, class_id, madrasa_id)
  select (x->>'admin_user_id')::uuid, mp.new_id, a.madrasa_id
    from jsonb_array_elements(v_rows) x
    join restore_id_map mp on mp.old_id = (x->>'class_id')::uuid
    join admin_users au on au.id = (x->>'admin_user_id')::uuid
                       and au.madrasa_id = a.madrasa_id
                       and au.role = 'teacher'
  on conflict do nothing;
  get diagnostics v_n = row_count;
  v_counts := v_counts || jsonb_build_object('teacher_classes', v_n);

  -- রসিদ নম্বরের ক্রম যেন পেছনে না যায়
  perform setval('fee_receipt_seq', greatest(
    (select last_value from fee_receipt_seq),
    coalesce((select max(substring(receipt_no from 3)::bigint)
                from fee_payments where receipt_no ~ '^R-[0-9]+$'), 0)));
  perform setval('donation_receipt_seq', greatest(
    (select last_value from donation_receipt_seq),
    coalesce((select max(substring(receipt_no from 3)::bigint)
                from donations where receipt_no ~ '^D-[0-9]+$'), 0)));

  return jsonb_build_object('restored', true, 'counts', v_counts);
end $$;


-- ---------- ৯) SMS: শুধু পাসওয়ার্ড রিসেট + quota ----------
-- HM-এর সিদ্ধান্ত (2026-12-28): SMS আপাতত শুধু forgot/password
-- reset-এর জন্য; অন্য SMS বন্ধ। কিউতে পড়ে থাকা অন্য SMS পাঠানো
-- হবে না।
update pathangon_sms_outbox
   set status = 'failed',
       error = 'SMS এখন শুধু পাসওয়ার্ড রিসেটের জন্য চালু আছে।'
 where status = 'queued'
   and purpose not in ('password_reset', 'test');


create or replace function sms_enqueue(
  p_token uuid, p_to text, p_body text,
  p_institution uuid default null, p_purpose text default 'general')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
begin
  -- step46: সাধারণ SMS বন্ধ (শুধু পাসওয়ার্ড রিসেট কোড যায়,
  -- সেটা password_reset_send নিজে কিউতে রাখে)।
  raise exception 'SMS এখন শুধু পাসওয়ার্ড রিসেটের জন্য চালু আছে। অন্য SMS পাঠানো বন্ধ আছে।';
end $$;

create or replace function sms_enqueue_bulk(
  p_token uuid, p_body text, p_class_id uuid default null,
  p_purpose text default 'guardian_notice')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
begin
  raise exception 'SMS এখন শুধু পাসওয়ার্ড রিসেটের জন্য চালু আছে। অভিভাবকদের SMS পাঠানো বন্ধ আছে।';
end $$;
revoke execute on function sms_enqueue(uuid, text, text, uuid, text) from public;
revoke execute on function sms_enqueue_bulk(uuid, text, uuid, text) from public;
grant execute on function sms_enqueue(uuid, text, text, uuid, text) to anon, authenticated;
grant execute on function sms_enqueue_bulk(uuid, text, uuid, text) to anon, authenticated;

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
             secure_6digit_code(),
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


-- ---------- ১০) cross-tenant ----------
-- ছাত্র কোড: একই প্রতিষ্ঠানে একসঙ্গে দুজন বানালে সংঘর্ষ নয়
create or replace function next_student_code(p_madrasa uuid)
returns text language plpgsql security definer
set search_path = public as $$
declare v_n bigint;
begin
  perform pg_advisory_xact_lock(
    hashtext('student_code:' || p_madrasa::text));
  select coalesce(max(substring(student_code from 2)::bigint), 0) + 1
    into v_n
    from students
   where madrasa_id = p_madrasa and student_code ~ '^S[0-9]+$';
  return 'S' || lpad(v_n::text, 4, '0');
end $$;
revoke execute on function next_student_code(uuid) from public, anon, authenticated;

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
  select * into ap from admission_applications
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending';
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

create or replace function admin_save_routine_entry(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_day int; v_period int;
        v_teacher uuid; v_teacher_name text;
begin
  a := require_user_module(p_token, 'routine', array['muhtamim','teacher']);
  if not exists (select 1 from classes
                  where id = nullif(p->>'class_id','')::uuid
                    and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  -- step46: শিক্ষক শুধু নিজের জামাতের রুটিন (দায়িত্ব থাকলে সব)
  if not has_duty(a, 'routine') then
    perform require_teacher_class(a, (p->>'class_id')::uuid);
  end if;
  v_day := nullif(p->>'day_of_week','')::int;
  if v_day is null or v_day < 0 or v_day > 6 then raise exception 'দিন বেছে নিন।'; end if;
  if coalesce(trim(p->>'subject'),'') = '' then raise exception 'বিষয়ের নাম দিন।'; end if;
  v_period := nullif(p->>'period_no','')::int;
  if v_period is not null and v_period < 1 then raise exception 'ক্লাসের ক্রম ঠিক দিন।'; end if;
  v_teacher := nullif(p->>'teacher_id','')::uuid;
  v_teacher_name := coalesce(trim(p->>'teacher_name'),'');
  if v_teacher is not null then
    select name into v_teacher_name from teachers
     where id = v_teacher and madrasa_id = a.madrasa_id;
    if v_teacher_name is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  end if;
  if nullif(p->>'id','') is null then
    if v_period is null then
      v_period := coalesce((select max(period_no)+1 from routine_entries
                             where madrasa_id = a.madrasa_id
                               and class_id = (p->>'class_id')::uuid
                               and day_of_week = v_day), 1);
    end if;
    insert into routine_entries (madrasa_id, class_id, day_of_week, period_no,
                                 subject, teacher_name, teacher_id, time_text, sort_order)
    values (a.madrasa_id, (p->>'class_id')::uuid, v_day, v_period,
            trim(p->>'subject'), v_teacher_name, v_teacher,
            coalesce(trim(p->>'time_text'),''), v_period)
    returning id into v_id;
  else
    if not has_duty(a, 'routine') then
      perform require_teacher_class(a,
        (select class_id from routine_entries
          where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id));
    end if;
    update routine_entries set
           class_id = (p->>'class_id')::uuid, day_of_week = v_day,
           period_no = coalesce(v_period, period_no),
           sort_order = coalesce(v_period, sort_order),
           subject = trim(p->>'subject'),
           teacher_name = v_teacher_name,
           teacher_id = v_teacher,
           time_text = coalesce(trim(p->>'time_text'),'')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'রুটিনের ক্লাস পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;


create or replace function admin_delete_routine_entry(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_class uuid;
begin
  a := require_user_module(p_token, 'routine', array['muhtamim','teacher']);
  select class_id into v_class from routine_entries
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_class is null then return; end if;
  if not has_duty(a, 'routine') then
    perform require_teacher_class(a, v_class);
  end if;
  delete from routine_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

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
    if a.role = 'teacher' then
      perform require_teacher_class(a, v_class);
    end if;
  elsif v_audience = 'student' then
    if v_student is null or not exists (
      select 1 from students
       where id = v_student and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ছাত্রের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' then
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

create or replace function admin_delete_notice(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_old notices;
begin
  a := require_user_module(p_token, 'notices', array['muhtamim','teacher']);
  select * into v_old from notices
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_old.id is null then return; end if;
  if a.role = 'teacher' and not has_duty(a, 'notices')
     and v_old.created_by is distinct from a.id then
    raise exception 'নোটিশ পাওয়া যায়নি।';
  end if;
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;


-- বদলানো RPC-গুলোর অনুমতি আগের মতোই (ভেতরে টোকেন যাচাই হয়)
grant execute on function admin_qr_attendance(uuid, text, date) to anon, authenticated;
grant execute on function admin_student_qr(uuid, uuid) to anon, authenticated;
grant execute on function admin_backup_data(uuid) to anon, authenticated;
grant execute on function admin_restore_data(uuid, jsonb) to anon, authenticated;
grant execute on function super_2fa_issue(uuid, text) to service_role;
revoke execute on function super_2fa_issue(uuid, text) from public, anon, authenticated;
grant execute on function super_2fa_verify(uuid, text) to anon, authenticated;
grant execute on function sms_claim(text, int) to anon, authenticated;
grant execute on function password_reset_send(uuid) to anon, authenticated;
grant execute on function app_password_reset_start(text) to anon, authenticated;
grant execute on function admin_save_student(uuid, jsonb) to anon, authenticated;
grant execute on function submit_admission(text, jsonb) to anon, authenticated;
grant execute on function admin_decide_application(uuid, uuid, boolean, text, numeric, numeric) to anon, authenticated;
grant execute on function admin_save_routine_entry(uuid, jsonb) to anon, authenticated;
grant execute on function admin_delete_routine_entry(uuid, uuid) to anon, authenticated;
grant execute on function admin_save_notice(uuid, jsonb) to anon, authenticated;
grant execute on function admin_delete_notice(uuid, uuid) to anon, authenticated;
grant execute on function payment_ingest_sms(text, text, text, timestamptz) to anon, authenticated;
grant execute on function payment_create_test_transaction(text, text, int) to anon, authenticated;

-- যাচাই
select 'step46' as step,
  not has_function_privilege('anon', 'public.session_admin(uuid)', 'execute') as helper_blocked,
  not has_function_privilege('anon', 'public.require_admin(uuid,text[])', 'execute') as require_admin_blocked,
  not has_function_privilege('anon', 'public.guardian_student(uuid,uuid)', 'execute') as guardian_student_blocked,
  not has_function_privilege('anon', 'public.exam_result_rows(exams)', 'execute') as exam_rows_blocked,
  not has_function_privilege('anon', 'public.super_audit(admin_users,text,jsonb)', 'execute') as super_audit_blocked,
  not has_function_privilege('anon', 'public.assistant_use(text,text)', 'execute') as assistant_use_anon_blocked,
  has_function_privilege('service_role', 'public.assistant_use(text,text)', 'execute') as assistant_use_service_ok,
  not has_function_privilege('anon', 'public.assistant_context(text)', 'execute') as assistant_context_anon_blocked,
  (select bool_and(relrowsecurity) from pg_class
    where relname in ('assistant_notes','assistant_usage',
      'user_module_permissions','event_fees','event_fee_claims')) as five_tables_rls,
  not has_table_privilege('anon', 'public.user_module_permissions', 'insert') as duty_table_blocked,
  not has_table_privilege('anon', 'public.event_fee_claims', 'update') as claims_table_blocked,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'pathangon_payment_sms'
             and column_name = 'is_received') as payment_received_col,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'pathangon_payment_sms'
             and column_name = 'method') as payment_method_col,
  to_regprocedure('public.payment_submit_trx(uuid,text,text,text)') is not null as submit_method_fn,
  to_regprocedure('public.admin_event_fee_collect(uuid,uuid,text)') is null as old_collect_gone,
  to_regprocedure('public.admin_decide_application(uuid,uuid,boolean)') is null as old_decide_gone,
  to_regprocedure('public.secure_6digit_code()') is not null as secure_code_fn;
