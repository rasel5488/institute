-- step57: প্রতিষ্ঠান registration — email code + আবেদন জমা (ধাপ ২)
-- Rasel-এর নিয়ম ২০২৬-১২-৩০: form submit হলে দেওয়া email-এ
-- code যাবে, code বসালে তবেই registration সম্পূর্ণ হবে, যাতে
-- ভুয়া registration না হয়। সফল হলে আবেদন কর্তৃপক্ষের কাছে
-- পৌঁছেছে বলে popup দেখাবে।
-- এই ধাপে শুধু আবেদন জমা (অবস্থা pending)। প্রতিষ্ঠান live,
-- super-admin approve, login — পরের ধাপে। Form-এ ফ্রি ট্রায়াল
-- বা website নাম নেই; website আমরাই দেব, trial পরে দেওয়া হবে।
-- Login মোবাইল নম্বর ও মোহতামিমের নাম দুটো দিয়েই হবে বলে
-- আবেদনে দুটোই সংরক্ষণ করা হয়।
-- নিরাপত্তা: PIN ও code দুটোই hash হয়ে থাকে, plain কোথাও নয়।
-- Code বানায়/যাচাই করে শুধু service_role RPC (দোকানের
-- api/registration.js); anon সরাসরি টেবিল/RPC ছুঁতে পারবে না।
-- Code: ৬ সংখ্যা, মেয়াদ ১০ মিনিট, ভুলের সীমা ৫, পাঠানোর
-- সীমা ৩, দুই পাঠানোর মাঝে ১ মিনিট (step44-এর একই নিয়ম)।
-- Idempotent: বারবার চালালেও একই ফল, জমা আবেদন মুছবে না।

create table if not exists public.institution_registrations (
  id uuid primary key default gen_random_uuid(),
  institution_name text not null,
  institution_type text not null
    check (institution_type in ('madrasa', 'school')),
  district text not null default '',
  upazila text not null default '',
  address text not null default '',
  student_count int not null check (student_count between 1 and 100000),
  head_name text not null,          -- মোহতামিম/প্রধান শিক্ষক; login-এও চলবে
  mobile text not null check (mobile ~ '^01[3-9][0-9]{8}$'),
  email text not null,
  template_choice text not null
    check (template_choice in ('1', '2', '3', '4', '5')),
  pin_hash text not null,
  status text not null default 'code_pending'
    check (status in ('code_pending', 'pending', 'approved', 'rejected')),
  code_hash text,
  code_expires_at timestamptz,
  code_attempts int not null default 0,
  code_send_count int not null default 0,
  last_code_sent_at timestamptz,
  email_verified_at timestamptz,
  submitted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.institution_registrations enable row level security;
revoke all on public.institution_registrations from anon, authenticated;
grant all on public.institution_registrations to service_role;

-- একই মোবাইল/email-এ চলমান বা জমা আবেদন একটাই; rejected হলে
-- আবার আবেদন করা যাবে।
create unique index if not exists institution_registrations_mobile_live
  on public.institution_registrations (mobile)
  where status in ('code_pending', 'pending', 'approved');
create unique index if not exists institution_registrations_email_live
  on public.institution_registrations (lower(email))
  where status in ('code_pending', 'pending', 'approved');
create index if not exists institution_registrations_status_idx
  on public.institution_registrations (status, created_at desc);

-- ---------- আবেদন + code চাওয়া ----------
-- p: form-এর সব field (pin plain আসে, এখানেই hash হয়)।
-- ফেরত code শুধু service_role API-র জন্য (email পাঠাতে);
-- browser-এ code কখনো যাবে না।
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
    -- অসমাপ্ত আবেদন: একই মোবাইল+email হলে তথ্য হালনাগাদ করে
    -- আবার code; আলাদা হলে duplicate (অন্যের আবেদন বদলানো নয়)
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
        'registration_id', r.id, 'email', r.email);
    end if;
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    update institution_registrations set
      institution_name = v_name, institution_type = v_type,
      district = v_district, upazila = v_upazila, address = v_address,
      student_count = v_students, head_name = v_head,
      template_choice = v_template,
      pin_hash = crypt(v_pin, gen_salt('bf')),
      code_hash = crypt(v_code, gen_salt('bf')),
      code_expires_at = now() + interval '10 minutes',
      code_attempts = 0, code_send_count = code_send_count + 1,
      last_code_sent_at = now(), updated_at = now()
     where id = r.id;
    return jsonb_build_object('ok', true, 'registration_id', r.id,
      'email', v_email, 'code', v_code);
  end if;

  v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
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
    'email', v_email, 'code', v_code);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'code', 'duplicate',
    'error', 'এই মোবাইল বা Email দিয়ে আগেই registration করা হয়েছে। কর্তৃপক্ষের সঙ্গে যোগাযোগ করুন।');
end $$;
revoke execute on function public.registration_request_code(jsonb)
  from public, anon, authenticated;
grant execute on function public.registration_request_code(jsonb)
  to service_role;

-- ---------- আবার code পাঠানো ----------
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
  v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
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

-- ---------- code যাচাই: মিললেই আবেদন pending ----------
create or replace function public.registration_verify_code(
  p_registration_id uuid, p_code text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  r institution_registrations;
  v_code text := normalize_pin(trim(coalesce(p_code, '')));
begin
  select * into r from institution_registrations
   where id = p_registration_id for update;
  if r.id is null then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'আবেদনটি পাওয়া যাচ্ছে না। আবার form পূরণ করুন।');
  end if;
  if r.status = 'pending' then
    return jsonb_build_object('ok', true, 'already_submitted', true,
      'registration_id', r.id, 'status', r.status);
  end if;
  if r.status <> 'code_pending' or r.code_hash is null then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'আবেদনটি পাওয়া যাচ্ছে না। আবার form পূরণ করুন।');
  end if;
  if r.code_expires_at < now() then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'কোডের মেয়াদ শেষ। আবার কোড পাঠান।');
  end if;
  if r.code_attempts >= 5 then
    return jsonb_build_object('ok', false, 'code', 'too_many',
      'error', 'অনেকবার ভুল কোড দেওয়া হয়েছে। আবার কোড পাঠান।');
  end if;
  if v_code !~ '^[0-9]{6}$' or r.code_hash <> crypt(v_code, r.code_hash) then
    update institution_registrations
       set code_attempts = code_attempts + 1, updated_at = now()
     where id = r.id;
    return jsonb_build_object('ok', false, 'code', 'wrong_code',
      'error', 'কোড ভুল হয়েছে। Email-এর কোডটি আবার দেখে বসান।',
      'attempts_left', greatest(0, 5 - (r.code_attempts + 1)));
  end if;
  update institution_registrations set
    status = 'pending', code_hash = null, code_expires_at = null,
    email_verified_at = now(), submitted_at = now(), updated_at = now()
   where id = r.id;
  return jsonb_build_object('ok', true, 'registration_id', r.id,
    'status', 'pending');
end $$;
revoke execute on function public.registration_verify_code(uuid, text)
  from public, anon, authenticated;
grant execute on function public.registration_verify_code(uuid, text)
  to service_role;

notify pgrst, 'reload schema';

-- ---------- যাচাই ----------
select
  'step57' as step,
  to_regclass('public.institution_registrations') is not null as table_ok,
  (select relrowsecurity from pg_class
    where oid = 'public.institution_registrations'::regclass) as rls_on,
  not has_table_privilege('anon',
    'public.institution_registrations', 'select') as anon_blocked,
  not has_table_privilege('authenticated',
    'public.institution_registrations', 'select') as auth_blocked,
  has_table_privilege('service_role',
    'public.institution_registrations', 'select') as service_ok,
  to_regprocedure('public.registration_request_code(jsonb)') is not null
    as request_fn,
  to_regprocedure('public.registration_resend_code(uuid)') is not null
    as resend_fn,
  to_regprocedure('public.registration_verify_code(uuid,text)') is not null
    as verify_fn,
  not has_function_privilege('anon',
    'public.registration_request_code(jsonb)', 'execute')
    as request_anon_blocked,
  not has_function_privilege('anon',
    'public.registration_verify_code(uuid,text)', 'execute')
    as verify_anon_blocked,
  has_function_privilege('service_role',
    'public.registration_request_code(jsonb)', 'execute')
    as request_service_ok,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'institution_registrations_mobile_live')
    as mobile_unique_idx,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'institution_registrations_email_live')
    as email_unique_idx;
