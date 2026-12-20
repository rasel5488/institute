-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — একবারের সেটআপ ফাইল
-- নতুন Supabase প্রজেক্টের SQL Editor-এ পুরো ফাইলটা চালালেই
-- সব টেবিল, ফাংশন, নিরাপত্তা (RLS) আর স্টোরেজ বাকেট তৈরি হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent যতটা সম্ভব)।
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- মূল টেবিল ----------
create table if not exists madrasas (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  name text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists madrasa_modules (
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  module_key text not null,
  is_enabled boolean not null default true,
  primary key (madrasa_id, module_key)
);

create table if not exists institution_settings (
  madrasa_id uuid primary key references madrasas(id) on delete cascade,
  name text not null default 'জামিয়া নূরুল হুদা মাদ্রাসা',
  slogan text default '',
  logo_data text,               -- ছোট লোগো (data URL) বা লিংক
  address text default '',
  phone text default '',
  email text default '',
  website text default '',
  about text default '',
  departments text default '',   -- প্রতি লাইনে একটি বিভাগ
  admission_info text default '',
  bkash_number text default '',
  id_card_template text not null default 'green-wave',
  updated_at timestamptz not null default now()
);

-- অ্যাডমিন ব্যবহারকারী (মুহতামিম/হিসাবরক্ষক/শিক্ষক) + সুপার অ্যাডমিন (madrasa_id null)
create table if not exists admin_users (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid references madrasas(id) on delete cascade,
  username text not null,
  display_name text not null default '',
  role text not null check (role in ('super_admin','muhtamim','accountant','teacher')),
  pin_hash text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (madrasa_id, username)
);
create unique index if not exists admin_users_super_username
  on admin_users (username) where madrasa_id is null;

create table if not exists sessions (
  token uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('admin','guardian')),
  admin_user_id uuid references admin_users(id) on delete cascade,
  madrasa_id uuid references madrasas(id) on delete cascade,
  guardian_mobile text,
  expires_at timestamptz not null default now() + interval '7 days',
  created_at timestamptz not null default now()
);

-- ক্লাস/জামাত ও ক্যাটাগরি: ক্লায়েন্ট নিজে বানায়, ক্রম ঠিক যেমন বানানো তেমনই থাকে
create table if not exists classes (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  name text not null,
  section text default '',
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists categories (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  kind text not null check (kind in ('income','expense','donation','file')),
  name text not null,
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists students (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_code text not null,               -- আইডি নং
  name text not null,
  father_name text default '',
  mother_name text default '',
  class_id uuid references classes(id) on delete set null,
  roll_no text default '',
  date_of_birth date,
  blood_group text default '',
  guardian_name text default '',
  guardian_mobile text not null,            -- অভিভাবক লগইনের নম্বর
  guardian_pin_hash text,                   -- অ্যাডমিন বসায়; না বসালে লগইন হবে না
  address text default '',
  photo_data text,                          -- সংকুচিত ছবি (data URL, ~৫০KB)
  card_expiry date,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (madrasa_id, student_code)
);
create index if not exists students_guardian_idx on students (madrasa_id, guardian_mobile);

create table if not exists admission_applications (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_name text not null,
  father_name text default '',
  mother_name text default '',
  class_id uuid references classes(id) on delete set null,
  class_name text default '',
  date_of_birth date,
  blood_group text default '',
  guardian_name text default '',
  guardian_mobile text not null,
  address text default '',
  photo_data text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by uuid references admin_users(id),
  decided_at timestamptz,
  created_student_id uuid references students(id),
  created_at timestamptz not null default now()
);

-- ---------- বাকি মডিউলের টেবিল (ধাপে ধাপে UI আসবে) ----------
create table if not exists attendance (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  att_date date not null,
  status text not null check (status in ('present','absent','leave')),
  marked_by uuid references admin_users(id),
  unique (student_id, att_date)
);

create table if not exists class_fees (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  class_id uuid references classes(id) on delete cascade,
  title text not null,
  amount numeric(12,2) not null default 0,
  sort_order int not null default 0
);

create table if not exists fee_payments (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  title text not null,
  amount numeric(12,2) not null,
  paid_on date not null default current_date,
  method text not null default 'cash' check (method in ('cash','bkash','bank')),
  receipt_no text default '',
  received_by uuid references admin_users(id),
  created_at timestamptz not null default now()
);

create table if not exists donors (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  name text not null,
  mobile text default '',
  address text default '',
  created_at timestamptz not null default now()
);

-- যাকাত/সদকা/লিল্লাহ আলাদা খাত — কখনো মেশানো হবে না
create table if not exists donations (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  donor_id uuid references donors(id) on delete set null,
  donor_name text default '',
  fund text not null check (fund in ('zakat','sadaqah','lillah','general')),
  amount numeric(12,2) not null,
  donated_on date not null default current_date,
  receipt_no text default '',
  created_at timestamptz not null default now()
);

create table if not exists ledger_entries (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  kind text not null check (kind in ('income','expense')),
  category_id uuid references categories(id) on delete set null,
  category_name text default '',
  title text not null,
  amount numeric(12,2) not null,
  entry_date date not null default current_date,
  note text default '',
  created_at timestamptz not null default now()
);

create table if not exists files (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  category_id uuid references categories(id) on delete set null,
  title text not null,
  file_url text not null,
  is_public boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists notices (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  title text not null,
  body text default '',
  is_public boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists gallery_photos (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  photo_data text not null,
  caption text default '',
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists teachers (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  name text not null,
  mobile text default '',
  designation text default '',
  monthly_salary numeric(12,2) not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists salary_payments (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  teacher_id uuid not null references teachers(id) on delete cascade,
  month text not null,               -- YYYY-MM
  amount numeric(12,2) not null,
  paid_on date not null default current_date,
  unique (teacher_id, month)
);

create table if not exists exams (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  name text not null,
  exam_year int not null,
  created_at timestamptz not null default now()
);

create table if not exists exam_subjects (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  exam_id uuid not null references exams(id) on delete cascade,
  class_id uuid references classes(id) on delete cascade,
  subject text not null,
  full_marks numeric(8,2) not null default 100,
  sort_order int not null default 0
);

create table if not exists marks (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  exam_subject_id uuid not null references exam_subjects(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  obtained numeric(8,2),
  unique (exam_subject_id, student_id)
);

create table if not exists routine_entries (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  class_id uuid not null references classes(id) on delete cascade,
  day_of_week int not null check (day_of_week between 0 and 6),
  period_no int not null,
  subject text not null,
  teacher_name text default '',
  time_text text default '',
  sort_order int not null default 0
);

create table if not exists leave_applications (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  from_date date not null,
  to_date date not null,
  reason text default '',
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by uuid references admin_users(id),
  created_at timestamptz not null default now()
);

create table if not exists library_books (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  title text not null,
  author text default '',
  total_copies int not null default 1,
  created_at timestamptz not null default now()
);

create table if not exists book_loans (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  book_id uuid not null references library_books(id) on delete cascade,
  student_id uuid references students(id) on delete set null,
  borrower_name text default '',
  issued_on date not null default current_date,
  returned_on date
);

create table if not exists bkash_submissions (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  amount numeric(12,2) not null,
  trx_id text not null,
  screenshot_data text,              -- অনুমোদন/বাতিল হলে মুছে ফেলা হয়
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by uuid references admin_users(id),
  created_at timestamptz not null default now()
);

-- গেট মেশিন SMS: কাঠামো তৈরি, সংযোগ পরে (মেশিন + গেটওয়ে লাগবে)
create table if not exists sms_settings (
  madrasa_id uuid primary key references madrasas(id) on delete cascade,
  is_connected boolean not null default false,
  device_name text default '',
  gateway_name text default '',
  send_on_entry boolean not null default true,
  send_on_exit boolean not null default true,
  entry_message text default 'আপনার সন্তান মাদ্রাসায় পৌঁছেছে।',
  exit_message text default 'আপনার সন্তান মাদ্রাসা থেকে বের হয়েছে।'
);

create table if not exists sms_log (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid references students(id) on delete set null,
  mobile text not null,
  message text not null,
  status text not null default 'queued',
  created_at timestamptz not null default now()
);

-- ---------- নিরাপত্তা: সরাসরি টেবিলে কারো প্রবেশ নেই ----------
-- সব কাজ হয় নিচের ফাংশন (RPC) দিয়ে; ফাংশন নিজে সেশন যাচাই করে।
do $$
declare t text;
begin
  foreach t in array array['madrasas','madrasa_modules','institution_settings','admin_users',
    'sessions','classes','categories','students','admission_applications','attendance',
    'class_fees','fee_payments','donors','donations','ledger_entries','files','notices',
    'gallery_photos','teachers','salary_payments','exams','exam_subjects','marks',
    'routine_entries','leave_applications','library_books','book_loans','bkash_submissions',
    'sms_settings','sms_log']
  loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon, authenticated', t);
  end loop;
end $$;

-- ---------- সাহায্যকারী ফাংশন ----------
create or replace function normalize_mobile(p text) returns text
language sql immutable as $$
  select regexp_replace(
           translate(coalesce(p,''), '০১২৩৪৫৬৭৮৯', '0123456789'),
           '[^0-9]', '', 'g')
$$;

-- পিন বাংলা বা ইংরেজি সংখ্যায় লিখলেও একই হবে
create or replace function normalize_pin(p text) returns text
language sql immutable as $$
  select translate(coalesce(p,''), '০১২৩৪৫৬৭৮৯', '0123456789')
$$;

create or replace function session_admin(p_token uuid)
returns admin_users language sql stable security definer set search_path = public as $$
  select a.* from sessions s join admin_users a on a.id = s.admin_user_id
  where s.token = p_token and s.kind = 'admin' and s.expires_at > now() and a.is_active
$$;

create or replace function require_admin(p_token uuid, p_roles text[] default null)
returns admin_users language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  if p_roles is not null and not (a.role = any(p_roles)) then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  return a;
end $$;

create or replace function madrasa_by_slug(p_slug text) returns madrasas
language sql stable security definer set search_path = public as $$
  select * from madrasas where slug = p_slug
$$;

-- ---------- পাবলিক ওয়েবসাইট ----------
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then return jsonb_build_object('found', true, 'active', false, 'name', m.name); end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'settings', to_jsonb(s) - 'madrasa_id',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('title', title, 'body', body, 'created_at', created_at)
                                           order by created_at desc)
                          from (select * from notices where madrasa_id = m.id and is_public
                                order by created_at desc limit 20) n), '[]'::jsonb),
    'files', coalesce((select jsonb_agg(jsonb_build_object('title', title, 'file_url', file_url)
                                         order by sort_order, created_at)
                        from files where madrasa_id = m.id and is_public), '[]'::jsonb),
    'gallery', coalesce((select jsonb_agg(jsonb_build_object('photo_data', photo_data, 'caption', caption)
                                           order by sort_order, created_at)
                          from gallery_photos where madrasa_id = m.id), '[]'::jsonb)
  );
end $$;

create or replace function submit_admission(p_slug text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m madrasas; v_id uuid;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'student_name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  if length(normalize_mobile(p->>'guardian_mobile')) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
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
      coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
      coalesce(p->>'class_name',''), nullif(p->>'date_of_birth','')::date,
      coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
      normalize_mobile(p->>'guardian_mobile'), coalesce(p->>'address',''),
      nullif(p->>'photo_data',''))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'duplicate', false);
end $$;

-- ---------- লগইন ----------
create or replace function login_admin(p_slug text, p_username text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m madrasas; a admin_users; v_token uuid;
begin
  if p_slug is null or p_slug = '' then
    select * into a from admin_users
     where madrasa_id is null and username = lower(trim(p_username)) and is_active;
  else
    m := madrasa_by_slug(p_slug);
    if m.id is null then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
    if not m.is_active then raise exception 'এই মাদ্রাসার সাইট এখন বন্ধ আছে।'; end if;
    select * into a from admin_users
     where madrasa_id = m.id and username = lower(trim(p_username)) and is_active;
  end if;
  if a.id is null or a.pin_hash <> crypt(normalize_pin(p_pin), a.pin_hash) then
    raise exception 'নাম বা পিন ভুল হয়েছে।';
  end if;
  insert into sessions (kind, admin_user_id, madrasa_id) values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('token', v_token, 'role', a.role,
                            'display_name', a.display_name, 'madrasa_id', a.madrasa_id);
end $$;

create or replace function login_guardian(p_slug text, p_mobile text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m madrasas; v_mobile text; v_token uuid; v_ok boolean;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
  v_mobile := normalize_mobile(p_mobile);
  if right(v_mobile, 11) <> v_mobile then v_mobile := right(v_mobile, 11); end if;
  select exists (
    select 1 from students
     where madrasa_id = m.id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = v_mobile
       and guardian_pin_hash is not null
       and guardian_pin_hash = crypt(normalize_pin(p_pin), guardian_pin_hash)
  ) into v_ok;
  if not v_ok then raise exception 'মোবাইল নম্বর বা পিন ভুল হয়েছে।'; end if;
  insert into sessions (kind, madrasa_id, guardian_mobile) values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('token', v_token);
end $$;

create or replace function logout(p_token uuid) returns void
language sql security definer set search_path = public as $$
  delete from sessions where token = p_token
$$;

create or replace function guardian_children(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  select * into s from sessions
   where token = p_token and kind = 'guardian' and expires_at > now();
  if s.token is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'father_name', st.father_name, 'blood_group', st.blood_group,
      'photo_data', st.photo_data,
      'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      order by st.created_at)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = s.madrasa_id and st.is_active
      and right(normalize_mobile(st.guardian_mobile), 11) = s.guardian_mobile
  ), '[]'::jsonb);
end $$;

-- ---------- অ্যাডমিন: ক্লাস/জামাত ----------
create or replace function admin_list_classes(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((select jsonb_agg(to_jsonb(c) order by c.sort_order, c.created_at)
                    from classes c where c.madrasa_id = a.madrasa_id), '[]'::jsonb);
end $$;

create or replace function admin_save_class(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'জামাতের নাম দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into classes (madrasa_id, name, section, sort_order)
    values (a.madrasa_id, trim(p->>'name'), coalesce(p->>'section',''),
            coalesce((select max(sort_order)+1 from classes where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update classes set name = trim(p->>'name'), section = coalesce(p->>'section','')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id returning id into v_id;
    if v_id is null then raise exception 'জামাত পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_class(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  delete from classes where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ছাত্র ----------
create or replace function admin_list_students(p_token uuid, p_search text default '') returns jsonb
language plpgsql stable security definer set search_path = public as $$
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
      and (coalesce(p_search,'') = '' or st.name ilike '%'||p_search||'%'
           or st.student_code ilike '%'||p_search||'%'
           or st.guardian_mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_student(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_code text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  if length(normalize_mobile(p->>'guardian_mobile')) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  v_code := nullif(trim(coalesce(p->>'student_code','')),'');
  if v_code is null then
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
  end if;
  if nullif(p->>'id','') is null then
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, card_expiry)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        normalize_mobile(p->>'guardian_mobile'),
        case when coalesce(p->>'guardian_pin','') <> '' then crypt(normalize_pin(p->>'guardian_pin'), gen_salt('bf')) end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date)
    returning id into v_id;
  else
    update students set
        student_code = v_code, name = trim(p->>'name'),
        father_name = coalesce(p->>'father_name',''), mother_name = coalesce(p->>'mother_name',''),
        class_id = nullif(p->>'class_id','')::uuid, roll_no = coalesce(p->>'roll_no',''),
        date_of_birth = nullif(p->>'date_of_birth','')::date,
        blood_group = coalesce(p->>'blood_group',''),
        guardian_name = coalesce(p->>'guardian_name',''),
        guardian_mobile = normalize_mobile(p->>'guardian_mobile'),
        guardian_pin_hash = case when coalesce(p->>'guardian_pin','') <> ''
                                 then crypt(normalize_pin(p->>'guardian_pin'), gen_salt('bf'))
                                 else guardian_pin_hash end,
        address = coalesce(p->>'address',''),
        photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','') else photo_data end,
        card_expiry = nullif(p->>'card_expiry','')::date,
        is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id, 'student_code', v_code);
exception when unique_violation then
  raise exception 'এই আইডি নম্বর আগেই আছে। অন্য আইডি নম্বর দিন।';
end $$;

create or replace function admin_delete_student(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  delete from students where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ভর্তি আবেদন ----------
create or replace function admin_list_applications(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (select ap.*, coalesce(c.name,'') as class_label
            from admission_applications ap left join classes c on c.id = ap.class_id
           where ap.madrasa_id = a.madrasa_id
             and (coalesce(p_status,'') = '' or ap.status = p_status)) x
  ), '[]'::jsonb);
end $$;

create or replace function admin_decide_application(p_token uuid, p_id uuid, p_approve boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; ap admission_applications; v_student uuid; v_code text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  select * into ap from admission_applications
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending';
  if ap.id is null then raise exception 'আবেদন পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।'; end if;
  if p_approve then
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        date_of_birth, blood_group, guardian_name, guardian_mobile, address, photo_data)
    values (a.madrasa_id, v_code, ap.student_name, ap.father_name, ap.mother_name, ap.class_id,
        ap.date_of_birth, ap.blood_group, ap.guardian_name, ap.guardian_mobile,
        ap.address, ap.photo_data)
    returning id into v_student;
    update admission_applications set status = 'approved', decided_by = a.id,
           decided_at = now(), created_student_id = v_student where id = p_id;
    return jsonb_build_object('status','approved','student_id',v_student,'student_code',v_code);
  else
    update admission_applications set status = 'rejected', decided_by = a.id,
           decided_at = now() where id = p_id;
    return jsonb_build_object('status','rejected');
  end if;
end $$;

-- ---------- অ্যাডমিন: সেটিংস ----------
create or replace function admin_get_settings(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; s institution_settings;
begin
  a := require_admin(p_token);
  select * into s from institution_settings where madrasa_id = a.madrasa_id;
  return to_jsonb(s);
end $$;

create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  update institution_settings set
    name = coalesce(nullif(trim(p->>'name'),''), name),
    slogan = coalesce(p->>'slogan', slogan),
    logo_data = case when p ? 'logo_data' then nullif(p->>'logo_data','') else logo_data end,
    address = coalesce(p->>'address', address), phone = coalesce(p->>'phone', phone),
    email = coalesce(p->>'email', email), website = coalesce(p->>'website', website),
    about = coalesce(p->>'about', about), departments = coalesce(p->>'departments', departments),
    admission_info = coalesce(p->>'admission_info', admission_info),
    bkash_number = coalesce(p->>'bkash_number', bkash_number),
    id_card_template = coalesce(nullif(p->>'id_card_template',''), id_card_template),
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- সুপার অ্যাডমিন ----------
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text;
begin
  a := require_admin(p_token, array['super_admin']);
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name) values (v_id, trim(p->>'name'));
    insert into sms_settings (madrasa_id) values (v_id);
    foreach k in array array['attendance','fees','donors','files','notices','gallery','exams',
                             'routine','leave','library','bkash','sms','reports','id_card']
    loop insert into madrasa_modules values (v_id, k, true); end loop;
  else
    v_id := (p->>'id')::uuid;
    update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name),
           is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

create or replace function super_set_module(p_token uuid, p_madrasa uuid, p_key text, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  insert into madrasa_modules values (p_madrasa, p_key, p_on)
  on conflict (madrasa_id, module_key) do update set is_enabled = excluded.is_enabled;
end $$;

create or replace function super_create_admin(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['super_admin']);
  if length(coalesce(p->>'pin','')) < 4 then raise exception 'পিন কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values ((p->>'madrasa_id')::uuid, lower(trim(p->>'username')),
          coalesce(p->>'display_name',''), p->>'role',
          crypt(normalize_pin(p->>'pin'), gen_salt('bf')))
  returning id into v_id;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই ব্যবহারকারীর নাম আগেই আছে।';
end $$;

-- ---------- ধাপ ২: হাজিরা + ফি/রসিদ/বকেয়া ----------
-- রসিদ নম্বরের ক্রম (সব মাদ্রাসায় অনন্য)
create sequence if not exists fee_receipt_seq;

-- ---------- সাহায্যকারী: মডিউল ও অভিভাবক যাচাই ----------
create or replace function require_module(p_madrasa uuid, p_key text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if exists (select 1 from madrasa_modules
              where madrasa_id = p_madrasa and module_key = p_key and not is_enabled) then
    raise exception 'এই অংশ এখন বন্ধ আছে।';
  end if;
end $$;

create or replace function require_guardian(p_token uuid) returns sessions
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  select * into s from sessions
   where token = p_token and kind = 'guardian' and expires_at > now();
  if s.token is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  return s;
end $$;

-- অভিভাবক শুধু নিজের সন্তানের তথ্যই দেখতে পারবেন
create or replace function guardian_student(p_token uuid, p_student_id uuid) returns students
language plpgsql stable security definer set search_path = public as $$
declare s sessions; st students;
begin
  s := require_guardian(p_token);
  select * into st from students
   where id = p_student_id and madrasa_id = s.madrasa_id and is_active
     and right(normalize_mobile(guardian_mobile), 11) = s.guardian_mobile;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return st;
end $$;

-- ছাত্রের মোট নির্ধারিত ফি: নিজের জামাতের খাত + সবার জন্য খাত (class_id null)
create or replace function student_fee_total(p_student students) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from class_fees
   where madrasa_id = p_student.madrasa_id
     and (class_id is null or class_id = p_student.class_id)
$$;

create or replace function student_fee_paid(p_student_id uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from fee_payments where student_id = p_student_id
$$;

-- ---------- অ্যাডমিন: হাজিরা ----------
-- জামাত + তারিখ অনুযায়ী ছাত্র তালিকা, ওই দিনের হাজিরাসহ
create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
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
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'attendance');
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
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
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
create or replace function admin_list_class_fees(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id, 'class_id', f.class_id, 'title', f.title, 'amount', f.amount,
      'class_name', case when f.class_id is null then 'সব জামাত'
                         else coalesce(c.name,'') ||
                              case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end end)
      order by c.sort_order nulls first, f.sort_order, f.title)
    from class_fees f left join classes c on c.id = f.class_id
    where f.madrasa_id = a.madrasa_id
      and (p_class_id is null or f.class_id = p_class_id or f.class_id is null)
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_class_fee(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'ফি খাতের নাম দিন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount < 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if nullif(p->>'class_id','') is not null and not exists (
       select 1 from classes where id = (p->>'class_id')::uuid and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if nullif(p->>'id','') is null then
    insert into class_fees (madrasa_id, class_id, title, amount, sort_order)
    values (a.madrasa_id, nullif(p->>'class_id','')::uuid, trim(p->>'title'), v_amount,
            coalesce((select max(sort_order)+1 from class_fees where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update class_fees set class_id = nullif(p->>'class_id','')::uuid,
           title = trim(p->>'title'), amount = v_amount
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id returning id into v_id;
    if v_id is null then raise exception 'ফি খাত পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_class_fee(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  delete from class_fees where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ফি পরিশোধ ও রসিদ ----------
create or replace function admin_record_fee_payment(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text; v_amount numeric;
        v_total numeric; v_paid numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'কোন খাতে টাকা নিচ্ছেন লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
  insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method,
                            receipt_no, received_by)
  values (a.madrasa_id, st.id, trim(p->>'title'), v_amount,
          coalesce(nullif(p->>'paid_on','')::date, current_date),
          coalesce(p->>'method','cash'), v_receipt, a.id)
  returning id into v_id;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt,
    'student_name', st.name, 'student_code', st.student_code,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

-- ভুল পরিশোধ মোছা: শুধু মুহতামিম
create or replace function admin_delete_fee_payment(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'fees');
  delete from fee_payments where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ছাত্রপ্রতি ফি হিসাব: নির্ধারিত খাত, পরিশোধ ইতিহাস, বকেয়া
create or replace function admin_student_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; st students; v_total numeric; v_paid numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  select * into st from students where id = p_student_id and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by sort_order, title)
      from class_fees where madrasa_id = a.madrasa_id
        and (class_id is null or class_id = st.class_id)), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- জামাত অনুযায়ী বকেয়া তালিকা (p_class_id null হলে সব জামাত)
create or replace function admin_fee_dues(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(t.x order by t.class_sort, t.roll_sort nulls last, t.name)
    from (
      select jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'guardian_mobile', st.guardian_mobile,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'total_due', student_fee_total(st),
        'total_paid', student_fee_paid(st.id),
        'balance', greatest(student_fee_total(st) - student_fee_paid(st.id), 0)) as x,
        coalesce(c.sort_order, 9999) as class_sort,
        (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) as roll_sort, st.name as name
      from students st left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
    ) t
  ), '[]'::jsonb);
end $$;

-- ---------- অভিভাবক: হাজিরা ও ফি ----------
create or replace function guardian_attendance(p_token uuid, p_student_id uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st students; v_from date; v_to date;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'attendance');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'present', (select count(*) from attendance where student_id = st.id
                  and status = 'present' and att_date >= v_from and att_date < v_to),
    'absent',  (select count(*) from attendance where student_id = st.id
                  and status = 'absent' and att_date >= v_from and att_date < v_to),
    'leave',   (select count(*) from attendance where student_id = st.id
                  and status = 'leave' and att_date >= v_from and att_date < v_to),
    'recent', coalesce((
      select jsonb_agg(jsonb_build_object('date', att_date, 'status', status)
                       order by att_date desc)
      from (select att_date, status from attendance
             where student_id = st.id order by att_date desc limit 31) r
    ), '[]'::jsonb));
end $$;

create or replace function guardian_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students; v_total numeric; v_paid numeric;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by sort_order, title)
      from class_fees where madrasa_id = st.madrasa_id
        and (class_id is null or class_id = st.class_id)), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;

-- ---------- স্টোরেজ বাকেট (পরে ফাইল/PDF-এর জন্য) ----------
insert into storage.buckets (id, name, public) values
  ('madrasa-files', 'madrasa-files', true),
  ('bkash-screenshots', 'bkash-screenshots', false)
on conflict (id) do nothing;

-- ---------- প্রথম মাদ্রাসা (নাম পরে সেটিংস থেকে বদলানো যাবে) ----------
insert into madrasas (slug, name) values ('jamia-nurul-huda', 'জামিয়া নূরুল হুদা মাদ্রাসা')
on conflict (slug) do nothing;

insert into institution_settings (madrasa_id, name)
select id, name from madrasas where slug = 'jamia-nurul-huda'
on conflict (madrasa_id) do nothing;

insert into sms_settings (madrasa_id)
select id from madrasas where slug = 'jamia-nurul-huda'
on conflict (madrasa_id) do nothing;

insert into madrasa_modules (madrasa_id, module_key, is_enabled)
select m.id, k, true from madrasas m,
  unnest(array['attendance','fees','donors','files','notices','gallery','exams',
               'routine','leave','library','bkash','sms','reports','id_card']) as k
where m.slug = 'jamia-nurul-huda'
on conflict (madrasa_id, module_key) do nothing;

-- ============================================================
-- প্রথম সুপার অ্যাডমিন বানানো (নিজের পিন বসিয়ে এই অংশটা চালান):
--
-- insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
-- values (null, 'superadmin', 'সুপার অ্যাডমিন', 'super_admin',
--         crypt(normalize_pin('এখানে-নিজের-শক্ত-পিন'), gen_salt('bf')));
--
-- তারপর সাইটে ফুটারের "সুপার অ্যাডমিন" লিংক থেকে লগইন করে
-- মাদ্রাসার মুহতামিমের অ্যাকাউন্ট বানিয়ে দিন।
-- ============================================================

-- pgcrypto extensions স্কিমায় থাকে; PIN ফাংশনগুলো যেন সেটা খুঁজে পায়
alter function login_admin(text, text, text) set search_path = public, extensions;
alter function login_guardian(text, text, text) set search_path = public, extensions;
alter function admin_save_student(uuid, jsonb) set search_path = public, extensions;
alter function super_create_admin(uuid, jsonb) set search_path = public, extensions;

-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ৩: দাতা/শুভাকাঙ্ক্ষী + আয়-ব্যয়
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
--
-- হিসাবের নিয়ম (গুরুত্বপূর্ণ):
--  * যাকাতের টাকা কখনো সাধারণ হিসাবের সঙ্গে মেশানো হয় না।
--    প্রতিটা রিপোর্টে যাকাত আলাদা লাইনে/আলাদা ব্যালান্সে দেখায়।
--  * ফি পরিশোধ ও অনুদান আয়-ব্যয়ের খাতায় আবার লেখা হয় না —
--    রিপোর্টে আলাদা লাইনে নিজে থেকে যোগ হয়, তাই দ্বিগুণ গণনা নেই।
--    আয়-ব্যয়ের খাতায় শুধু হাতে লেখা (ম্যানুয়াল) আয়/ব্যয় থাকে।
--  * সাধারণ নগদ ব্যালান্স = শুরুর ব্যালান্স + ফি + যাকাত ছাড়া অনুদান
--    + ম্যানুয়াল আয় − সাধারণ ব্যয়।
--  * যাকাত ব্যালান্স = যাকাতের শুরুর ব্যালান্স + যাকাত অনুদান
--    − যাকাত তহবিল থেকে ব্যয়।
-- ============================================================

-- অনুদান রসিদ নম্বরের ক্রম (সব মাদ্রাসায় অনন্য, ফি রসিদের মতোই)
create sequence if not exists donation_receipt_seq;

-- শুরুর ব্যালান্স: সেটিংস থেকে মুহতামিম বসাতে পারবেন।
-- সাধারণ ও যাকাতের শুরুর ব্যালান্স আলাদা আলাদা।
alter table institution_settings
  add column if not exists opening_balance numeric(14,2) not null default 0;
alter table institution_settings
  add column if not exists opening_zakat_balance numeric(14,2) not null default 0;

-- অনুদানে মাধ্যম/নোট/গ্রহণকারী
alter table donations
  add column if not exists method text not null default 'cash'
  check (method in ('cash','bkash','bank'));
alter table donations add column if not exists note text not null default '';
alter table donations
  add column if not exists received_by uuid references admin_users(id);

-- আয়-ব্যয়ের এন্ট্রিতে তহবিল: ব্যয় যাকাত তহবিল থেকে হলে 'zakat',
-- নইলে 'general'। ম্যানুয়াল আয় সবসময় সাধারণ হিসাবে যায়।
alter table ledger_entries
  add column if not exists fund text not null default 'general'
  check (fund in ('general','zakat'));
alter table ledger_entries
  add column if not exists created_by uuid references admin_users(id);

create index if not exists donations_madrasa_date_idx
  on donations (madrasa_id, donated_on);
create index if not exists ledger_madrasa_date_idx
  on ledger_entries (madrasa_id, entry_date);
create index if not exists fee_payments_madrasa_paid_idx
  on fee_payments (madrasa_id, paid_on);

-- আয়-ব্যয়ের জন্য নতুন মডিউল key 'accounts' — সব মাদ্রাসায় চালু করে দেওয়া,
-- সুপার অ্যাডমিন চাইলে বন্ধ করতে পারবেন।
insert into madrasa_modules (madrasa_id, module_key, is_enabled)
select id, 'accounts', true from madrasas
on conflict (madrasa_id, module_key) do nothing;

-- নতুন মাদ্রাসা বানালে 'accounts' মডিউলও যেন থাকে (আগের ফাংশনের হালনাগাদ)
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text;
begin
  a := require_admin(p_token, array['super_admin']);
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name) values (v_id, trim(p->>'name'));
    insert into sms_settings (madrasa_id) values (v_id);
    foreach k in array array['attendance','fees','donors','accounts','files','notices','gallery',
                             'exams','routine','leave','library','bkash','sms','reports','id_card']
    loop insert into madrasa_modules values (v_id, k, true); end loop;
  else
    v_id := (p->>'id')::uuid;
    update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name),
           is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

-- সেটিংস সংরক্ষণে শুরুর ব্যালান্স দুটো যোগ (আগের ফাংশনের হালনাগাদ)
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if coalesce(nullif(p->>'opening_balance','')::numeric, 0) < 0
     or coalesce(nullif(p->>'opening_zakat_balance','')::numeric, 0) < 0 then
    raise exception 'শুরুর ব্যালান্স ঋণাত্মক হতে পারে না।';
  end if;
  update institution_settings set
    name = coalesce(nullif(trim(p->>'name'),''), name),
    slogan = coalesce(p->>'slogan', slogan),
    logo_data = case when p ? 'logo_data' then nullif(p->>'logo_data','') else logo_data end,
    address = coalesce(p->>'address', address), phone = coalesce(p->>'phone', phone),
    email = coalesce(p->>'email', email), website = coalesce(p->>'website', website),
    about = coalesce(p->>'about', about), departments = coalesce(p->>'departments', departments),
    admission_info = coalesce(p->>'admission_info', admission_info),
    bkash_number = coalesce(p->>'bkash_number', bkash_number),
    id_card_template = coalesce(nullif(p->>'id_card_template',''), id_card_template),
    opening_balance = coalesce(nullif(p->>'opening_balance','')::numeric, opening_balance),
    opening_zakat_balance = coalesce(nullif(p->>'opening_zakat_balance','')::numeric,
                                     opening_zakat_balance),
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: দাতা/শুভাকাঙ্ক্ষী ----------
-- দাতা তালিকা: মোট অনুদান, যাকাত আলাদা করে, শেষ অনুদানের তারিখসহ
create or replace function admin_list_donors(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', d.id, 'name', d.name, 'mobile', d.mobile, 'address', d.address,
      'donation_count', coalesce(x.cnt, 0),
      'total', coalesce(x.total, 0),
      'zakat_total', coalesce(x.zakat_total, 0),
      'last_on', x.last_on)
      order by d.name)
    from donors d
    left join (
      select donor_id, count(*) as cnt, sum(amount) as total,
             sum(amount) filter (where fund = 'zakat') as zakat_total,
             max(donated_on) as last_on
        from donations where madrasa_id = a.madrasa_id and donor_id is not null
       group by donor_id
    ) x on x.donor_id = d.id
    where d.madrasa_id = a.madrasa_id
      and (coalesce(p_search,'') = '' or d.name ilike '%'||p_search||'%'
           or d.mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_donor(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'দাতার নাম দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into donors (madrasa_id, name, mobile, address)
    values (a.madrasa_id, trim(p->>'name'),
            case when coalesce(trim(p->>'mobile'),'') = '' then ''
                 else normalize_mobile(p->>'mobile') end,
            coalesce(p->>'address',''))
    returning id into v_id;
  else
    update donors set name = trim(p->>'name'),
           mobile = case when coalesce(trim(p->>'mobile'),'') = '' then ''
                         else normalize_mobile(p->>'mobile') end,
           address = coalesce(p->>'address','')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'দাতা পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- দাতা মোছা: শুধু মুহতামিম। আগের অনুদান মুছবে না, নামটা রেকর্ডে থেকে যাবে।
create or replace function admin_delete_donor(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'donors');
  delete from donors where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: অনুদান গ্রহণ ও রসিদ ----------
-- দাতা তালিকা থেকে বেছে নেওয়া যায়, আবার সরাসরি নাম লিখেও নেওয়া যায়।
-- নাম না দিলে "নাম প্রকাশে অনিচ্ছুক" হিসেবে থাকবে।
create or replace function admin_record_donation(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; d donors; v_id uuid; v_receipt text;
        v_amount numeric; v_name text; v_date date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
  if coalesce(p->>'fund','') not in ('zakat','sadaqah','lillah','general') then
    raise exception 'অনুদানের খাত বেছে নিন (যাকাত/সদকা/লিল্লাহ/সাধারণ)।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  if nullif(p->>'donor_id','') is not null then
    select * into d from donors
     where id = (p->>'donor_id')::uuid and madrasa_id = a.madrasa_id;
    if d.id is null then raise exception 'দাতা পাওয়া যায়নি।'; end if;
    v_name := d.name;
  else
    v_name := coalesce(nullif(trim(p->>'donor_name'),''), 'নাম প্রকাশে অনিচ্ছুক');
  end if;
  v_date := coalesce(nullif(p->>'donated_on','')::date, current_date);
  v_receipt := 'D-' || lpad(nextval('donation_receipt_seq')::text, 6, '0');
  insert into donations (madrasa_id, donor_id, donor_name, fund, amount, donated_on,
                         receipt_no, method, note, received_by)
  values (a.madrasa_id, d.id, v_name, p->>'fund', v_amount, v_date,
          v_receipt, coalesce(p->>'method','cash'), coalesce(p->>'note',''), a.id)
  returning id into v_id;
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt, 'donor_name', v_name,
    'donor_mobile', coalesce(d.mobile,''),
    'fund', p->>'fund', 'amount', v_amount, 'donated_on', v_date,
    'method', coalesce(p->>'method','cash'), 'note', coalesce(p->>'note',''));
end $$;

-- অনুদান তালিকা: মাস (YYYY-MM) ও খাত দিয়ে ছাঁকা যায়; মাস খালি হলে সাম্প্রতিকগুলো
create or replace function admin_list_donations(p_token uuid, p_month text default '',
                                               p_fund text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
  if coalesce(p_month,'') <> '' then
    begin
      v_from := (p_month || '-01')::date;
    exception when others then
      raise exception 'মাস ঠিকমতো দিন।';
    end;
    v_to := (v_from + interval '1 month')::date;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', dn.id, 'donor_id', dn.donor_id, 'donor_name', dn.donor_name,
      'fund', dn.fund, 'amount', dn.amount, 'donated_on', dn.donated_on,
      'receipt_no', dn.receipt_no, 'method', dn.method, 'note', dn.note)
      order by dn.donated_on desc, dn.created_at desc)
    from (select * from donations
           where madrasa_id = a.madrasa_id
             and (v_from is null or (donated_on >= v_from and donated_on < v_to))
             and (coalesce(p_fund,'') = '' or fund = p_fund)
           order by donated_on desc, created_at desc limit 300) dn
  ), '[]'::jsonb);
end $$;

-- ভুল অনুদান মোছা: শুধু মুহতামিম
create or replace function admin_delete_donation(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'donors');
  delete from donations where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- বার্ষিক অনুদান রিপোর্ট: প্রতি মাসে খাত অনুযায়ী আলাদা আলাদা + বছরের মোট।
-- যাকাত সবসময় আলাদা কলামে, অন্য খাতের সঙ্গে যোগ হয় না।
create or replace function admin_donation_report(p_token uuid, p_year int)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
  perform require_module(a.madrasa_id, 'reports');
  if p_year is null or p_year < 2000 or p_year > 2100 then
    raise exception 'বছর ঠিকমতো দিন।';
  end if;
  return jsonb_build_object(
    'year', p_year,
    'months', coalesce((
      select jsonb_agg(jsonb_build_object(
        'month', m,
        'zakat', coalesce(x.zakat, 0), 'sadaqah', coalesce(x.sadaqah, 0),
        'lillah', coalesce(x.lillah, 0), 'general', coalesce(x.general, 0),
        'count', coalesce(x.cnt, 0)) order by m)
      from generate_series(1, 12) as m
      left join (
        select extract(month from donated_on)::int as mm,
               sum(amount) filter (where fund = 'zakat') as zakat,
               sum(amount) filter (where fund = 'sadaqah') as sadaqah,
               sum(amount) filter (where fund = 'lillah') as lillah,
               sum(amount) filter (where fund = 'general') as general,
               count(*) as cnt
          from donations
         where madrasa_id = a.madrasa_id
           and donated_on >= make_date(p_year, 1, 1)
           and donated_on < make_date(p_year + 1, 1, 1)
         group by 1
      ) x on x.mm = m
    ), '[]'::jsonb),
    'totals', (
      select jsonb_build_object(
        'zakat', coalesce(sum(amount) filter (where fund = 'zakat'), 0),
        'sadaqah', coalesce(sum(amount) filter (where fund = 'sadaqah'), 0),
        'lillah', coalesce(sum(amount) filter (where fund = 'lillah'), 0),
        'general', coalesce(sum(amount) filter (where fund = 'general'), 0),
        'count', count(*))
      from donations
      where madrasa_id = a.madrasa_id
        and donated_on >= make_date(p_year, 1, 1)
        and donated_on < make_date(p_year + 1, 1, 1)));
end $$;

-- ---------- অ্যাডমিন: আয়-ব্যয়ের ক্যাটাগরি ----------
-- ক্যাটাগরি ক্লায়েন্ট নিজে বানায়; ক্রম যেমন বানানো তেমনই থাকে (sort_order)
create or replace function admin_list_categories(p_token uuid, p_kind text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  if coalesce(p_kind,'') not in ('income','expense') then
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'name', name)
                     order by sort_order, created_at)
    from categories where madrasa_id = a.madrasa_id and kind = p_kind
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_category(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  if coalesce(p->>'kind','') not in ('income','expense') then
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ক্যাটাগরির নাম দিন।'; end if;
  if exists (select 1 from categories
              where madrasa_id = a.madrasa_id and kind = p->>'kind'
                and lower(name) = lower(trim(p->>'name'))
                and id is distinct from nullif(p->>'id','')::uuid) then
    raise exception 'এই নামের ক্যাটাগরি আগেই আছে।';
  end if;
  if nullif(p->>'id','') is null then
    insert into categories (madrasa_id, kind, name, sort_order)
    values (a.madrasa_id, p->>'kind', trim(p->>'name'),
            coalesce((select max(sort_order)+1 from categories
                       where madrasa_id = a.madrasa_id and kind = p->>'kind'), 0))
    returning id into v_id;
  else
    update categories set name = trim(p->>'name')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id and kind = p->>'kind'
    returning id into v_id;
    if v_id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
    -- পুরনো এন্ট্রিতে নামের ছাপটাও হালনাগাদ
    update ledger_entries set category_name = trim(p->>'name')
     where category_id = v_id and madrasa_id = a.madrasa_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- ক্যাটাগরি মোছা: আগের এন্ট্রি মুছবে না, নামটা এন্ট্রিতে থেকে যাবে
create or replace function admin_delete_category(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  delete from categories where id = p_id and madrasa_id = a.madrasa_id
    and kind in ('income','expense');
end $$;

-- ---------- অ্যাডমিন: আয়-ব্যয় এন্ট্রি (ম্যানুয়াল) ----------
-- এখানে শুধু হাতে লেখা আয়/ব্যয়। ফি ও অনুদান এখানে লিখতে হয় না —
-- রিপোর্টে আলাদা লাইনে নিজে থেকে যোগ হয়।
create or replace function admin_save_ledger(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
        v_cat categories; v_fund text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  if coalesce(p->>'kind','') not in ('income','expense') then
    raise exception 'আয় না ব্যয়, বেছে নিন।';
  end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'বিবরণ লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  -- তহবিল: শুধু ব্যয় যাকাত তহবিল থেকে হতে পারে; আয় সবসময় সাধারণ
  v_fund := case when p->>'kind' = 'expense'
                  and coalesce(p->>'fund','general') = 'zakat'
                 then 'zakat' else 'general' end;
  if p->>'kind' = 'expense'
     and coalesce(p->>'fund','general') not in ('general','zakat') then
    raise exception 'তহবিল ঠিক বেছে নিন।';
  end if;
  if nullif(p->>'category_id','') is not null then
    select * into v_cat from categories
     where id = (p->>'category_id')::uuid and madrasa_id = a.madrasa_id;
    if v_cat.id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
    if v_cat.kind <> p->>'kind' then
      raise exception 'এই ক্যাটাগরি এই ধরনের এন্ট্রির জন্য নয়।';
    end if;
  end if;
  if nullif(p->>'id','') is null then
    insert into ledger_entries (madrasa_id, kind, category_id, category_name, title,
                                amount, entry_date, note, fund, created_by)
    values (a.madrasa_id, p->>'kind', v_cat.id, coalesce(v_cat.name,''),
            trim(p->>'title'), v_amount,
            coalesce(nullif(p->>'entry_date','')::date, current_date),
            coalesce(p->>'note',''), v_fund, a.id)
    returning id into v_id;
  else
    update ledger_entries set kind = p->>'kind', category_id = v_cat.id,
           category_name = coalesce(v_cat.name,''), title = trim(p->>'title'),
           amount = v_amount,
           entry_date = coalesce(nullif(p->>'entry_date','')::date, entry_date),
           note = coalesce(p->>'note',''), fund = v_fund
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'এন্ট্রি পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- মাসের ম্যানুয়াল এন্ট্রির তালিকা
create or replace function admin_list_ledger(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'kind', kind, 'category_id', category_id,
      'category_name', category_name, 'title', title, 'amount', amount,
      'entry_date', entry_date, 'note', note, 'fund', fund)
      order by entry_date desc, created_at desc)
    from ledger_entries
    where madrasa_id = a.madrasa_id and entry_date >= v_from and entry_date < v_to
  ), '[]'::jsonb);
end $$;

-- ভুল এন্ট্রি মোছা: শুধু মুহতামিম
create or replace function admin_delete_ledger(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'accounts');
  delete from ledger_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ব্যালান্স ও মাসের সারাংশ ----------
-- সাধারণ ব্যালান্স আর যাকাত ব্যালান্স সবসময় আলাদা।
create or replace function admin_accounts_summary(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; s institution_settings; v_from date; v_to date;
        v_fee numeric; v_don_zakat numeric; v_don_other numeric;
        v_inc numeric; v_exp numeric; v_exp_zakat numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  select * into s from institution_settings where madrasa_id = a.madrasa_id;

  select coalesce(sum(amount),0) into v_fee from fee_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;
  select coalesce(sum(amount) filter (where fund = 'zakat'),0),
         coalesce(sum(amount) filter (where fund <> 'zakat'),0)
    into v_don_zakat, v_don_other
    from donations
   where madrasa_id = a.madrasa_id and donated_on >= v_from and donated_on < v_to;
  select coalesce(sum(amount) filter (where kind = 'income'),0),
         coalesce(sum(amount) filter (where kind = 'expense' and fund = 'general'),0),
         coalesce(sum(amount) filter (where kind = 'expense' and fund = 'zakat'),0)
    into v_inc, v_exp, v_exp_zakat
    from ledger_entries
   where madrasa_id = a.madrasa_id and entry_date >= v_from and entry_date < v_to;

  return jsonb_build_object(
    'month', p_month,
    'opening_balance', coalesce(s.opening_balance, 0),
    'opening_zakat_balance', coalesce(s.opening_zakat_balance, 0),
    -- সার্বিক (শুরু থেকে আজ পর্যন্ত) ব্যালান্স
    'cash_balance',
      coalesce(s.opening_balance, 0)
      + (select coalesce(sum(amount),0) from fee_payments where madrasa_id = a.madrasa_id)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund <> 'zakat')
      + (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'income')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'),
    'zakat_balance',
      coalesce(s.opening_zakat_balance, 0)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund = 'zakat')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'),
    -- এই মাসের হিসাব
    'month_fee_income', v_fee,
    'month_donation_other', v_don_other,
    'month_manual_income', v_inc,
    'month_general_income', v_fee + v_don_other + v_inc,
    'month_expense', v_exp,
    'month_general_net', v_fee + v_don_other + v_inc - v_exp,
    'month_zakat_donation', v_don_zakat,
    'month_zakat_expense', v_exp_zakat,
    'month_zakat_net', v_don_zakat - v_exp_zakat);
end $$;

-- মাসিক আয়-ব্যয় রিপোর্ট: ফি/অনুদান আলাদা লাইনে, ম্যানুয়াল ক্যাটাগরি অনুযায়ী,
-- যাকাত পুরোপুরি আলাদা অংশে। দ্বিগুণ গণনা নেই।
create or replace function admin_accounts_report(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  perform require_module(a.madrasa_id, 'reports');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'fee_income', (select coalesce(sum(amount),0) from fee_payments
                    where madrasa_id = a.madrasa_id
                      and paid_on >= v_from and paid_on < v_to),
    'donations', (
      select jsonb_build_object(
        'sadaqah', coalesce(sum(amount) filter (where fund = 'sadaqah'),0),
        'lillah',  coalesce(sum(amount) filter (where fund = 'lillah'),0),
        'general', coalesce(sum(amount) filter (where fund = 'general'),0),
        'zakat',   coalesce(sum(amount) filter (where fund = 'zakat'),0))
      from donations
      where madrasa_id = a.madrasa_id and donated_on >= v_from and donated_on < v_to),
    'income_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'income'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'expense_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'zakat_expense_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'manual_income', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'income'
                         and entry_date >= v_from and entry_date < v_to),
    'expense', (select coalesce(sum(amount),0) from ledger_entries
                 where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
                   and entry_date >= v_from and entry_date < v_to),
    'zakat_expense', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
                         and entry_date >= v_from and entry_date < v_to));
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;

-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ৪: পরীক্ষা/নম্বর/মেধা + ক্লাস রুটিন + ছুটির আবেদন
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
--
-- নিয়মগুলো:
--  * পরীক্ষা/নম্বর: লিখতে পারেন মুহতামিম ও শিক্ষক; হিসাবরক্ষক শুধু
--    দেখতে পারেন (হাজিরার মতোই)। পরীক্ষা/বিষয় মোছা শুধু মুহতামিম।
--  * রুটিন: বানানো/বদলানো/মোছা মুহতামিম ও শিক্ষক; হিসাবরক্ষক শুধু দেখা।
--    দিনের সংখ্যা: ০=শনিবার, ১=রবিবার, ২=সোমবার, ৩=মঙ্গলবার,
--    ৪=বুধবার, ৫=বৃহস্পতিবার, ৬=শুক্রবার।
--  * ছুটি: অভিভাবক আবেদন করেন; অনুমোদন/বাতিল শুধু মুহতামিম,
--    শিক্ষক শুধু তালিকা দেখতে পারেন, হিসাবরক্ষক দেখতেও পারেন না।
--    অনুমোদন হলে ওই তারিখগুলোতে হাজিরায় "ছুটি" বসে যায়।
--  * গ্রেড শতকরা অনুযায়ী: ৮০+ A+, ৭০+ A, ৬০+ A-, ৫০+ B,
--    ৪০+ C, ৩৩+ D, ৩৩-এর নিচে F।
--  * মেধাক্রম জামাতের মধ্যে মোট নম্বর অনুযায়ী; সমান মোট হলে একই
--    মেধাক্রম, পরের ক্রম সেই অনুযায়ী এগিয়ে যায় (১, ২, ২, ৪)।
--    কোনো বিষয়ে নম্বরই না বসলে মেধাক্রম দেখায় না।
--  * মডিউল (exams / routine / leave) বন্ধ থাকলে মেনুও বন্ধ,
--    ডাটাবেসের ফাংশনও বন্ধ।
-- ============================================================

-- ---------- টেবিল (আগে থেকে থাকলে যেমন আছে তেমনই থাকবে) ----------
create table if not exists exams (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  name text not null,
  exam_year int not null,
  created_at timestamptz not null default now()
);

create table if not exists exam_subjects (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  exam_id uuid not null references exams(id) on delete cascade,
  class_id uuid references classes(id) on delete cascade,
  subject text not null,
  full_marks numeric(8,2) not null default 100,
  sort_order int not null default 0
);

create table if not exists marks (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  exam_subject_id uuid not null references exam_subjects(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  obtained numeric(8,2),
  unique (exam_subject_id, student_id)
);

create table if not exists routine_entries (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  class_id uuid not null references classes(id) on delete cascade,
  day_of_week int not null check (day_of_week between 0 and 6),
  period_no int not null,
  subject text not null,
  teacher_name text default '',
  time_text text default '',
  sort_order int not null default 0
);

create table if not exists leave_applications (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  from_date date not null,
  to_date date not null,
  reason text default '',
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by uuid references admin_users(id),
  created_at timestamptz not null default now()
);

-- পরীক্ষা কোন জামাতের ও কবে — ধাপ ৪-এ যোগ
alter table exams add column if not exists class_id uuid references classes(id) on delete set null;
alter table exams add column if not exists exam_date date;

-- নম্বর কে বসালেন (রেকর্ডের জন্য)
alter table marks add column if not exists entered_by uuid references admin_users(id);

-- ছুটির সিদ্ধান্তের মন্তব্য ও সময়
alter table leave_applications add column if not exists decision_note text not null default '';
alter table leave_applications add column if not exists decided_at timestamptz;

create index if not exists exams_madrasa_class_idx on exams (madrasa_id, class_id);
create index if not exists exam_subjects_exam_idx on exam_subjects (exam_id, sort_order);
create index if not exists marks_student_idx on marks (student_id);
create index if not exists routine_class_day_idx on routine_entries (madrasa_id, class_id, day_of_week, period_no);
create index if not exists leave_madrasa_status_idx on leave_applications (madrasa_id, status, created_at desc);

-- সরাসরি টেবিলে কারো প্রবেশ নেই (আগের ধাপের মতোই; আবার চালালেও ক্ষতি নেই)
do $$
declare t text;
begin
  foreach t in array array['exams','exam_subjects','marks','routine_entries','leave_applications']
  loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon, authenticated', t);
  end loop;
end $$;

-- মডিউল key গুলো সব মাদ্রাসায় থাকা নিশ্চিত করা (বন্ধ করা থাকলে বন্ধই থাকবে)
insert into madrasa_modules (madrasa_id, module_key, is_enabled)
select m.id, k, true from madrasas m, unnest(array['exams','routine','leave']) as k
on conflict (madrasa_id, module_key) do nothing;

-- ---------- সাহায্যকারী: গ্রেড ----------
create or replace function grade_of(p_percent numeric) returns text
language sql immutable as $$
  select case
    when p_percent is null then null
    when p_percent >= 80 then 'A+'
    when p_percent >= 70 then 'A'
    when p_percent >= 60 then 'A-'
    when p_percent >= 50 then 'B'
    when p_percent >= 40 then 'C'
    when p_percent >= 33 then 'D'
    else 'F' end
$$;

-- এক পরীক্ষার পুরো ফলাফল: বিষয় তালিকা + জামাতের সব ছাত্রের
-- বিষয়ভিত্তিক নম্বর, মোট, শতকরা, গ্রেড, মেধাক্রম।
-- অ্যাডমিন ও অভিভাবক — দুই জায়গাতেই এই হিসাবই ব্যবহার হয়।
create or replace function exam_result_rows(p_exam exams) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_full numeric;
begin
  select coalesce(sum(full_marks), 0) into v_full
    from exam_subjects where exam_id = p_exam.id and madrasa_id = p_exam.madrasa_id;
  return jsonb_build_object(
    'full_total', v_full,
    'subjects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', es.id, 'subject', es.subject, 'full_marks', es.full_marks)
        order by es.sort_order, es.subject)
      from exam_subjects es
      where es.exam_id = p_exam.id and es.madrasa_id = p_exam.madrasa_id
    ), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code,
        'roll_no', x.roll_no, 'photo_data', x.photo_data,
        'marks', x.marks, 'entered', x.entered,
        'total', x.total, 'full_total', v_full,
        'percent', case when v_full > 0 and x.entered > 0
                        then round(x.total * 100 / v_full, 2) end,
        'grade', case when v_full > 0 and x.entered > 0
                      then grade_of(round(x.total * 100 / v_full, 2)) end,
        'merit', x.merit)
        order by x.merit nulls last, x.total desc, x.name)
      from (
        select y.*,
          case when y.entered > 0 then rank() over (order by y.total desc) end as merit
        from (
          select st.id, st.name, st.student_code, st.roll_no, st.photo_data,
            coalesce((select jsonb_object_agg(m.exam_subject_id, m.obtained)
                        from marks m
                        join exam_subjects es2 on es2.id = m.exam_subject_id
                       where m.student_id = st.id and es2.exam_id = p_exam.id
                         and m.obtained is not null), '{}'::jsonb) as marks,
            (select count(*) from marks m
               join exam_subjects es2 on es2.id = m.exam_subject_id
              where m.student_id = st.id and es2.exam_id = p_exam.id
                and m.obtained is not null) as entered,
            coalesce((select sum(m.obtained) from marks m
                        join exam_subjects es2 on es2.id = m.exam_subject_id
                       where m.student_id = st.id and es2.exam_id = p_exam.id), 0) as total
          from students st
          where st.madrasa_id = p_exam.madrasa_id and st.is_active
            and st.class_id = p_exam.class_id
        ) y
      ) x
    ), '[]'::jsonb));
end $$;

-- পরীক্ষার তথ্য এক আকারে (নাম/জামাত/তারিখসহ)
create or replace function exam_json(p_exam exams) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', p_exam.id, 'name', p_exam.name, 'class_id', p_exam.class_id,
    'exam_date', p_exam.exam_date, 'exam_year', p_exam.exam_year,
    'class_name', coalesce((select c.name ||
                      case when coalesce(c.section,'') <> ''
                           then ' (' || c.section || ')' else '' end
                      from classes c where c.id = p_exam.class_id), ''))
$$;

-- মার্কশিট/সার্টিফিকেটের তথ্য: মাদ্রাসার নাম-লোগো-স্লোগান সেটিংস থেকে
create or replace function marksheet_json(p_exam exams, p_student students) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s institution_settings; r jsonb; v_row jsonb;
begin
  select * into s from institution_settings where madrasa_id = p_exam.madrasa_id;
  r := exam_result_rows(p_exam);
  select elem into v_row from jsonb_array_elements(r->'students') elem
   where elem->>'id' = p_student.id::text;
  return jsonb_build_object(
    'settings', jsonb_build_object(
      'name', coalesce(s.name, ''), 'slogan', coalesce(s.slogan, ''),
      'logo_data', s.logo_data, 'address', coalesce(s.address, ''),
      'phone', coalesce(s.phone, '')),
    'exam', exam_json(p_exam),
    'student', jsonb_build_object(
      'id', p_student.id, 'name', p_student.name,
      'student_code', p_student.student_code, 'roll_no', p_student.roll_no,
      'father_name', p_student.father_name, 'photo_data', p_student.photo_data,
      'class_name', coalesce((select c.name ||
                        case when coalesce(c.section,'') <> ''
                             then ' (' || c.section || ')' else '' end
                        from classes c where c.id = p_student.class_id), '')),
    'subjects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'subject', es.subject, 'full_marks', es.full_marks,
        'obtained', (select m.obtained from marks m
                      where m.exam_subject_id = es.id
                        and m.student_id = p_student.id))
        order by es.sort_order, es.subject)
      from exam_subjects es
      where es.exam_id = p_exam.id and es.madrasa_id = p_exam.madrasa_id
    ), '[]'::jsonb),
    'total', coalesce((v_row->>'total')::numeric, 0),
    'full_total', coalesce((r->>'full_total')::numeric, 0),
    'percent', (v_row->>'percent')::numeric,
    'grade', v_row->>'grade',
    'merit', (v_row->>'merit')::int,
    'class_students', jsonb_array_length(r->'students'));
end $$;

-- ---------- অ্যাডমিন: পরীক্ষা ----------
-- তালিকা সব অ্যাডমিন দেখতে পারেন (হিসাবরক্ষকসহ); জামাত দিয়ে ছাঁকা যায়
create or replace function admin_list_exams(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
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
      and (p_class_id is null or e.class_id = p_class_id)
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_exam(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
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
create or replace function admin_delete_exam(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'exams');
  delete from exams where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: পরীক্ষার বিষয় ----------
-- বিষয় ক্লায়েন্ট নিজে বানায়; ক্রম যেমন বানানো তেমনই থাকে
create or replace function admin_save_exam_subject(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; e exams; v_id uuid; v_full numeric;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams
   where id = nullif(p->>'exam_id','')::uuid and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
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
create or replace function admin_delete_exam_subject(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'exams');
  delete from exam_subjects where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ফলাফল ও নম্বর এন্ট্রি ----------
create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; e exams;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  return jsonb_build_object('exam', exam_json(e)) || exam_result_rows(e);
end $$;

-- একবারে অনেক নম্বর সেভ: পুরো জামাতের এক বিষয় হোক বা এক ছাত্রের
-- সব বিষয় — একই ফাংশন। obtained খালি (null) দিলে ওই নম্বর মুছে যাবে।
-- একটা ভুল থাকলে পুরোটাই বাতিল হবে, আংশিক সেভ হবে না।
create or replace function admin_save_marks(p_token uuid, p_exam_id uuid, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; e exams; m jsonb; es exam_subjects; v_obt numeric; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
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
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; e exams; st students;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id and class_id = e.class_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return marksheet_json(e, st);
end $$;

-- ---------- অ্যাডমিন: ক্লাস রুটিন ----------
create or replace function admin_list_routine(p_token uuid, p_class_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; c classes;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'routine');
  select * into c from classes where id = p_class_id and madrasa_id = a.madrasa_id;
  if c.id is null then raise exception 'জামাত পাওয়া যায়নি।'; end if;
  return jsonb_build_object(
    'class_id', c.id,
    'class_name', c.name || case when coalesce(c.section,'') <> ''
                                 then ' (' || c.section || ')' else '' end,
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id, 'day_of_week', r.day_of_week, 'period_no', r.period_no,
        'subject', r.subject, 'teacher_name', r.teacher_name,
        'time_text', r.time_text)
        order by r.day_of_week, r.period_no, r.sort_order)
      from routine_entries r
      where r.madrasa_id = a.madrasa_id and r.class_id = c.id
    ), '[]'::jsonb));
end $$;

create or replace function admin_save_routine_entry(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_day int; v_period int;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'routine');
  if not exists (select 1 from classes
                  where id = nullif(p->>'class_id','')::uuid
                    and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  v_day := nullif(p->>'day_of_week','')::int;
  if v_day is null or v_day < 0 or v_day > 6 then raise exception 'দিন বেছে নিন।'; end if;
  if coalesce(trim(p->>'subject'),'') = '' then raise exception 'বিষয়ের নাম দিন।'; end if;
  v_period := nullif(p->>'period_no','')::int;
  if v_period is not null and v_period < 1 then raise exception 'ক্লাসের ক্রম ঠিক দিন।'; end if;
  if nullif(p->>'id','') is null then
    if v_period is null then
      v_period := coalesce((select max(period_no)+1 from routine_entries
                             where madrasa_id = a.madrasa_id
                               and class_id = (p->>'class_id')::uuid
                               and day_of_week = v_day), 1);
    end if;
    insert into routine_entries (madrasa_id, class_id, day_of_week, period_no,
                                 subject, teacher_name, time_text, sort_order)
    values (a.madrasa_id, (p->>'class_id')::uuid, v_day, v_period,
            trim(p->>'subject'), coalesce(trim(p->>'teacher_name'),''),
            coalesce(trim(p->>'time_text'),''), v_period)
    returning id into v_id;
  else
    update routine_entries set
           class_id = (p->>'class_id')::uuid, day_of_week = v_day,
           period_no = coalesce(v_period, period_no),
           sort_order = coalesce(v_period, sort_order),
           subject = trim(p->>'subject'),
           teacher_name = coalesce(trim(p->>'teacher_name'),''),
           time_text = coalesce(trim(p->>'time_text'),'')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'রুটিনের ক্লাস পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_routine_entry(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'routine');
  delete from routine_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ছুটির আবেদন ----------
-- তালিকা মুহতামিম ও শিক্ষক দেখতে পারেন; সিদ্ধান্ত শুধু মুহতামিম
create or replace function admin_list_leave(p_token uuid, p_status text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'leave');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', l.id, 'student_id', l.student_id, 'student_name', st.name,
      'student_code', st.student_code, 'roll_no', st.roll_no,
      'class_name', coalesce(c.name,'') ||
        case when coalesce(c.section,'') <> '' then ' (' || c.section || ')' else '' end,
      'guardian_name', st.guardian_name, 'guardian_mobile', st.guardian_mobile,
      'from_date', l.from_date, 'to_date', l.to_date, 'reason', l.reason,
      'status', l.status, 'decision_note', l.decision_note,
      'created_at', l.created_at, 'decided_at', l.decided_at)
      order by (l.status = 'pending') desc, l.created_at desc)
    from leave_applications l
    join students st on st.id = l.student_id
    left join classes c on c.id = st.class_id
    where l.madrasa_id = a.madrasa_id
      and (coalesce(p_status,'') = '' or l.status = p_status)
  ), '[]'::jsonb);
end $$;

-- অনুমোদন হলে ওই তারিখগুলোতে হাজিরায় "ছুটি" বসে যায়
-- (আগে উপস্থিত/অনুপস্থিত থাকলেও ছুটি হয়ে যাবে)।
create or replace function admin_decide_leave(p_token uuid, p_id uuid,
                                             p_approve boolean, p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; l leave_applications; v_days int := 0; d date;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'leave');
  select * into l from leave_applications
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending';
  if l.id is null then raise exception 'আবেদন পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।'; end if;
  update leave_applications set
         status = case when p_approve then 'approved' else 'rejected' end,
         decision_note = coalesce(trim(p_note), ''),
         decided_by = a.id, decided_at = now()
   where id = p_id;
  if p_approve then
    for d in select generate_series(l.from_date, l.to_date, interval '1 day')::date loop
      insert into attendance (madrasa_id, student_id, att_date, status, marked_by)
      values (a.madrasa_id, l.student_id, d, 'leave', a.id)
      on conflict (student_id, att_date)
      do update set status = 'leave', marked_by = excluded.marked_by;
      v_days := v_days + 1;
    end loop;
  end if;
  return jsonb_build_object(
    'status', case when p_approve then 'approved' else 'rejected' end,
    'leave_days', v_days);
end $$;

-- ---------- অভিভাবক: ফলাফল, রুটিন, ছুটি ----------
-- সন্তানের জামাতের সব পরীক্ষার ফলাফল (বিষয়ভিত্তিক নম্বরসহ)
create or replace function guardian_results(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students; e exams; v_out jsonb := '[]'::jsonb; r jsonb; v_row jsonb;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'exams');
  if st.class_id is null then return v_out; end if;
  for e in select * from exams
            where madrasa_id = st.madrasa_id and class_id = st.class_id
            order by exam_date desc nulls last, created_at desc loop
    r := exam_result_rows(e);
    select elem into v_row from jsonb_array_elements(r->'students') elem
     where elem->>'id' = st.id::text;
    v_out := v_out || jsonb_build_object(
      'exam', exam_json(e),
      'subjects', coalesce((
        select jsonb_agg(jsonb_build_object(
          'subject', es.subject, 'full_marks', es.full_marks,
          'obtained', (select m.obtained from marks m
                        where m.exam_subject_id = es.id and m.student_id = st.id))
          order by es.sort_order, es.subject)
        from exam_subjects es where es.exam_id = e.id), '[]'::jsonb),
      'total', coalesce((v_row->>'total')::numeric, 0),
      'full_total', coalesce((r->>'full_total')::numeric, 0),
      'percent', (v_row->>'percent')::numeric,
      'grade', v_row->>'grade',
      'merit', (v_row->>'merit')::int,
      'entered', coalesce((v_row->>'entered')::int, 0));
  end loop;
  return v_out;
end $$;

create or replace function guardian_marksheet(p_token uuid, p_exam_id uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st students; e exams;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'exams');
  select * into e from exams
   where id = p_exam_id and madrasa_id = st.madrasa_id and class_id = st.class_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  return marksheet_json(e, st);
end $$;

-- অভিভাবক শুধু নিজের সন্তানের জামাতের রুটিন দেখবেন
create or replace function guardian_routine(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students; c classes;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'routine');
  select * into c from classes where id = st.class_id and madrasa_id = st.madrasa_id;
  return jsonb_build_object(
    'class_name', case when c.id is null then ''
                       else c.name || case when coalesce(c.section,'') <> ''
                                           then ' (' || c.section || ')' else '' end end,
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id, 'day_of_week', r.day_of_week, 'period_no', r.period_no,
        'subject', r.subject, 'teacher_name', r.teacher_name,
        'time_text', r.time_text)
        order by r.day_of_week, r.period_no, r.sort_order)
      from routine_entries r
      where r.madrasa_id = st.madrasa_id and r.class_id = st.class_id
    ), '[]'::jsonb));
end $$;

create or replace function guardian_apply_leave(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st students; v_from date; v_to date; v_id uuid;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  perform require_module(st.madrasa_id, 'leave');
  v_from := nullif(p->>'from_date','')::date;
  v_to := nullif(p->>'to_date','')::date;
  if v_from is null or v_to is null then raise exception 'ছুটির তারিখ দিন।'; end if;
  if v_to < v_from then raise exception 'শেষ তারিখ শুরুর তারিখের আগে হতে পারে না।'; end if;
  if v_to - v_from > 60 then raise exception 'একবারে সর্বোচ্চ ৬১ দিনের ছুটির আবেদন করা যাবে। মাদ্রাসায় যোগাযোগ করুন।'; end if;
  if coalesce(trim(p->>'reason'),'') = '' then raise exception 'ছুটির কারণ লিখুন।'; end if;
  if exists (select 1 from leave_applications
              where student_id = st.id and status in ('pending','approved')
                and from_date <= v_to and to_date >= v_from) then
    raise exception 'ওই তারিখে আগেই ছুটির আবেদন আছে।';
  end if;
  insert into leave_applications (madrasa_id, student_id, from_date, to_date, reason)
  values (st.madrasa_id, st.id, v_from, v_to, trim(p->>'reason'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'status', 'pending');
end $$;

create or replace function guardian_leave_list(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'leave');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', l.id, 'from_date', l.from_date, 'to_date', l.to_date,
      'reason', l.reason, 'status', l.status,
      'decision_note', l.decision_note, 'created_at', l.created_at)
      order by l.created_at desc)
    from leave_applications l
    where l.madrasa_id = st.madrasa_id and l.student_id = st.id
  ), '[]'::jsonb);
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;

-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ৫ (শেষ ধাপ):
-- বিকাশ ফি + লাইব্রেরি + গ্যালারি + ফাইল/PDF + নোটিশ +
-- শিক্ষক ও বেতন + ID কার্ড (৬ টেমপ্লেট, সাইটের দিকে) +
-- ব্যাকআপ/restore + রিপোর্ট/CSV + গেট SMS সেটিংস
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
--
-- নিয়মগুলো:
--  * বিকাশ: অভিভাবক পরিমাণ + Transaction ID + স্ক্রিনশট জমা দেন।
--    অ্যাডমিন (মুহতামিম/হিসাবরক্ষক) অনুমোদন করলে ফি পরিশোধে
--    রসিদ নম্বরসহ ধরা হয়। অনুমোদন বা বাতিল — দুই ক্ষেত্রেই
--    স্ক্রিনশট মুছে যায় (জায়গা ও গোপনীয়তা দুটোই বাঁচে)।
--  * লাইব্রেরি: বই দেওয়া/ফেরত মুহতামিম ও শিক্ষক; হিসাবরক্ষক
--    শুধু দেখতে পারেন। বই মোছা শুধু মুহতামিম।
--  * গ্যালারি/ফাইল/নোটিশ: লেখা মুহতামিম ও শিক্ষক, মোছা মুহতামিম,
--    হিসাবরক্ষক শুধু দেখা। "ওয়েবসাইটে দেখান" বন্ধ থাকলে ফাইল/নোটিশ
--    শুধু অভিভাবক লগইনে দেখায়, ওয়েবসাইটে নয়।
--  * শিক্ষক ও বেতন সংবেদনশীল: শিক্ষকের তথ্য (বেতনসহ) শুধু
--    মুহতামিম ও হিসাবরক্ষক দেখতে পারেন, শিক্ষক রোল দেখতে পারেন না।
--    শিক্ষক যোগ/সম্পাদনা/মোছা শুধু মুহতামিম; বেতন রেকর্ড করতে
--    পারেন মুহতামিম ও হিসাবরক্ষক, ভুল রেকর্ড মোছা শুধু মুহতামিম।
--    বেতন আয়-ব্যয়ে আলাদা লাইনে নিজে থেকে ব্যয় ধরা হয় —
--    ম্যানুয়াল খাতায় আবার লিখতে হয় না, দ্বিগুণ গণনা হয় না।
--    নতুন মডিউল key: teachers।
--  * ব্যাকআপ/restore ও রিপোর্ট/CSV: reports মডিউলের অধীনে।
--    ব্যাকআপ ডাউনলোড ও restore শুধু মুহতামিম। ব্যাকআপে PIN hash
--    ও session থাকে না (নিরাপত্তা) — restore-এর পর অভিভাবকদের
--    পিন আবার বসাতে হবে। restore শুধু নিজের মাদ্রাসার ডাটা
--    বদলায়; অন্য মাদ্রাসার ডাটা ছোঁয়া হয় না (সব আইডি নতুন করে
--    বসানো হয়, তাই অন্য মাদ্রাসার ব্যাকআপ এখানে বসালেও তাদের
--    ডাটা অক্ষত থাকে, শুধু এই মাদ্রাসায় কপি হয়)।
--  * গেট SMS: এখন শুধু সেটিংস। মেশিন ও গেটওয়ে সংযোগ না হওয়া
--    পর্যন্ত কোনো SMS যাবে না — পাঠানোর ভান করা হয় না,
--    পাঠানো তালিকাও খালি থাকে।
--  * মডিউল (bkash / library / gallery / files / notices /
--    teachers / reports / sms / id_card) বন্ধ থাকলে মেনুও বন্ধ,
--    ডাটাবেসের ফাংশনও বন্ধ, ওয়েবসাইটেও দেখায় না।
-- ============================================================

-- ---------- টেবিল (আগে থেকে থাকলে যেমন আছে তেমনই থাকবে) ----------
create table if not exists files (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  category_id uuid references categories(id) on delete set null,
  title text not null,
  file_url text not null,
  is_public boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists notices (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  title text not null,
  body text default '',
  is_public boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists gallery_photos (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  photo_data text not null,
  caption text default '',
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists teachers (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  name text not null,
  mobile text default '',
  designation text default '',
  monthly_salary numeric(12,2) not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists salary_payments (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  teacher_id uuid not null references teachers(id) on delete cascade,
  month text not null,
  amount numeric(12,2) not null,
  paid_on date not null default current_date,
  unique (teacher_id, month)
);
create table if not exists library_books (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  title text not null,
  author text default '',
  total_copies int not null default 1,
  created_at timestamptz not null default now()
);
create table if not exists book_loans (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  book_id uuid not null references library_books(id) on delete cascade,
  student_id uuid references students(id) on delete set null,
  borrower_name text default '',
  issued_on date not null default current_date,
  returned_on date
);
create table if not exists bkash_submissions (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  amount numeric(12,2) not null,
  trx_id text not null,
  screenshot_data text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by uuid references admin_users(id),
  created_at timestamptz not null default now()
);
create table if not exists sms_settings (
  madrasa_id uuid primary key references madrasas(id) on delete cascade,
  is_connected boolean not null default false,
  device_name text default '',
  gateway_name text default '',
  send_on_entry boolean not null default true,
  send_on_exit boolean not null default true,
  entry_message text default 'আপনার সন্তান {নাম} মাদ্রাসায় পৌঁছেছে। সময়: {সময়}',
  exit_message text default 'আপনার সন্তান {নাম} মাদ্রাসা থেকে বের হয়েছে। সময়: {সময়}'
);
create table if not exists sms_log (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid references students(id) on delete set null,
  mobile text not null,
  message text not null,
  status text not null default 'queued',
  created_at timestamptz not null default now()
);

-- ---------- ধাপ ৫-এ যোগ হওয়া কলাম ----------
alter table bkash_submissions add column if not exists fee_title text not null default '';
alter table bkash_submissions add column if not exists decided_at timestamptz;
alter table bkash_submissions add column if not exists decision_note text not null default '';
alter table bkash_submissions add column if not exists receipt_no text not null default '';
alter table book_loans add column if not exists due_on date;
alter table notices add column if not exists notice_date date not null default current_date;
alter table files add column if not exists file_name text not null default '';
alter table files add column if not exists size_bytes int not null default 0;
alter table teachers add column if not exists joining_date date;
alter table salary_payments add column if not exists note text not null default '';
alter table salary_payments add column if not exists recorded_by uuid references admin_users(id);
alter table sms_settings add column if not exists device_id text not null default '';
alter table sms_settings add column if not exists gateway_url text not null default '';

create index if not exists bkash_madrasa_status_idx on bkash_submissions (madrasa_id, status, created_at);
create index if not exists book_loans_madrasa_idx on book_loans (madrasa_id, returned_on);
create index if not exists salary_madrasa_paid_idx on salary_payments (madrasa_id, paid_on);
create index if not exists notices_madrasa_date_idx on notices (madrasa_id, notice_date);

-- সরাসরি টেবিলে কারো প্রবেশ নেই (আগের নিয়মই)
do $$
declare t text;
begin
  foreach t in array array['files','notices','gallery_photos','teachers','salary_payments',
    'library_books','book_loans','bkash_submissions','sms_settings','sms_log']
  loop
    execute format('alter table %I enable row level security', t);
    execute format('revoke all on %I from anon, authenticated', t);
  end loop;
end $$;

-- শিক্ষক ও বেতনের জন্য নতুন মডিউল key 'teachers'
insert into madrasa_modules (madrasa_id, module_key, is_enabled)
select id, 'teachers', true from madrasas
on conflict (madrasa_id, module_key) do nothing;

-- নতুন মাদ্রাসা বানালে 'teachers' মডিউলও যেন থাকে (আগের ফাংশনের হালনাগাদ)
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text;
begin
  a := require_admin(p_token, array['super_admin']);
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name) values (v_id, trim(p->>'name'));
    insert into sms_settings (madrasa_id) values (v_id);
    foreach k in array array['attendance','fees','donors','accounts','files','notices','gallery',
                             'exams','routine','leave','library','bkash','sms','reports','id_card',
                             'teachers']
    loop insert into madrasa_modules values (v_id, k, true); end loop;
  else
    v_id := (p->>'id')::uuid;
    update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name),
           is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

-- মডিউল চালু আছে কিনা (ওয়েবসাইটে দেখানো/না-দেখানোর জন্য)
create or replace function module_enabled(p_madrasa uuid, p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from madrasa_modules
                      where madrasa_id = p_madrasa and module_key = p_key
                        and not is_enabled)
$$;

-- ---------- পাবলিক ওয়েবসাইট (হালনাগাদ: মডিউল বন্ধে অংশ বন্ধ,
-- নোটিশের তারিখ, ফাইলের ক্যাটাগরি) ----------
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then return jsonb_build_object('found', true, 'active', false, 'name', m.name); end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'settings', to_jsonb(s) - 'madrasa_id',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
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
                                          'category_name', coalesce(c.name,''))
                       order by f.sort_order, f.created_at)
        from files f left join categories c on c.id = f.category_id
       where f.madrasa_id = m.id and f.is_public), '[]'::jsonb)
      else '[]'::jsonb end,
    'gallery', case when module_enabled(m.id, 'gallery') then coalesce((
      select jsonb_agg(jsonb_build_object('photo_data', photo_data, 'caption', caption)
                       order by sort_order, created_at)
        from (select * from gallery_photos where madrasa_id = m.id
              order by sort_order, created_at limit 60) g), '[]'::jsonb)
      else '[]'::jsonb end
  );
end $$;

-- ---------- ক্যাটাগরি (হালনাগাদ: ফাইলের ক্যাটাগরি kind='file') ----------
-- আয়/ব্যয়ের ক্যাটাগরি আগের মতোই (accounts মডিউল, মুহতামিম/হিসাবরক্ষক)।
-- ফাইলের ক্যাটাগরি files মডিউলের অধীনে, মুহতামিম/শিক্ষক/হিসাবরক্ষক।
create or replace function admin_list_categories(p_token uuid, p_kind text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  if coalesce(p_kind,'') = 'file' then
    a := require_admin(p_token);
    perform require_module(a.madrasa_id, 'files');
  elsif coalesce(p_kind,'') in ('income','expense') then
    a := require_admin(p_token, array['muhtamim','accountant']);
    perform require_module(a.madrasa_id, 'accounts');
  else
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'name', name)
                     order by sort_order, created_at)
    from categories where madrasa_id = a.madrasa_id and kind = p_kind
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_category(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  if coalesce(p->>'kind','') = 'file' then
    a := require_admin(p_token, array['muhtamim','teacher']);
    perform require_module(a.madrasa_id, 'files');
  elsif coalesce(p->>'kind','') in ('income','expense') then
    a := require_admin(p_token, array['muhtamim','accountant']);
    perform require_module(a.madrasa_id, 'accounts');
  else
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ক্যাটাগরির নাম দিন।'; end if;
  if exists (select 1 from categories
              where madrasa_id = a.madrasa_id and kind = p->>'kind'
                and lower(name) = lower(trim(p->>'name'))
                and id is distinct from nullif(p->>'id','')::uuid) then
    raise exception 'এই নামের ক্যাটাগরি আগেই আছে।';
  end if;
  if nullif(p->>'id','') is null then
    insert into categories (madrasa_id, kind, name, sort_order)
    values (a.madrasa_id, p->>'kind', trim(p->>'name'),
            coalesce((select max(sort_order)+1 from categories
                       where madrasa_id = a.madrasa_id and kind = p->>'kind'), 0))
    returning id into v_id;
  else
    update categories set name = trim(p->>'name')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id and kind = p->>'kind'
    returning id into v_id;
    if v_id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
    update ledger_entries set category_name = trim(p->>'name')
     where category_id = v_id and madrasa_id = a.madrasa_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_category(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_kind text;
begin
  a := require_admin(p_token);
  select kind into v_kind from categories
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_kind is null then return; end if;
  if v_kind = 'file' then
    if a.role not in ('muhtamim','teacher') then
      raise exception 'এই কাজের অনুমতি আপনার নেই।';
    end if;
    perform require_module(a.madrasa_id, 'files');
  else
    if a.role not in ('muhtamim','accountant') then
      raise exception 'এই কাজের অনুমতি আপনার নেই।';
    end if;
    perform require_module(a.madrasa_id, 'accounts');
  end if;
  delete from categories where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ============================================================
-- বিকাশ ফি
-- ============================================================
-- অভিভাবক জমা দেন: কোন ছাত্র, কোন খাত, পরিমাণ, Transaction ID,
-- স্ক্রিনশট (সংকুচিত ছবি)। বিকাশ নম্বর সেটিংস থেকে ওয়েবসাইটে দেখায়।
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
  if exists (select 1 from bkash_submissions
              where madrasa_id = st.madrasa_id and upper(trx_id) = v_trx
                and status in ('pending','approved')) then
    raise exception 'এই Transaction ID আগেই জমা হয়েছে।';
  end if;
  insert into bkash_submissions (madrasa_id, student_id, amount, trx_id,
                                 screenshot_data, fee_title)
  values (st.madrasa_id, st.id, v_amount, v_trx,
          p->>'screenshot_data', trim(p->>'fee_title'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'status', 'pending');
end $$;

-- অভিভাবক নিজের সন্তানের জমার অবস্থা দেখেন (স্ক্রিনশট ফেরত যায় না)
create or replace function guardian_bkash_list(p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'bkash');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'fee_title', fee_title, 'amount', amount, 'trx_id', trx_id,
      'status', status, 'receipt_no', receipt_no,
      'decision_note', decision_note, 'created_at', created_at,
      'decided_at', decided_at) order by created_at desc)
    from bkash_submissions where student_id = st.id
  ), '[]'::jsonb);
end $$;

-- অ্যাডমিন তালিকা: স্ক্রিনশটসহ (শুধু অপেক্ষমাণগুলোর স্ক্রিনশট থাকে)
create or replace function admin_list_bkash(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'bkash');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', b.id, 'student_id', b.student_id, 'student_name', st.name,
      'student_code', st.student_code,
      'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                        then ' ('||c.section||')' else '' end,
      'fee_title', b.fee_title, 'amount', b.amount, 'trx_id', b.trx_id,
      'screenshot_data', b.screenshot_data, 'status', b.status,
      'receipt_no', b.receipt_no, 'decision_note', b.decision_note,
      'created_at', b.created_at, 'decided_at', b.decided_at)
      order by b.created_at desc)
    from bkash_submissions b
    join students st on st.id = b.student_id
    left join classes c on c.id = st.class_id
    where b.madrasa_id = a.madrasa_id
      and (coalesce(p_status,'') = '' or b.status = p_status)
  ), '[]'::jsonb);
end $$;

-- অনুমোদন/বাতিল: অনুমোদনে ফি পরিশোধ ধরা হয় (method bkash, রসিদ নম্বর)।
-- দুই ক্ষেত্রেই স্ক্রিনশট মুছে যায়।
create or replace function admin_decide_bkash(p_token uuid, p_id uuid,
                                              p_approve boolean,
                                              p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; b bkash_submissions; v_receipt text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'bkash');
  select * into b from bkash_submissions
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending'
   for update;
  if b.id is null then
    raise exception 'জমাটা পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।';
  end if;
  if p_approve then
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount, paid_on,
                              method, receipt_no, received_by)
    values (a.madrasa_id, b.student_id,
            coalesce(nullif(b.fee_title,''), 'বিকাশ ফি'), b.amount,
            current_date, 'bkash', v_receipt, a.id);
    update bkash_submissions set status = 'approved', decided_by = a.id,
           decided_at = now(), receipt_no = v_receipt,
           decision_note = coalesce(p_note,''), screenshot_data = null
     where id = b.id;
    return jsonb_build_object('status','approved','receipt_no',v_receipt);
  else
    update bkash_submissions set status = 'rejected', decided_by = a.id,
           decided_at = now(), decision_note = coalesce(p_note,''),
           screenshot_data = null
     where id = b.id;
    return jsonb_build_object('status','rejected');
  end if;
end $$;

-- ============================================================
-- লাইব্রেরি
-- ============================================================
create or replace function admin_list_books(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'library');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', bk.id, 'title', bk.title, 'author', bk.author,
      'total_copies', bk.total_copies,
      'copies_out', coalesce(x.out_count, 0),
      'copies_available', greatest(bk.total_copies - coalesce(x.out_count,0), 0))
      order by bk.title)
    from library_books bk
    left join (select book_id, count(*) as out_count from book_loans
                where madrasa_id = a.madrasa_id and returned_on is null
                group by book_id) x on x.book_id = bk.id
    where bk.madrasa_id = a.madrasa_id
      and (coalesce(p_search,'') = '' or bk.title ilike '%'||p_search||'%'
           or bk.author ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_book(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_copies int;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'library');
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'বইয়ের নাম দিন।'; end if;
  v_copies := coalesce(nullif(p->>'total_copies','')::int, 1);
  if v_copies < 0 then raise exception 'কপির সংখ্যা ঠিক দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into library_books (madrasa_id, title, author, total_copies)
    values (a.madrasa_id, trim(p->>'title'), coalesce(p->>'author',''), v_copies)
    returning id into v_id;
  else
    if v_copies < (select count(*) from book_loans
                    where book_id = (p->>'id')::uuid and returned_on is null) then
      raise exception 'এতগুলো কপি এখন বাইরে আছে; কপির সংখ্যা তার কম করা যাবে না।';
    end if;
    update library_books set title = trim(p->>'title'),
           author = coalesce(p->>'author',''), total_copies = v_copies
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'বই পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_book(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'library');
  if exists (select 1 from book_loans
              where book_id = p_id and madrasa_id = a.madrasa_id
                and returned_on is null) then
    raise exception 'এই বই এখন কারো কাছে আছে; ফেরত এলে তারপর মোছা যাবে।';
  end if;
  delete from library_books where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- বই দেওয়া: ছাত্রকে, তারিখ ও ফেরতের তারিখসহ (না দিলে ১৪ দিন)
create or replace function admin_issue_book(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; bk library_books; st students; v_id uuid; v_out int;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'library');
  select * into bk from library_books
   where id = nullif(p->>'book_id','')::uuid and madrasa_id = a.madrasa_id
   for update;
  if bk.id is null then raise exception 'বই পাওয়া যায়নি।'; end if;
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  select count(*) into v_out from book_loans
   where book_id = bk.id and returned_on is null;
  if v_out >= bk.total_copies then
    raise exception 'এই বইয়ের সব কপি এখন বাইরে আছে।';
  end if;
  insert into book_loans (madrasa_id, book_id, student_id, borrower_name,
                          issued_on, due_on)
  values (a.madrasa_id, bk.id, st.id, st.name,
          coalesce(nullif(p->>'issued_on','')::date, current_date),
          coalesce(nullif(p->>'due_on','')::date,
                   coalesce(nullif(p->>'issued_on','')::date, current_date) + 14))
  returning id into v_id;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_return_book(p_token uuid, p_loan_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'library');
  update book_loans set returned_on = current_date
   where id = p_loan_id and madrasa_id = a.madrasa_id and returned_on is null
  returning id into v_id;
  if v_id is null then raise exception 'এই বইটা আগেই ফেরত এসেছে বা পাওয়া যায়নি।'; end if;
  return jsonb_build_object('id', v_id, 'returned_on', current_date);
end $$;

-- কার কাছে কোন বই আছে (মেয়াদ পেরোলে চিহ্নসহ), ফেরত আসাগুলোও
create or replace function admin_list_loans(p_token uuid, p_only_out boolean default true)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'library');
  return coalesce((
    select jsonb_agg(x order by x_out desc, x_due)
    from (
      select jsonb_build_object(
        'id', l.id, 'book_id', l.book_id, 'book_title', bk.title,
        'student_id', l.student_id,
        'student_name', coalesce(st.name, l.borrower_name),
        'student_code', coalesce(st.student_code,''),
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                          then ' ('||c.section||')' else '' end,
        'issued_on', l.issued_on, 'due_on', l.due_on,
        'returned_on', l.returned_on,
        'is_overdue', l.returned_on is null and l.due_on is not null
                      and l.due_on < current_date) as x,
        (l.returned_on is null) as x_out,
        coalesce(l.due_on, l.issued_on) as x_due
      from book_loans l
      join library_books bk on bk.id = l.book_id
      left join students st on st.id = l.student_id
      left join classes c on c.id = st.class_id
      where l.madrasa_id = a.madrasa_id
        and (not coalesce(p_only_out,true) or l.returned_on is null)
    ) t
  ), '[]'::jsonb);
end $$;

-- ============================================================
-- গ্যালারি (ছবি সংকুচিত data URL, ওয়েবসাইটে দেখায়)
-- ============================================================
create or replace function admin_list_gallery(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'gallery');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'photo_data', photo_data, 'caption', caption,
      'sort_order', sort_order) order by sort_order, created_at)
    from gallery_photos where madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_gallery_photo(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'gallery');
  if nullif(p->>'id','') is null then
    if coalesce(p->>'photo_data','') not like 'data:image/%' then
      raise exception 'ছবি বেছে দিন।';
    end if;
    if length(p->>'photo_data') > 400000 then
      raise exception 'ছবিটা অনেক বড়। আরেকবার ছোট করে দিন।';
    end if;
    insert into gallery_photos (madrasa_id, photo_data, caption, sort_order)
    values (a.madrasa_id, p->>'photo_data', coalesce(p->>'caption',''),
            coalesce(nullif(p->>'sort_order','')::int,
                     (select coalesce(max(sort_order)+1,0) from gallery_photos
                       where madrasa_id = a.madrasa_id)))
    returning id into v_id;
  else
    update gallery_photos set
      caption = coalesce(p->>'caption', caption),
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order),
      photo_data = case when coalesce(p->>'photo_data','') like 'data:image/%'
                        then p->>'photo_data' else photo_data end
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছবি পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_gallery_photo(p_token uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'gallery');
  delete from gallery_photos where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ============================================================
-- ফাইল / PDF (data URL, সর্বোচ্চ ২ MB; ক্যাটাগরি kind='file')
-- is_public = ওয়েবসাইটেও দেখাবে; না হলে শুধু অভিভাবক লগইনে।
-- ============================================================
create or replace function admin_list_files(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'files');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id, 'title', f.title, 'file_url', f.file_url,
      'file_name', f.file_name, 'size_bytes', f.size_bytes,
      'category_id', f.category_id, 'category_name', coalesce(c.name,''),
      'is_public', f.is_public, 'sort_order', f.sort_order,
      'created_at', f.created_at) order by f.sort_order, f.created_at)
    from files f left join categories c on c.id = f.category_id
    where f.madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_file(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_cat categories; v_data text;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'files');
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'ফাইলের শিরোনাম দিন।'; end if;
  if nullif(p->>'category_id','') is not null then
    select * into v_cat from categories
     where id = (p->>'category_id')::uuid and madrasa_id = a.madrasa_id
       and kind = 'file';
    if v_cat.id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
  end if;
  v_data := nullif(p->>'file_url','');
  if v_data is not null then
    if v_data not like 'data:%' then raise exception 'ফাইলটা ঠিকমতো আসেনি। আবার দিন।'; end if;
    -- ২ MB ফাইল base64-এ প্রায় ২.৮ MB অক্ষর হয়
    if length(v_data) > 2800000 then
      raise exception 'ফাইলটা ২ MB-এর বড়। ছোট ফাইল দিন।';
    end if;
  end if;
  if nullif(p->>'id','') is null then
    if v_data is null then raise exception 'ফাইল বেছে দিন।'; end if;
    insert into files (madrasa_id, category_id, title, file_url, file_name,
                       size_bytes, is_public, sort_order)
    values (a.madrasa_id, v_cat.id, trim(p->>'title'), v_data,
            coalesce(p->>'file_name',''),
            coalesce(nullif(p->>'size_bytes','')::int, (length(v_data)*3/4)),
            coalesce((p->>'is_public')::boolean, true),
            coalesce((select max(sort_order)+1 from files
                       where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update files set title = trim(p->>'title'), category_id = v_cat.id,
      is_public = coalesce((p->>'is_public')::boolean, is_public),
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order),
      file_url = coalesce(v_data, file_url),
      file_name = case when v_data is not null
                       then coalesce(p->>'file_name','') else file_name end,
      size_bytes = case when v_data is not null
                        then coalesce(nullif(p->>'size_bytes','')::int,
                                      (length(v_data)*3/4))
                        else size_bytes end
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ফাইল পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_file(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'files');
  delete from files where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- অভিভাবক সব ফাইল ডাউনলোড করতে পারেন (ওয়েবসাইটেরগুলোসহ)
create or replace function guardian_files(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  s := require_guardian(p_token);
  perform require_module(s.madrasa_id, 'files');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id, 'title', f.title, 'file_url', f.file_url,
      'file_name', f.file_name, 'size_bytes', f.size_bytes,
      'category_name', coalesce(c.name,''))
      order by f.sort_order, f.created_at)
    from files f left join categories c on c.id = f.category_id
    where f.madrasa_id = s.madrasa_id
  ), '[]'::jsonb);
end $$;

-- ============================================================
-- নোটিশ (ওয়েবসাইট + অভিভাবক; is_public বন্ধে শুধু অভিভাবক)
-- ============================================================
create or replace function admin_list_notices(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'title', title, 'body', body, 'notice_date', notice_date,
      'is_public', is_public, 'created_at', created_at)
      order by notice_date desc, created_at desc)
    from notices where madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_notice(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'নোটিশের শিরোনাম দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into notices (madrasa_id, title, body, notice_date, is_public)
    values (a.madrasa_id, trim(p->>'title'), coalesce(p->>'body',''),
            coalesce(nullif(p->>'notice_date','')::date, current_date),
            coalesce((p->>'is_public')::boolean, true))
    returning id into v_id;
  else
    update notices set title = trim(p->>'title'), body = coalesce(p->>'body',''),
      notice_date = coalesce(nullif(p->>'notice_date','')::date, notice_date),
      is_public = coalesce((p->>'is_public')::boolean, is_public)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'নোটিশ পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_notice(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'notices');
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function guardian_notices(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  s := require_guardian(p_token);
  perform require_module(s.madrasa_id, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'title', title, 'body', body, 'notice_date', notice_date)
      order by notice_date desc, created_at desc)
    from (select * from notices where madrasa_id = s.madrasa_id
          order by notice_date desc, created_at desc limit 30) n
  ), '[]'::jsonb);
end $$;

-- ============================================================
-- শিক্ষক ও বেতন (মডিউল teachers; বেতন সংবেদনশীল)
-- দেখা: মুহতামিম + হিসাবরক্ষক। শিক্ষক যোগ/সম্পাদনা/মোছা: মুহতামিম।
-- বেতন রেকর্ড: মুহতামিম + হিসাবরক্ষক। ভুল রেকর্ড মোছা: মুহতামিম।
-- ============================================================
create or replace function admin_list_teachers(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'teachers');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'name', t.name, 'designation', t.designation,
      'mobile', t.mobile, 'joining_date', t.joining_date,
      'monthly_salary', t.monthly_salary, 'is_active', t.is_active,
      'last_paid_month', x.last_month, 'last_paid_on', x.last_on)
      order by t.is_active desc, t.name)
    from teachers t
    left join (select teacher_id, max(month) as last_month,
                      max(paid_on) as last_on
                 from salary_payments where madrasa_id = a.madrasa_id
                group by teacher_id) x on x.teacher_id = t.id
    where t.madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_teacher(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_salary numeric;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'teachers');
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'শিক্ষকের নাম দিন।'; end if;
  v_salary := coalesce(nullif(p->>'monthly_salary','')::numeric, 0);
  if v_salary < 0 then raise exception 'বেতনের পরিমাণ ঠিক দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into teachers (madrasa_id, name, designation, mobile,
                          joining_date, monthly_salary, is_active)
    values (a.madrasa_id, trim(p->>'name'), coalesce(p->>'designation',''),
            normalize_mobile(p->>'mobile'),
            nullif(p->>'joining_date','')::date, v_salary,
            coalesce((p->>'is_active')::boolean, true))
    returning id into v_id;
  else
    update teachers set name = trim(p->>'name'),
      designation = coalesce(p->>'designation',''),
      mobile = normalize_mobile(p->>'mobile'),
      joining_date = nullif(p->>'joining_date','')::date,
      monthly_salary = v_salary,
      is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_teacher(p_token uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'teachers');
  delete from teachers where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- মাসের বেতন রেকর্ডের তালিকা
create or replace function admin_list_salaries(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'teachers');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', sp.id, 'teacher_id', sp.teacher_id, 'teacher_name', t.name,
      'designation', t.designation, 'month', sp.month, 'amount', sp.amount,
      'paid_on', sp.paid_on, 'note', sp.note) order by t.name)
    from salary_payments sp join teachers t on t.id = sp.teacher_id
    where sp.madrasa_id = a.madrasa_id and sp.month = p_month
  ), '[]'::jsonb);
end $$;

-- বেতন রেকর্ড: এক শিক্ষকের এক মাসে একটাই রেকর্ড; আবার দিলে হালনাগাদ হয়।
-- এই টাকা ম্যানুয়াল আয়-ব্যয় খাতায় লেখা হয় না — রিপোর্টে আলাদা
-- লাইনে নিজে থেকে ব্যয় ধরা হয় (নিচের summary/report হালনাগাদ)।
create or replace function admin_record_salary(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; t teachers; v_id uuid; v_amount numeric; v_month text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'teachers');
  select * into t from teachers
   where id = nullif(p->>'teacher_id','')::uuid and madrasa_id = a.madrasa_id;
  if t.id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  v_month := coalesce(nullif(p->>'month',''), to_char(current_date,'YYYY-MM'));
  if v_month !~ '^[0-9]{4}-[0-9]{2}$' then raise exception 'মাস ঠিকমতো দিন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, t.monthly_salary);
  if v_amount <= 0 then raise exception 'বেতনের পরিমাণ ঠিক দিন।'; end if;
  insert into salary_payments (madrasa_id, teacher_id, month, amount,
                               paid_on, note, recorded_by)
  values (a.madrasa_id, t.id, v_month, v_amount,
          coalesce(nullif(p->>'paid_on','')::date, current_date),
          coalesce(p->>'note',''), a.id)
  on conflict (teacher_id, month) do update
    set amount = excluded.amount, paid_on = excluded.paid_on,
        note = excluded.note, recorded_by = excluded.recorded_by
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'teacher_name', t.name,
                            'month', v_month, 'amount', v_amount);
end $$;

create or replace function admin_delete_salary(p_token uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'teachers');
  delete from salary_payments where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- আয়-ব্যয় সারাংশ ও রিপোর্ট (হালনাগাদ: বেতন আলাদা লাইনে) ----------
-- বেতন পরিশোধের তারিখ (paid_on) অনুযায়ী ব্যয় ধরা হয়। ম্যানুয়াল
-- খাতায় বেতন লেখা হয় না, তাই দ্বিগুণ গণনা নেই। যাকাত আগের মতোই আলাদা।
create or replace function admin_accounts_summary(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; s institution_settings; v_from date; v_to date;
        v_fee numeric; v_don_zakat numeric; v_don_other numeric;
        v_inc numeric; v_exp numeric; v_exp_zakat numeric; v_salary numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  select * into s from institution_settings where madrasa_id = a.madrasa_id;

  select coalesce(sum(amount),0) into v_fee from fee_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;
  select coalesce(sum(amount) filter (where fund = 'zakat'),0),
         coalesce(sum(amount) filter (where fund <> 'zakat'),0)
    into v_don_zakat, v_don_other
    from donations
   where madrasa_id = a.madrasa_id and donated_on >= v_from and donated_on < v_to;
  select coalesce(sum(amount) filter (where kind = 'income'),0),
         coalesce(sum(amount) filter (where kind = 'expense' and fund = 'general'),0),
         coalesce(sum(amount) filter (where kind = 'expense' and fund = 'zakat'),0)
    into v_inc, v_exp, v_exp_zakat
    from ledger_entries
   where madrasa_id = a.madrasa_id and entry_date >= v_from and entry_date < v_to;
  select coalesce(sum(amount),0) into v_salary from salary_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;

  return jsonb_build_object(
    'month', p_month,
    'opening_balance', coalesce(s.opening_balance, 0),
    'opening_zakat_balance', coalesce(s.opening_zakat_balance, 0),
    'cash_balance',
      coalesce(s.opening_balance, 0)
      + (select coalesce(sum(amount),0) from fee_payments where madrasa_id = a.madrasa_id)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund <> 'zakat')
      + (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'income')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general')
      - (select coalesce(sum(amount),0) from salary_payments
          where madrasa_id = a.madrasa_id),
    'zakat_balance',
      coalesce(s.opening_zakat_balance, 0)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund = 'zakat')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'),
    'month_fee_income', v_fee,
    'month_donation_other', v_don_other,
    'month_manual_income', v_inc,
    'month_general_income', v_fee + v_don_other + v_inc,
    'month_manual_expense', v_exp,
    'month_salary_expense', v_salary,
    'month_expense', v_exp + v_salary,
    'month_general_net', v_fee + v_don_other + v_inc - v_exp - v_salary,
    'month_zakat_donation', v_don_zakat,
    'month_zakat_expense', v_exp_zakat,
    'month_zakat_net', v_don_zakat - v_exp_zakat);
end $$;

create or replace function admin_accounts_report(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
        v_manual_exp numeric; v_salary numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  perform require_module(a.madrasa_id, 'reports');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  select coalesce(sum(amount),0) into v_manual_exp from ledger_entries
   where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
     and entry_date >= v_from and entry_date < v_to;
  select coalesce(sum(amount),0) into v_salary from salary_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;
  return jsonb_build_object(
    'month', p_month,
    'fee_income', (select coalesce(sum(amount),0) from fee_payments
                    where madrasa_id = a.madrasa_id
                      and paid_on >= v_from and paid_on < v_to),
    'donations', (
      select jsonb_build_object(
        'sadaqah', coalesce(sum(amount) filter (where fund = 'sadaqah'),0),
        'lillah',  coalesce(sum(amount) filter (where fund = 'lillah'),0),
        'general', coalesce(sum(amount) filter (where fund = 'general'),0),
        'zakat',   coalesce(sum(amount) filter (where fund = 'zakat'),0))
      from donations
      where madrasa_id = a.madrasa_id and donated_on >= v_from and donated_on < v_to),
    'income_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'income'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'expense_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'zakat_expense_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'manual_income', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'income'
                         and entry_date >= v_from and entry_date < v_to),
    'manual_expense', v_manual_exp,
    'salary_expense', v_salary,
    'expense', v_manual_exp + v_salary,
    'zakat_expense', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
                         and entry_date >= v_from and entry_date < v_to));
end $$;

-- ============================================================
-- রিপোর্ট / CSV ডাউনলোডের ডাটা (মডিউল reports)
-- CSV ফাইল সাইটের দিক থেকে বানানো হয় (BOMসহ, যাতে Excel-এ
-- বাংলা ঠিকমতো খোলে)। এখানে শুধু সারিগুলো দেওয়া হয়।
-- kind: students / fees / attendance / accounts
-- ============================================================
create or replace function admin_report_data(p_token uuid, p_kind text,
                                             p_month text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'reports');
  if coalesce(p_month,'') <> '' then
    begin
      v_from := (p_month || '-01')::date;
    exception when others then
      raise exception 'মাস ঠিকমতো দিন।';
    end;
    v_to := (v_from + interval '1 month')::date;
  end if;

  if p_kind = 'students' then
    return coalesce((
      select jsonb_agg(jsonb_build_object(
        'student_code', st.student_code, 'name', st.name,
        'father_name', st.father_name, 'mother_name', st.mother_name,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                          then ' ('||c.section||')' else '' end,
        'roll_no', st.roll_no, 'date_of_birth', st.date_of_birth,
        'blood_group', st.blood_group, 'guardian_name', st.guardian_name,
        'guardian_mobile', st.guardian_mobile, 'address', st.address,
        'is_active', st.is_active)
        order by c.sort_order, st.roll_no, st.name)
      from students st left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id
    ), '[]'::jsonb);

  elsif p_kind = 'fees' then
    return coalesce((
      select jsonb_agg(jsonb_build_object(
        'paid_on', fp.paid_on, 'receipt_no', fp.receipt_no,
        'student_name', st.name, 'student_code', st.student_code,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                          then ' ('||c.section||')' else '' end,
        'title', fp.title, 'method', fp.method, 'amount', fp.amount)
        order by fp.paid_on, fp.created_at)
      from fee_payments fp
      join students st on st.id = fp.student_id
      left join classes c on c.id = st.class_id
      where fp.madrasa_id = a.madrasa_id
        and (v_from is null or (fp.paid_on >= v_from and fp.paid_on < v_to))
    ), '[]'::jsonb);

  elsif p_kind = 'attendance' then
    if v_from is null then raise exception 'মাস বেছে দিন।'; end if;
    return coalesce((
      select jsonb_agg(jsonb_build_object(
        'student_name', st.name, 'student_code', st.student_code,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                          then ' ('||c.section||')' else '' end,
        'roll_no', st.roll_no,
        'present', coalesce(x.present,0), 'absent', coalesce(x.absent,0),
        'leave', coalesce(x.leave,0))
        order by c.sort_order, st.roll_no, st.name)
      from students st
      left join classes c on c.id = st.class_id
      left join (
        select student_id,
               count(*) filter (where status = 'present') as present,
               count(*) filter (where status = 'absent') as absent,
               count(*) filter (where status = 'leave') as leave
          from attendance
         where madrasa_id = a.madrasa_id
           and att_date >= v_from and att_date < v_to
         group by student_id
      ) x on x.student_id = st.id
      where st.madrasa_id = a.madrasa_id and st.is_active
    ), '[]'::jsonb);

  elsif p_kind = 'accounts' then
    if v_from is null then raise exception 'মাস বেছে দিন।'; end if;
    return coalesce((
      select jsonb_agg(row_obj order by row_date, row_kind)
      from (
        select fp.paid_on as row_date, 1 as row_kind, jsonb_build_object(
          'date', fp.paid_on, 'type', 'আয়', 'fund', 'সাধারণ',
          'category', 'ফি পরিশোধ',
          'title', st.name || ' — ' || fp.title
                   || case when fp.receipt_no <> ''
                           then ' (' || fp.receipt_no || ')' else '' end,
          'income', fp.amount, 'expense', 0) as row_obj
          from fee_payments fp join students st on st.id = fp.student_id
         where fp.madrasa_id = a.madrasa_id
           and fp.paid_on >= v_from and fp.paid_on < v_to
        union all
        select d.donated_on, 2, jsonb_build_object(
          'date', d.donated_on, 'type', 'আয়',
          'fund', case d.fund when 'zakat' then 'যাকাত' else 'সাধারণ' end,
          'category', 'অনুদান (' || case d.fund
                        when 'zakat' then 'যাকাত' when 'sadaqah' then 'সদকা'
                        when 'lillah' then 'লিল্লাহ' else 'সাধারণ' end || ')',
          'title', coalesce(nullif(d.donor_name,''),
                            (select name from donors where id = d.donor_id),
                            'নাম প্রকাশে অনিচ্ছুক')
                   || case when d.receipt_no <> ''
                           then ' (' || d.receipt_no || ')' else '' end,
          'income', d.amount, 'expense', 0)
          from donations d
         where d.madrasa_id = a.madrasa_id
           and d.donated_on >= v_from and d.donated_on < v_to
        union all
        select le.entry_date, 3, jsonb_build_object(
          'date', le.entry_date,
          'type', case le.kind when 'income' then 'আয়' else 'ব্যয়' end,
          'fund', case le.fund when 'zakat' then 'যাকাত' else 'সাধারণ' end,
          'category', coalesce(nullif(le.category_name,''), 'ম্যানুয়াল এন্ট্রি'),
          'title', le.title,
          'income', case le.kind when 'income' then le.amount else 0 end,
          'expense', case le.kind when 'expense' then le.amount else 0 end)
          from ledger_entries le
         where le.madrasa_id = a.madrasa_id
           and le.entry_date >= v_from and le.entry_date < v_to
        union all
        select sp.paid_on, 4, jsonb_build_object(
          'date', sp.paid_on, 'type', 'ব্যয়', 'fund', 'সাধারণ',
          'category', 'শিক্ষক বেতন',
          'title', t.name || ' — ' || sp.month || ' মাসের বেতন',
          'income', 0, 'expense', sp.amount)
          from salary_payments sp join teachers t on t.id = sp.teacher_id
         where sp.madrasa_id = a.madrasa_id
           and sp.paid_on >= v_from and sp.paid_on < v_to
      ) u
    ), '[]'::jsonb);
  end if;
  raise exception 'রিপোর্টের ধরন ঠিক বেছে নিন।';
end $$;

-- ============================================================
-- গেট SMS সেটিংস (মডিউল sms; শুধু মুহতামিম)
-- মেশিন ও গেটওয়ে সংযোগ না হওয়া পর্যন্ত SMS যাবে না।
-- is_connected কেউ হাতে চালু করতে পারবেন না — সংযোগের কাজ
-- পরে মেশিন বসলে হবে। পাঠানো তালিকা (sms_log) এখন খালি।
-- বার্তায় {নাম} ও {সময়} লিখলে পাঠানোর সময় বসে যাবে।
-- ============================================================
create or replace function admin_get_sms_settings(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; s sms_settings;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'sms');
  insert into sms_settings (madrasa_id) values (a.madrasa_id)
  on conflict (madrasa_id) do nothing;
  select * into s from sms_settings where madrasa_id = a.madrasa_id;
  return to_jsonb(s) - 'madrasa_id';
end $$;

create or replace function admin_save_sms_settings(p_token uuid, p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'sms');
  insert into sms_settings (madrasa_id) values (a.madrasa_id)
  on conflict (madrasa_id) do nothing;
  update sms_settings set
    device_name = coalesce(p->>'device_name', device_name),
    device_id = coalesce(p->>'device_id', device_id),
    gateway_name = coalesce(p->>'gateway_name', gateway_name),
    gateway_url = coalesce(p->>'gateway_url', gateway_url),
    send_on_entry = coalesce((p->>'send_on_entry')::boolean, send_on_entry),
    send_on_exit = coalesce((p->>'send_on_exit')::boolean, send_on_exit),
    entry_message = coalesce(nullif(trim(p->>'entry_message'),''), entry_message),
    exit_message = coalesce(nullif(trim(p->>'exit_message'),''), exit_message),
    is_connected = false
  where madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_list_sms_log(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'sms');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', l.id, 'student_name', coalesce(st.name,''),
      'mobile', l.mobile, 'message', l.message, 'status', l.status,
      'created_at', l.created_at) order by l.created_at desc)
    from (select * from sms_log where madrasa_id = a.madrasa_id
          order by created_at desc limit 100) l
    left join students st on st.id = l.student_id
  ), '[]'::jsonb);
end $$;

-- ============================================================
-- ব্যাকআপ ডাউনলোড + restore (মডিউল reports; শুধু মুহতামিম)
-- ব্যাকআপে নিজের মাদ্রাসার সব টেবিলের ডাটা থাকে, কিন্তু
-- PIN hash, session ও বিকাশের স্ক্রিনশট থাকে না (নিরাপত্তা)।
-- restore-এ নিজের মাদ্রাসার বর্তমান ডাটা মুছে ব্যাকআপের ডাটা
-- বসে; সব আইডি নতুন করে বসানো হয় বলে অন্য মাদ্রাসার ডাটা
-- কোনোভাবেই ছোঁয়া হয় না। restore-এর পর অভিভাবকদের পিন
-- আবার বসাতে হবে (পিন ব্যাকআপে ছিল না)।
-- ============================================================
create or replace function admin_backup_data(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'reports');
  select * into m from madrasas where id = a.madrasa_id;
  return jsonb_build_object(
    'format', 'madrasa-backup',
    'version', 1,
    'exported_at', now(),
    'madrasa', jsonb_build_object('slug', m.slug, 'name', m.name),
    'note', 'এই ব্যাকআপে PIN hash, session ও বিকাশের স্ক্রিনশট নেই। restore-এর পর অভিভাবকদের পিন আবার বসাতে হবে।',
    'tables', jsonb_build_object(
      'institution_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from institution_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'madrasa_modules', coalesce((select jsonb_agg(to_jsonb(x))
        from madrasa_modules x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'sms_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from sms_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'classes', coalesce((select jsonb_agg(to_jsonb(x))
        from classes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'categories', coalesce((select jsonb_agg(to_jsonb(x))
        from categories x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'students', coalesce((select jsonb_agg(to_jsonb(x) - 'guardian_pin_hash')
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
        from sms_log x where x.madrasa_id = a.madrasa_id), '[]'::jsonb)
    ));
end $$;

create or replace function admin_restore_data(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; t text; row jsonb; fk text;
  v_old uuid; v_new uuid; v_counts jsonb := '{}'::jsonb; v_n int;
  -- বাবা-টেবিল আগে (যাদের দিকে অন্য টেবিল তাকিয়ে থাকে)
  v_tables text[] := array['classes','categories','students',
    'admission_applications','class_fees','fee_payments','donors','donations',
    'ledger_entries','files','notices','gallery_photos','teachers',
    'salary_payments','exams','exam_subjects','marks','routine_entries',
    'leave_applications','library_books','book_loans','bkash_submissions',
    'attendance','sms_log'];
  -- মোছার সময় উল্টো ক্রম (সন্তান-টেবিল আগে)
  v_delete text[] := array['sms_log','attendance','bkash_submissions',
    'book_loans','library_books','leave_applications','routine_entries',
    'marks','exam_subjects','exams','salary_payments','teachers',
    'gallery_photos','notices','files','ledger_entries','donations','donors',
    'fee_payments','class_fees','admission_applications','students',
    'categories','classes'];
  v_fks text[] := array['class_id','category_id','student_id','donor_id',
    'exam_id','exam_subject_id','teacher_id','book_id','created_student_id'];
  v_admin_refs text[] := array['decided_by','received_by','marked_by',
    'created_by','recorded_by'];
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'reports');
  if coalesce(p->>'format','') <> 'madrasa-backup'
     or coalesce((p->>'version')::int, 0) <> 1
     or jsonb_typeof(p->'tables') is distinct from 'object' then
    raise exception 'এই ফাইলটা এই সিস্টেমের ব্যাকআপ নয়।';
  end if;

  create temp table if not exists restore_id_map (
    old_id uuid primary key, new_id uuid not null) on commit drop;
  delete from restore_id_map;

  -- নিজের মাদ্রাসার বর্তমান ডাটা মোছা (অন্য মাদ্রাসারটা ছোঁয়া হয় না)
  foreach t in array v_delete loop
    execute format('delete from %I where madrasa_id = $1', t)
      using a.madrasa_id;
  end loop;

  -- সেটিংস (থাকলে বদলে বসে)
  if jsonb_array_length(coalesce(p->'tables'->'institution_settings','[]'::jsonb)) > 0 then
    row := (p->'tables'->'institution_settings'->0)
           || jsonb_build_object('madrasa_id', a.madrasa_id);
    delete from institution_settings where madrasa_id = a.madrasa_id;
    insert into institution_settings
      select * from jsonb_populate_record(null::institution_settings, row);
    update madrasas set name = coalesce(nullif(row->>'name',''), name)
     where id = a.madrasa_id;
  end if;
  if jsonb_array_length(coalesce(p->'tables'->'sms_settings','[]'::jsonb)) > 0 then
    row := (p->'tables'->'sms_settings'->0)
           || jsonb_build_object('madrasa_id', a.madrasa_id,
                                 'is_connected', false);
    delete from sms_settings where madrasa_id = a.madrasa_id;
    insert into sms_settings
      select * from jsonb_populate_record(null::sms_settings, row);
  end if;
  if jsonb_array_length(coalesce(p->'tables'->'madrasa_modules','[]'::jsonb)) > 0 then
    delete from madrasa_modules where madrasa_id = a.madrasa_id;
    insert into madrasa_modules (madrasa_id, module_key, is_enabled)
      select a.madrasa_id, x->>'module_key',
             coalesce((x->>'is_enabled')::boolean, true)
        from jsonb_array_elements(p->'tables'->'madrasa_modules') x
       where coalesce(x->>'module_key','') <> ''
      on conflict (madrasa_id, module_key) do nothing;
    -- ব্যাকআপে না থাকা মডিউল চালু অবস্থায় যোগ হয়ে থাকবে
    insert into madrasa_modules (madrasa_id, module_key, is_enabled)
      select a.madrasa_id, k, true from unnest(array[
        'attendance','fees','donors','accounts','files','notices','gallery',
        'exams','routine','leave','library','bkash','sms','reports',
        'id_card','teachers']) as k
      on conflict (madrasa_id, module_key) do nothing;
  end if;

  -- বাকি টেবিল: প্রতিটা সারির আইডি নতুন, সম্পর্কগুলো নতুন আইডিতে
  foreach t in array v_tables loop
    v_n := 0;
    for row in select value from jsonb_array_elements(
                 coalesce(p->'tables'->t, '[]'::jsonb)) loop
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
      row := row - 'guardian_pin_hash' - 'pin_hash' - 'screenshot_data';
      execute format(
        'insert into %I select * from jsonb_populate_record(null::%I, $1)',
        t, t) using row;
      v_n := v_n + 1;
    end loop;
    v_counts := v_counts || jsonb_build_object(t, v_n);
  end loop;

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

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;
