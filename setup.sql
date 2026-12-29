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

-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ৬: ওয়েবসাইট টেমপ্লেট বাছাই
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
--
-- টেমপ্লেট দুটো:
--  * 'madrasa-1' = মাদ্রাসা টেমপ্লেট ১ — জামিয়া ধাঁচ (আগের সাজ, ডিফল্ট)
--  * 'madrasa-2' = মাদ্রাসা টেমপ্লেট ২ — আল-নূর ধাঁচ (মিনিমাল সবুজ-সাদা)
-- বাছাই থাকে institution_settings.site_template-এ; শুধু সুপার অ্যাডমিন
-- বদলাতে পারেন (super_set_template / নতুন মাদ্রাসা বানানোর সময়)।
-- প্রতিষ্ঠানের অ্যাডমিনের সেটিংস সেভে (admin_save_settings) এই কলাম
-- ছোঁয়া হয় না, তাই তাদের সেভে টেমপ্লেট বদলাবে না।
-- public_site এখন শিক্ষকদের নাম-পদবিও দেয় (মোবাইল/বেতন নয়),
-- যাতে টেমপ্লেট ২-এর হোমপেজে শিক্ষকবৃন্দ আসল ডেটা থেকে আসে।
-- ============================================================

-- টেমপ্লেট বাছাইয়ের কলাম (আগের সব মাদ্রাসায় ডিফল্ট টেমপ্লেট ১)
alter table institution_settings
  add column if not exists site_template text not null default 'madrasa-1'
  check (site_template in ('madrasa-1', 'madrasa-2'));

-- ---------- সুপার অ্যাডমিন: টেমপ্লেট বাছাই সেভ ----------
create or replace function super_set_template(p_token uuid, p_madrasa uuid, p_template text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  if coalesce(p_template, '') not in ('madrasa-1', 'madrasa-2') then
    raise exception 'টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  insert into institution_settings (madrasa_id, site_template)
  values (p_madrasa, p_template)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template, updated_at = now();
end $$;

-- ---------- সুপার অ্যাডমিন: তালিকায় টেমপ্লেটও দেখাবে ----------
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'site_template', coalesce((select site_template from institution_settings
                                  where madrasa_id = m.id), 'madrasa-1'),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

-- ---------- নতুন মাদ্রাসা বানানোর সময়ই টেমপ্লেট বেছে দেওয়া যাবে ----------
-- (আগের ফাংশনের হালনাগাদ; p-তে site_template না থাকলে ডিফল্ট টেমপ্লেট ১,
--  পুরনো কল — যেমন সাইট চালু/বন্ধ — টেমপ্লেট ছোঁবে না)
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text; v_tpl text;
begin
  a := require_admin(p_token, array['super_admin']);
  v_tpl := case when p->>'site_template' in ('madrasa-1', 'madrasa-2')
                then p->>'site_template' else 'madrasa-1' end;
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name, site_template)
    values (v_id, trim(p->>'name'), v_tpl);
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
    if p ? 'site_template' then
      insert into institution_settings (madrasa_id, site_template)
      values (v_id, v_tpl)
      on conflict (madrasa_id) do update
        set site_template = excluded.site_template, updated_at = now();
    end if;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

-- ---------- পাবলিক ওয়েবসাইট (হালনাগাদ: শিক্ষকদের নাম-পদবি যোগ) ----------
-- settings-এর ভিতরে site_template এমনিতেই আসে (to_jsonb(s))।
-- শিক্ষক: শুধু নাম ও পদবি, মোবাইল/বেতন কখনো নয়; 'teachers' মডিউল
-- বন্ধ থাকলে তালিকা খালি যাবে।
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
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'designation', designation)
                       order by created_at)
        from teachers where madrasa_id = m.id and is_active), '[]'::jsonb)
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

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;

-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ৭: তৃতীয় ওয়েবসাইট টেমপ্লেট
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না। step6 আগে চালানো
-- থাকতে হবে (site_template কলাম ও শিক্ষক তালিকা সেখান থেকে আসে)।
--
-- টেমপ্লেট তিনটা:
--  * 'madrasa-1' = মাদ্রাসা টেমপ্লেট ১ — জামিয়া ধাঁচ (আগের সাজ, ডিফল্ট)
--  * 'madrasa-2' = মাদ্রাসা টেমপ্লেট ২ — আল-নূর ধাঁচ (মিনিমাল সবুজ-সাদা)
--  * 'madrasa-3' = মাদ্রাসা টেমপ্লেট ৩ — দারুল হিকমা ধাঁচ (টিল-নীল)
-- বাছাই থাকে institution_settings.site_template-এ; শুধু সুপার অ্যাডমিন
-- বদলাতে পারেন (super_set_template / নতুন মাদ্রাসা বানানোর সময়)।
-- ============================================================

-- site_template-এর পুরনো চেক (শুধু ১/২) সরিয়ে তিনটাই অনুমোদন
alter table institution_settings
  add column if not exists site_template text not null default 'madrasa-1';
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'institution_settings'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) like '%site_template%'
  loop
    execute format('alter table institution_settings drop constraint %I', c.conname);
  end loop;
end $$;
alter table institution_settings
  add constraint institution_settings_site_template_check
  check (site_template in ('madrasa-1', 'madrasa-2', 'madrasa-3'));

-- ---------- সুপার অ্যাডমিন: টেমপ্লেট বাছাই সেভ (তিনটাই) ----------
create or replace function super_set_template(p_token uuid, p_madrasa uuid, p_template text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  if coalesce(p_template, '') not in ('madrasa-1', 'madrasa-2', 'madrasa-3') then
    raise exception 'টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  insert into institution_settings (madrasa_id, site_template)
  values (p_madrasa, p_template)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template, updated_at = now();
end $$;

-- ---------- নতুন মাদ্রাসা বানানোর সময়ই টেমপ্লেট ১/২/৩ বেছে দেওয়া যাবে ----------
-- (আগের ফাংশনের হালনাগাদ; p-তে site_template না থাকলে ডিফল্ট টেমপ্লেট ১,
--  পুরনো কল — যেমন সাইট চালু/বন্ধ — টেমপ্লেট ছোঁবে না)
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text; v_tpl text;
begin
  a := require_admin(p_token, array['super_admin']);
  v_tpl := case when p->>'site_template' in ('madrasa-1', 'madrasa-2', 'madrasa-3')
                then p->>'site_template' else 'madrasa-1' end;
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name, site_template)
    values (v_id, trim(p->>'name'), v_tpl);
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
    if p ? 'site_template' then
      insert into institution_settings (madrasa_id, site_template)
      values (v_id, v_tpl)
      on conflict (madrasa_id) do update
        set site_template = excluded.site_template, updated_at = now();
    end if;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;

-- ============================================================
-- ধাপ ৮: চতুর্থ ও পঞ্চম ওয়েবসাইট টেমপ্লেট (step8.sql-এর অংশ)
-- 'madrasa-4' = টেমপ্লেট ৪ — ফালাহ ধাঁচ, 'madrasa-5' = টেমপ্লেট ৫ — রহমানিয়া ধাঁচ
-- ============================================================
alter table institution_settings
  add column if not exists site_template text not null default 'madrasa-1';
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'institution_settings'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) like '%site_template%'
  loop
    execute format('alter table institution_settings drop constraint %I', c.conname);
  end loop;
end $$;
alter table institution_settings
  add constraint institution_settings_site_template_check
  check (site_template in ('madrasa-1', 'madrasa-2', 'madrasa-3', 'madrasa-4', 'madrasa-5'));

create or replace function super_set_template(p_token uuid, p_madrasa uuid, p_template text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  if coalesce(p_template, '') not in ('madrasa-1', 'madrasa-2', 'madrasa-3', 'madrasa-4', 'madrasa-5') then
    raise exception 'টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  insert into institution_settings (madrasa_id, site_template)
  values (p_madrasa, p_template)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template, updated_at = now();
end $$;

create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text; v_tpl text;
begin
  a := require_admin(p_token, array['super_admin']);
  v_tpl := case when p->>'site_template' in ('madrasa-1', 'madrasa-2', 'madrasa-3', 'madrasa-4', 'madrasa-5')
                then p->>'site_template' else 'madrasa-1' end;
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name, site_template)
    values (v_id, trim(p->>'name'), v_tpl);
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
    if p ? 'site_template' then
      insert into institution_settings (madrasa_id, site_template)
      values (v_id, v_tpl)
      on conflict (madrasa_id) do update
        set site_template = excluded.site_template, updated_at = now();
    end if;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

grant execute on all functions in schema public to anon, authenticated;

-- ============================================================
-- ধাপ ৯: সুপার অ্যাডমিনের কাজ ও পারমিশন (step9.sql-এর অংশ)
-- ============================================================
-- ============================================================
-- পাঠাঙ্গন — ধাপ ৯: সুপার অ্যাডমিনের কাজ ও পারমিশন
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না। step6–8 আগে চালানো
-- থাকতে হবে (site_template কলাম সেখান থেকে আসে)।
--
-- যা যা যোগ হলো:
--  * প্রতিষ্ঠানের ধরন (school/madrasa) ও সাবস্ক্রিপশনের মেয়াদ/অবস্থা
--  * স্কুল টেমপ্লেট school-1 … school-5 টেমপ্লেট চেকে
--  * এক ফর্মে প্রতিষ্ঠান + অ্যাডমিন অ্যাকাউন্ট + মডিউল বাছাই তৈরি
--    (super_create_institution)
--  * অ্যাডমিন অ্যাকাউন্টের তালিকা, PIN রিসেট, বন্ধ/চালু;
--    আলাদা সুপার অ্যাডমিন অ্যাকাউন্ট তৈরির ফাংশন
--  * লিডের তালিকা, নতুন লিডের সংখ্যা, দেখা হয়েছে চিহ্ন
--  * সাইট বন্ধ করলে ওই প্রতিষ্ঠানের চলতি সেশনও বন্ধ
--  * সুপার অ্যাডমিনের গুরুত্বপূর্ণ কাজের রেকর্ড (super_audit_log)
--  * আইডি কার্ড মডিউলের সার্ভার-পাশের বন্ধ-যাচাই
-- সব নতুন ফাংশনে সার্ভার পাশে super_admin যাচাই আছে।
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- প্রতিষ্ঠানের ধরন ও সাবস্ক্রিপশন ----------
alter table madrasas
  add column if not exists institution_type text not null default 'madrasa';
alter table madrasas
  add column if not exists subscription_until date;
alter table madrasas
  add column if not exists subscription_status text not null default 'active';

do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'madrasas'::regclass and contype = 'c'
       and (pg_get_constraintdef(oid) like '%institution_type%'
            or pg_get_constraintdef(oid) like '%subscription_status%')
  loop
    execute format('alter table madrasas drop constraint %I', c.conname);
  end loop;
end $$;
alter table madrasas
  add constraint madrasas_institution_type_check
  check (institution_type in ('school', 'madrasa'));
alter table madrasas
  add constraint madrasas_subscription_status_check
  check (subscription_status in ('active', 'expired'));

-- ---------- টেমপ্লেট চেকে স্কুল টেমপ্লেট ১–৫ ----------
alter table institution_settings
  add column if not exists site_template text not null default 'madrasa-1';
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'institution_settings'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) like '%site_template%'
  loop
    execute format('alter table institution_settings drop constraint %I', c.conname);
  end loop;
end $$;
alter table institution_settings
  add constraint institution_settings_site_template_check
  check (site_template in ('madrasa-1', 'madrasa-2', 'madrasa-3', 'madrasa-4', 'madrasa-5',
                           'school-1', 'school-2', 'school-3', 'school-4', 'school-5'));

-- ---------- লিড (দোকানের যোগাযোগ ফর্ম থেকে আসে; লাইভে টেবিল আগেই আছে) ----------
create table if not exists pathangon_leads (
  id uuid primary key default gen_random_uuid(),
  name text not null default '',
  institution text not null default '',
  phone text not null check (phone ~ '^01[0-9]{9}$'),
  type text not null default '',
  template text not null default '',
  created_at timestamptz not null default now()
);
alter table pathangon_leads add column if not exists seen_at timestamptz;
alter table pathangon_leads
  add column if not exists seen_by uuid references admin_users(id) on delete set null;
alter table pathangon_leads enable row level security;
-- ওয়েবসাইট শুধু লিড জমা দিতে পারবে, পড়তে/বদলাতে পারবে না
grant insert on public.pathangon_leads to anon;
do $$
begin
  if not exists (select 1 from pg_policies
                  where schemaname = 'public' and tablename = 'pathangon_leads'
                    and policyname = 'website can insert lead') then
    create policy "website can insert lead" on public.pathangon_leads
      for insert to anon with check (true);
  end if;
end $$;

-- ---------- সুপার অ্যাডমিনের কাজের রেকর্ড ----------
create table if not exists super_audit_log (
  id uuid primary key default gen_random_uuid(),
  admin_user_id uuid references admin_users(id) on delete set null,
  admin_username text not null default '',
  action text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table super_audit_log enable row level security;
revoke all on super_audit_log from anon, authenticated;

-- ---------- সাহায্যকারী ----------
create or replace function super_audit(p_admin admin_users, p_action text,
                                       p_details jsonb default '{}'::jsonb)
returns void language sql security definer set search_path = public as $$
  insert into super_audit_log (admin_user_id, admin_username, action, details)
  values (p_admin.id, p_admin.username, p_action, coalesce(p_details, '{}'::jsonb))
$$;

create or replace function valid_site_template(p_type text, p_template text)
returns boolean language sql immutable as $$
  select case
    when p_type = 'school' then
      coalesce(p_template, '') in ('school-1','school-2','school-3','school-4','school-5')
    when p_type = 'madrasa' then
      coalesce(p_template, '') in ('madrasa-1','madrasa-2','madrasa-3','madrasa-4','madrasa-5')
    else false end
$$;

create or replace function all_module_keys() returns text[]
language sql immutable as $$
  select array['attendance','fees','donors','accounts','files','notices','gallery',
               'exams','routine','leave','library','bkash','sms','reports','id_card',
               'teachers']
$$;

-- সাইট বন্ধ থাকলে প্রতিষ্ঠানের অ্যাডমিনের চলতি সেশনও কাজ করবে না
-- (সুপার অ্যাডমিনের madrasa_id null, তাদের সেশন আগের মতোই)
create or replace function session_admin(p_token uuid)
returns admin_users language sql stable security definer set search_path = public as $$
  select a.* from sessions s
    join admin_users a on a.id = s.admin_user_id
    left join madrasas m on m.id = a.madrasa_id
   where s.token = p_token and s.kind = 'admin' and s.expires_at > now() and a.is_active
     and (a.madrasa_id is null or m.is_active)
$$;

-- অভিভাবকের সেশনও সাইট বন্ধ হলে কাজ করবে না
create or replace function require_guardian(p_token uuid) returns sessions
language plpgsql stable security definer set search_path = public as $$
declare v_s sessions;
begin
  select s.* into v_s from sessions s
    join madrasas m on m.id = s.madrasa_id
   where s.token = p_token and s.kind = 'guardian' and s.expires_at > now() and m.is_active;
  if v_s.token is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  return v_s;
end $$;

create or replace function guardian_children(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  s := require_guardian(p_token);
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

-- ---------- পাবলিক ওয়েবসাইট: ধরন ও slug-ও যাবে ----------
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'designation', designation)
                       order by created_at)
        from teachers where madrasa_id = m.id and is_active), '[]'::jsonb)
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

-- ---------- আইডি কার্ড মডিউলের সার্ভার-পাশের যাচাই ----------
-- আইডি কার্ড ব্রাউজারেই বানানো হয়; খোলার আগে এই ফাংশন দিয়ে
-- সার্ভার থেকে যাচাই হবে মডিউল চালু আছে কিনা।
create or replace function admin_check_module(p_token uuid, p_key text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant','teacher']);
  if coalesce(p_key, '') <> all(all_module_keys()) then
    raise exception 'মডিউল ঠিক বেছে নিন।';
  end if;
  perform require_module(a.madrasa_id, p_key);
  return true;
end $$;

-- সেটিংসে আইডি কার্ডের টেমপ্লেট বদলাতে গেলেও মডিউল চালু থাকতে হবে
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if nullif(p->>'id_card_template','') is not null then
    perform require_module(a.madrasa_id, 'id_card');
  end if;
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

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের তালিকা ----------
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'institution_type', m.institution_type,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status,
      'subscription_effective', case
        when m.subscription_status = 'expired'
             or (m.subscription_until is not null and m.subscription_until < current_date)
        then 'expired' else 'active' end,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'admins', (select count(*) from admin_users au where au.madrasa_id = m.id),
      'site_template', coalesce((select site_template from institution_settings
                                  where madrasa_id = m.id),
                                 case when m.institution_type = 'school'
                                      then 'school-1' else 'madrasa-1' end),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

-- ---------- সুপার অ্যাডমিন: এক ফর্মে প্রতিষ্ঠান তৈরি ----------
-- p: {institution_type, name, slug, site_template,
--     admin_username, admin_display_name, admin_pin,
--     modules: {attendance: true, fees: true, ...}}
-- modules-এ না থাকলে মূল অংশ (হাজিরা/ফি/নোটিশ/শিক্ষক) চালু, বাকি বন্ধ।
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
                        subscription_until, subscription_status)
  values (v_slug, v_name, v_type,
          nullif(p->>'subscription_until','')::date,
          case when p->>'subscription_status' in ('active','expired')
               then p->>'subscription_status' else 'active' end)
  returning id into v_id;
  insert into institution_settings (madrasa_id, name, site_template)
  values (v_id, v_name, v_tpl);
  insert into sms_settings (madrasa_id) values (v_id)
  on conflict (madrasa_id) do nothing;
  foreach k in array all_module_keys() loop
    insert into madrasa_modules values (
      v_id, k,
      case when (p->'modules') ? k then coalesce((p->'modules'->>k)::boolean, false)
           else k in ('attendance','fees','notices','teachers') end);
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

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের তথ্য বদল / সাইট চালু-বন্ধ ----------
-- পুরনো কলও চলবে: {id, is_active} বা {id, name}।
-- নতুন: institution_type, subscription_until, subscription_status।
-- সাইট বন্ধ করলে ওই প্রতিষ্ঠানের সব চলতি সেশন মুছে যাবে।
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
      insert into madrasa_modules values (v_id, k, k in ('attendance','fees','notices','teachers'));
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
      subscription_until = case when p ? 'subscription_until'
                                then nullif(p->>'subscription_until','')::date
                                else subscription_until end,
      subscription_status = coalesce(nullif(p->>'subscription_status',''), subscription_status)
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

-- ---------- সুপার অ্যাডমিন: টেমপ্লেট বাছাই ----------
create or replace function super_set_template(p_token uuid, p_madrasa uuid, p_template text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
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

-- ---------- সুপার অ্যাডমিন: মডিউল চালু/বন্ধ ----------
create or replace function super_set_module(p_token uuid, p_madrasa uuid, p_key text, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  if coalesce(p_key, '') <> all(all_module_keys()) then
    raise exception 'মডিউল ঠিক বেছে নিন।';
  end if;
  select * into m from madrasas where id = p_madrasa;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  insert into madrasa_modules values (p_madrasa, p_key, p_on)
  on conflict (madrasa_id, module_key) do update set is_enabled = excluded.is_enabled;
  perform super_audit(a, 'module_set', jsonb_build_object(
    'madrasa_id', p_madrasa, 'slug', m.slug, 'module', p_key, 'is_enabled', p_on));
end $$;

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের অ্যাডমিন অ্যাকাউন্ট ----------
-- এখান থেকে সুপার অ্যাডমিন ভূমিকা দেওয়া যাবে না; তার জন্য আলাদা ফাংশন।
create or replace function super_create_admin(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; m madrasas;
  v_role text := coalesce(nullif(p->>'role',''), 'muhtamim');
  v_user text := lower(trim(coalesce(p->>'username','')));
  v_pin text := normalize_pin(coalesce(p->>'pin',''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_role not in ('muhtamim','accountant','teacher') then
    raise exception 'ভূমিকা ঠিক বেছে নিন। সুপার অ্যাডমিন অ্যাকাউন্ট আলাদা অংশ থেকে বানাতে হবে।';
  end if;
  select * into m from madrasas where id = nullif(p->>'madrasa_id','')::uuid;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  if v_user !~ '^[a-z0-9._-]{3,}$' then
    raise exception 'ব্যবহারকারীর নাম ইংরেজিতে কমপক্ষে ৩ অক্ষরের দিন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then raise exception 'PIN কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (m.id, v_user, coalesce(p->>'display_name',''), v_role,
          crypt(v_pin, gen_salt('bf')))
  returning id into v_id;
  perform super_audit(a, 'admin_create', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'admin_id', v_id,
    'username', v_user, 'role', v_role));
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই ব্যবহারকারীর নাম আগেই আছে।';
end $$;

-- ---------- সুপার অ্যাডমিন: আলাদা সুপার অ্যাডমিন অ্যাকাউন্ট ----------
create or replace function super_create_super_admin(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid;
  v_user text := lower(trim(coalesce(p->>'username','')));
  v_pin text := normalize_pin(coalesce(p->>'pin',''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_user !~ '^[a-z0-9._-]{3,}$' then
    raise exception 'ব্যবহারকারীর নাম ইংরেজিতে কমপক্ষে ৩ অক্ষরের দিন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then raise exception 'PIN কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (null, v_user, coalesce(p->>'display_name',''), 'super_admin',
          crypt(v_pin, gen_salt('bf')))
  returning id into v_id;
  perform super_audit(a, 'super_admin_create', jsonb_build_object(
    'admin_id', v_id, 'username', v_user));
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই ব্যবহারকারীর নাম আগেই আছে।';
end $$;

-- অ্যাকাউন্টের তালিকা: p_madrasa দিলে ওই প্রতিষ্ঠানের, না দিলে সুপার অ্যাডমিনদের।
-- PIN বা তার হ্যাশ কখনো ফেরত যাবে না।
create or replace function super_list_admins(p_token uuid, p_madrasa uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', au.id, 'madrasa_id', au.madrasa_id, 'username', au.username,
      'display_name', au.display_name, 'role', au.role,
      'is_active', au.is_active, 'created_at', au.created_at)
      order by au.created_at)
    from admin_users au
    where (p_madrasa is null and au.madrasa_id is null)
       or au.madrasa_id = p_madrasa), '[]'::jsonb);
end $$;

create or replace function super_reset_admin_pin(p_token uuid, p_admin uuid, p_pin text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; t admin_users; v_pin text := normalize_pin(coalesce(p_pin,''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_pin !~ '^[0-9]{4,}$' then raise exception 'PIN কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  select * into t from admin_users where id = p_admin;
  if t.id is null then raise exception 'অ্যাকাউন্ট পাওয়া যায়নি।'; end if;
  update admin_users set pin_hash = crypt(v_pin, gen_salt('bf')) where id = p_admin;
  delete from sessions where admin_user_id = p_admin;
  perform super_audit(a, 'admin_pin_reset', jsonb_build_object(
    'admin_id', p_admin, 'username', t.username, 'role', t.role,
    'madrasa_id', t.madrasa_id));
end $$;

create or replace function super_set_admin_active(p_token uuid, p_admin uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; t admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  if p_admin = a.id and not p_on then
    raise exception 'নিজের অ্যাকাউন্ট বন্ধ করা যাবে না।';
  end if;
  select * into t from admin_users where id = p_admin;
  if t.id is null then raise exception 'অ্যাকাউন্ট পাওয়া যায়নি।'; end if;
  if t.role = 'super_admin' and not p_on
     and (select count(*) from admin_users
           where role = 'super_admin' and is_active and id <> p_admin) = 0 then
    raise exception 'শেষ সুপার অ্যাডমিন অ্যাকাউন্ট বন্ধ করা যাবে না।';
  end if;
  update admin_users set is_active = p_on where id = p_admin;
  if not p_on then delete from sessions where admin_user_id = p_admin; end if;
  perform super_audit(a, 'admin_set_active', jsonb_build_object(
    'admin_id', p_admin, 'username', t.username, 'role', t.role,
    'madrasa_id', t.madrasa_id, 'is_active', p_on));
end $$;

-- ---------- সুপার অ্যাডমিন: লিড ----------
create or replace function super_list_leads(p_token uuid, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return jsonb_build_object(
    'new_count', (select count(*) from pathangon_leads where seen_at is null),
    'leads', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'name', l.name, 'institution', l.institution,
        'phone', l.phone, 'type', l.type, 'template', l.template,
        'created_at', l.created_at, 'seen_at', l.seen_at,
        'seen', l.seen_at is not null)
        order by l.created_at desc)
      from (select * from pathangon_leads
             order by created_at desc
             limit greatest(1, least(coalesce(p_limit, 100), 500))) l),
      '[]'::jsonb));
end $$;

create or replace function super_mark_lead_seen(p_token uuid, p_lead uuid,
                                                p_seen boolean default true)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; l pathangon_leads;
begin
  a := require_admin(p_token, array['super_admin']);
  update pathangon_leads
     set seen_at = case when p_seen then now() else null end,
         seen_by = case when p_seen then a.id else null end
   where id = p_lead
   returning * into l;
  if l.id is null then raise exception 'লিড পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'lead_mark_seen', jsonb_build_object(
    'lead_id', p_lead, 'phone', l.phone, 'seen', p_seen));
end $$;

-- ---------- সুপার অ্যাডমিন: কাজের রেকর্ডের তালিকা ----------
create or replace function super_list_audit(p_token uuid, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', x.id, 'admin_username', x.admin_username, 'action', x.action,
      'details', x.details, 'created_at', x.created_at)
      order by x.created_at desc)
    from (select * from super_audit_log
           order by created_at desc
           limit greatest(1, least(coalesce(p_limit, 100), 500))) x),
    '[]'::jsonb);
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;
-- সাহায্যকারী ফাংশন বাইরে থেকে ডাকা যাবে না
revoke execute on function super_audit(admin_users, text, jsonb) from anon, authenticated;
revoke execute on function valid_site_template(text, text) from anon, authenticated;
revoke execute on function all_module_keys() from anon, authenticated;

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১০: SMS-ডিটেক্ট পেমেন্ট (বিকাশ/নগদ)
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না। step9 আগে চালানো
-- থাকতে হবে (require_admin, super_audit_log সেখান থেকে আসে)।
--
-- যা যা যোগ হলো:
--  * পেমেন্ট অর্ডার (pathangon_payment_orders) — দাম সার্ভারেই হিসাব,
--    ক্লায়েন্টের পাঠানো amount বিশ্বাস করা হয় না
--  * মালিকের ফোন থেকে ফরোয়ার্ড হওয়া পেমেন্ট SMS
--    (pathangon_payment_sms) — শুধু অফিসিয়াল sender (bKash/16247/
--    Nagad/16167) হলেই অর্ডারের সঙ্গে মেলানো হয়
--  * SMS ফরোয়ার্ড করা ডিভাইস (pathangon_payment_devices) —
--    সিক্রেট শুধু hash (sha256) আকারে থাকে, একবারই দেখানো হয়
--  * মেলানো হয় তিনটা জিনিস একসঙ্গে: যে নম্বর থেকে টাকা পাঠানো
--    হয়েছে (কাস্টমার TrxID-এর সঙ্গে দেয়) + TrxID + পরিমাণ;
--    অন্যের TrxID বসালে নম্বর মিলবে না বলে আটকে যাবে
--  * anon RPC: payment_create_order, payment_submit_trx,
--    payment_order_status, payment_ingest_sms (ডিভাইস সিক্রেট লাগে)
--  * সুপার অ্যাডমিন RPC: super_payment_list, super_payment_decide,
--    super_payment_device_create (ভিতরে super_admin যাচাই হয়)
--  * প্রত্যেক প্রতিষ্ঠানের নির্দিষ্ট আইডি madrasas.public_code
--    (PA-1001 ধাঁচ; পুরনোগুলোতে backfill, নতুনে trigger-এ অটো)
--  * অর্ডারে product (website/app/both) ও order_type (new/renewal);
--    কোড দিয়ে renewal অর্ডার, matched/approve হলে সাবস্ক্রিপশনের
--    মেয়াদ একবারই অটো বাড়ে (monthly ১ মাস / yearly ১ বছর)
--  * anon RPC payment_lookup_institution (কোড দিয়ে নাম/ধরন),
--    প্রতিষ্ঠান অ্যাডমিনের admin_subscription_status ও
--    admin_payment_create_order (শুধু muhtamim, অর্থাৎ প্রতিষ্ঠান অ্যাডমিন)
-- টেবিলে anon/authenticated-এর সরাসরি অ্যাক্সেস নেই (RLS চালু,
-- কোনো policy নেই) — সব কাজ security definer RPC দিয়ে।
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- প্রতিষ্ঠানের নির্দিষ্ট আইডি (public_code, PA-1001 ধাঁচ) ----------
alter table madrasas add column if not exists public_code text;
create sequence if not exists pathangon_institution_code_seq start with 1001;

-- নতুন প্রতিষ্ঠান তৈরিতে (super_create_institution হোক বা অন্য পথ)
-- public_code খালি থাকলে trigger অটো বসিয়ে দেয়
create or replace function institution_public_code_assign()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare v_code text;
begin
  if new.public_code is null or trim(new.public_code) = '' then
    loop
      v_code := 'PA-' || nextval('pathangon_institution_code_seq');
      exit when not exists (select 1 from madrasas
                             where public_code = v_code and id <> new.id);
    end loop;
    new.public_code := v_code;
  else
    new.public_code := upper(trim(new.public_code));
  end if;
  return new;
end $$;
drop trigger if exists madrasas_public_code_trigger on madrasas;
create trigger madrasas_public_code_trigger
  before insert or update of public_code on madrasas
  for each row execute function institution_public_code_assign();

-- পুরনো প্রতিষ্ঠানগুলোতে backfill (তৈরির ক্রমে PA-1001 থেকে);
-- sequence-কে বিদ্যমান সর্বোচ্চ কোডের পরে বসানো হয়, যাতে
-- নতুন কোড পুরনোর সঙ্গে না মেলে। আবার চালালে কিছু বদলায় না।
do $$
declare
  r record;
  v_base int;
  v_seq_last bigint;
  v_seq_called boolean;
begin
  select coalesce(max(substring(public_code from 4)::int), 1000)
    into v_base from madrasas where public_code ~ '^PA-[0-9]+$';
  select last_value, is_called into v_seq_last, v_seq_called
    from pathangon_institution_code_seq;
  perform setval('pathangon_institution_code_seq',
                 greatest(v_base,
                          case when v_seq_called then v_seq_last
                               else v_seq_last - 1 end),
                 true);
  for r in select id from madrasas
            where public_code is null or trim(public_code) = ''
            order by created_at, id
  loop
    update madrasas
       set public_code = 'PA-' || nextval('pathangon_institution_code_seq')
     where id = r.id;
  end loop;
end $$;
create unique index if not exists madrasas_public_code_key
  on madrasas (public_code);
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'madrasas'::regclass and contype = 'c'
       and conname = 'madrasas_public_code_check'
  loop
    execute format('alter table madrasas drop constraint %I', c.conname);
  end loop;
end $$;
alter table madrasas
  add constraint madrasas_public_code_check
  check (public_code ~ '^PA-[0-9]+$');
alter table madrasas alter column public_code set not null;
revoke all on sequence pathangon_institution_code_seq
  from public, anon, authenticated;

-- ---------- টেবিল: ডিভাইস ----------
create table if not exists pathangon_payment_devices (
  id uuid primary key default gen_random_uuid(),
  name text not null default '',
  secret_hash text not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz
);
alter table pathangon_payment_devices
  add column if not exists name text not null default '';
alter table pathangon_payment_devices
  add column if not exists secret_hash text;
alter table pathangon_payment_devices
  add column if not exists active boolean not null default true;
alter table pathangon_payment_devices
  add column if not exists created_at timestamptz not null default now();
alter table pathangon_payment_devices
  add column if not exists last_seen_at timestamptz;
create unique index if not exists pathangon_payment_devices_secret_hash_key
  on pathangon_payment_devices (secret_hash);

-- ---------- টেবিল: SMS ----------
-- matched_order_id-র foreign key অর্ডার টেবিল তৈরির পর যোগ হয় (নিচে),
-- কারণ দুই টেবিল একে অপরকে নির্দেশ করে।
create table if not exists pathangon_payment_sms (
  id uuid primary key default gen_random_uuid(),
  sender text not null default '',
  body text not null default '',
  parsed_amount int,
  parsed_trx_id text,
  parsed_sender_number text,
  is_official boolean not null default false,
  received_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  matched_order_id uuid
);
alter table pathangon_payment_sms
  add column if not exists sender text not null default '';
alter table pathangon_payment_sms
  add column if not exists body text not null default '';
alter table pathangon_payment_sms add column if not exists parsed_amount int;
alter table pathangon_payment_sms add column if not exists parsed_trx_id text;
alter table pathangon_payment_sms
  add column if not exists parsed_sender_number text;
alter table pathangon_payment_sms
  add column if not exists is_official boolean not null default false;
alter table pathangon_payment_sms
  add column if not exists received_at timestamptz not null default now();
alter table pathangon_payment_sms
  add column if not exists created_at timestamptz not null default now();
alter table pathangon_payment_sms add column if not exists matched_order_id uuid;

-- একই TrxID-র অফিসিয়াল SMS দুইবার নয় (ডুপ্লিকেট ফরোয়ার্ড আটকায়)।
-- ব্যক্তিগত নম্বর থেকে আসা ভুয়া SMS এই index-এর বাইরে রাখা হয়েছে,
-- যাতে ভুয়া SMS আগে এসে আসল অফিসিয়াল SMS-কে আটকে দিতে না পারে।
create unique index if not exists pathangon_payment_sms_official_trx_key
  on pathangon_payment_sms (parsed_trx_id)
  where parsed_trx_id is not null and is_official;
create index if not exists pathangon_payment_sms_trx_idx
  on pathangon_payment_sms (parsed_trx_id)
  where parsed_trx_id is not null;
create index if not exists pathangon_payment_sms_received_idx
  on pathangon_payment_sms (received_at desc);

-- ---------- টেবিল: অর্ডার ----------
create table if not exists pathangon_payment_orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique,
  institution_id uuid
    constraint pathangon_payment_orders_institution_fk
    references madrasas(id) on delete set null,
  institution_name text not null default '',
  contact_name text not null default '',
  -- লগইন করা অ্যাডমিনের renewal অর্ডারে ফোন নাও থাকতে পারে (null)
  phone text check (phone is null or phone ~ '^01[0-9]{9}$'),
  product text not null default 'both'
    check (product in ('website', 'app', 'both')),
  order_type text not null default 'new'
    check (order_type in ('new', 'renewal')),
  package text not null check (package in ('small', 'medium', 'large')),
  billing text not null check (billing in ('monthly', 'yearly')),
  amount int not null check (amount > 0),
  trx_id text,
  -- যে নম্বর থেকে টাকা পাঠানো হয়েছে (কাস্টমার TrxID-এর সঙ্গে দেয়)
  sender_number text
    check (sender_number is null or sender_number ~ '^01[0-9]{9}$'),
  status text not null default 'created'
    check (status in ('created', 'submitted', 'matched',
                      'amount_mismatch', 'sender_mismatch',
                      'rejected', 'approved')),
  matched_sms_id uuid
    constraint pathangon_payment_orders_matched_sms_fk
    references pathangon_payment_sms(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  decided_by uuid
    constraint pathangon_payment_orders_decided_by_fk
    references admin_users(id) on delete set null,
  decided_at timestamptz,
  note text,
  subscription_applied_at timestamptz,
  subscription_extended_until date
);
alter table pathangon_payment_orders
  add column if not exists order_code text;
alter table pathangon_payment_orders
  add column if not exists institution_name text not null default '';
alter table pathangon_payment_orders
  add column if not exists contact_name text not null default '';
alter table pathangon_payment_orders add column if not exists phone text;
alter table pathangon_payment_orders add column if not exists package text;
alter table pathangon_payment_orders add column if not exists billing text;
alter table pathangon_payment_orders add column if not exists amount int;
alter table pathangon_payment_orders add column if not exists trx_id text;
alter table pathangon_payment_orders
  add column if not exists sender_number text;
alter table pathangon_payment_orders
  add column if not exists status text not null default 'created';
alter table pathangon_payment_orders add column if not exists matched_sms_id uuid;
alter table pathangon_payment_orders
  add column if not exists created_at timestamptz not null default now();
alter table pathangon_payment_orders
  add column if not exists updated_at timestamptz not null default now();
alter table pathangon_payment_orders add column if not exists decided_by uuid;
alter table pathangon_payment_orders add column if not exists decided_at timestamptz;
alter table pathangon_payment_orders add column if not exists note text;
alter table pathangon_payment_orders add column if not exists institution_id uuid;
alter table pathangon_payment_orders
  add column if not exists product text not null default 'both';
alter table pathangon_payment_orders
  add column if not exists order_type text not null default 'new';
alter table pathangon_payment_orders
  add column if not exists subscription_applied_at timestamptz;
alter table pathangon_payment_orders
  add column if not exists subscription_extended_until date;
alter table pathangon_payment_orders alter column phone drop not null;

create unique index if not exists pathangon_payment_orders_order_code_key
  on pathangon_payment_orders (order_code);
create index if not exists pathangon_payment_orders_trx_idx
  on pathangon_payment_orders (trx_id) where trx_id is not null;
create index if not exists pathangon_payment_orders_status_idx
  on pathangon_payment_orders (status, created_at desc);
create index if not exists pathangon_payment_orders_phone_idx
  on pathangon_payment_orders (phone, created_at desc);
create index if not exists pathangon_payment_orders_institution_idx
  on pathangon_payment_orders (institution_id)
  where institution_id is not null;

-- চেকগুলো নাম ধরে আবার বসানো (আগের আংশিক চালানো থাকলেও ঠিক থাকে)
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'pathangon_payment_orders'::regclass and contype = 'c'
       and conname in ('pathangon_payment_orders_phone_check',
                       'pathangon_payment_orders_package_check',
                       'pathangon_payment_orders_billing_check',
                       'pathangon_payment_orders_amount_check',
                       'pathangon_payment_orders_status_check',
                       'pathangon_payment_orders_sender_number_check',
                       'pathangon_payment_orders_product_check',
                       'pathangon_payment_orders_order_type_check')
  loop
    execute format('alter table pathangon_payment_orders drop constraint %I',
                   c.conname);
  end loop;
end $$;
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_phone_check
  check (phone is null or phone ~ '^01[0-9]{9}$');
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_product_check
  check (product in ('website', 'app', 'both'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_order_type_check
  check (order_type in ('new', 'renewal'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_package_check
  check (package in ('small', 'medium', 'large'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_billing_check
  check (billing in ('monthly', 'yearly'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_amount_check
  check (amount > 0);
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_sender_number_check
  check (sender_number is null or sender_number ~ '^01[0-9]{9}$');
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_status_check
  check (status in ('created', 'submitted', 'matched',
                    'amount_mismatch', 'sender_mismatch',
                    'rejected', 'approved'));

-- দুই টেবিলের পারস্পরিক foreign key (না থাকলে যোগ)
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_orders_matched_sms_fk'
                    and conrelid = 'pathangon_payment_orders'::regclass) then
    alter table pathangon_payment_orders
      add constraint pathangon_payment_orders_matched_sms_fk
      foreign key (matched_sms_id)
      references pathangon_payment_sms(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_sms_matched_order_fk'
                    and conrelid = 'pathangon_payment_sms'::regclass) then
    alter table pathangon_payment_sms
      add constraint pathangon_payment_sms_matched_order_fk
      foreign key (matched_order_id)
      references pathangon_payment_orders(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_orders_institution_fk'
                    and conrelid = 'pathangon_payment_orders'::regclass) then
    alter table pathangon_payment_orders
      add constraint pathangon_payment_orders_institution_fk
      foreign key (institution_id)
      references madrasas(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_orders_decided_by_fk'
                    and conrelid = 'pathangon_payment_orders'::regclass) then
    alter table pathangon_payment_orders
      add constraint pathangon_payment_orders_decided_by_fk
      foreign key (decided_by)
      references admin_users(id) on delete set null;
  end if;
end $$;

-- ---------- RLS: সরাসরি টেবিল অ্যাক্সেস কারো নয় ----------
alter table pathangon_payment_orders enable row level security;
alter table pathangon_payment_sms enable row level security;
alter table pathangon_payment_devices enable row level security;
revoke all on pathangon_payment_orders from public, anon, authenticated;
revoke all on pathangon_payment_sms from public, anon, authenticated;
revoke all on pathangon_payment_devices from public, anon, authenticated;

-- ---------- সাহায্যকারী (বাইরে থেকে ডাকা যাবে না) ----------

-- মোবাইল নম্বর স্বাভাবিক করা: +8801… / 8801… / ফাঁক-ড্যাশসহ এলে
-- 01… আকারে; ঠিক আকার না হলে null
create or replace function payment_normalize_number(p_number text)
returns text language plpgsql immutable as $$
declare
  v text := regexp_replace(coalesce(p_number, ''), '[^0-9+]', '', 'g');
begin
  if v like '+880%' then
    v := '0' || substr(v, 5);
  elsif v like '8801%' and length(v) = 13 then
    v := '0' || substr(v, 4);
  end if;
  return case when v ~ '^01[0-9]{9}$' then v end;
end $$;

-- দাম সার্ভারেই ঠিক হয়; package/billing ভুল হলে null
create or replace function payment_package_amount(p_package text, p_billing text)
returns int language sql immutable as $$
  select case
    when p_package = 'small'  and p_billing = 'monthly' then 590
    when p_package = 'small'  and p_billing = 'yearly'  then 5000
    when p_package = 'medium' and p_billing = 'monthly' then 890
    when p_package = 'medium' and p_billing = 'yearly'  then 8000
    when p_package = 'large'  and p_billing = 'monthly' then 1390
    when p_package = 'large'  and p_billing = 'yearly'  then 13000
  end
$$;

create or replace function payment_status_message(p_status text)
returns text language sql immutable as $$
  select case p_status
    when 'created' then
      'অর্ডার তৈরি হয়েছে। টাকা পাঠিয়ে পাঠানো নম্বর ও TrxID দিন।'
    when 'submitted' then
      'নম্বর ও TrxID পাওয়া গেছে। পেমেন্টের SMS এলে যাচাই সম্পন্ন হবে, একটু অপেক্ষা করুন।'
    when 'matched' then
      'পেমেন্ট যাচাই সম্পন্ন হয়েছে। ধন্যবাদ!'
    when 'amount_mismatch' then
      'পাঠানো টাকার পরিমাণ অর্ডারের পরিমাণের সঙ্গে মেলেনি। আমাদের সঙ্গে যোগাযোগ করুন।'
    when 'sender_mismatch' then
      'যে নম্বর থেকে টাকা পাঠানো হয়েছে, সেই নম্বরটি মেলেনি। সঠিক নম্বর ও TrxID দিয়ে আবার জমা দিন, অথবা আমাদের সঙ্গে যোগাযোগ করুন।'
    when 'rejected' then
      'এই অর্ডারটি বাতিল করা হয়েছে। আমাদের সঙ্গে যোগাযোগ করুন।'
    when 'approved' then
      'পেমেন্ট অনুমোদন করা হয়েছে। ধন্যবাদ!'
    else 'অর্ডারের অবস্থা জানা যায়নি।'
  end
$$;

-- renewal অর্ডার matched/approved হলে প্রতিষ্ঠানের সাবস্ক্রিপশনের
-- মেয়াদ একবারই বাড়ে: max(আজ, বর্তমান মেয়াদ) থেকে monthly ১ মাস,
-- yearly ১ বছর (ঢাকার তারিখ অনুযায়ী)। subscription_applied_at
-- পতাকা দুইবার বাড়া আটকায় (matched-এর পর approve হলেও নয়)।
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
  update madrasas
     set subscription_until =
           (greatest(v_today, coalesce(subscription_until, v_today))
            + case when o.billing = 'yearly'
                   then interval '1 year' else interval '1 month' end)::date,
         subscription_status = 'active'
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

-- অর্ডার বসানোর সাধারণ অংশ (পাবলিক ও অ্যাডমিন দুই পথেই);
-- দাম এখানেই সার্ভারে হিসাব হয়, অর্ডার কোডও এখানে তৈরি হয়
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

-- অর্ডারের trx_id দিয়ে অফিসিয়াল SMS খুঁজে মেলানোর চেষ্টা।
-- তিনটা জিনিস একসঙ্গে মিলতে হবে: পাঠানো নম্বর (অর্ডারের
-- sender_number = SMS-এর parsed_sender_number) + TrxID + পরিমাণ।
-- SMS না থাকলে 'submitted' (অপেক্ষা), নম্বর না মিললে
-- 'sender_mismatch' (SMS এই অর্ডারে বাঁধা হয় না, যাতে অন্যের
-- TrxID বসিয়ে আসল মালিককে আটকানো না যায়), পরিমাণ না মিললে
-- 'amount_mismatch', তিনটাই মিললে 'matched'।
-- অর্ডারের নতুন status ফেরত দেয়।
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
       set status = v_status, matched_sms_id = null, updated_at = now()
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
       set status = v_status, matched_sms_id = null, updated_at = now()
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
     set status = v_status, matched_sms_id = s.id, updated_at = now()
   where id = o.id;
  if v_status = 'matched' then
    perform payment_apply_subscription(o.id);
  end if;
  return v_status;
end $$;

-- সুপার অ্যাডমিনের কাজের রেকর্ড (super_audit থাকলেই লেখা হয়)
create or replace function payment_audit(p_admin admin_users, p_action text,
                                         p_details jsonb)
returns void language plpgsql security definer
set search_path = public, extensions as $$
begin
  if to_regprocedure('super_audit(admin_users,text,jsonb)') is not null then
    execute 'select super_audit($1, $2, $3)'
      using p_admin, p_action, coalesce(p_details, '{}'::jsonb);
  end if;
end $$;

-- ---------- পাবলিক RPC: অর্ডার তৈরি ----------
-- p_product: website/app/both (default both)।
-- p_institution_code দিলে renewal অর্ডার: প্রতিষ্ঠান মিলিয়ে
-- institution_id ও প্রতিষ্ঠানের আসল নাম বসে; কোড ভুল হলে এরর।
-- পুরনো ৫-প্যারামিটার ডাকও চলবে (বাকি দুটোর default আছে)।
drop function if exists
  payment_create_order(text, text, text, text, text);
create or replace function payment_create_order(
  p_institution text, p_contact text, p_phone text,
  p_package text, p_billing text,
  p_product text default 'both',
  p_institution_code text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_institution text := trim(coalesce(p_institution, ''));
  v_contact text := trim(coalesce(p_contact, ''));
  v_phone text := payment_normalize_number(p_phone);
  v_package text := lower(trim(coalesce(p_package, '')));
  v_billing text := lower(trim(coalesce(p_billing, '')));
  v_product text := lower(trim(coalesce(nullif(p_product, ''), 'both')));
  v_code text := upper(trim(coalesce(p_institution_code, '')));
  m madrasas;
begin
  if v_code <> '' then
    select * into m from madrasas where public_code = v_code;
    if m.id is null then
      raise exception 'প্রতিষ্ঠানের আইডি ঠিক নয়। আইডি যাচাই করে আবার দিন।';
    end if;
    v_institution := m.name;
  end if;
  if v_institution = '' or length(v_institution) > 200 then
    raise exception 'প্রতিষ্ঠানের নাম দিন।';
  end if;
  if v_contact = '' or length(v_contact) > 200 then
    raise exception 'যোগাযোগের ব্যক্তির নাম দিন।';
  end if;
  if v_phone is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if payment_package_amount(v_package, v_billing) is null then
    raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।';
  end if;
  if v_product not in ('website', 'app', 'both') then
    raise exception 'পণ্য ঠিক বেছে নিন (website/app/both)।';
  end if;
  return payment_insert_order(
    m.id, v_institution, v_contact, v_phone, v_package, v_billing,
    v_product,
    case when m.id is not null then 'renewal' else 'new' end,
    m.public_code);
end $$;

-- ---------- পাবলিক RPC: কোড দিয়ে প্রতিষ্ঠান খোঁজা ----------
-- শুধু নাম/ধরন/কোড; ফোন বা অন্য তথ্য নয়। ভুল কোডে found=false।
create or replace function payment_lookup_institution(p_code text)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  v_code text := upper(trim(coalesce(p_code, '')));
  m madrasas;
begin
  if v_code !~ '^PA-[0-9]+$' then
    return jsonb_build_object('found', false, 'institution_name', null,
                              'institution_type', null, 'public_code', null);
  end if;
  select * into m from madrasas where public_code = v_code;
  if m.id is null then
    return jsonb_build_object('found', false, 'institution_name', null,
                              'institution_type', null, 'public_code', null);
  end if;
  return jsonb_build_object(
    'found', true,
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code);
end $$;

-- ---------- প্রতিষ্ঠান অ্যাডমিন: সাবস্ক্রিপশনের অবস্থা ----------
-- শুধু muhtamim (প্রতিষ্ঠান অ্যাডমিন); accountant, teacher,
-- guardian ও super_admin আটকাবে
-- (require_admin সেশন ও ভূমিকা দুটোই যাচাই করে)
create or replace function admin_subscription_status(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_status text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  v_status := case
    when m.subscription_status = 'expired'
         or (m.subscription_until is not null
             and m.subscription_until < v_today)
    then 'expired' else 'active' end;
  return jsonb_build_object(
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code,
    'subscription_expires_at', m.subscription_until,
    'days_left', case when m.subscription_until is null then null
                      else m.subscription_until - v_today end,
    'status', v_status,
    'message_bn', case when v_status = 'expired'
                       then 'সাবস্ক্রিপশনের মেয়াদ শেষ। নবায়ন করুন।'
                       else 'সাবস্ক্রিপশন চালু আছে।' end);
end $$;

-- ---------- প্রতিষ্ঠান অ্যাডমিন: renewal অর্ডার ----------
create or replace function admin_payment_create_order(
  p_token uuid, p_package text, p_billing text,
  p_product text default 'both')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  v_package text := lower(trim(coalesce(p_package, '')));
  v_billing text := lower(trim(coalesce(p_billing, '')));
  v_product text := lower(trim(coalesce(nullif(p_product, ''), 'both')));
  v_phone text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  if payment_package_amount(v_package, v_billing) is null then
    raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।';
  end if;
  if v_product not in ('website', 'app', 'both') then
    raise exception 'পণ্য ঠিক বেছে নিন (website/app/both)।';
  end if;
  -- প্রতিষ্ঠানের সেটিংসে ঠিক ফোন থাকলে অর্ডারে যাবে, না হলে null
  select payment_normalize_number(phone) into v_phone
    from institution_settings where madrasa_id = m.id;
  return payment_insert_order(
    m.id, m.name,
    coalesce(nullif(trim(a.display_name), ''), a.username),
    v_phone, v_package, v_billing, v_product, 'renewal', m.public_code);
end $$;

-- ---------- পাবলিক RPC: পাঠানো নম্বর + TrxID জমা ও মেলানো ----------
-- কাস্টমার যে নম্বর থেকে টাকা পাঠিয়েছে সেই নম্বর আর TrxID দুটোই
-- দেয়; SMS-এর সঙ্গে নম্বর + TrxID + পরিমাণ তিনটাই মিললেই matched।
-- পুরনো ২-প্যারামিটার রূপ ফেলে দেওয়া হয়, যাতে নম্বর ছাড়া ডাক
-- কোনোভাবেই মেলাতে না পারে।
drop function if exists payment_submit_trx(uuid, text);
create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_trx text := upper(regexp_replace(coalesce(p_trx_id, ''),
                                     '[^A-Za-z0-9]', '', 'g'));
  v_sender text := payment_normalize_number(p_sender_number);
  v_status text;
begin
  if v_trx !~ '^[A-Z0-9]{6,20}$' then
    raise exception 'সঠিক TrxID দিন।';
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
     and o.status in ('matched', 'approved',
                      'amount_mismatch', 'sender_mismatch') then
    return jsonb_build_object(
      'order_id', o.id, 'status', o.status, 'amount', o.amount,
      'sender_number', o.sender_number,
      'message_bn', payment_status_message(o.status));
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
    'message_bn', payment_status_message(v_status));
end $$;

-- ---------- পাবলিক RPC: অর্ডারের অবস্থা (ব্যক্তিগত তথ্য নয়) ----------
create or replace function payment_order_status(p_order_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare o pathangon_payment_orders;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;
  return jsonb_build_object(
    'order_id', o.id,
    'order_code', o.order_code,
    'status', o.status,
    'amount', o.amount,
    'package', o.package,
    'billing', o.billing,
    'product', o.product,
    'order_type', o.order_type,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_status_message(o.status));
end $$;

-- ---------- ডিভাইস RPC: SMS জমা ও মেলানো ----------
-- বিকাশ: "You have received Tk 590.00 from 01XXXXXXXXX. Fee Tk 0.00.
--         Balance Tk ... TrxID ABC123XYZ at ..."
-- নগদ:  "Money Received. Amount: Tk 590.00 Sender: 01... TxnID: ..."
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
     is_official, received_at)
  values (v_sender, v_body, v_parsed_amount, v_trx, v_sender_number,
          v_official, coalesce(p_received_at, now()))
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
  v_is_received := v_body ~* '(received|cash[[:space:]]*in)';
  if v_official and v_is_received and v_trx is not null then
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

-- ---------- সুপার অ্যাডমিন: অর্ডার + SMS + ডিভাইস তালিকা ----------
create or replace function super_payment_list(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return jsonb_build_object(
    'orders', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'order_code', x.order_code,
        'institution_name', x.institution_name,
        'contact_name', x.contact_name, 'phone', x.phone,
        'package', x.package, 'billing', x.billing,
        'product', x.product, 'order_type', x.order_type,
        'institution_id', x.institution_id,
        'institution_public_code', pm.public_code,
        'amount', x.amount, 'trx_id', x.trx_id,
        'sender_number', x.sender_number, 'status', x.status,
        'subscription_applied_at', x.subscription_applied_at,
        'subscription_extended_until', x.subscription_extended_until,
        'matched_sms_id', x.matched_sms_id,
        'matched_sms_amount', s.parsed_amount,
        'matched_sms_sender_number', s.parsed_sender_number,
        'created_at', x.created_at, 'updated_at', x.updated_at,
        'decided_by', x.decided_by,
        'decided_by_username', au.username,
        'decided_at', x.decided_at, 'note', x.note)
        order by x.created_at desc)
      from (select * from pathangon_payment_orders
             order by created_at desc limit 200) x
      left join pathangon_payment_sms s on s.id = x.matched_sms_id
      left join madrasas pm on pm.id = x.institution_id
      left join admin_users au on au.id = x.decided_by),
      '[]'::jsonb),
    'sms', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'sender', x.sender, 'body', x.body,
        'parsed_amount', x.parsed_amount,
        'parsed_trx_id', x.parsed_trx_id,
        'parsed_sender_number', x.parsed_sender_number,
        'is_official', x.is_official,
        'received_at', x.received_at, 'created_at', x.created_at,
        'matched_order_id', x.matched_order_id)
        order by x.received_at desc)
      from (select * from pathangon_payment_sms
             order by received_at desc limit 200) x),
      '[]'::jsonb),
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'active', x.active,
        'created_at', x.created_at, 'last_seen_at', x.last_seen_at)
        order by x.created_at desc)
      from pathangon_payment_devices x),
      '[]'::jsonb));
end $$;

-- ---------- সুপার অ্যাডমিন: হাতে অনুমোদন / বাতিল ----------
create or replace function super_payment_decide(
  p_token uuid, p_order_id uuid, p_decision text,
  p_note text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  o pathangon_payment_orders;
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

  v_status := case when v_decision = 'approve'
                   then 'approved' else 'rejected' end;

  if v_decision = 'reject' then
    -- বাতিল হলে SMS-এর বাঁধন ছাড়িয়ে দেওয়া হয়, যাতে আসল
    -- ক্রেতা একই TrxID দিয়ে নতুন অর্ডারে মেলাতে পারেন;
    -- রেকর্ড audit log-এ থাকে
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
    -- অফিসিয়াল SMS থাকলে অনুমোদনের সঙ্গে বেঁধে দেওয়া হয়
    if o.trx_id is not null and o.matched_sms_id is null then
      update pathangon_payment_sms s
         set matched_order_id = o.id
       where s.is_official and s.parsed_trx_id = o.trx_id
         and s.matched_order_id is null;
      update pathangon_payment_orders x
         set matched_sms_id = s.id
        from pathangon_payment_sms s
       where x.id = o.id and s.is_official
         and s.parsed_trx_id = o.trx_id and s.matched_order_id = o.id;
    end if;
    -- renewal হলে মেয়াদ বাড়বে (আগে matched-এ বেড়ে থাকলে আর নয়)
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

  return jsonb_build_object(
    'ok', true, 'order_id', o.id, 'status', v_status,
    'message_bn', payment_status_message(v_status));
end $$;

-- ---------- সুপার অ্যাডমিন: ডিভাইস তৈরি (সিক্রেট একবারই) ----------
create or replace function super_payment_device_create(
  p_token uuid, p_name text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_name text := trim(coalesce(p_name, ''));
  v_secret text;
  v_id uuid;
begin
  a := require_admin(p_token, array['super_admin']);
  if v_name = '' or length(v_name) > 200 then
    raise exception 'ডিভাইসের নাম দিন।';
  end if;
  v_secret := 'pa_' || encode(gen_random_bytes(32), 'hex');
  insert into pathangon_payment_devices (name, secret_hash)
  values (v_name, encode(digest(v_secret, 'sha256'), 'hex'))
  returning id into v_id;

  perform payment_audit(a, 'payment_device_create',
    jsonb_build_object('device_id', v_id, 'name', v_name));

  return jsonb_build_object(
    'device_id', v_id, 'name', v_name, 'secret', v_secret,
    'message_bn',
      'সিক্রেটটি এখনই কপি করে রাখুন, পরে আর দেখা যাবে না।');
end $$;

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের তালিকায় public_code ----------
-- step9-এর super_list_madrasas হুবহু, শুধু public_code যোগ
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'public_code', m.public_code,
      'institution_type', m.institution_type,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status,
      'subscription_effective', case
        when m.subscription_status = 'expired'
             or (m.subscription_until is not null and m.subscription_until < current_date)
        then 'expired' else 'active' end,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'admins', (select count(*) from admin_users au where au.madrasa_id = m.id),
      'site_template', coalesce((select site_template from institution_settings
                                  where madrasa_id = m.id),
                                 case when m.institution_type = 'school'
                                      then 'school-1' else 'madrasa-1' end),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

-- ---------- অনুমতি: শুধু RPC execute, সাহায্যকারী নয় ----------
revoke execute on function payment_normalize_number(text)
  from public, anon, authenticated;
revoke execute on function payment_package_amount(text, text)
  from public, anon, authenticated;
revoke execute on function payment_status_message(text)
  from public, anon, authenticated;
revoke execute on function payment_try_match(uuid)
  from public, anon, authenticated;
revoke execute on function payment_audit(admin_users, text, jsonb)
  from public, anon, authenticated;
revoke execute on function payment_apply_subscription(uuid)
  from public, anon, authenticated;
revoke execute on function payment_insert_order(
  uuid, text, text, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function institution_public_code_assign()
  from public, anon, authenticated;

revoke execute on function
  payment_create_order(text, text, text, text, text, text, text)
  from public;
revoke execute on function payment_lookup_institution(text) from public;
revoke execute on function admin_subscription_status(uuid) from public;
revoke execute on function
  admin_payment_create_order(uuid, text, text, text) from public;
revoke execute on function super_list_madrasas(uuid) from public;
revoke execute on function
  payment_submit_trx(uuid, text, text) from public;
revoke execute on function payment_order_status(uuid) from public;
revoke execute on function
  payment_ingest_sms(text, text, text, timestamptz) from public;
revoke execute on function super_payment_list(uuid) from public;
revoke execute on function
  super_payment_decide(uuid, uuid, text, text) from public;
revoke execute on function
  super_payment_device_create(uuid, text) from public;

grant execute on function
  payment_create_order(text, text, text, text, text, text, text)
  to anon, authenticated;
grant execute on function payment_lookup_institution(text)
  to anon, authenticated;
grant execute on function admin_subscription_status(uuid)
  to anon, authenticated;
grant execute on function
  admin_payment_create_order(uuid, text, text, text)
  to anon, authenticated;
grant execute on function super_list_madrasas(uuid)
  to anon, authenticated;
grant execute on function payment_submit_trx(uuid, text, text)
  to anon, authenticated;
grant execute on function payment_order_status(uuid)
  to anon, authenticated;
grant execute on function
  payment_ingest_sms(text, text, text, timestamptz)
  to anon, authenticated;
grant execute on function super_payment_list(uuid)
  to anon, authenticated;
grant execute on function
  super_payment_decide(uuid, uuid, text, text)
  to anon, authenticated;
grant execute on function
  super_payment_device_create(uuid, text)
  to anon, authenticated;

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১১: পেমেন্ট টেস্ট লেনদেন (APK থেকে)
-- step10.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- কী হয়:
--  * APK-র টেস্ট অংশ থেকে পাঠানো নম্বর + পরিমাণ দিলে সার্ভার
--    আসল বিকাশ SMS-এর ধাঁচে একটা টেস্ট SMS তৈরি করে জমা রাখে
--    এবং একটা TrxID ফেরত দেয়। পেমেন্ট পেজে সেই নম্বর + TrxID
--    বসালে অর্ডারের পরিমাণ মিললেই matched — ঠিক আসলের মতো।
--    নম্বর বা পরিমাণ এদিক-সেদিক হলে মিলবে না।
--  * নিরাপত্তা: টেস্ট লেনদেন শুধু ডিভাইস সিক্রেট দিয়ে তৈরি হয়
--    (সিক্রেট শুধু মালিকের ফোনে)। টেস্ট SMS ও টেস্টে মেলা
--    অর্ডারে is_test = true চিহ্ন থাকে, সুপার অ্যাডমিন তালিকায়
--    "টেস্ট" দেখা যায়। আসল SMS কখনো টেস্ট বলে চিহ্নিত হয় না,
--    কারণ চিহ্নটা শুধু এই RPC-ই বসায়।
-- ============================================================

-- ---------- টেস্ট চিহ্নের কলাম ----------
alter table pathangon_payment_sms
  add column if not exists is_test boolean not null default false;
alter table pathangon_payment_orders
  add column if not exists is_test boolean not null default false;

-- ---------- মেলানো: টেস্ট SMS-এ মিললে অর্ডারেও টেস্ট চিহ্ন ----------
-- step10-এর payment_try_match হুবহু, শুধু is_test বসানো যোগ।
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

-- ---------- ডিভাইস RPC: টেস্ট লেনদেন তৈরি ----------
-- APK-র টেস্ট অংশ ডাকে। ডিভাইস সিক্রেট যাচাই ছাড়া কিছুই হয় না।
-- সার্ভার নিজে TrxID বানায় (TEST দিয়ে শুরু, যাতে চেনা যায়) এবং
-- আসল বিকাশ SMS-এর ধাঁচে body লিখে is_test চিহ্নসহ জমা রাখে।
-- অর্ডার আগে জমা থাকলে (submitted) সঙ্গে সঙ্গে মেলানোর চেষ্টা হয়।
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
     is_official, is_test, received_at)
  values ('bKash', v_body, p_amount, v_trx, v_number,
          true, true, now())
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

-- ---------- সুপার অ্যাডমিন তালিকা: is_test যোগ ----------
-- step10-এর super_payment_list হুবহু, শুধু is_test ফিল্ড যোগ।
create or replace function super_payment_list(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return jsonb_build_object(
    'orders', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'order_code', x.order_code,
        'institution_name', x.institution_name,
        'contact_name', x.contact_name, 'phone', x.phone,
        'package', x.package, 'billing', x.billing,
        'product', x.product, 'order_type', x.order_type,
        'institution_id', x.institution_id,
        'institution_public_code', pm.public_code,
        'amount', x.amount, 'trx_id', x.trx_id,
        'sender_number', x.sender_number, 'status', x.status,
        'is_test', x.is_test,
        'subscription_applied_at', x.subscription_applied_at,
        'subscription_extended_until', x.subscription_extended_until,
        'matched_sms_id', x.matched_sms_id,
        'matched_sms_amount', s.parsed_amount,
        'matched_sms_sender_number', s.parsed_sender_number,
        'matched_sms_is_test', s.is_test,
        'created_at', x.created_at, 'updated_at', x.updated_at,
        'decided_by', x.decided_by,
        'decided_by_username', au.username,
        'decided_at', x.decided_at, 'note', x.note)
        order by x.created_at desc)
      from (select * from pathangon_payment_orders
             order by created_at desc limit 200) x
      left join pathangon_payment_sms s on s.id = x.matched_sms_id
      left join madrasas pm on pm.id = x.institution_id
      left join admin_users au on au.id = x.decided_by),
      '[]'::jsonb),
    'sms', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'sender', x.sender, 'body', x.body,
        'parsed_amount', x.parsed_amount,
        'parsed_trx_id', x.parsed_trx_id,
        'parsed_sender_number', x.parsed_sender_number,
        'is_official', x.is_official, 'is_test', x.is_test,
        'received_at', x.received_at, 'created_at', x.created_at,
        'matched_order_id', x.matched_order_id)
        order by x.received_at desc)
      from (select * from pathangon_payment_sms
             order by received_at desc limit 200) x),
      '[]'::jsonb),
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'active', x.active,
        'created_at', x.created_at, 'last_seen_at', x.last_seen_at)
        order by x.created_at desc)
      from pathangon_payment_devices x),
      '[]'::jsonb));
end $$;

-- ---------- অনুমতি ----------
revoke execute on function
  payment_create_test_transaction(text, text, int) from public;
grant execute on function
  payment_create_test_transaction(text, text, int)
  to anon, authenticated;
revoke execute on function super_payment_list(uuid) from public;
grant execute on function super_payment_list(uuid)
  to anon, authenticated;
revoke execute on function payment_try_match(uuid)
  from public, anon, authenticated;

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১২: বার্ষিক দাম বদল (২০২৬-১২-২৭)
-- step10.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- রাসেল ভাইয়ের সিদ্ধান্ত: বার্ষিকে ছোট প্যাকেজে প্রায় ২৫%,
-- মাঝারিতে প্রায় ৩০%, বড়তে প্রায় ৩৫% ছাড়, গোল সংখ্যায়।
-- মাসিক দাম আগের মতোই।
--   ছোট:   মাসে ৫৯০,  বছরে ৫,৩০০
--   মাঝারি: মাসে ৮৯০,  বছরে ৭,৫০০
--   বড়:    মাসে ১,৩৯০, বছরে ১০,৮০০
--
-- দাম শুধু payment_package_amount ফাংশনেই হিসাব হয়
-- (payment_create_order ও admin_payment_create_order দুটোই
-- এটাই ডাকে), তাই শুধু এই ফাংশনটা বদলালেই নতুন অর্ডারে
-- নতুন দাম আসবে। পুরনো অর্ডারের পরিমাণ বদলাবে না।
-- ============================================================

create or replace function payment_package_amount(p_package text, p_billing text)
returns int language sql immutable as $$
  select case
    when p_package = 'small'  and p_billing = 'monthly' then 590
    when p_package = 'small'  and p_billing = 'yearly'  then 5300
    when p_package = 'medium' and p_billing = 'monthly' then 890
    when p_package = 'medium' and p_billing = 'yearly'  then 7500
    when p_package = 'large'  and p_billing = 'monthly' then 1390
    when p_package = 'large'  and p_billing = 'yearly'  then 10800
  end
$$;

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৩: ৭ দিনের ফ্রি ট্রায়াল শেষের লগইন বার্তা
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step12.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * প্রতিষ্ঠানে is_trial চিহ্ন থাকে। সুপার অ্যাডমিন ট্রায়াল চালু
--    করলে (নতুন প্রতিষ্ঠান তৈরির সময় বা পরে "৭ দিনের ফ্রি
--    ট্রায়াল চালু করুন" বোতামে) মেয়াদ আজ থেকে ৭ দিন বসে।
--  * ট্রায়ালের মেয়াদ শেষ হলে সঠিক PIN দিলেও লগইন হবে না;
--    "পাসওয়ার্ড ভুল" না দেখিয়ে দেখাবে ফ্রি ট্রায়ালের মেয়াদ
--    পূর্ণ হয়েছে, প্যাকেজ কিনে আবার চালু করুন।
--  * ভুল PIN-এ আগের মতোই ভুল বার্তা (আগে PIN যাচাই, তারপর
--    ট্রায়াল যাচাই — তথ্য ফাঁস নয়)।
--  * "পাসওয়ার্ড ভুলে গেছেন" পথেও (login_password_help) ট্রায়াল
--    শেষ হলে একই বার্তা; পাসওয়ার্ড বদলে বাধা এড়ানো যাবে না।
--  * প্যাকেজ কিনলে (পেমেন্ট মিললে) বা সুপার অ্যাডমিন হাতে মেয়াদ
--    বাড়ালে is_trial উঠে যায়, স্বাভাবিক লগইন ফিরে আসে।
--  * ট্রায়াল নয় এমন প্রতিষ্ঠানের মেয়াদ শেষ হলে আগের মতোই
--    লগইন করে রিনিউ করা যাবে (বদল হয়নি)।
-- ============================================================

alter table madrasas
  add column if not exists is_trial boolean not null default false;

-- ---------- লগইন: ট্রায়াল শেষ হলে স্পষ্ট বার্তা ----------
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
  if m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।';
  end if;
  insert into sessions (kind, madrasa_id, guardian_mobile) values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('token', v_token);
end $$;

-- ---------- সুপার অ্যাডমিন: ট্রায়ালসহ প্রতিষ্ঠান তৈরি ----------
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
               then (now() at time zone 'Asia/Dhaka')::date + 7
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
      case when (p->'modules') ? k then coalesce((p->'modules'->>k)::boolean, false)
           else k in ('attendance','fees','notices','teachers') end);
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

-- ---------- সুপার অ্যাডমিন: মেয়াদ হাতে বাড়ালে ট্রায়াল চিহ্ন ওঠে ----------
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
      insert into madrasa_modules values (v_id, k, k in ('attendance','fees','notices','teachers'));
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
                                then (now() at time zone 'Asia/Dhaka')::date + 7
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

-- ---------- সুপার অ্যাডমিন: তালিকায় ট্রায়াল চিহ্ন ----------
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'public_code', m.public_code,
      'institution_type', m.institution_type,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status,
      'is_trial', coalesce(m.is_trial, false),
      'subscription_effective', case
        when m.subscription_status = 'expired'
             or (m.subscription_until is not null and m.subscription_until < current_date)
        then 'expired' else 'active' end,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'admins', (select count(*) from admin_users au where au.madrasa_id = m.id),
      'site_template', coalesce((select site_template from institution_settings
                                  where madrasa_id = m.id),
                                 case when m.institution_type = 'school'
                                      then 'school-1' else 'madrasa-1' end),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

-- ---------- প্যাকেজ কিনলে ট্রায়াল চিহ্ন ওঠে ----------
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
  update madrasas
     set subscription_until =
           (greatest(v_today, coalesce(subscription_until, v_today))
            + case when o.billing = 'yearly'
                   then interval '1 year' else interval '1 month' end)::date,
         subscription_status = 'active',
         is_trial = false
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

-- ---------- "পাসওয়ার্ড ভুলে গেছেন" ----------
-- ট্রায়াল শেষ হলে এখানেও একই বার্তা, পাসওয়ার্ড বদলের পথ নেই।
-- প্রতিষ্ঠান-স্তরের তথ্য মাত্র, কোনো অ্যাকাউন্টের তথ্য ফাঁস হয় না।
create or replace function login_password_help(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    return jsonb_build_object('trial_expired', true,
      'message_bn', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  return jsonb_build_object('trial_expired', false,
    'message_bn', 'পাসওয়ার্ড ভুলে গেলে আপনার প্রতিষ্ঠানের অ্যাডমিনের সঙ্গে যোগাযোগ করুন। তিনি নতুন PIN বসিয়ে দিতে পারবেন।');
end $$;

-- ---------- সুপার অ্যাডমিন: এক বোতামে ৭ দিনের ট্রায়াল ----------
create or replace function super_start_trial(p_token uuid, p_madrasa uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set is_trial = true,
         subscription_status = 'active',
         subscription_until = (now() at time zone 'Asia/Dhaka')::date + 7
   where id = p_madrasa
   returning * into m;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'trial_start', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'name', m.name,
    'subscription_until', m.subscription_until));
  return jsonb_build_object('id', m.id,
    'subscription_until', m.subscription_until, 'is_trial', true);
end $$;

-- ---------- অনুমতি ----------
revoke execute on function login_password_help(text) from public;
revoke execute on function super_start_trial(uuid, uuid) from public;
grant execute on function login_password_help(text) to anon, authenticated;
grant execute on function super_start_trial(uuid, uuid) to anon, authenticated;

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৪: "সার্ভিস নেবেন না" — আর ফোন নয়
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step13.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * প্রতিষ্ঠানে do_not_call চিহ্ন থাকে। কেউ বললে সার্ভিস নেবেন
--    না, সুপার অ্যাডমিন "আর ফোন করবেন না" চিহ্ন দিলে প্রতিষ্ঠান
--    ট্রায়াল ফলো-আপ তালিকা থেকে সরে যায়, আর ফোন করা হয় না।
--  * ভুল হলে চিহ্ন তুলে আবার তালিকায় আনা যায়।
--  * নতুন ট্রায়াল চালু করলে চিহ্ন নিজে থেকে উঠে যায়।
-- ============================================================

alter table madrasas
  add column if not exists do_not_call boolean not null default false;

-- ---------- সুপার অ্যাডমিন: তালিকায় চিহ্ন ----------
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'public_code', m.public_code,
      'institution_type', m.institution_type,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status,
      'is_trial', coalesce(m.is_trial, false),
      'do_not_call', coalesce(m.do_not_call, false),
      'subscription_effective', case
        when m.subscription_status = 'expired'
             or (m.subscription_until is not null and m.subscription_until < current_date)
        then 'expired' else 'active' end,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'admins', (select count(*) from admin_users au where au.madrasa_id = m.id),
      'site_template', coalesce((select site_template from institution_settings
                                  where madrasa_id = m.id),
                                 case when m.institution_type = 'school'
                                      then 'school-1' else 'madrasa-1' end),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

-- ---------- সুপার অ্যাডমিন: চিহ্ন দেওয়া/তোলা ----------
create or replace function super_set_do_not_call(p_token uuid, p_madrasa uuid, p_on boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set do_not_call = coalesce(p_on, true)
   where id = p_madrasa
   returning * into m;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'do_not_call_set', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'name', m.name,
    'do_not_call', m.do_not_call));
  return jsonb_build_object('id', m.id, 'do_not_call', m.do_not_call);
end $$;

-- ---------- নতুন ট্রায়ালে চিহ্ন ওঠে ----------
create or replace function super_start_trial(p_token uuid, p_madrasa uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set is_trial = true,
         do_not_call = false,
         subscription_status = 'active',
         subscription_until = (now() at time zone 'Asia/Dhaka')::date + 7
   where id = p_madrasa
   returning * into m;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'trial_start', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'name', m.name,
    'subscription_until', m.subscription_until));
  return jsonb_build_object('id', m.id,
    'subscription_until', m.subscription_until, 'is_trial', true);
end $$;

-- ---------- অনুমতি ----------
revoke execute on function super_set_do_not_call(uuid, uuid, boolean) from public;
grant execute on function super_set_do_not_call(uuid, uuid, boolean) to anon, authenticated;

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৫: পরিমাণ না মিললে সঠিক হিসাব জানানো
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step14.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়: amount_mismatch হলে কাস্টমার শুধু "মেলেনি" নয়,
-- অর্ডারের পরিমাণ, আসলে পাঠানো পরিমাণ (TrxID + পাঠানো নম্বর
-- মিলে যাওয়া অফিসিয়াল SMS থেকে) আর কত টাকা কম/বেশি —
-- সবই বার্তায় দেখতে পায়। অন্য সব অবস্থার বার্তা আগের মতোই।
-- ============================================================

-- অর্ডার অনুযায়ী বার্তা: amount_mismatch হলে হিসাবসহ,
-- না হলে আগের payment_status_message-ই।
create or replace function payment_order_message(p_order_id uuid)
returns text language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_sent int;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    return payment_status_message(null);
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

-- ---------- পাবলিক RPC: TrxID জমা (বার্তা হিসাবসহ) ----------
create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_trx text := upper(regexp_replace(coalesce(p_trx_id, ''),
                                     '[^A-Za-z0-9]', '', 'g'));
  v_sender text := payment_normalize_number(p_sender_number);
  v_status text;
begin
  if v_trx !~ '^[A-Z0-9]{6,20}$' then
    raise exception 'সঠিক TrxID দিন।';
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

-- ---------- পাবলিক RPC: অর্ডারের অবস্থা (বার্তা হিসাবসহ) ----------
create or replace function payment_order_status(p_order_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare o pathangon_payment_orders;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;
  return jsonb_build_object(
    'order_id', o.id,
    'order_code', o.order_code,
    'status', o.status,
    'amount', o.amount,
    'package', o.package,
    'billing', o.billing,
    'product', o.product,
    'order_type', o.order_type,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;

revoke execute on function payment_submit_trx(uuid, text, text) from public;
revoke execute on function payment_order_status(uuid) from public;
grant execute on function payment_submit_trx(uuid, text, text)
  to anon, authenticated;
grant execute on function payment_order_status(uuid)
  to anon, authenticated;

-- ===== ধাপ ১৬: নিজের সিম থেকে SMS পাঠানো (step16.sql) =====
-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৬: নিজের সিম থেকে SMS পাঠানো (আউটবক্স)
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step15.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * pathangon_sms_outbox টেবিলে পাঠানোর SMS জমে (queued)।
--  * পেমেন্ট ফোনের অ্যাপ (v1.2) ডিভাইস সিক্রেট দিয়ে sms_claim
--    ডেকে ব্যাচে SMS নেয়, নিজের সিম (Cirkle প্যাক) থেকে পাঠায়,
--    তারপর sms_report দিয়ে সফল/ব্যর্থ জানায়।
--  * sms_enqueue শুধু লগইন করা অ্যাডমিন/সুপার অ্যাডমিনের সেশন
--    টোকেন দিয়ে ডাকা যায় — anon-এর জন্য খোলা নয়।
--  * sms_enqueue_test ডিভাইস সিক্রেট দিয়ে শুধু পরীক্ষার SMS
--    কিউতে রাখে (দিনে সর্বোচ্চ ১০টি), যাতে অ্যাপ থেকেই
--    পাঠানো পরীক্ষা করা যায়।
--  * টেবিলে সরাসরি অ্যাক্সেস কারো নয় (RLS + revoke), RPC only।
-- ============================================================

-- ---------- টেবিল: SMS আউটবক্স ----------
create table if not exists pathangon_sms_outbox (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid references madrasas(id) on delete set null,
  to_number text not null,
  body text not null,
  status text not null default 'queued'
    check (status in ('queued', 'sending', 'sent', 'failed')),
  purpose text not null default 'general',
  attempts int not null default 0,
  error text,
  device_id uuid references pathangon_payment_devices(id) on delete set null,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  sent_at timestamptz
);
alter table pathangon_sms_outbox
  add column if not exists institution_id uuid
    references madrasas(id) on delete set null;
alter table pathangon_sms_outbox
  add column if not exists purpose text not null default 'general';
alter table pathangon_sms_outbox
  add column if not exists attempts int not null default 0;
alter table pathangon_sms_outbox
  add column if not exists error text;
alter table pathangon_sms_outbox
  add column if not exists device_id uuid
    references pathangon_payment_devices(id) on delete set null;
alter table pathangon_sms_outbox
  add column if not exists claimed_at timestamptz;
alter table pathangon_sms_outbox
  add column if not exists sent_at timestamptz;
create index if not exists pathangon_sms_outbox_queue_idx
  on pathangon_sms_outbox (status, created_at);

alter table pathangon_sms_outbox enable row level security;
revoke all on pathangon_sms_outbox from public, anon, authenticated;

-- ---------- সাহায্যকারী: ডিভাইস সিক্রেট যাচাই ----------
-- পেমেন্ট SMS-এর মতোই hash মিলিয়ে; active ডিভাইসই শুধু।
-- বাইরে থেকে ডাকা যাবে না।
create or replace function sms_device_by_secret(p_secret text)
returns pathangon_payment_devices
language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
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
  return d;
end $$;
revoke execute on function sms_device_by_secret(text)
  from public, anon, authenticated;

-- ---------- SMS কিউতে রাখা (অ্যাডমিন/সুপার অ্যাডমিন সেশন) ----------
-- সুপার অ্যাডমিন যেকোনো প্রতিষ্ঠানের (বা প্রতিষ্ঠান ছাড়া) SMS
-- রাখতে পারবে; প্রতিষ্ঠানের অ্যাডমিন (muhtamim) শুধু নিজের
-- প্রতিষ্ঠানের। অন্য ভূমিকা পারবে না।
create or replace function sms_enqueue(
  p_token uuid, p_to text, p_body text,
  p_institution uuid default null, p_purpose text default 'general')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_to text := payment_normalize_number(p_to);
  v_body text := trim(coalesce(p_body, ''));
  v_inst uuid := p_institution;
  v_id uuid;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if a.role = 'super_admin' then
    null; -- যেকোনো প্রতিষ্ঠান বা প্রতিষ্ঠান ছাড়া
  elsif a.role = 'muhtamim' then
    if v_inst is not null and v_inst <> a.madrasa_id then
      raise exception 'শুধু নিজের প্রতিষ্ঠানের SMS পাঠানো যাবে।';
    end if;
    v_inst := a.madrasa_id;
  else
    raise exception 'SMS পাঠানোর অনুমতি নেই।';
  end if;
  if v_to is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if v_body = '' or length(v_body) > 1000 then
    raise exception 'SMS-এর লেখা ঠিক নেই।';
  end if;
  insert into pathangon_sms_outbox
    (institution_id, to_number, body, purpose)
  values (v_inst, v_to, v_body,
          coalesce(nullif(trim(coalesce(p_purpose, '')), ''), 'general'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'to_number', v_to, 'status', 'queued');
end $$;

-- ---------- পরীক্ষার SMS কিউতে রাখা (ডিভাইস সিক্রেট) ----------
-- অ্যাপ থেকে পাঠানো পরীক্ষার জন্য। দিনে সর্বোচ্চ ১০টি টেস্ট SMS,
-- যাতে সিক্রেট ফাঁস হলেও সিমের ব্যালান্স শেষ না হয়।
create or replace function sms_enqueue_test(
  p_secret text, p_to text, p_body text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_to text := payment_normalize_number(p_to);
  v_body text := trim(coalesce(p_body, ''));
  v_today int;
  v_id uuid;
begin
  d := sms_device_by_secret(p_secret);
  if v_to is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if v_body = '' or length(v_body) > 1000 then
    raise exception 'SMS-এর লেখা ঠিক নেই।';
  end if;
  select count(*) into v_today from pathangon_sms_outbox
   where purpose = 'test'
     and (created_at at time zone 'Asia/Dhaka')::date
         = (now() at time zone 'Asia/Dhaka')::date;
  if v_today >= 10 then
    raise exception 'আজকের টেস্ট SMS-এর সীমা (১০টি) শেষ। কাল আবার চেষ্টা করুন।';
  end if;
  insert into pathangon_sms_outbox (to_number, body, purpose)
  values (v_to, v_body, 'test')
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'to_number', v_to, 'status', 'queued');
end $$;

-- ---------- অ্যাপের জন্য ব্যাচে SMS নেওয়া (ডিভাইস সিক্রেট) ----------
-- queued SMS সর্বোচ্চ p_limitটি (১–৫০, ডিফল্ট ২০) sending করে
-- ফেরত দেয়। ৫ মিনিটের বেশি sending পড়ে থাকলে (অ্যাপ মরে
-- গেলে/নেট গেলে) আবার queued হয়ে যায়, যাতে SMS হারিয়ে না যায়।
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

-- ---------- পাঠানোর ফল জানানো (ডিভাইস সিক্রেট) ----------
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
           device_id = d.id
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'sent');
  else
    update pathangon_sms_outbox
       set status = 'failed',
           error = left(coalesce(nullif(trim(coalesce(p_error, '')), ''),
                                 'পাঠানো যায়নি'), 500),
           device_id = d.id
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'failed');
  end if;
end $$;

-- ---------- আউটবক্সের অবস্থা (সুপার অ্যাডমিন) ----------
create or replace function sms_outbox_status(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null or a.role <> 'super_admin' then
    raise exception 'অনুমতি নেই।';
  end if;
  return jsonb_build_object(
    'queued',  (select count(*) from pathangon_sms_outbox where status = 'queued'),
    'sending', (select count(*) from pathangon_sms_outbox where status = 'sending'),
    'sent_today', (select count(*) from pathangon_sms_outbox
                    where status = 'sent'
                      and (sent_at at time zone 'Asia/Dhaka')::date
                          = (now() at time zone 'Asia/Dhaka')::date),
    'failed_today', (select count(*) from pathangon_sms_outbox
                      where status = 'failed'
                        and (created_at at time zone 'Asia/Dhaka')::date
                            = (now() at time zone 'Asia/Dhaka')::date));
end $$;

-- ---------- অনুমতি: RPC ডাকা যাবে, ভেতরে টোকেন/সিক্রেট যাচাই ----------
revoke execute on function
  sms_enqueue(uuid, text, text, uuid, text) from public;
revoke execute on function sms_enqueue_test(text, text, text) from public;
revoke execute on function sms_claim(text, int) from public;
revoke execute on function sms_report(text, uuid, boolean, text) from public;
revoke execute on function sms_outbox_status(uuid) from public;

grant execute on function
  sms_enqueue(uuid, text, text, uuid, text) to anon, authenticated;
grant execute on function sms_enqueue_test(text, text, text)
  to anon, authenticated;
grant execute on function sms_claim(text, int) to anon, authenticated;
grant execute on function sms_report(text, uuid, boolean, text)
  to anon, authenticated;
grant execute on function sms_outbox_status(uuid) to anon, authenticated;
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

-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৮: pgcrypto search_path বাগ ঠিক করা
-- (২০২৬-১২-২৭, সুপার অ্যাডমিন থেকে নতুন মাদ্রাসা যোগ করতে গিয়ে
--  এরর: "function gen_salt(unknown) does not exist")
-- step17.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- কারণ: Supabase-এ pgcrypto (crypt / gen_salt / digest /
-- gen_random_bytes) extensions স্কিমায় থাকে। যেসব ফাংশনে
-- "set search_path = public" আছে (extensions নেই), তারা ওগুলো
-- খুঁজে পায় না।
--
-- শুরুর দিকে ৪টি ফাংশনে alter করে extensions যোগ করা হয়েছিল
-- (login_admin, login_guardian, admin_save_student,
-- super_create_admin)। কিন্তু পরে create or replace দিয়ে ফাংশন
-- আবার বানালে আগের alter মুছে যায়:
--   * step9:  super_create_institution, super_create_admin,
--             super_create_super_admin, super_reset_admin_pin
--             — এগুলোতে extensions কখনো যোগই হয়নি / মুছে গেছে।
--   * step13: login_guardian ও super_create_institution আবার
--             বানানোয় search_path আবার শুধু public হয়ে গেছে।
--   * step17: login_admin ঠিকভাবে public, extensions দিয়ে
--             বানানো, তাই অ্যাডমিন লগইন চলছিল।
-- ফলে নতুন প্রতিষ্ঠান তৈরি (super_create_institution-এর
-- crypt/gen_salt) ভেঙে পড়ছিল; একই কারণে অভিভাবক লগইন,
-- অ্যাডমিন তৈরি, সুপার অ্যাডমিন তৈরি ও PIN রিসেটও ভাঙার কথা।
--
-- এই ধাপে public স্কিমার যেসব ফাংশনের ভেতরে সরাসরি
-- crypt / gen_salt / digest / hmac / gen_random_bytes /
-- gen_random_uuid / pgp_* / armor / dearmor ব্যবহার আছে,
-- সবগুলোর search_path = public, extensions করে দেওয়া হয়।
-- তালিকা হাতে না লিখে pg_proc থেকে খুঁজে করা হয়, যাতে
-- কোনোটা বাদ না পড়ে এবং পরে নতুন ফাংশন এলেও ধরা পড়ে।
-- বর্তমান setup.sql অনুযায়ী আক্রান্ত ফাংশন:
--   login_admin(text, text, text)                [আগেই ঠিক ছিল]
--   login_guardian(text, text, text)             [ভাঙা ছিল]
--   admin_save_student(uuid, jsonb)              [alter-এ ঠিক ছিল]
--   admin_restore_data(uuid, jsonb)              [gen_random_uuid]
--   super_create_institution(uuid, jsonb)        [ভাঙা ছিল — এই এরর]
--   super_create_admin(uuid, jsonb)              [ভাঙা ছিল]
--   super_create_super_admin(uuid, jsonb)        [ভাঙা ছিল]
--   super_reset_admin_pin(uuid, uuid, text)      [ভাঙা ছিল]
--   payment_insert_order(uuid, text, text, text, text, text,
--                        text, text, text)       [আগেই ঠিক ছিল]
--   payment_ingest_sms(text, text, text, timestamptz)
--                                                [আগেই ঠিক ছিল]
--   super_payment_device_create(uuid, text)      [আগেই ঠিক ছিল]
--   payment_create_test_transaction(text, text, int)
--                                                [আগেই ঠিক ছিল]
--   sms_device_by_secret(text)                   [আগেই ঠিক ছিল]
--   password_reset_send(uuid)                    [আগেই ঠিক ছিল]
--   password_reset_confirm(uuid, text, text)     [আগেই ঠিক ছিল]
--
-- সতর্কতা (ভবিষ্যতের জন্য): কোনো ফাংশন create or replace দিয়ে
-- আবার বানালে তার সংজ্ঞাতেই
-- "set search_path = public, extensions" লিখতে হবে, নইলে
-- এই বাগ আবার ফিরবে।
-- ============================================================

-- pgcrypto extensions স্কিমাতেই থাকুক (আগে থেকে থাকলে কিছু হয় না)
create extension if not exists pgcrypto with schema extensions;

-- pgcrypto ব্যবহারকারী সব public ফাংশনের search_path ঠিক করা
do $$
declare
  r record;
begin
  for r in
    select p.proname as fname,
           pg_get_function_identity_arguments(p.oid) as fargs
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind = 'f'
      and p.prosrc ~ '\m(crypt|gen_salt|digest|hmac|gen_random_bytes|gen_random_uuid|pgp_sym_encrypt|pgp_sym_decrypt|pgp_pub_encrypt|pgp_pub_decrypt|armor|dearmor)[[:space:]]*\('
  loop
    execute format(
      'alter function public.%I(%s) set search_path = public, extensions',
      r.fname, r.fargs);
  end loop;
end $$;

-- যাচাই: pgcrypto ব্যবহারকারী ফাংশনগুলোর বর্তমান search_path
-- (সবগুলোতে search_path=public, extensions দেখানোর কথা)
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       p.proconfig as settings
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind = 'f'
  and p.prosrc ~ '\m(crypt|gen_salt|digest|hmac|gen_random_bytes|gen_random_uuid|pgp_sym_encrypt|pgp_sym_decrypt|pgp_pub_encrypt|pgp_pub_decrypt|armor|dearmor)[[:space:]]*\('
order by p.proname;

-- ============================================================
-- ধাপ ১৯: pathangon.com/<slug> routing-এর জন্য সংরক্ষিত slug নিষেধ
-- দোকানের নিজের পেজ/ফাইলের নাম (school, payment, preview-* ইত্যাদি)
-- প্রতিষ্ঠানের slug হলে ওই ঠিকানায় প্রতিষ্ঠান পাওয়া যাবে না,
-- তাই ডেটাবেসেই বাধা। idempotent: আবার চালালেও ক্ষতি নেই।
-- ============================================================

alter table madrasas drop constraint if exists madrasas_slug_not_reserved;
alter table madrasas add constraint madrasas_slug_not_reserved
  check (slug not in ('school', 'madrasa', 'id-card', 'payment', 'preview', 'super-admin', 'api', 'images', 'css', 'js', 'fonts', 'img', 'assets', 'admin', 'superadmin', 'porichalona', 'index', 'robots', 'sitemap', 'favicon', 'config', 'app', 'style', 'voice', 'lang', 'lang-dict', 'id-cards', 'login', 'register', 'about', 'contact', 'help', 'support', 'www', 'mail', 'ftp', 'blog', 'news', 'shop', 'store', 'pricing', 'packages', 'features', 'templates', 'template', 'demo', 'sample', 'namuna', 'test', 'pathangon', 'institute', 'account', 'accounts', 'dashboard', 'super', 'guardian', 'teacher', 'student', 'students', 'admission', 'notice', 'notices', 'gallery', 'routine', 'result', 'results', 'exam', 'exams', 'library', 'donation', 'zakat', 'fee', 'fees', 'attendance', 'settings', 'profile', 'home', 'main', 'public', 'private', 'static', 'media', 'files', 'file', 'upload', 'uploads', 'download', 'downloads', 'vercel')
         and slug not like 'preview-%');

-- যাচাই: constraint আছে কিনা
select conname from pg_constraint where conname = 'madrasas_slug_not_reserved';
-- ============================================================
-- ধাপ ২০: "ওয়েবসাইট সাজান" পেজের ডেটা
-- প্রতিষ্ঠান অ্যাডমিন (muhtamim) নিজে manually ওয়েবসাইট সাজাবেন:
-- হিরোর শিরোনাম/লেখা/ছবি, মুহতামিম/প্রধান শিক্ষকের বার্তা ও ছবি,
-- অফিস সময়/ম্যাপ/সোশ্যাল লিংক, হোমপেজের অংশ দেখানো/লুকানো,
-- নিজের ধরনের টেমপ্লেট বাছাই, শিক্ষকের ছবি ও ক্রম।
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
-- ============================================================

-- ---------- institution_settings: সাজানোর নতুন ঘর ----------
alter table institution_settings
  add column if not exists hero_title text not null default '';
alter table institution_settings
  add column if not exists hero_text text not null default '';
alter table institution_settings
  add column if not exists hero_photo_data text;
alter table institution_settings
  add column if not exists principal_name text not null default '';
alter table institution_settings
  add column if not exists principal_designation text not null default '';
alter table institution_settings
  add column if not exists principal_message text not null default '';
alter table institution_settings
  add column if not exists principal_photo_data text;
alter table institution_settings
  add column if not exists office_hours text not null default '';
alter table institution_settings
  add column if not exists map_url text not null default '';
alter table institution_settings
  add column if not exists facebook_url text not null default '';
alter table institution_settings
  add column if not exists youtube_url text not null default '';
-- হোমপেজের অংশ দেখানো/লুকানো: {"notices": false, ...} — ঘর না থাকলে দেখাবে
alter table institution_settings
  add column if not exists site_sections jsonb not null default '{}'::jsonb;

-- ---------- teachers: ছবি ও সাজানোর ক্রম ----------
alter table teachers add column if not exists photo_data text;
alter table teachers
  add column if not exists sort_order int not null default 0;

-- ---------- অ্যাডমিন: সেটিংস সেভ (সাজানোর ঘরসহ) ----------
-- আগের সব ঘর আগের মতোই; নতুন ঘরগুলো p-তে থাকলেই বদলাবে
-- (আংশিক সেভে বাকি ঘর ছোঁয়া হয় না)। টেমপ্লেট বাছাই এখন
-- প্রতিষ্ঠান অ্যাডমিনও পারবেন, তবে শুধু নিজের ধরনের (স্কুল/মাদ্রাসা)।
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_type text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if nullif(p->>'id_card_template','') is not null then
    perform require_module(a.madrasa_id, 'id_card');
  end if;
  if coalesce(nullif(p->>'opening_balance','')::numeric, 0) < 0
     or coalesce(nullif(p->>'opening_zakat_balance','')::numeric, 0) < 0 then
    raise exception 'শুরুর ব্যালান্স ঋণাত্মক হতে পারে না।';
  end if;
  if nullif(p->>'site_template','') is not null then
    select institution_type into v_type from madrasas where id = a.madrasa_id;
    if not valid_site_template(coalesce(v_type, 'madrasa'), p->>'site_template') then
      raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
    end if;
  end if;
  if (p ? 'site_sections') and jsonb_typeof(p->'site_sections') <> 'object' then
    raise exception 'অংশের সেটিং ঠিকমতো আসেনি। আবার চেষ্টা করুন।';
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
    hero_title = coalesce(p->>'hero_title', hero_title),
    hero_text = coalesce(p->>'hero_text', hero_text),
    hero_photo_data = case when p ? 'hero_photo_data'
                           then nullif(p->>'hero_photo_data','') else hero_photo_data end,
    principal_name = coalesce(p->>'principal_name', principal_name),
    principal_designation = coalesce(p->>'principal_designation', principal_designation),
    principal_message = coalesce(p->>'principal_message', principal_message),
    principal_photo_data = case when p ? 'principal_photo_data'
                                then nullif(p->>'principal_photo_data','')
                                else principal_photo_data end,
    office_hours = coalesce(p->>'office_hours', office_hours),
    map_url = coalesce(p->>'map_url', map_url),
    facebook_url = coalesce(p->>'facebook_url', facebook_url),
    youtube_url = coalesce(p->>'youtube_url', youtube_url),
    site_sections = case when p ? 'site_sections' then p->'site_sections'
                         else site_sections end,
    site_template = coalesce(nullif(p->>'site_template',''), site_template),
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- পাবলিক ওয়েবসাইট: শিক্ষকের ছবি ও ক্রম ----------
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'designation', designation,
                                          'photo_data', photo_data)
                       order by sort_order, created_at)
        from teachers where madrasa_id = m.id and is_active), '[]'::jsonb)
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

-- ---------- অ্যাডমিন: শিক্ষক তালিকা (ছবি ও ক্রমসহ) ----------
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
      'photo_data', t.photo_data, 'sort_order', t.sort_order,
      'last_paid_month', x.last_month, 'last_paid_on', x.last_on)
      order by t.is_active desc, t.sort_order, t.created_at)
    from teachers t
    left join (select teacher_id, max(month) as last_month,
                      max(paid_on) as last_on
                 from salary_payments where madrasa_id = a.madrasa_id
                group by teacher_id) x on x.teacher_id = t.id
    where t.madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

-- ---------- অ্যাডমিন: শিক্ষক সেভ (ছবি ও ক্রমসহ) ----------
-- photo_data/sort_order p-তে না থাকলে আগেরটাই থাকবে, তাই
-- বেতন-পেজের পুরনো ফর্ম থেকে সেভেও ছবি/ক্রম মুছবে না।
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
                          joining_date, monthly_salary, is_active,
                          photo_data, sort_order)
    values (a.madrasa_id, trim(p->>'name'), coalesce(p->>'designation',''),
            normalize_mobile(p->>'mobile'),
            nullif(p->>'joining_date','')::date, v_salary,
            coalesce((p->>'is_active')::boolean, true),
            case when p ? 'photo_data' then nullif(p->>'photo_data','') end,
            coalesce(nullif(p->>'sort_order','')::int, 0))
    returning id into v_id;
  else
    update teachers set name = trim(p->>'name'),
      designation = coalesce(p->>'designation',''),
      mobile = normalize_mobile(p->>'mobile'),
      joining_date = nullif(p->>'joining_date','')::date,
      monthly_salary = v_salary,
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','')
                        else photo_data end,
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- যাচাই: নতুন ঘরগুলো আছে কিনা
select table_name, column_name from information_schema.columns
where table_schema = 'public'
  and ((table_name = 'institution_settings' and column_name in
        ('hero_title','hero_text','hero_photo_data','principal_name',
         'principal_designation','principal_message','principal_photo_data',
         'office_hours','map_url','facebook_url','youtube_url','site_sections'))
       or (table_name = 'teachers' and column_name in ('photo_data','sort_order')))
order by table_name, column_name;

-- ============================================================
-- ধাপ ২১: অ্যাপ লগইন (slug ছাড়া এক ঘরে), লগইনে rate limit,
-- শিক্ষকের ক্লাসভিত্তিক অনুমতি
--
-- ১) app_login(p_identifier, p_pin, p_choice):
--    অ্যাপের একটাই ঘর — username অথবা মোবাইল + PIN।
--    অ্যাডমিন (muhtamim/accountant/teacher/super) ও অভিভাবক
--    দুটোই এই এক RPC দিয়ে ঢুকবে। ফেরতে টোকেন, ভূমিকা,
--    প্রতিষ্ঠান ও ধরন, slug, চালু মডিউল, সেশনের মেয়াদ।
--    একই username/মোবাইল একাধিক প্রতিষ্ঠানে PINসহ মিললে
--    আগে প্রতিষ্ঠান বেছে নেওয়ার তালিকা ফেরত আসবে
--    (code = 'choose_institution'); অ্যাপ choice_id বসিয়ে
--    আবার একই RPC ডাকবে, PIN আবার যাচাই হবে।
--    ট্রায়াল শেষ হলে code = 'trial_expired' + বার্তা +
--    payment_url; মেয়াদের তথ্য (subscription) শুধু
--    muhtamim-এর ফেরতে থাকবে, অন্য কারো নয়।
--    ভুল PIN-এ সাধারণ বার্তা — কোন প্রতিষ্ঠান/অ্যাকাউন্ট
--    আছে তা ফাঁস হয় না (তালিকা আসে PIN মেলার পরেই)।
--
-- ২) Rate limit: একই পরিচয়ে ১৫ মিনিটে ৫ বার ভুল হলে
--    কিছুক্ষণ লগইন বন্ধ (code = 'locked')। app_login,
--    login_admin, login_guardian — তিনটাতেই প্রযোজ্য।
--    এজন্য login_admin/login_guardian এখন ভুল হলে exception
--    না দিয়ে {ok:false, error:...} ফেরত দেয় (exception
--    দিলে ভুল চেষ্টার রেকর্ডটাই rollback হয়ে যেত)।
--    ওয়েবসাইটের js/api.js এই ok:false দেখে আগের মতোই
--    error দেখায়। ডিপ্লয়ের ক্রম: আগে js/api.js, তারপর
--    এই SQL — উল্টো করলে পুরনো ওয়েব লগইন ভাঙবে।
--
-- ৩) শিক্ষক অনুমতি: teacher_classes টেবিলে মুহতামিম ঠিক
--    করে দেবেন কোন শিক্ষক কোন ক্লাস/জামাতের। শিক্ষক শুধু
--    নিজের ক্লাসের হাজিরা ও নম্বর দেখতে/বসাতে পারবেন;
--    ফি/হিসাব আগের মতোই শিক্ষকের জন্য বন্ধ। মুহতামিম ও
--    হিসাবরক্ষকের কাজ আগের মতোই, কিছু বদলায়নি।
--    খেয়াল: ক্লাস বসানো না থাকলে শিক্ষক কোনো ক্লাসের
--    হাজিরা/নম্বরেই ঢুকতে পারবেন না — আগে মুহতামিমকে
--    admin_set_teacher_classes দিয়ে ক্লাস বসাতে হবে।
--
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই
-- অংশ আছে, তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
-- ============================================================

-- ---------- লগইন ভুল চেষ্টার রেকর্ড ----------
create table if not exists login_attempts (
  id bigint generated always as identity primary key,
  identifier_key text not null,
  failed_at timestamptz not null default now()
);
create index if not exists login_attempts_key_idx
  on login_attempts (identifier_key, failed_at);
alter table login_attempts enable row level security;
revoke all on login_attempts from public, anon, authenticated;

-- ১৫ মিনিটে ৫ বার ভুল হলে বাকি অপেক্ষার সেকেন্ড, নইলে ০
create or replace function login_lock_retry_after(p_key text)
returns int language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_count int; v_oldest timestamptz;
begin
  select count(*), min(failed_at) into v_count, v_oldest
    from login_attempts
   where identifier_key = p_key
     and failed_at > now() - interval '15 minutes';
  if v_count >= 5 then
    return greatest(1,
      ceil(extract(epoch from (v_oldest + interval '15 minutes' - now())))::int);
  end if;
  return 0;
end $$;
revoke execute on function login_lock_retry_after(text)
  from public, anon, authenticated;

create or replace function login_record_failure(p_key text)
returns void language plpgsql security definer
set search_path = public, extensions as $$
begin
  insert into login_attempts (identifier_key) values (p_key);
  -- পুরনো রেকর্ড জমতে দেওয়া হবে না
  delete from login_attempts
   where identifier_key = p_key
     and failed_at < now() - interval '1 day';
end $$;
revoke execute on function login_record_failure(text)
  from public, anon, authenticated;

create or replace function login_clear_failures(p_key text)
returns void language sql security definer
set search_path = public, extensions as $$
  delete from login_attempts where identifier_key = p_key
$$;
revoke execute on function login_clear_failures(text)
  from public, anon, authenticated;

-- বন্ধ থাকলে ফেরতের আকার একটাই
create or replace function login_locked_json(p_retry int)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'ok', false, 'code', 'locked', 'retry_after_seconds', p_retry,
    'error', 'অনেকবার ভুল চেষ্টা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।')
$$;
revoke execute on function login_locked_json(int)
  from public, anon, authenticated;

-- ---------- ট্রায়াল শেষ কিনা (আগের নিয়ম হুবহু) ----------
create or replace function institution_trial_expired(m madrasas)
returns boolean language sql stable as $$
  select m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date))
$$;
revoke execute on function institution_trial_expired(madrasas)
  from public, anon, authenticated;

-- ---------- প্রতিষ্ঠানের সব মডিউলের অবস্থা ----------
-- madrasa_modules-এ সারি না থাকলে চালু ধরা হয় (require_module-এর নিয়ম)
create or replace function institution_modules_json(p_madrasa uuid)
returns jsonb language sql stable security definer
set search_path = public, extensions as $$
  select coalesce(jsonb_object_agg(k, coalesce(mm.is_enabled, true)), '{}'::jsonb)
    from unnest(all_module_keys()) as k
    left join madrasa_modules mm
      on mm.madrasa_id = p_madrasa and mm.module_key = k
$$;
revoke execute on function institution_modules_json(uuid)
  from public, anon, authenticated;

-- ============================================================
-- অ্যাপ লগইন: username অথবা মোবাইল + PIN, slug লাগবে না
-- ============================================================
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
  v_token uuid; v_expires timestamptz;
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
grant execute on function app_login(text, text, text) to anon, authenticated;

-- ============================================================
-- ওয়েব লগইন: আগের নিয়ম হুবহু, সঙ্গে rate limit।
-- ভুল হলে exception-এর বদলে {ok:false, error:...} ফেরত
-- (js/api.js এটা দেখে আগের মতোই error দেখাবে)।
-- ============================================================
create or replace function login_admin(p_slug text, p_username text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid;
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
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token, 'role', a.role,
                            'display_name', a.display_name,
                            'madrasa_id', a.madrasa_id);
end $$;
grant execute on function login_admin(text, text, text) to anon, authenticated;

create or replace function login_guardian(p_slug text, p_mobile text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; v_mobile text; v_token uuid; v_ok boolean;
  v_key text; v_retry int;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'মাদ্রাসা পাওয়া যায়নি।');
  end if;
  v_mobile := normalize_mobile(p_mobile);
  if right(v_mobile, 11) <> v_mobile then v_mobile := right(v_mobile, 11); end if;
  v_key := 'guardian:' || m.slug || ':' || v_mobile;
  v_retry := login_lock_retry_after(v_key);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  select exists (
    select 1 from students
     where madrasa_id = m.id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = v_mobile
       and guardian_pin_hash is not null
       and guardian_pin_hash = crypt(normalize_pin(p_pin), guardian_pin_hash)
  ) into v_ok;
  if not v_ok then
    perform login_record_failure(v_key);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'মোবাইল নম্বর বা পিন ভুল হয়েছে।');
  end if;
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures(v_key);
  insert into sessions (kind, madrasa_id, guardian_mobile)
  values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token);
end $$;
grant execute on function login_guardian(text, text, text) to anon, authenticated;

-- ============================================================
-- শিক্ষকের ক্লাসভিত্তিক অনুমতি
-- ============================================================
create table if not exists teacher_classes (
  admin_user_id uuid not null references admin_users(id) on delete cascade,
  class_id uuid not null references classes(id) on delete cascade,
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (admin_user_id, class_id)
);
create index if not exists teacher_classes_class_idx
  on teacher_classes (class_id);
alter table teacher_classes enable row level security;
revoke all on teacher_classes from public, anon, authenticated;

-- শিক্ষক হলে ওই ক্লাস তার দায়িত্বে থাকতে হবে; অন্য ভূমিকায় বাধা নেই
create or replace function require_teacher_class(a admin_users, p_class_id uuid)
returns void language plpgsql stable security definer
set search_path = public, extensions as $$
begin
  if a.role = 'teacher' and not exists (
    select 1 from teacher_classes
     where admin_user_id = a.id and class_id = p_class_id
       and madrasa_id = a.madrasa_id
  ) then
    raise exception 'এই ক্লাস/জামাতের অনুমতি আপনার নেই।';
  end if;
end $$;
revoke execute on function require_teacher_class(admin_users, uuid)
  from public, anon, authenticated;

-- মুহতামিম শিক্ষকের ক্লাস বসাবেন/বদলাবেন (পুরো তালিকা একবারে)
create or replace function admin_set_teacher_classes(
  p_token uuid, p_admin_user_id uuid, p_class_ids uuid[])
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; t admin_users; v_bad int;
begin
  a := require_admin(p_token, array['muhtamim']);
  select * into t from admin_users
   where id = p_admin_user_id and madrasa_id = a.madrasa_id
     and role = 'teacher';
  if t.id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  select count(*) into v_bad
    from unnest(coalesce(p_class_ids, '{}'::uuid[])) as cid
   where not exists (select 1 from classes
                      where id = cid and madrasa_id = a.madrasa_id);
  if v_bad > 0 then raise exception 'ক্লাস/জামাত পাওয়া যায়নি।'; end if;
  delete from teacher_classes where admin_user_id = t.id;
  insert into teacher_classes (admin_user_id, class_id, madrasa_id)
  select t.id, cid, a.madrasa_id
    from unnest(coalesce(p_class_ids, '{}'::uuid[])) as cid
  on conflict do nothing;
  return jsonb_build_object('admin_user_id', t.id,
    'class_ids', coalesce((
      select jsonb_agg(class_id) from teacher_classes
       where admin_user_id = t.id), '[]'::jsonb));
end $$;
grant execute on function admin_set_teacher_classes(uuid, uuid, uuid[])
  to anon, authenticated;

-- শিক্ষকের ক্লাসের তালিকা: মুহতামিম যেকোনো শিক্ষকেরটা,
-- শিক্ষক নিজেরটা (p_admin_user_id খালি দিলে নিজের)
create or replace function admin_teacher_classes(
  p_token uuid, p_admin_user_id uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_target uuid;
begin
  a := require_admin(p_token, array['muhtamim', 'teacher']);
  v_target := coalesce(p_admin_user_id, a.id);
  if a.role = 'teacher' and v_target <> a.id then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'name', c.name, 'section', c.section)
           order by c.sort_order, c.created_at)
      from teacher_classes tc
      join classes c on c.id = tc.class_id
     where tc.admin_user_id = v_target
       and tc.madrasa_id = a.madrasa_id), '[]'::jsonb);
end $$;
grant execute on function admin_teacher_classes(uuid, uuid)
  to anon, authenticated;

-- ---------- হাজিরা ও নম্বর: শিক্ষক শুধু নিজের ক্লাস ----------
-- নিচের ফাংশনগুলো আগেরটাই, শুধু require_teacher_class যাচাই
-- আর শিক্ষকের জন্য তালিকা ছাঁকনি যোগ হয়েছে। ফি/হিসাবের RPC
-- আগের মতোই muhtamim+accountant — শিক্ষকের জন্য বন্ধই ছিল।

create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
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
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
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
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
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


create or replace function admin_list_classes(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((select jsonb_agg(to_jsonb(c) order by c.sort_order, c.created_at)
                    from classes c where c.madrasa_id = a.madrasa_id
                      and (a.role <> 'teacher' or exists (
                        select 1 from teacher_classes tc
                         where tc.admin_user_id = a.id and tc.class_id = c.id))),
                  '[]'::jsonb);
end $$;



create or replace function admin_list_students(p_token uuid, p_search text default '') returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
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
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = st.class_id))
      and (coalesce(p_search,'') = '' or st.name ilike '%'||p_search||'%'
           or st.student_code ilike '%'||p_search||'%'
           or st.guardian_mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;



create or replace function admin_list_exams(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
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
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = e.class_id))
      and (p_class_id is null or e.class_id = p_class_id)
  ), '[]'::jsonb);
end $$;



create or replace function admin_save_exam(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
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
  perform require_teacher_class(a, (p->>'class_id')::uuid);
  if nullif(p->>'id','') is not null and a.role = 'teacher' then
    perform require_teacher_class(a,
      (select class_id from exams
        where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id));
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


create or replace function admin_save_exam_subject(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; v_id uuid; v_full numeric;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams
   where id = nullif(p->>'exam_id','')::uuid and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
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


create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  perform require_teacher_class(a, e.class_id);
  return jsonb_build_object('exam', exam_json(e)) || exam_result_rows(e);
end $$;

-- একবারে অনেক নম্বর সেভ: পুরো জামাতের এক বিষয় হোক বা এক ছাত্রের
-- সব বিষয় — একই ফাংশন। obtained খালি (null) দিলে ওই নম্বর মুছে যাবে।
-- একটা ভুল থাকলে পুরোটাই বাতিল হবে, আংশিক সেভ হবে না।


create or replace function admin_save_marks(p_token uuid, p_exam_id uuid, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; m jsonb; es exam_subjects; v_obt numeric; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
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
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams; st students;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id and class_id = e.class_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return marksheet_json(e, st);
end $$;

-- ---------- অ্যাডমিন: ক্লাস রুটিন ----------


create or replace function admin_list_applications(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (select ap.*, coalesce(c.name,'') as class_label
            from admission_applications ap left join classes c on c.id = ap.class_id
           where ap.madrasa_id = a.madrasa_id
             and (coalesce(p_status,'') = '' or ap.status = p_status)) x
  ), '[]'::jsonb);
end $$;



-- যাচাই: নতুন টেবিল/ফাংশন আছে কিনা
select 'step21' as step,
       to_regclass('public.login_attempts') is not null as login_attempts,
       to_regclass('public.teacher_classes') is not null as teacher_classes,
       to_regprocedure('public.app_login(text,text,text)') is not null as app_login;

-- ============================================================
-- ধাপ ২২: রাসেল ভাইয়ের ৯ বিষয়ের ঘাটতি ঠিক করা (সব প্রতিষ্ঠান)
--
-- ২) ছাত্র যোগ করলেই অভিভাবকের অ্যাকাউন্ট: মোবাইলই username,
--    পিন অ্যাডমিন নিজে দেবেন (বাধ্যতামূলক)। একই মোবাইলের
--    আরেক সন্তান থাকলে আগের পিনই চলবে। অভিভাবক লগইন করে
--    নিজে পিন বদলাতে পারবেন (guardian_change_pin)।
--    ভর্তি আবেদন অনুমোদনের সময়ও পিন দিতে হবে।
-- ৩) ছাত্রের ছবি: বকেয়া তালিকা, মাসিক হাজিরা, রসিদ ও
--    ছাত্রের ফি হিসাবে photo_data যোগ।
-- ৪) fetch শুধু যা চাওয়া হবে: public_site থেকে ভেতরের
--    ব্যালান্স বাদ; site_core (শুধু সেটিংস+মডিউল, গ্যালারি/
--    নোটিশ/শিক্ষকের ছবি নয়) অ্যাডমিন/লগইন পেজের জন্য;
--    admin_list_students-এর হালকা রূপ (p_light) ফি পেজের
--    ড্রপডাউনের জন্য — ছবি/ঠিকানা আসবে না।
-- ৭) টেমপ্লেট বদলানো যাবে না: admin_save_settings-এ
--    site_template বদলাতে গেলে error (সুপার অ্যাডমিনের
--    বাছাইই শেষ)। নাম/স্লোগান/লোগো আগের মতোই বদলানো যাবে।
-- ৯) সাবস্ক্রিপশন: কোন প্যাকেজ, কত টাকায়, ট্রায়াল কিনা —
--    admin_subscription_status-এ যোগ। নোটিশ শিক্ষকও
--    মুছতে পারবেন (আগে শুধু মুহতামিম পারতেন)।
--
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই
-- অংশ আছে। pgcrypto ব্যবহার করা ফাংশনে search_path
-- public, extensions রাখা হয়েছে (step18-এর শিক্ষা)।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js
-- (নতুন app.js guardian_change_pin/site_core ডাকে)।
-- ============================================================

-- ---------- ৪) হালকা সাইট তথ্য: অ্যাডমিন/লগইন পেজের জন্য ----------
-- শুধু সেটিংস (ব্যালান্স ছাড়া) + মডিউল; গ্যালারি/নোটিশ/
-- শিক্ষকের ছবি আসবে না — যা চাওয়া হবে শুধু তাই fetch।
create or replace function site_core(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true, 'core', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id'
                - 'opening_balance' - 'opening_zakat_balance',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
    'notices', '[]'::jsonb, 'files', '[]'::jsonb, 'gallery', '[]'::jsonb);
end $$;

-- ---------- ৪) পাবলিক সাইট: ভেতরের ব্যালান্স বাইরে যাবে না ----------
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id'
                - 'opening_balance' - 'opening_zakat_balance',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'designation', designation,
                                          'photo_data', photo_data)
                       order by sort_order, created_at)
        from teachers where madrasa_id = m.id and is_active), '[]'::jsonb)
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

-- ---------- ৭) সেটিংস সেভ: টেমপ্লেট বদলানো যাবে না ----------
-- step20-এর ফাংশন হুবহু, শুধু site_template বদলের চেষ্টায়
-- error, আর ID কার্ডের টেমপ্লেট বাছতে মডিউল লাগবে না
-- (আইডি কার্ড সবসময় দেখা যাবে)।
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_current text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if coalesce(nullif(p->>'opening_balance','')::numeric, 0) < 0
     or coalesce(nullif(p->>'opening_zakat_balance','')::numeric, 0) < 0 then
    raise exception 'শুরুর ব্যালান্স ঋণাত্মক হতে পারে না।';
  end if;
  if nullif(p->>'site_template','') is not null then
    select site_template into v_current
      from institution_settings where madrasa_id = a.madrasa_id;
    if p->>'site_template' is distinct from v_current then
      raise exception 'টেমপ্লেট বদলানো যাবে না। প্রথমে যেটা বেছে নেওয়া হয়েছে সেটাই থাকবে।';
    end if;
  end if;
  if (p ? 'site_sections') and jsonb_typeof(p->'site_sections') <> 'object' then
    raise exception 'অংশের সেটিং ঠিকমতো আসেনি। আবার চেষ্টা করুন।';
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
    hero_title = coalesce(p->>'hero_title', hero_title),
    hero_text = coalesce(p->>'hero_text', hero_text),
    hero_photo_data = case when p ? 'hero_photo_data'
                           then nullif(p->>'hero_photo_data','') else hero_photo_data end,
    principal_name = coalesce(p->>'principal_name', principal_name),
    principal_designation = coalesce(p->>'principal_designation', principal_designation),
    principal_message = coalesce(p->>'principal_message', principal_message),
    principal_photo_data = case when p ? 'principal_photo_data'
                                then nullif(p->>'principal_photo_data','')
                                else principal_photo_data end,
    office_hours = coalesce(p->>'office_hours', office_hours),
    map_url = coalesce(p->>'map_url', map_url),
    facebook_url = coalesce(p->>'facebook_url', facebook_url),
    youtube_url = coalesce(p->>'youtube_url', youtube_url),
    site_sections = case when p ? 'site_sections' then p->'site_sections'
                         else site_sections end,
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- ২) ছাত্র সেভ: অভিভাবকের পিন বাধ্যতামূলক ----------
-- নতুন ছাত্রে পিন না দিলে একই মোবাইলের আগের সন্তানের পিন
-- চলবে; তাও না থাকলে error — অ্যাকাউন্ট ছাড়া ছাত্র হবে না।
-- পিন দিলে একই মোবাইলের সব সন্তানে একই পিন বসবে
-- (অভিভাবকের একটাই অ্যাকাউন্ট)।
create or replace function admin_save_student(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_code text;
        v_mobile text; v_pin text; v_hash text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  v_mobile := normalize_mobile(p->>'guardian_mobile');
  if length(v_mobile) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  v_pin := coalesce(p->>'guardian_pin','');
  if v_pin <> '' and length(normalize_pin(v_pin)) < 4 then
    raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  -- একই মোবাইলের আগের সন্তানের পিন (থাকলে)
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
    -- সম্পাদনায় আইডি খালি রাখলে আগেরটাই থাকবে
    select student_code into v_code from students
     where id = nullif(p->>'id','')::uuid and madrasa_id = a.madrasa_id;
  end if;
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
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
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
        guardian_mobile = v_mobile,
        guardian_pin_hash = case when v_pin <> ''
                                 then crypt(normalize_pin(v_pin), gen_salt('bf'))
                                 when guardian_pin_hash is null then v_hash
                                 else guardian_pin_hash end,
        address = coalesce(p->>'address',''),
        photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','') else photo_data end,
        card_expiry = nullif(p->>'card_expiry','')::date,
        is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  end if;
  -- পিন বসালে একই মোবাইলের সব সন্তানে একই পিন (এক অ্যাকাউন্ট)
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

-- ---------- ২) ভর্তি আবেদন অনুমোদন: পিনসহ ----------
-- পুরনো ৩-আর্গুমেন্ট রূপ বাদ; নতুনটায় p_guardian_pin
-- ঐচ্ছিক (না দিলে একই মোবাইলের আগের পিন, তাও না থাকলে
-- error — অনুমোদন হবে না, আগে পিন দিতে হবে)।
drop function if exists admin_decide_application(uuid, uuid, boolean);
create or replace function admin_decide_application(
  p_token uuid, p_id uuid, p_approve boolean, p_guardian_pin text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; ap admission_applications; v_student uuid; v_code text;
        v_hash text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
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
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data)
    values (a.madrasa_id, v_code, ap.student_name, ap.father_name, ap.mother_name, ap.class_id,
        ap.date_of_birth, ap.blood_group, ap.guardian_name, ap.guardian_mobile, v_hash,
        ap.address, ap.photo_data)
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

-- ---------- ২) অভিভাবক নিজে পিন বদলাবেন (লগইন অবস্থায়) ----------
create or replace function guardian_change_pin(
  p_token uuid, p_old_pin text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare s sessions; v_hash text;
begin
  s := require_guardian(p_token);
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
  update students
     set guardian_pin_hash = crypt(normalize_pin(p_new_pin), gen_salt('bf'))
   where madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11);
  -- অন্য জায়গার লগইন বন্ধ, এই লগইনটা থাকবে
  delete from sessions
   where kind = 'guardian' and madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and token <> p_token;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- ৪) ছাত্র তালিকা: হালকা রূপ (ড্রপডাউনের জন্য) ----------
drop function if exists admin_list_students(uuid, text);
create or replace function admin_list_students(
  p_token uuid, p_search text default '', p_light boolean default false)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((
    select jsonb_agg(
      case when coalesce(p_light, false) then jsonb_build_object(
        'id', st.id, 'student_code', st.student_code, 'name', st.name,
        'class_id', st.class_id, 'is_active', st.is_active,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      else jsonb_build_object(
        'id', st.id, 'student_code', st.student_code, 'name', st.name,
        'father_name', st.father_name, 'mother_name', st.mother_name,
        'class_id', st.class_id, 'roll_no', st.roll_no,
        'date_of_birth', st.date_of_birth, 'blood_group', st.blood_group,
        'guardian_name', st.guardian_name, 'guardian_mobile', st.guardian_mobile,
        'address', st.address, 'photo_data', st.photo_data,
        'card_expiry', st.card_expiry, 'is_active', st.is_active,
        'has_pin', st.guardian_pin_hash is not null,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      end
      order by c.sort_order, st.roll_no, st.name)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = st.class_id))
      and (coalesce(p_search,'') = '' or st.name ilike '%'||p_search||'%'
           or st.student_code ilike '%'||p_search||'%'
           or st.guardian_mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

-- ---------- ৩) বকেয়া তালিকায় ছাত্রের ছবি ----------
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
        'photo_data', st.photo_data,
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

-- ---------- ৩) মাসিক হাজিরায় ছাত্রের ছবি ----------
create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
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
        'photo_data', x.photo_data,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no, st.photo_data,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active and st.class_id = p_class_id
        group by st.id, st.name, st.student_code, st.roll_no, st.photo_data
      ) x
    ), '[]'::jsonb));
end $$;

-- ---------- ৩+৮) রসিদে ছাত্রের ছবি ----------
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
    'photo_data', st.photo_data,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

-- ---------- ৩+৮) ছাত্রের ফি হিসাবে ছবি ----------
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
      'photo_data', st.photo_data,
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

-- ---------- ৯) নোটিশ শিক্ষকও মুছতে পারবেন ----------
create or replace function admin_delete_notice(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- ৯) সাবস্ক্রিপশন: প্যাকেজ ও টাকা ----------
create or replace function admin_subscription_status(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  o pathangon_payment_orders;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_status text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  v_status := case
    when m.subscription_status = 'expired'
         or (m.subscription_until is not null
             and m.subscription_until < v_today)
    then 'expired' else 'active' end;
  -- সর্বশেষ মিলে-যাওয়া/অনুমোদিত অর্ডার = নেওয়া প্যাকেজ
  select * into o from pathangon_payment_orders
   where institution_id = m.id and status in ('matched', 'approved')
   order by updated_at desc, created_at desc limit 1;
  return jsonb_build_object(
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code,
    'subscription_expires_at', m.subscription_until,
    'days_left', case when m.subscription_until is null then null
                      else m.subscription_until - v_today end,
    'status', v_status,
    'is_trial', coalesce(m.is_trial, false),
    'has_package', o.id is not null,
    'package', o.package,
    'billing', o.billing,
    'product', o.product,
    'amount', o.amount,
    'last_payment_at', case when o.id is null then null else o.updated_at end,
    'message_bn', case
      when coalesce(m.is_trial, false) and o.id is null
        then 'ফ্রি ট্রায়াল চলছে। এখনো কোনো প্যাকেজ নেওয়া হয়নি।'
      when o.id is null
        then 'এখনো কোনো প্যাকেজ নেওয়া হয়নি।'
      when v_status = 'expired'
        then 'সাবস্ক্রিপশনের মেয়াদ শেষ। নবায়ন করুন।'
      else 'সাবস্ক্রিপশন চালু আছে।' end);
end $$;

grant execute on function site_core(text) to anon, authenticated;
grant execute on function guardian_change_pin(uuid, text, text) to anon, authenticated;
grant execute on function admin_decide_application(uuid, uuid, boolean, text)
  to anon, authenticated;
grant execute on function admin_list_students(uuid, text, boolean)
  to anon, authenticated;

-- যাচাই
select 'step22' as step,
       to_regprocedure('public.site_core(text)') is not null as site_core,
       to_regprocedure('public.guardian_change_pin(uuid,text,text)') is not null
         as guardian_change_pin,
       to_regprocedure('public.admin_decide_application(uuid,uuid,boolean,text)')
         is not null as decide_with_pin,
       to_regprocedure('public.admin_list_students(uuid,text,boolean)')
         is not null as students_light;
-- ============================================================
-- ধাপ ২৩: অ্যাডমিন প্যানেলের ঘাটতি পূরণ (সব প্রতিষ্ঠান)
--
-- ১) হোম (ড্যাশবোর্ড): admin_dashboard — মোট ছাত্র, আজকের
--    হাজিরা, অপেক্ষমাণ ভর্তি আবেদন, শিক্ষক সংখ্যা; ফির
--    হিসাব শুধু মুহতামিম/হিসাবরক্ষক (শিক্ষকের জন্য নয়)।
-- ২) হাজিরা: জামাত খালি (null) দিলে সব জামাত একসঙ্গে;
--    শিক্ষক হলে শুধু নিজের দায়িত্বের জামাতগুলো।
-- ৩) ফি: ছাত্র যোগ/ভর্তির সময় ভর্তি ফি ও মাসিক ফি ধরা
--    যাবে (students.admission_fee / monthly_fee)। ছাত্রের
--    মোট নির্ধারিত = জামাতের খাত + ভর্তি ফি + মাসিক ফি।
--    admin_fee_summary: মোট ছাত্র, মোট নির্ধারিত, আজ আদায়,
--    এই মাসে আদায়, মাসের মাসিক ফি মোট ও বাকি, মোট বকেয়া।
--    অভিভাবকের ফি হিসাবে ছাত্রের তথ্য যাবে, যাতে তিনি
--    ডিজিটাল রসিদ দেখতে/ছাপতে পারেন।
-- ৪) পরীক্ষা: ফলাফল পাবলিশ না করলে অভিভাবক দেখতে পাবেন
--    না (exams.is_published)। আগের পরীক্ষাগুলো পাবলিশ
--    করা ধরা হয়েছে (default true), নতুন পরীক্ষা অপাবলিশ
--    অবস্থায় তৈরি হবে; অ্যাডমিন পাবলিশ বোতামে প্রকাশ
--    করবেন (admin_publish_exam)।
-- ৫) রুটিন/নোটিশ/শিক্ষক+বেতন/দাতা আগেই ছিল — বদল নেই।
--
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই
-- অংশ আছে। pgcrypto ফাংশনে search_path public, extensions।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js + css/app.css
-- (নতুন app.js admin_dashboard/admin_fee_summary/
-- admin_publish_exam ডাকে)।
-- ============================================================

alter table students add column if not exists
  admission_fee numeric(12,2) not null default 0;
alter table students add column if not exists
  monthly_fee numeric(12,2) not null default 0;
alter table exams add column if not exists
  is_published boolean not null default true;

-- ---------- ৩) ছাত্রের মোট নির্ধারিত ফি ----------
-- জামাতের খাত + সবার খাত + নিজের ভর্তি ফি + মাসিক ফি
create or replace function student_fee_total(p_student students) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(amount) from class_fees
                    where madrasa_id = p_student.madrasa_id
                      and (class_id is null or class_id = p_student.class_id)), 0)
       + coalesce(p_student.admission_fee, 0)
       + coalesce(p_student.monthly_fee, 0)
$$;

-- ---------- ৩) ছাত্র সেভ: ভর্তি ফি ও মাসিক ফিসহ ----------
-- step22-এর ফাংশন হুবহু, শুধু দুটি ফি যোগ। ফি না পাঠালে
-- (পুরনো কলার) আগের মানই থাকবে, শূন্য হয়ে যাবে না।
create or replace function admin_save_student(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_code text;
        v_mobile text; v_pin text; v_hash text;
        v_adm numeric; v_mon numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  v_mobile := normalize_mobile(p->>'guardian_mobile');
  if length(v_mobile) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  v_pin := coalesce(p->>'guardian_pin','');
  if v_pin <> '' and length(normalize_pin(v_pin)) < 4 then
    raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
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
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
  end if;
  if nullif(p->>'id','') is null then
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, card_expiry, admission_fee, monthly_fee)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date, v_adm, v_mon)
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

-- ---------- ৩) ভর্তি অনুমোদন: পিন + ভর্তি ফি + মাসিক ফি ----------
drop function if exists admin_decide_application(uuid, uuid, boolean, text);
create or replace function admin_decide_application(
  p_token uuid, p_id uuid, p_approve boolean, p_guardian_pin text default null,
  p_admission_fee numeric default 0, p_monthly_fee numeric default 0)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; ap admission_applications; v_student uuid; v_code text;
        v_hash text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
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
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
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

-- ---------- ৩) ছাত্র তালিকা: ফি দুটি + হালকা রূপে রোল ----------
create or replace function admin_list_students(
  p_token uuid, p_search text default '', p_light boolean default false)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((
    select jsonb_agg(
      case when coalesce(p_light, false) then jsonb_build_object(
        'id', st.id, 'student_code', st.student_code, 'name', st.name,
        'roll_no', st.roll_no,
        'class_id', st.class_id, 'is_active', st.is_active,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      else jsonb_build_object(
        'id', st.id, 'student_code', st.student_code, 'name', st.name,
        'father_name', st.father_name, 'mother_name', st.mother_name,
        'class_id', st.class_id, 'roll_no', st.roll_no,
        'date_of_birth', st.date_of_birth, 'blood_group', st.blood_group,
        'guardian_name', st.guardian_name, 'guardian_mobile', st.guardian_mobile,
        'address', st.address, 'photo_data', st.photo_data,
        'card_expiry', st.card_expiry, 'is_active', st.is_active,
        'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
        'has_pin', st.guardian_pin_hash is not null,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      end
      order by c.sort_order, st.roll_no, st.name)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = st.class_id))
      and (coalesce(p_search,'') = '' or st.name ilike '%'||p_search||'%'
           or st.student_code ilike '%'||p_search||'%'
           or st.roll_no ilike '%'||p_search||'%'
           or st.guardian_mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

-- ---------- ৩) ফি সারসংক্ষেপ: আজ / এই মাসে আদায় ও বাকি ----------
create or replace function admin_fee_summary(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_month date := date_trunc('month',
                          (now() at time zone 'Asia/Dhaka')::date)::date;
        v_students int; v_due numeric; v_paid numeric;
        v_today_paid numeric; v_month_paid numeric; v_month_fee numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  select count(*), coalesce(sum(student_fee_total(st)),0),
         coalesce(sum(st.monthly_fee),0)
    into v_students, v_due, v_month_fee
    from students st
   where st.madrasa_id = a.madrasa_id and st.is_active;
  select coalesce(sum(amount),0),
         coalesce(sum(amount) filter (where paid_on = v_today),0),
         coalesce(sum(amount) filter (where paid_on >= v_month
                                        and paid_on < v_month + interval '1 month'),0)
    into v_paid, v_today_paid, v_month_paid
    from fee_payments where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'total_students', v_students,
    'total_due', v_due, 'total_paid', v_paid,
    'balance', greatest(v_due - v_paid, 0),
    'today_collected', v_today_paid,
    'month_collected', v_month_paid,
    'month_expected', v_month_fee,
    'month_remaining', greatest(v_month_fee - v_month_paid, 0));
end $$;

-- ---------- ১) হোম ড্যাশবোর্ড ----------
create or replace function admin_dashboard(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_scope int; v_present int; v_absent int; v_leave int;
begin
  a := require_admin(p_token);
  select count(*) into v_scope from students st
   where st.madrasa_id = a.madrasa_id and st.is_active
     and (a.role <> 'teacher' or exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id));
  select count(*) filter (where at.status = 'present'),
         count(*) filter (where at.status = 'absent'),
         count(*) filter (where at.status = 'leave')
    into v_present, v_absent, v_leave
    from attendance at
    join students st on st.id = at.student_id
   where at.madrasa_id = a.madrasa_id and at.att_date = v_today
     and st.is_active
     and (a.role <> 'teacher' or exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id));
  return jsonb_build_object(
    'total_students', v_scope,
    'total_classes', (select count(*) from classes c
                       where c.madrasa_id = a.madrasa_id
                         and (a.role <> 'teacher' or exists (
                           select 1 from teacher_classes tc
                            where tc.admin_user_id = a.id
                              and tc.class_id = c.id))),
    'total_teachers', (select count(*) from teachers
                        where madrasa_id = a.madrasa_id and is_active),
    'pending_applications', case
      when a.role in ('muhtamim','accountant') then
        (select count(*) from admission_applications
          where madrasa_id = a.madrasa_id and status = 'pending')
      else null end,
    'today_present', coalesce(v_present,0),
    'today_absent', coalesce(v_absent,0),
    'today_leave', coalesce(v_leave,0),
    'today_not_marked', greatest(v_scope - coalesce(v_present,0)
                                  - coalesce(v_absent,0)
                                  - coalesce(v_leave,0), 0),
    'fees', case
      when a.role in ('muhtamim','accountant')
           and module_enabled(a.madrasa_id, 'fees')
      then admin_fee_summary(p_token) else null end);
end $$;

-- ---------- ২) হাজিরা: সব জামাত একসঙ্গে (null = সব) ----------
create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  return jsonb_build_object(
    'date', p_date,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'photo_data', st.photo_data,
        'class_id', st.class_id,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'status', at.status)
        order by coalesce(c.sort_order, 9999),
                 (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) nulls last,
                 st.name)
      from students st
      left join classes c on c.id = st.class_id
      left join attendance at on at.student_id = st.id and at.att_date = p_date
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
        and (a.role <> 'teacher' or exists (
          select 1 from teacher_classes tc
           where tc.admin_user_id = a.id and tc.class_id = st.class_id))
    ), '[]'::jsonb));
end $$;

create or replace function admin_save_attendance(p_token uuid, p_class_id uuid, p_date date, p_marks jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  if p_date is null then raise exception 'তারিখ দিন।'; end if;
  if p_date > (now() at time zone 'Asia/Dhaka')::date then raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।'; end if;
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    if not exists (select 1 from students st
                    where st.id = (m->>'student_id')::uuid
                      and st.madrasa_id = a.madrasa_id
                      and (p_class_id is null or st.class_id = p_class_id)
                      and (a.role <> 'teacher' or exists (
                        select 1 from teacher_classes tc
                         where tc.admin_user_id = a.id
                           and tc.class_id = st.class_id))) then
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

create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'days_marked', (select count(distinct at.att_date) from attendance at
                     join students st on st.id = at.student_id
                     where at.madrasa_id = a.madrasa_id
                       and at.att_date >= v_from and at.att_date < v_to
                       and (p_class_id is null or st.class_id = p_class_id)
                       and (a.role <> 'teacher' or exists (
                         select 1 from teacher_classes tc
                          where tc.admin_user_id = a.id
                            and tc.class_id = st.class_id))),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code, 'roll_no', x.roll_no,
        'photo_data', x.photo_data, 'class_name', x.class_name,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by x.class_sort,
                 (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no, st.photo_data,
          coalesce(c.name,'') ||
            case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end
            as class_name,
          coalesce(c.sort_order, 9999) as class_sort,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join classes c on c.id = st.class_id
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active
          and (p_class_id is null or st.class_id = p_class_id)
          and (a.role <> 'teacher' or exists (
            select 1 from teacher_classes tc
             where tc.admin_user_id = a.id and tc.class_id = st.class_id))
        group by st.id, st.name, st.student_code, st.roll_no, st.photo_data,
                 c.name, c.section, c.sort_order
      ) x
    ), '[]'::jsonb));
end $$;

-- ---------- ৩) ছাত্রের ফি হিসাব: নিজের ফি দুটিসহ ----------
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
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
        union all
        select 3, title, amount from class_fees
         where madrasa_id = a.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- ---------- ৩) অভিভাবকের ফি ও ডিজিটাল রসিদ ----------
create or replace function guardian_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students; v_total numeric; v_paid numeric;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
        union all
        select 3, title, amount from class_fees
         where madrasa_id = st.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- ---------- ৪) পরীক্ষা পাবলিশ ----------
create or replace function exam_json(p_exam exams) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', p_exam.id, 'name', p_exam.name, 'class_id', p_exam.class_id,
    'exam_date', p_exam.exam_date, 'exam_year', p_exam.exam_year,
    'is_published', coalesce(p_exam.is_published, true),
    'class_name', coalesce((select c.name ||
                      case when coalesce(c.section,'') <> ''
                           then ' (' || c.section || ')' else '' end
                      from classes c where c.id = p_exam.class_id), ''))
$$;

-- নতুন পরীক্ষা অপাবলিশ অবস্থায় তৈরি হবে
create or replace function admin_save_exam(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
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
  perform require_teacher_class(a, (p->>'class_id')::uuid);
  if nullif(p->>'id','') is not null and a.role = 'teacher' then
    perform require_teacher_class(a,
      (select class_id from exams
        where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id));
  end if;
  v_date := nullif(p->>'exam_date','')::date;
  if nullif(p->>'id','') is null then
    insert into exams (madrasa_id, name, class_id, exam_date, exam_year, is_published)
    values (a.madrasa_id, trim(p->>'name'), (p->>'class_id')::uuid, v_date,
            coalesce(extract(year from v_date)::int, extract(year from current_date)::int),
            false)
    returning id into v_id;
  else
    update exams set name = trim(p->>'name'), class_id = (p->>'class_id')::uuid,
           exam_date = v_date,
           exam_year = coalesce(extract(year from v_date)::int, exam_year)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
    update exam_subjects set class_id = (p->>'class_id')::uuid where exam_id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_publish_exam(
  p_token uuid, p_exam_id uuid, p_published boolean)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'exams');
  select * into e from exams
   where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  update exams set is_published = coalesce(p_published, true)
   where id = e.id;
  return jsonb_build_object('id', e.id,
                            'is_published', coalesce(p_published, true));
end $$;

-- অভিভাবক শুধু পাবলিশ করা ফলাফল দেখবেন
create or replace function guardian_results(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students; e exams; v_out jsonb := '[]'::jsonb; r jsonb; v_row jsonb;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'exams');
  if st.class_id is null then return v_out; end if;
  for e in select * from exams
            where madrasa_id = st.madrasa_id and class_id = st.class_id
              and coalesce(is_published, true)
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
  if not coalesce(e.is_published, true) then
    raise exception 'ফলাফল এখনো প্রকাশ হয়নি।';
  end if;
  return marksheet_json(e, st);
end $$;

grant execute on function admin_dashboard(uuid) to anon, authenticated;
grant execute on function admin_fee_summary(uuid) to anon, authenticated;
grant execute on function admin_publish_exam(uuid, uuid, boolean)
  to anon, authenticated;
grant execute on function admin_decide_application(
  uuid, uuid, boolean, text, numeric, numeric) to anon, authenticated;

-- যাচাই
select 'step23' as step,
       to_regprocedure('public.admin_dashboard(uuid)') is not null as dashboard,
       to_regprocedure('public.admin_fee_summary(uuid)') is not null as fee_summary,
       to_regprocedure('public.admin_publish_exam(uuid,uuid,boolean)')
         is not null as publish_exam,
       exists (select 1 from information_schema.columns
                where table_name = 'students'
                  and column_name = 'admission_fee') as admission_fee,
       exists (select 1 from information_schema.columns
                where table_name = 'students'
                  and column_name = 'monthly_fee') as monthly_fee;
-- ============================================================
-- ধাপ ২৪: তিন প্যানেল (রাসেলের নির্দেশ ২০২৬-১২-২৮ রাত)
--
-- ১) শিক্ষক যোগের সময় অ্যাডমিন নম্বর (মোবাইল) ও পাসওয়ার্ড
--    দেবেন — শিক্ষকের লগইন অ্যাকাউন্ট তখনই তৈরি হবে
--    (teachers.admin_user_id দিয়ে যুক্ত)। একই ফর্মে কোন
--    ক্লাস/জামাত তার দায়িত্বে তাও বসানো যাবে।
-- ২) শিক্ষক প্যানেলের হোম: teacher_home — নিজের ক্লাস,
--    আজকের হাজিরা, পরীক্ষা ও ছুটির আবেদনের সংখ্যা।
-- ৩) শিক্ষক/অ্যাডমিন নিজের পাসওয়ার্ড বদলাতে পারবেন:
--    admin_change_own_pin।
-- ৪) অভিভাবক প্যানেলের সারসংক্ষেপ: guardian_summary —
--    এই মাসের উপস্থিত/অনুপস্থিত/ছুটি, ফি বকেয়া আছে কিনা,
--    সর্বশেষ প্রকাশিত পরীক্ষার ফল (না থাকলে null)।
-- ৫) শিক্ষক মুছলে তার লগইন অ্যাকাউন্টও মুছবে।
--
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js ও css/app.css।
-- ============================================================

alter table teachers add column if not exists
  admin_user_id uuid references admin_users(id) on delete set null;
create unique index if not exists teachers_admin_user_unique
  on teachers (admin_user_id) where admin_user_id is not null;

-- ---------- শিক্ষক সেভ: লগইন অ্যাকাউন্ট + ক্লাসসহ ----------
-- p-তে login_pin থাকলে (খালি নয়) লগইন তৈরি/পাসওয়ার্ড বদল;
-- class_ids থাকলে দায়িত্বের ক্লাসের তালিকা পুরোটা বসবে।
-- মোবাইল নম্বরই লগইনের নাম।
create or replace function admin_save_teacher(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users; v_id uuid; v_salary numeric;
  v_mobile text; v_pin text; v_admin uuid; v_active boolean;
  v_bad int; cid text;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'teachers');
  if coalesce(trim(p->>'name'),'') = '' then
    raise exception 'শিক্ষকের নাম দিন।';
  end if;
  v_salary := coalesce(nullif(p->>'monthly_salary','')::numeric, 0);
  if v_salary < 0 then raise exception 'বেতনের পরিমাণ ঠিক দিন।'; end if;
  v_mobile := normalize_mobile(p->>'mobile');
  v_pin := coalesce(p->>'login_pin','');
  v_active := coalesce((p->>'is_active')::boolean, true);

  if nullif(p->>'id','') is null then
    insert into teachers (madrasa_id, name, designation, mobile,
                          joining_date, monthly_salary, is_active,
                          photo_data, sort_order)
    values (a.madrasa_id, trim(p->>'name'), coalesce(p->>'designation',''),
            v_mobile, nullif(p->>'joining_date','')::date, v_salary,
            v_active,
            case when p ? 'photo_data' then nullif(p->>'photo_data','') end,
            coalesce(nullif(p->>'sort_order','')::int, 0))
    returning id into v_id;
  else
    update teachers set name = trim(p->>'name'),
      designation = coalesce(p->>'designation',''),
      mobile = v_mobile,
      joining_date = nullif(p->>'joining_date','')::date,
      monthly_salary = v_salary,
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','')
                        else photo_data end,
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id, admin_user_id into v_id, v_admin;
    if v_id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  end if;

  -- লগইন অ্যাকাউন্ট
  if v_pin <> '' then
    if length(v_mobile) < 11 then
      raise exception 'লগইনের জন্য শিক্ষকের সঠিক মোবাইল নম্বর দিন।';
    end if;
    if length(normalize_pin(v_pin)) < 4 then
      raise exception 'পাসওয়ার্ড কমপক্ষে ৪ সংখ্যার হতে হবে।';
    end if;
    if exists (select 1 from admin_users
                where (madrasa_id = a.madrasa_id and username = v_mobile
                       or mobile = v_mobile)
                  and id is distinct from v_admin) then
      raise exception 'এই নম্বরে আগেই একটা অ্যাকাউন্ট আছে।';
    end if;
    if v_admin is null then
      insert into admin_users (madrasa_id, username, display_name, role,
                               pin_hash, mobile, is_active)
      values (a.madrasa_id, v_mobile, trim(p->>'name'), 'teacher',
              crypt(normalize_pin(v_pin), gen_salt('bf')), v_mobile, v_active)
      returning id into v_admin;
      update teachers set admin_user_id = v_admin where id = v_id;
    else
      update admin_users set username = v_mobile, mobile = v_mobile,
        display_name = trim(p->>'name'),
        pin_hash = crypt(normalize_pin(v_pin), gen_salt('bf')),
        is_active = v_active
       where id = v_admin;
      delete from sessions where admin_user_id = v_admin;
    end if;
  elsif v_admin is not null then
    -- পাসওয়ার্ড না দিলে আগেরটাই থাকবে; নাম/নম্বর/চালু মিলিয়ে দেওয়া
    if length(v_mobile) >= 11 and exists (
        select 1 from admin_users
         where (madrasa_id = a.madrasa_id and username = v_mobile
                or mobile = v_mobile)
           and id is distinct from v_admin) then
      raise exception 'এই নম্বরে আগেই একটা অ্যাকাউন্ট আছে।';
    end if;
    update admin_users set display_name = trim(p->>'name'),
      is_active = v_active,
      username = case when length(v_mobile) >= 11 then v_mobile
                      else username end,
      mobile = case when length(v_mobile) >= 11 then v_mobile
                    else mobile end
     where id = v_admin;
    if not v_active then
      delete from sessions where admin_user_id = v_admin;
    end if;
  end if;

  -- দায়িত্বের ক্লাস/জামাত
  if p ? 'class_ids' and (v_admin is not null
     or jsonb_array_length(coalesce(p->'class_ids','[]'::jsonb)) > 0) then
    if v_admin is null then
      raise exception 'ক্লাস বসাতে আগে শিক্ষকের লগইন পাসওয়ার্ড দিন।';
    end if;
    select count(*) into v_bad
      from jsonb_array_elements_text(coalesce(p->'class_ids','[]'::jsonb)) x
     where not exists (select 1 from classes
                        where id = x::uuid and madrasa_id = a.madrasa_id);
    if v_bad > 0 then raise exception 'ক্লাস/জামাত পাওয়া যায়নি।'; end if;
    delete from teacher_classes where admin_user_id = v_admin;
    for cid in select jsonb_array_elements_text(
                     coalesce(p->'class_ids','[]'::jsonb)) loop
      insert into teacher_classes (admin_user_id, class_id, madrasa_id)
      values (v_admin, cid::uuid, a.madrasa_id)
      on conflict do nothing;
    end loop;
  end if;

  return jsonb_build_object('id', v_id, 'admin_user_id', v_admin,
                            'has_login', v_admin is not null);
end $$;
grant execute on function admin_save_teacher(uuid, jsonb)
  to anon, authenticated;

-- ---------- শিক্ষক তালিকা: লগইন ও ক্লাসসহ ----------
create or replace function admin_list_teachers(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'teachers');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'name', t.name, 'designation', t.designation,
      'mobile', t.mobile, 'joining_date', t.joining_date,
      'monthly_salary', t.monthly_salary, 'is_active', t.is_active,
      'photo_data', t.photo_data, 'sort_order', t.sort_order,
      'admin_user_id', t.admin_user_id,
      'has_login', t.admin_user_id is not null,
      'class_ids', coalesce((select jsonb_agg(tc.class_id)
                                from teacher_classes tc
                               where tc.admin_user_id = t.admin_user_id),
                            '[]'::jsonb),
      'class_names', coalesce((select jsonb_agg(c.name
                                  order by c.sort_order, c.created_at)
                                from teacher_classes tc
                                join classes c on c.id = tc.class_id
                               where tc.admin_user_id = t.admin_user_id),
                            '[]'::jsonb),
      'last_paid_month', x.last_month, 'last_paid_on', x.last_on)
      order by t.is_active desc, t.sort_order, t.created_at)
    from teachers t
    left join (select teacher_id, max(month) as last_month,
                      max(paid_on) as last_on
                 from salary_payments where madrasa_id = a.madrasa_id
                group by teacher_id) x on x.teacher_id = t.id
    where t.madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;
grant execute on function admin_list_teachers(uuid) to anon, authenticated;

-- ---------- শিক্ষক মুছলে লগইন অ্যাকাউন্টও মুছবে ----------
create or replace function admin_delete_teacher(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_admin uuid;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'teachers');
  select admin_user_id into v_admin from teachers
   where id = p_id and madrasa_id = a.madrasa_id;
  delete from teachers where id = p_id and madrasa_id = a.madrasa_id;
  if v_admin is not null then
    delete from admin_users where id = v_admin
      and madrasa_id = a.madrasa_id and role = 'teacher';
  end if;
end $$;
grant execute on function admin_delete_teacher(uuid, uuid)
  to anon, authenticated;

-- ---------- নিজের পাসওয়ার্ড বদল (শিক্ষক/অ্যাডমিন) ----------
create or replace function admin_change_own_pin(
  p_token uuid, p_old_pin text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  if a.pin_hash <> crypt(normalize_pin(p_old_pin), a.pin_hash) then
    raise exception 'আগের পাসওয়ার্ড ঠিক নয়।';
  end if;
  if length(normalize_pin(p_new_pin)) < 4 then
    raise exception 'নতুন পাসওয়ার্ড কমপক্ষে ৪ সংখ্যার হতে হবে।';
  end if;
  update admin_users
     set pin_hash = crypt(normalize_pin(p_new_pin), gen_salt('bf'))
   where id = a.id;
  delete from sessions where admin_user_id = a.id and token <> p_token;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_change_own_pin(uuid, text, text)
  to anon, authenticated;

-- ---------- শিক্ষক প্যানেলের হোম ----------
create or replace function teacher_home(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_today date;
begin
  a := require_admin(p_token, array['teacher']);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  return jsonb_build_object(
    'display_name', a.display_name,
    'today', v_today,
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'section', c.section,
        'students', (select count(*) from students st
                      where st.class_id = c.id and st.is_active),
        'present_today', (select count(*) from attendance at
                           join students st on st.id = at.student_id
                          where st.class_id = c.id and st.is_active
                            and at.att_date = v_today
                            and at.status = 'present'),
        'absent_today', (select count(*) from attendance at
                          join students st on st.id = at.student_id
                         where st.class_id = c.id and st.is_active
                           and at.att_date = v_today
                           and at.status = 'absent'),
        'marked_today', (select count(*) from attendance at
                          join students st on st.id = at.student_id
                         where st.class_id = c.id and st.is_active
                           and at.att_date = v_today))
        order by c.sort_order, c.created_at)
      from teacher_classes tc
      join classes c on c.id = tc.class_id
     where tc.admin_user_id = a.id and tc.madrasa_id = a.madrasa_id),
    '[]'::jsonb),
    'exams_unpublished', (select count(*) from exams e
       join teacher_classes tc on tc.class_id = e.class_id
        and tc.admin_user_id = a.id
      where e.madrasa_id = a.madrasa_id and not e.is_published),
    'leave_pending', (select count(*) from leave_applications la
       join students st on st.id = la.student_id
       join teacher_classes tc on tc.class_id = st.class_id
        and tc.admin_user_id = a.id
      where la.madrasa_id = a.madrasa_id and la.status = 'pending'));
end $$;
grant execute on function teacher_home(uuid) to anon, authenticated;

-- ---------- অভিভাবক প্যানেলের সারসংক্ষেপ ----------
create or replace function guardian_summary(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  st students; v_month date; v_exam jsonb;
  v_att boolean; v_fees boolean; v_exams boolean;
begin
  st := guardian_student(p_token, p_student_id);
  v_month := date_trunc('month',
    (now() at time zone 'Asia/Dhaka')::date)::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_fees := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'fees'
      and not is_enabled);
  v_exams := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'exams'
      and not is_enabled);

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
                           - student_fee_paid(st.id), 0))
      end,
    'latest_exam', v_exam);
end $$;
grant execute on function guardian_summary(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step24' as step,
  to_regprocedure('public.teacher_home(uuid)') is not null as teacher_home,
  to_regprocedure('public.guardian_summary(uuid,uuid)') is not null
    as guardian_summary,
  to_regprocedure('public.admin_change_own_pin(uuid,text,text)')
    is not null as change_own_pin,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'teachers'
             and column_name = 'admin_user_id') as teacher_login_link;

-- ---------- অভিভাবকের সন্তান তালিকা: রোলসহ ----------
create or replace function guardian_children(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare s sessions;
begin
  s := require_guardian(p_token);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'roll_no', st.roll_no,
      'father_name', st.father_name, 'blood_group', st.blood_group,
      'photo_data', st.photo_data,
      'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      order by st.created_at)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = s.madrasa_id and st.is_active
      and right(normalize_mobile(st.guardian_mobile), 11) = s.guardian_mobile
  ), '[]'::jsonb);
end $$;
grant execute on function guardian_children(uuid) to anon, authenticated;


-- ============================================================
-- ধাপ ২৫: নোটিশ আলাদা দল বেছে পাঠানো (রাসেলের নির্দেশ
-- ২০২৬-১২-২৮ সকাল)
--
-- নোটিশ দেওয়ার সময় বেছে নেওয়া যাবে কারা পাবে:
--   public    = সবার জন্য (ওয়েবসাইটসহ)
--   teachers  = সব শিক্ষক
--   teacher   = নির্দিষ্ট শিক্ষক (audience_teacher_id)
--   guardians = সব অভিভাবক (শিক্ষকরা দেখবেন না, ওয়েবসাইটেও নয়)
--   class     = নির্দিষ্ট ক্লাস/জামাতের অভিভাবক (audience_class_id)
--   student   = নির্দিষ্ট ছাত্রের অভিভাবক (audience_student_id)
--
-- যার জন্য নয় সে দেখতে পাবে না — সার্ভারেই আটকানো:
--   * ওয়েবসাইটে শুধু public (is_public শুধু তখনই true থাকে,
--     তাই পাবলিক পেজের পুরনো হিসাব বদলাতে হয়নি)
--   * অভিভাবক প্যানেলে public/guardians + নিজের সন্তানের
--     ক্লাসের + নিজের সন্তানের নোটিশ
--   * শিক্ষক প্যানেলে public/teachers + নিজের নামে পাঠানো +
--     নিজে যেগুলো দিয়েছেন (created_by) সেগুলো
--   * মুহতামিম সব দেখবেন; হিসাবরক্ষক শুধু public
-- পুরনো নোটিশ আগের মতোই: is_public true -> public,
-- false -> guardians।
--
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js ও css/app.css।
-- ============================================================

alter table notices add column if not exists audience text;
alter table notices add column if not exists
  audience_teacher_id uuid references teachers(id) on delete set null;
alter table notices add column if not exists
  audience_class_id uuid references classes(id) on delete set null;
alter table notices add column if not exists
  audience_student_id uuid references students(id) on delete set null;
alter table notices add column if not exists
  created_by uuid references admin_users(id) on delete set null;

-- পুরনো নোটিশ: আগের আচরণই থাকবে
update notices
   set audience = case when is_public then 'public' else 'guardians' end
 where audience is null;

alter table notices alter column audience set default 'public';
alter table notices alter column audience set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'notices_audience_check'
       and conrelid = 'notices'::regclass
  ) then
    alter table notices add constraint notices_audience_check
      check (audience in
        ('public','teachers','teacher','guardians','class','student'));
  end if;
end $$;

create index if not exists notices_madrasa_audience_idx
  on notices (madrasa_id, audience, notice_date desc, created_at desc);

-- ---------- নোটিশের তালিকা: ভূমিকা অনুযায়ী ছাঁকা ----------
create or replace function admin_list_notices(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', n.id, 'title', n.title, 'body', n.body,
      'notice_date', n.notice_date,
      'is_public', n.is_public, 'created_at', n.created_at,
      'audience', n.audience,
      'audience_teacher_id', n.audience_teacher_id,
      'audience_class_id', n.audience_class_id,
      'audience_student_id', n.audience_student_id,
      'teacher_name', t.name,
      'class_name', case when c.id is null then null
        else c.name || case when coalesce(c.section,'') <> ''
          then ' (' || c.section || ')' else '' end end,
      'student_name', st.name)
      order by n.notice_date desc, n.created_at desc)
    from notices n
    left join teachers t on t.id = n.audience_teacher_id
    left join classes c on c.id = n.audience_class_id
    left join students st on st.id = n.audience_student_id
    where n.madrasa_id = a.madrasa_id
      and (
        a.role = 'muhtamim'
        or n.created_by = a.id
        or n.audience = 'public'
        or (a.role = 'teacher' and (
              n.audience = 'teachers'
              or (n.audience = 'teacher' and exists (
                    select 1 from teachers tt
                     where tt.id = n.audience_teacher_id
                       and tt.admin_user_id = a.id))
            ))
      )
  ), '[]'::jsonb);
end $$;
grant execute on function admin_list_notices(uuid) to anon, authenticated;

-- ---------- নোটিশের লক্ষ্য বাছাইয়ের তালিকা ----------
-- শুধু দরকার হলে ডাকা হবে (নির্দিষ্ট শিক্ষক/ক্লাস/ছাত্র বাছলে)।
-- শিক্ষক হলে ক্লাস/ছাত্র শুধু নিজের দায়িত্বের ক্লাসের।
create or replace function admin_notice_targets(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  return jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name, 'designation', t.designation,
        'has_login', t.admin_user_id is not null)
        order by t.sort_order, t.created_at)
      from teachers t
      where t.madrasa_id = a.madrasa_id and t.is_active
    ), '[]'::jsonb),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'section', c.section)
        order by c.sort_order, c.created_at)
      from classes c
      where c.madrasa_id = a.madrasa_id
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id and tc.class_id = c.id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'roll_no', st.roll_no,
        'class_id', st.class_id,
        'class_name', case when c.id is null then ''
          else c.name || case when coalesce(c.section,'') <> ''
            then ' (' || c.section || ')' else '' end end)
        order by c.sort_order, c.created_at, st.roll_no, st.name)
      from students st
      left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id
                 and tc.class_id = st.class_id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb));
end $$;
grant execute on function admin_notice_targets(uuid) to anon, authenticated;

-- ---------- নোটিশ সেভ: দল বেছে ----------
create or replace function admin_save_notice(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users; v_id uuid; v_audience text;
  v_teacher uuid; v_class uuid; v_student uuid;
  v_old notices;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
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
    -- শিক্ষক শুধু নিজের দেওয়া বা নিজের দেখার নোটিশ বদলাতে পারবেন
    if a.role = 'teacher' and not (
         v_old.created_by = a.id
         or v_old.audience in ('public','teachers')
         or (v_old.audience = 'teacher' and exists (
               select 1 from teachers tt
                where tt.id = v_old.audience_teacher_id
                  and tt.admin_user_id = a.id))) then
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
grant execute on function admin_save_notice(uuid, jsonb)
  to anon, authenticated;

-- ---------- নোটিশ মোছা: শিক্ষকও পারবেন, তবে নিজের দেখারটাই ----------
create or replace function admin_delete_notice(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_old notices;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  select * into v_old from notices
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_old.id is null then return; end if;
  if a.role = 'teacher' and not (
       v_old.created_by = a.id
       or v_old.audience in ('public','teachers')
       or (v_old.audience = 'teacher' and exists (
             select 1 from teachers tt
              where tt.id = v_old.audience_teacher_id
                and tt.admin_user_id = a.id))) then
    raise exception 'নোটিশ পাওয়া যায়নি।';
  end if;
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;
grant execute on function admin_delete_notice(uuid, uuid)
  to anon, authenticated;

-- ---------- অভিভাবকের নোটিশ: শুধু তার জন্য যেগুলো ----------
create or replace function guardian_notices(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare s sessions;
begin
  s := require_guardian(p_token);
  perform require_module(s.madrasa_id, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'title', title, 'body', body, 'notice_date', notice_date)
      order by notice_date desc, created_at desc)
    from (select n.* from notices n
           where n.madrasa_id = s.madrasa_id
             and (
               n.audience in ('public','guardians')
               or (n.audience = 'class' and exists (
                     select 1 from students st
                      where st.madrasa_id = s.madrasa_id
                        and st.is_active
                        and st.class_id = n.audience_class_id
                        and right(normalize_mobile(st.guardian_mobile), 11)
                            = s.guardian_mobile))
               or (n.audience = 'student' and exists (
                     select 1 from students st
                      where st.id = n.audience_student_id
                        and st.madrasa_id = s.madrasa_id
                        and st.is_active
                        and right(normalize_mobile(st.guardian_mobile), 11)
                            = s.guardian_mobile))
             )
          order by n.notice_date desc, n.created_at desc limit 30) n
  ), '[]'::jsonb);
end $$;
grant execute on function guardian_notices(uuid) to anon, authenticated;

-- যাচাই
select 'step25' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'notices'
             and column_name = 'audience') as notice_audience,
  to_regprocedure('public.admin_notice_targets(uuid)') is not null
    as notice_targets,
  to_regprocedure('public.guardian_notices(uuid)') is not null
    as guardian_notices,
  to_regprocedure('public.admin_save_notice(uuid,jsonb)') is not null
    as save_notice;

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
-- ============================================================
-- step28: প্রতিষ্ঠানভিত্তিক সহকারী (Rasel ভাইয়ের নির্দেশ 2026-12-28)
-- একটাই সহকারী সব জায়গায়, ভূমিকা জায়গা অনুযায়ী: দোকানে
-- পাঠাঙ্গনের সার্ভিসের কথা, প্রতিষ্ঠানের ওয়েবসাইটে ওই
-- প্রতিষ্ঠানের সহকারী — ওই প্রতিষ্ঠানের নিয়ম-শৃঙ্খলা-সুবিধা-
-- ভর্তির কথা বলবে। অ্যাডমিন প্যানেল থেকে শেখানো যাবে (লিখে
-- দিয়েও, চ্যাট করে করেও); শেখানো কথা এখানে সংরক্ষিত হয়ে
-- ভিজিটর-সহকারীর তথ্যে যোগ হবে।
-- তথ্য শুধু ওই প্রতিষ্ঠানের: assistant_context slug দিয়ে এক
-- প্রতিষ্ঠানেরই তথ্য দেয়, অন্য প্রতিষ্ঠানের কিছু আসে না।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর institute js/css, তারপর
-- দোকানের api (institute-chat / institute-voice-token /
-- institute-teach)।
-- ============================================================

-- ---------- শেখানো কথা ----------
create table if not exists assistant_notes (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  source text not null default 'written'
    check (source in ('written', 'chat')),
  created_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists assistant_notes_madrasa_idx
  on assistant_notes (madrasa_id, created_at);

-- ---------- ব্যবহারের হিসাব (খরচের সীমা) ----------
-- সহকারীর কলের খরচ ব্যবহার অনুযায়ী; প্রতিষ্ঠানপ্রতি দৈনিক
-- সীমা ছাড়ালে সেদিন আর উত্তর নয় (API স্তরে IP সীমাও আছে)।
create table if not exists assistant_usage (
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  usage_date date not null default current_date,
  kind text not null check (kind in ('chat', 'voice', 'teach')),
  used int not null default 0,
  primary key (madrasa_id, usage_date, kind)
);

-- ---------- সহকারীর তথ্যভাণ্ডার: শুধু ওই প্রতিষ্ঠানের ----------
-- পাবলিক তথ্যই: সাজান-এর তথ্য, ক্লাস/জামাত, সবার নোটিশ,
-- ফি-র হার, আর অ্যাডমিনের শেখানো কথা। ছাত্র/অভিভাবক/হিসাবের
-- কোনো ব্যক্তিগত তথ্য নয়, ব্যালান্স নয়।
create or replace function assistant_context(p_slug text) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false,
                              'name', m.name, 'slug', m.slug,
                              'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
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

-- ---------- ব্যবহার গোনা: সীমা ছাড়ালে false ----------
-- API সার্ভার প্রতিটি চ্যাট/ভয়েস/শেখানো-চ্যাটের আগে ডাকে।
create or replace function assistant_use(p_slug text, p_kind text)
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare m madrasas; v_used int; v_limit int;
begin
  if p_kind not in ('chat', 'voice', 'teach') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'error', 'not_found');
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

-- ---------- শেখানো কথা: শুধু প্রতিষ্ঠান অ্যাডমিন (muhtamim) ----------
create or replace function admin_assistant_notes(p_token uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  return coalesce((select jsonb_agg(jsonb_build_object(
        'id', n.id, 'body', n.body, 'source', n.source,
        'created_at', n.created_at)
      order by n.created_at)
    from assistant_notes n where n.madrasa_id = a.madrasa_id),
    '[]'::jsonb);
end $$;

create or replace function admin_assistant_add_note(
  p_token uuid, p_body text, p_source text default 'written')
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_body text; v_count int; v_chars int; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim']);
  v_body := trim(coalesce(p_body, ''));
  if v_body = '' then
    raise exception 'শেখানোর কথা খালি রাখা যাবে না।';
  end if;
  if char_length(v_body) > 2000 then
    raise exception 'একবারে সর্বোচ্চ ২০০০ অক্ষর শেখানো যাবে। ভাগ করে লিখুন।';
  end if;
  if coalesce(p_source, 'written') not in ('written', 'chat') then
    raise exception 'শেখানোর ধরন ঠিক আসেনি।';
  end if;
  select count(*), coalesce(sum(char_length(body)), 0)
    into v_count, v_chars
    from assistant_notes where madrasa_id = a.madrasa_id;
  if v_count >= 100 or v_chars + char_length(v_body) > 30000 then
    raise exception 'শেখানো কথার সীমা শেষ। পুরনো কিছু মুছে তারপর যোগ করুন।';
  end if;
  insert into assistant_notes (madrasa_id, body, source, created_by)
  values (a.madrasa_id, v_body, coalesce(p_source, 'written'), a.id)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function admin_assistant_delete_note(
  p_token uuid, p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_deleted int;
begin
  a := require_admin(p_token, array['muhtamim']);
  delete from assistant_notes
   where id = p_id and madrasa_id = a.madrasa_id;
  get diagnostics v_deleted = row_count;
  return jsonb_build_object('ok', v_deleted > 0);
end $$;

-- ---------- অনুমতি ----------
revoke execute on function assistant_context(text) from public;
revoke execute on function assistant_use(text, text) from public;
revoke execute on function admin_assistant_notes(uuid) from public;
revoke execute on function
  admin_assistant_add_note(uuid, text, text) from public;
revoke execute on function
  admin_assistant_delete_note(uuid, uuid) from public;
grant execute on function assistant_context(text)
  to anon, authenticated;
grant execute on function assistant_use(text, text)
  to anon, authenticated;
grant execute on function admin_assistant_notes(uuid)
  to anon, authenticated;
grant execute on function admin_assistant_add_note(uuid, text, text)
  to anon, authenticated;
grant execute on function admin_assistant_delete_note(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step28' as step,
  to_regprocedure('public.assistant_context(text)')
    is not null as context,
  to_regprocedure('public.assistant_use(text,text)')
    is not null as usage,
  to_regprocedure('public.admin_assistant_notes(uuid)')
    is not null as notes,
  to_regprocedure('public.admin_assistant_add_note(uuid,text,text)')
    is not null as add_note,
  exists (select 1 from information_schema.tables
           where table_schema = 'public'
             and table_name = 'assistant_notes') as table_ok;

-- ============================================================
-- step29: 'দায়িত্ব দিন' — ব্যক্তি-ভিত্তিক দায়িত্ব ভাগ
-- (Rasel ভাইয়ের নির্দেশ 2026-12-28)
-- অ্যাডমিন প্যানেলে 'দায়িত্ব দিন': ড্রপডাউন থেকে দায়িত্ব,
-- তারপর শিক্ষকের নাম বেছে দিলে ওই শিক্ষক ওই অনুমতি পাবেন।
-- এক স্তর অনুমতি (দেখা+কাজ একসাথে)। অনুমতি বসানো না
-- থাকলে আগের ভূমিকা-ভিত্তিক আচরণই চলবে — দায়িত্ব দেওয়া
-- মানে বাড়তি অনুমতি, কারো আগের অধিকার কেড়ে নেওয়া নয়।
-- ওয়েবসাইট সাজান, সহকারী শেখান, সাবস্ক্রিপশন, সেটিংস/
-- ব্যাকআপ শুধু মোহতামিমের — দায়িত্ব তালিকায় নেই।
-- এই ধাপে যাচাই বসেছে: শিক্ষার্থী/ভর্তি, হাজিরা, ফি, দাতা,
-- আয়-ব্যয়, বিকাশ, পরীক্ষা, রুটিন, ছুটি, লাইব্রেরি, গ্যালারি,
-- ফাইল, নোটিশ। বাকি (শিক্ষক ও বেতন, রিপোর্ট, গেট SMS,
-- আইডি কার্ড) পরের ধাপে — তালিকাতেও এখন নেই।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর institute js।
-- ============================================================

create table if not exists user_module_permissions (
  admin_user_id uuid not null references admin_users(id) on delete cascade,
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  module_key text not null check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices')),
  granted_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (admin_user_id, module_key)
);
create index if not exists user_module_permissions_madrasa_idx
  on user_module_permissions (madrasa_id, module_key);

-- দায়িত্বের তালিকা (কী + বাংলা নাম) — পর্দা এখান থেকেই সাজে
create or replace function duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','fees','name','ফি ও রসিদ'),
    jsonb_build_object('key','donors','name','দাতা ও যাকাত'),
    jsonb_build_object('key','accounts','name','আয়-ব্যয়'),
    jsonb_build_object('key','bkash','name','বিকাশ পেমেন্ট'),
    jsonb_build_object('key','exams','name','পরীক্ষা ও ফলাফল'),
    jsonb_build_object('key','routine','name','রুটিন'),
    jsonb_build_object('key','leave','name','ছুটির আবেদন'),
    jsonb_build_object('key','library','name','লাইব্রেরি'),
    jsonb_build_object('key','gallery','name','ছবি গ্যালারি'),
    jsonb_build_object('key','files','name','ফাইল / পিডিএফ'),
    jsonb_build_object('key','notices','name','নোটিশ'))
$$;

create or replace function has_duty(a admin_users, p_key text)
returns boolean language sql stable security definer
set search_path = public as $$
  select a.role = 'muhtamim' or exists (
    select 1 from user_module_permissions
     where admin_user_id = a.id and module_key = p_key)
$$;

create or replace function user_duties_json(p_user uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(module_key order by module_key), '[]'::jsonb)
    from user_module_permissions where admin_user_id = p_user
$$;

-- মূল যাচাই: ভূমিকায় অনুমতি থাকলে আগের মতোই; না থাকলে
-- মোহতামিমের দেওয়া দায়িত্ব থাকলে চলবে; দুটোই না থাকলে আটকাবে।
-- প্রতিষ্ঠানের মডিউল বন্ধ থাকলে দায়িত্ব থাকলেও চলবে না
-- ('students' মডিউল নয়, তাই ওখানে মডিউল যাচাই নেই)।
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
  if a.role <> 'muhtamim'
     and p_roles is not null
     and not (a.role = any(p_roles))
     and not has_duty(a, p_key) then
    raise exception 'এই দায়িত্ব আপনার দেওয়া হয়নি।';
  end if;
  if p_key <> 'students' then
    perform require_module(a.madrasa_id, p_key);
  end if;
  return a;
end $$;

-- ---------- মোহতামিমের পর্দার RPC ----------
create or replace function admin_duty_list(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  return jsonb_build_object(
    'duties', duty_catalog(),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', u.id, 'display_name', u.display_name,
               'role', u.role)
             order by u.role, u.display_name)
        from admin_users u
       where u.madrasa_id = a.madrasa_id and u.is_active
         and u.role in ('teacher','accountant')), '[]'::jsonb),
    'assigned', coalesce((
      select jsonb_agg(jsonb_build_object(
               'admin_user_id', p.admin_user_id,
               'module_key', p.module_key,
               'display_name', u.display_name, 'role', u.role)
             order by u.display_name, p.module_key)
        from user_module_permissions p
        join admin_users u on u.id = p.admin_user_id
       where p.madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;

create or replace function admin_duty_grant(
  p_token uuid, p_user_id uuid, p_module_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; u admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if not exists (select 1 from jsonb_array_elements(duty_catalog()) d
                  where d->>'key' = p_module_key) then
    raise exception 'এই দায়িত্ব দেওয়া যায় না।';
  end if;
  select * into u from admin_users
   where id = p_user_id and madrasa_id = a.madrasa_id and is_active
     and role in ('teacher','accountant');
  if u.id is null then
    raise exception 'শিক্ষক পাওয়া যায়নি।';
  end if;
  insert into user_module_permissions
    (admin_user_id, madrasa_id, module_key, granted_by)
  values (u.id, a.madrasa_id, p_module_key, a.id)
  on conflict (admin_user_id, module_key) do nothing;
  return jsonb_build_object('ok', true);
end $$;

create or replace function admin_duty_revoke(
  p_token uuid, p_user_id uuid, p_module_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_deleted int;
begin
  a := require_admin(p_token, array['muhtamim']);
  delete from user_module_permissions
   where admin_user_id = p_user_id and module_key = p_module_key
     and madrasa_id = a.madrasa_id;
  get diagnostics v_deleted = row_count;
  return jsonb_build_object('ok', v_deleted > 0);
end $$;

revoke execute on function duty_catalog() from public, anon, authenticated;
revoke execute on function has_duty(admin_users, text)
  from public, anon, authenticated;
revoke execute on function user_duties_json(uuid)
  from public, anon, authenticated;
revoke execute on function require_user_module(uuid, text, text[])
  from public, anon, authenticated;
revoke execute on function admin_duty_list(uuid) from public;
revoke execute on function admin_duty_grant(uuid, uuid, text) from public;
revoke execute on function admin_duty_revoke(uuid, uuid, text) from public;
grant execute on function admin_duty_list(uuid) to anon, authenticated;
grant execute on function admin_duty_grant(uuid, uuid, text)
  to anon, authenticated;
grant execute on function admin_duty_revoke(uuid, uuid, text)
  to anon, authenticated;

-- ---------- যাচাই বসানো RPC-গুলো (আগের সংজ্ঞা হুবহু,
-- শুধু require_admin+require_module-এর জায়গায়
-- require_user_module) ----------
create or replace function admin_accounts_report(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
        v_manual_exp numeric; v_salary numeric;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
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

create or replace function admin_accounts_summary(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; s institution_settings; v_from date; v_to date;
        v_fee numeric; v_don_zakat numeric; v_don_other numeric;
        v_inc numeric; v_exp numeric; v_exp_zakat numeric; v_salary numeric;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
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

create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  return jsonb_build_object(
    'date', p_date,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'photo_data', st.photo_data,
        'class_id', st.class_id,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'status', at.status)
        order by coalesce(c.sort_order, 9999),
                 (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) nulls last,
                 st.name)
      from students st
      left join classes c on c.id = st.class_id
      left join attendance at on at.student_id = st.id and at.att_date = p_date
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
        and (a.role <> 'teacher' or exists (
          select 1 from teacher_classes tc
           where tc.admin_user_id = a.id and tc.class_id = st.class_id))
    ), '[]'::jsonb));
end $$;

create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_user_module(p_token, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'days_marked', (select count(distinct at.att_date) from attendance at
                     join students st on st.id = at.student_id
                     where at.madrasa_id = a.madrasa_id
                       and at.att_date >= v_from and at.att_date < v_to
                       and (p_class_id is null or st.class_id = p_class_id)
                       and (a.role <> 'teacher' or exists (
                         select 1 from teacher_classes tc
                          where tc.admin_user_id = a.id
                            and tc.class_id = st.class_id))),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code, 'roll_no', x.roll_no,
        'photo_data', x.photo_data, 'class_name', x.class_name,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by x.class_sort,
                 (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no, st.photo_data,
          coalesce(c.name,'') ||
            case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end
            as class_name,
          coalesce(c.sort_order, 9999) as class_sort,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join classes c on c.id = st.class_id
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active
          and (p_class_id is null or st.class_id = p_class_id)
          and (a.role <> 'teacher' or exists (
            select 1 from teacher_classes tc
             where tc.admin_user_id = a.id and tc.class_id = st.class_id))
        group by st.id, st.name, st.student_code, st.roll_no, st.photo_data,
                 c.name, c.section, c.sort_order
      ) x
    ), '[]'::jsonb));
end $$;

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

create or replace function admin_decide_leave(p_token uuid, p_id uuid,
                                             p_approve boolean, p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; l leave_applications; v_days int := 0; d date;
begin
  a := require_user_module(p_token, 'leave', array['muhtamim']);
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

create or replace function admin_delete_book(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'library', array['muhtamim']);
  if exists (select 1 from book_loans
              where book_id = p_id and madrasa_id = a.madrasa_id
                and returned_on is null) then
    raise exception 'এই বই এখন কারো কাছে আছে; ফেরত এলে তারপর মোছা যাবে।';
  end if;
  delete from library_books where id = p_id and madrasa_id = a.madrasa_id;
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
    if a.role not in ('muhtamim','teacher') and not has_duty(a, 'files') then
      raise exception 'এই কাজের অনুমতি আপনার নেই।';
    end if;
    perform require_module(a.madrasa_id, 'files');
  else
    if a.role not in ('muhtamim','accountant') and not has_duty(a, 'accounts') then
      raise exception 'এই কাজের অনুমতি আপনার নেই।';
    end if;
    perform require_module(a.madrasa_id, 'accounts');
  end if;
  delete from categories where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_class_fee(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  delete from class_fees where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_donation(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim']);
  delete from donations where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_donor(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim']);
  delete from donors where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_exam(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim']);
  delete from exams where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_exam_subject(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim']);
  delete from exam_subjects where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_fee_payment(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim']);
  delete from fee_payments where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_file(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'files', array['muhtamim']);
  delete from files where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_gallery_photo(p_token uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'gallery', array['muhtamim']);
  delete from gallery_photos where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_ledger(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim']);
  delete from ledger_entries where id = p_id and madrasa_id = a.madrasa_id;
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
  if a.role = 'teacher' and not (
       v_old.created_by = a.id
       or v_old.audience in ('public','teachers')
       or (v_old.audience = 'teacher' and exists (
             select 1 from teachers tt
              where tt.id = v_old.audience_teacher_id
                and tt.admin_user_id = a.id))) then
    raise exception 'নোটিশ পাওয়া যায়নি।';
  end if;
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_routine_entry(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'routine', array['muhtamim','teacher']);
  delete from routine_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_donation_report(p_token uuid, p_year int)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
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

create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_user_module(p_token, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  perform require_teacher_class(a, e.class_id);
  return jsonb_build_object('exam', exam_json(e)) || exam_result_rows(e);
end $$;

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
        'balance', greatest(student_fee_total(st) - student_fee_paid(st.id), 0)) as x,
        coalesce(c.sort_order, 9999) as class_sort,
        (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) as roll_sort, st.name as name
      from students st left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function admin_fee_summary(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_month date := date_trunc('month',
                          (now() at time zone 'Asia/Dhaka')::date)::date;
        v_students int; v_due numeric; v_paid numeric;
        v_today_paid numeric; v_month_paid numeric; v_month_fee numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select count(*), coalesce(sum(student_fee_total(st)),0),
         coalesce(sum(st.monthly_fee),0)
    into v_students, v_due, v_month_fee
    from students st
   where st.madrasa_id = a.madrasa_id and st.is_active;
  select coalesce(sum(amount),0),
         coalesce(sum(amount) filter (where paid_on = v_today),0),
         coalesce(sum(amount) filter (where paid_on >= v_month
                                        and paid_on < v_month + interval '1 month'),0)
    into v_paid, v_today_paid, v_month_paid
    from fee_payments where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'total_students', v_students,
    'total_due', v_due, 'total_paid', v_paid,
    'balance', greatest(v_due - v_paid, 0),
    'today_collected', v_today_paid,
    'month_collected', v_month_paid,
    'month_expected', v_month_fee,
    'month_remaining', greatest(v_month_fee - v_month_paid, 0));
end $$;

create or replace function admin_issue_book(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; bk library_books; st students; v_id uuid; v_out int;
begin
  a := require_user_module(p_token, 'library', array['muhtamim','teacher']);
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

create or replace function admin_list_bkash(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'bkash', array['muhtamim','accountant']);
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

create or replace function admin_list_books(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'library');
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

create or replace function admin_list_categories(p_token uuid, p_kind text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  if coalesce(p_kind,'') = 'file' then
    a := require_user_module(p_token, 'files');
  elsif coalesce(p_kind,'') in ('income','expense') then
    a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  else
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'name', name)
                     order by sort_order, created_at)
    from categories where madrasa_id = a.madrasa_id and kind = p_kind
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_class_fees(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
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

create or replace function admin_list_donations(p_token uuid, p_month text default '',
                                               p_fund text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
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

create or replace function admin_list_donors(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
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

create or replace function admin_list_exams(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'exams');
  return coalesce((
    select jsonb_agg(exam_json(e) || jsonb_build_object(
      'subject_count', (select count(*) from exam_subjects es where es.exam_id = e.id),
      'full_total', coalesce((select sum(full_marks) from exam_subjects es
                               where es.exam_id = e.id), 0))
      order by e.exam_date desc nulls last, e.created_at desc)
    from exams e
    where e.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = e.class_id))
      and (p_class_id is null or e.class_id = p_class_id)
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_files(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'files');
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

create or replace function admin_list_gallery(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'gallery');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'photo_data', photo_data, 'caption', caption,
      'sort_order', sort_order) order by sort_order, created_at)
    from gallery_photos where madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_leave(p_token uuid, p_status text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'leave', array['muhtamim','teacher']);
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

create or replace function admin_list_ledger(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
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

create or replace function admin_list_loans(p_token uuid, p_only_out boolean default true)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'library');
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

create or replace function admin_list_notices(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', n.id, 'title', n.title, 'body', n.body,
      'notice_date', n.notice_date,
      'is_public', n.is_public, 'created_at', n.created_at,
      'audience', n.audience,
      'audience_teacher_id', n.audience_teacher_id,
      'audience_class_id', n.audience_class_id,
      'audience_student_id', n.audience_student_id,
      'teacher_name', t.name,
      'class_name', case when c.id is null then null
        else c.name || case when coalesce(c.section,'') <> ''
          then ' (' || c.section || ')' else '' end end,
      'student_name', st.name)
      order by n.notice_date desc, n.created_at desc)
    from notices n
    left join teachers t on t.id = n.audience_teacher_id
    left join classes c on c.id = n.audience_class_id
    left join students st on st.id = n.audience_student_id
    where n.madrasa_id = a.madrasa_id
      and (
        a.role = 'muhtamim'
        or n.created_by = a.id
        or n.audience = 'public'
        or (a.role = 'teacher' and (
              n.audience = 'teachers'
              or (n.audience = 'teacher' and exists (
                    select 1 from teachers tt
                     where tt.id = n.audience_teacher_id
                       and tt.admin_user_id = a.id))
            ))
      )
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_routine(p_token uuid, p_class_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; c classes;
begin
  a := require_user_module(p_token, 'routine');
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

create or replace function admin_marksheet(p_token uuid, p_exam_id uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams; st students;
begin
  a := require_user_module(p_token, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id and class_id = e.class_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return marksheet_json(e, st);
end $$;

create or replace function admin_notice_targets(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'notices', array['muhtamim','teacher']);
  return jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name, 'designation', t.designation,
        'has_login', t.admin_user_id is not null)
        order by t.sort_order, t.created_at)
      from teachers t
      where t.madrasa_id = a.madrasa_id and t.is_active
    ), '[]'::jsonb),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'section', c.section)
        order by c.sort_order, c.created_at)
      from classes c
      where c.madrasa_id = a.madrasa_id
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id and tc.class_id = c.id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'roll_no', st.roll_no,
        'class_id', st.class_id,
        'class_name', case when c.id is null then ''
          else c.name || case when coalesce(c.section,'') <> ''
            then ' (' || c.section || ')' else '' end end)
        order by c.sort_order, c.created_at, st.roll_no, st.name)
      from students st
      left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id
                 and tc.class_id = st.class_id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb));
end $$;

create or replace function admin_publish_exam(
  p_token uuid, p_exam_id uuid, p_published boolean)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams
   where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  update exams set is_published = coalesce(p_published, true)
   where id = e.id;
  return jsonb_build_object('id', e.id,
                            'is_published', coalesce(p_published, true));
end $$;

create or replace function admin_record_donation(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; d donors; v_id uuid; v_receipt text;
        v_amount numeric; v_name text; v_date date;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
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
    'photo_data', st.photo_data,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

create or replace function admin_return_book(p_token uuid, p_loan_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'library', array['muhtamim','teacher']);
  update book_loans set returned_on = current_date
   where id = p_loan_id and madrasa_id = a.madrasa_id and returned_on is null
  returning id into v_id;
  if v_id is null then raise exception 'এই বইটা আগেই ফেরত এসেছে বা পাওয়া যায়নি।'; end if;
  return jsonb_build_object('id', v_id, 'returned_on', current_date);
end $$;

create or replace function admin_save_attendance(p_token uuid, p_class_id uuid, p_date date, p_marks jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_user_module(p_token, 'attendance', array['muhtamim','teacher']);
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  if p_date is null then raise exception 'তারিখ দিন।'; end if;
  if p_date > (now() at time zone 'Asia/Dhaka')::date then raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।'; end if;
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    if not exists (select 1 from students st
                    where st.id = (m->>'student_id')::uuid
                      and st.madrasa_id = a.madrasa_id
                      and (p_class_id is null or st.class_id = p_class_id)
                      and (a.role <> 'teacher' or exists (
                        select 1 from teacher_classes tc
                         where tc.admin_user_id = a.id
                           and tc.class_id = st.class_id))) then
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

create or replace function admin_save_book(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_copies int;
begin
  a := require_user_module(p_token, 'library', array['muhtamim','teacher']);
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

create or replace function admin_save_category(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  if coalesce(p->>'kind','') = 'file' then
    a := require_user_module(p_token, 'files', array['muhtamim','teacher']);
  elsif coalesce(p->>'kind','') in ('income','expense') then
    a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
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

create or replace function admin_save_class_fee(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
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

create or replace function admin_save_donor(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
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

create or replace function admin_save_exam(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_date date;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'পরীক্ষার নাম দিন।'; end if;
  if nullif(p->>'class_id','') is null then raise exception 'জামাত বেছে নিন।'; end if;
  if not exists (select 1 from classes
                  where id = (p->>'class_id')::uuid and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  perform require_teacher_class(a, (p->>'class_id')::uuid);
  if nullif(p->>'id','') is not null and a.role = 'teacher' then
    perform require_teacher_class(a,
      (select class_id from exams
        where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id));
  end if;
  v_date := nullif(p->>'exam_date','')::date;
  if nullif(p->>'id','') is null then
    insert into exams (madrasa_id, name, class_id, exam_date, exam_year, is_published)
    values (a.madrasa_id, trim(p->>'name'), (p->>'class_id')::uuid, v_date,
            coalesce(extract(year from v_date)::int, extract(year from current_date)::int),
            false)
    returning id into v_id;
  else
    update exams set name = trim(p->>'name'), class_id = (p->>'class_id')::uuid,
           exam_date = v_date,
           exam_year = coalesce(extract(year from v_date)::int, exam_year)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
    update exam_subjects set class_id = (p->>'class_id')::uuid where exam_id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_exam_subject(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; v_id uuid; v_full numeric;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams
   where id = nullif(p->>'exam_id','')::uuid and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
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

create or replace function admin_save_file(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_cat categories; v_data text;
begin
  a := require_user_module(p_token, 'files', array['muhtamim','teacher']);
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

create or replace function admin_save_gallery_photo(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'gallery', array['muhtamim','teacher']);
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

create or replace function admin_save_ledger(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
        v_cat categories; v_fund text;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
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

create or replace function admin_save_marks(p_token uuid, p_exam_id uuid, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; m jsonb; es exam_subjects; v_obt numeric; v_saved int := 0;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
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
    -- শিক্ষক শুধু নিজের দেওয়া বা নিজের দেখার নোটিশ বদলাতে পারবেন
    if a.role = 'teacher' and not (
         v_old.created_by = a.id
         or v_old.audience in ('public','teachers')
         or (v_old.audience = 'teacher' and exists (
               select 1 from teachers tt
                where tt.id = v_old.audience_teacher_id
                  and tt.admin_user_id = a.id))) then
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

create or replace function admin_save_routine_entry(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_day int; v_period int;
begin
  a := require_user_module(p_token, 'routine', array['muhtamim','teacher']);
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

create or replace function admin_student_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; st students; v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select * into st from students where id = p_student_id and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
        union all
        select 3, title, amount from class_fees
         where madrasa_id = a.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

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
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
  end if;
  if nullif(p->>'id','') is null then
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, card_expiry, admission_fee, monthly_fee)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date, v_adm, v_mon)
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

create or replace function admin_delete_student(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'students', array['muhtamim']);
  delete from students where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_list_applications(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'students', array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (select ap.*, coalesce(c.name,'') as class_label
            from admission_applications ap left join classes c on c.id = ap.class_id
           where ap.madrasa_id = a.madrasa_id
             and (coalesce(p_status,'') = '' or ap.status = p_status)) x
  ), '[]'::jsonb);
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
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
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

create or replace function admin_save_class(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'students', array['muhtamim']);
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
  a := require_user_module(p_token, 'students', array['muhtamim']);
  delete from classes where id = p_id and madrasa_id = a.madrasa_id;
end $$;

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
  v_token uuid; v_expires timestamptz;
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

create or replace function login_admin(p_slug text, p_username text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid;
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
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token, 'role', a.role,
                            'display_name', a.display_name,
                            'madrasa_id', a.madrasa_id,
                            'duties', user_duties_json(a.id));
end $$;

-- যাচাই
select 'step29' as step,
  to_regprocedure('public.admin_duty_list(uuid)') is not null as duty_list,
  to_regprocedure('public.admin_duty_grant(uuid,uuid,text)')
    is not null as duty_grant,
  to_regprocedure('public.admin_duty_revoke(uuid,uuid,text)')
    is not null as duty_revoke,
  to_regprocedure('public.require_user_module(uuid,text,text[])')
    is not null as require_user_module,
  exists (select 1 from information_schema.tables
           where table_schema = 'public'
             and table_name = 'user_module_permissions') as table_ok;
-- ============================================================
-- step30: শিক্ষকের বিষয়ভিত্তিক দায়িত্ব রুটিন থেকে
-- (HM ভাইয়ের সিদ্ধান্ত 2026-12-28)
-- অ্যাডমিন প্যানেলে রুটিন বসানোর সময় ক্লাস/বিষয়ের পাশে
-- dropdown থেকে শিক্ষক বেছে দেওয়া হবে; সেই শিক্ষকই ওই
-- জামাতের ওই বিষয়ের নম্বর দেবেন।
-- নিয়ম: শিক্ষক শুধু রুটিনে তাঁকে দেওয়া জামাত+বিষয়ের
-- নম্বর দিতে পারবেন; মোহতামিম সব পারবেন; রুটিনে ওই
-- জামাত+বিষয়ে কোনো শিক্ষক বসানো না থাকলে আগের আচরণ
-- (জামাতের দায়িত্বে থাকা শিক্ষক নম্বর দিতে পারবেন)।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর institute js।
-- ============================================================

alter table routine_entries
  add column if not exists teacher_id uuid
  references teachers(id) on delete set null;
create index if not exists routine_teacher_idx
  on routine_entries (madrasa_id, class_id, teacher_id);

-- বিষয়ের নাম মেলানো: বাড়তি ফাঁকা জায়গা ও ইংরেজি বড়/ছোট হরফ উপেক্ষা
create or replace function subject_key(p_subject text) returns text
language sql immutable as $$
  select lower(regexp_replace(trim(coalesce(p_subject,'')), '\s+', ' ', 'g'))
$$;
revoke execute on function subject_key(text)
  from public, anon, authenticated;

-- এই শিক্ষক এই জামাতের এই বিষয়ের নম্বর দিতে পারবেন কিনা
create or replace function teacher_can_enter_subject(
  a admin_users, p_class_id uuid, p_subject text)
returns boolean language sql stable security definer
set search_path = public as $$
  select a.role <> 'teacher'
      or not exists (
           select 1 from routine_entries r
            where r.madrasa_id = a.madrasa_id
              and r.class_id = p_class_id
              and r.teacher_id is not null
              and subject_key(r.subject) = subject_key(p_subject))
      or exists (
           select 1 from routine_entries r
           join teachers t on t.id = r.teacher_id
            where r.madrasa_id = a.madrasa_id
              and r.class_id = p_class_id
              and subject_key(r.subject) = subject_key(p_subject)
              and t.admin_user_id = a.id)
$$;
revoke execute on function teacher_can_enter_subject(admin_users, uuid, text)
  from public, anon, authenticated;

create or replace function require_teacher_subject(
  a admin_users, p_class_id uuid, p_subject text)
returns void language plpgsql stable security definer
set search_path = public as $$
begin
  if not teacher_can_enter_subject(a, p_class_id, p_subject) then
    raise exception 'এই বিষয়ের (%) নম্বর দেওয়ার দায়িত্ব রুটিনে অন্য শিক্ষককে দেওয়া আছে।',
      p_subject;
  end if;
end $$;
revoke execute on function require_teacher_subject(admin_users, uuid, text)
  from public, anon, authenticated;

-- ---------- রুটিন তালিকা: শিক্ষক dropdown-এর তথ্যসহ ----------
create or replace function admin_list_routine(p_token uuid, p_class_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; c classes;
begin
  a := require_user_module(p_token, 'routine');
  select * into c from classes where id = p_class_id and madrasa_id = a.madrasa_id;
  if c.id is null then raise exception 'জামাত পাওয়া যায়নি।'; end if;
  return jsonb_build_object(
    'class_id', c.id,
    'class_name', c.name || case when coalesce(c.section,'') <> ''
                                 then ' (' || c.section || ')' else '' end,
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name,
        'has_login', t.admin_user_id is not null)
        order by t.sort_order, t.created_at)
      from teachers t
      where t.madrasa_id = a.madrasa_id and t.is_active
    ), '[]'::jsonb),
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id, 'day_of_week', r.day_of_week, 'period_no', r.period_no,
        'subject', r.subject, 'teacher_name', r.teacher_name,
        'teacher_id', r.teacher_id,
        'time_text', r.time_text)
        order by r.day_of_week, r.period_no, r.sort_order)
      from routine_entries r
      where r.madrasa_id = a.madrasa_id and r.class_id = c.id
    ), '[]'::jsonb));
end $$;

-- ---------- রুটিন সংরক্ষণ: dropdown থেকে শিক্ষক ----------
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

-- ---------- নম্বর সংরক্ষণ: বিষয়ভিত্তিক যাচাই ----------
create or replace function admin_save_marks(p_token uuid, p_exam_id uuid, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; m jsonb; es exam_subjects; v_obt numeric; v_saved int := 0;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    select * into es from exam_subjects
     where id = nullif(m->>'exam_subject_id','')::uuid
       and exam_id = e.id and madrasa_id = a.madrasa_id;
    if es.id is null then raise exception 'বিষয় পাওয়া যায়নি।'; end if;
    perform require_teacher_subject(a, e.class_id, es.subject);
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

-- ---------- পরীক্ষার ফলাফল: কোন বিষয়ে নম্বর দিতে পারবেন ----------
create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams; v jsonb;
begin
  a := require_user_module(p_token, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  perform require_teacher_class(a, e.class_id);
  v := jsonb_build_object('exam', exam_json(e)) || exam_result_rows(e);
  return jsonb_set(v, '{subjects}', coalesce((
    select jsonb_agg(s || jsonb_build_object(
             'can_enter',
             teacher_can_enter_subject(a, e.class_id, s->>'subject'))
             order by ord)
      from jsonb_array_elements(coalesce(v->'subjects','[]'::jsonb))
             with ordinality as t(s, ord)
  ), '[]'::jsonb));
end $$;

-- ---------- শিক্ষক প্যানেলের হোম: আমার বিষয় ----------
create or replace function teacher_home(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_today date;
begin
  a := require_admin(p_token, array['teacher']);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  return jsonb_build_object(
    'display_name', a.display_name,
    'today', v_today,
    'my_subjects', coalesce((
      select jsonb_agg(jsonb_build_object(
               'class_id', x.class_id, 'class_name', x.class_name,
               'subject', x.subject)
             order by x.class_sort, x.subject)
        from (select distinct r.class_id, r.subject,
                     c.name || case when coalesce(c.section,'') <> ''
                                    then ' (' || c.section || ')' else '' end
                       as class_name,
                     c.sort_order as class_sort
                from routine_entries r
                join teachers t on t.id = r.teacher_id
                join classes c on c.id = r.class_id
               where r.madrasa_id = a.madrasa_id
                 and t.admin_user_id = a.id) x
    ), '[]'::jsonb),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'section', c.section,
        'students', (select count(*) from students st
                      where st.class_id = c.id and st.is_active),
        'present_today', (select count(*) from attendance at
                           join students st on st.id = at.student_id
                          where st.class_id = c.id and st.is_active
                            and at.att_date = v_today
                            and at.status = 'present'),
        'absent_today', (select count(*) from attendance at
                          join students st on st.id = at.student_id
                         where st.class_id = c.id and st.is_active
                           and at.att_date = v_today
                           and at.status = 'absent'),
        'marked_today', (select count(*) from attendance at
                          join students st on st.id = at.student_id
                         where st.class_id = c.id and st.is_active
                           and at.att_date = v_today))
        order by c.sort_order, c.created_at)
      from teacher_classes tc
      join classes c on c.id = tc.class_id
     where tc.admin_user_id = a.id and tc.madrasa_id = a.madrasa_id),
    '[]'::jsonb),
    'exams_unpublished', (select count(*) from exams e
       join teacher_classes tc on tc.class_id = e.class_id
        and tc.admin_user_id = a.id
      where e.madrasa_id = a.madrasa_id and not e.is_published),
    'leave_pending', (select count(*) from leave_applications la
       join students st on st.id = la.student_id
       join teacher_classes tc on tc.class_id = st.class_id
        and tc.admin_user_id = a.id
      where la.madrasa_id = a.madrasa_id and la.status = 'pending'));
end $$;
grant execute on function teacher_home(uuid) to anon, authenticated;

-- যাচাই
select 'step30' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'routine_entries'
             and column_name = 'teacher_id') as teacher_id_col,
  to_regprocedure('public.teacher_can_enter_subject(admin_users,uuid,text)')
    is not null as can_enter_fn,
  to_regprocedure('public.admin_save_marks(uuid,uuid,jsonb)')
    is not null as save_marks,
  to_regprocedure('public.admin_list_routine(uuid,uuid)')
    is not null as list_routine,
  to_regprocedure('public.teacher_home(uuid)') is not null as teacher_home;

-- ============================================================
-- step31: আজকের উপস্থিতি অভিভাবকের সারসংক্ষেপে + ইভেন্ট ফি
-- HM ভাইয়ের অনুমতি 2026-12-28 সন্ধ্যা।
-- ১) guardian_summary-তে today: আজ উপস্থিত/অনুপস্থিত/ছুটি/
--    এখনো হাজিরা হয়নি — প্রতি সন্তানের জন্য এক লাইনে।
-- ২) ইভেন্ট ফি: ইভেন্ট (নাম, টাকা, শেষ তারিখ, জামাত বা
--    নির্দিষ্ট ছাত্র), ছাত্রভিত্তিক দাবি, কে দিল কে বাকি,
--    অভিভাবক বিকাশ TrxID জমা দেবেন, মঞ্জুরে রসিদ।
--    টাকা/মেয়াদ প্রতিষ্ঠান বসায়, নির্দিষ্ট অঙ্ক ধরা হয়নি।
-- ============================================================

-- ---------- ১) guardian_summary: আজকের অবস্থা ----------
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
                           - student_fee_paid(st.id), 0))
      end,
    'latest_exam', v_exam);
end $$;
grant execute on function guardian_summary(uuid, uuid)
  to anon, authenticated;

-- ---------- ২) ইভেন্ট ফি ----------
create table if not exists event_fees (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  title text not null,
  amount numeric(12,2) not null check (amount > 0),
  due_date date,
  class_id uuid references classes(id) on delete set null,
  note text not null default '',
  is_open boolean not null default true,
  created_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists event_fees_madrasa_idx
  on event_fees (madrasa_id, created_at desc);

create table if not exists event_fee_claims (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  event_fee_id uuid not null references event_fees(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  status text not null default 'due'
    check (status in ('due','pending','paid','waived')),
  receipt_no text not null default '',
  paid_on date,
  method text not null default '',
  decided_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (event_fee_id, student_id)
);
create index if not exists event_fee_claims_student_idx
  on event_fee_claims (student_id, status);

alter table bkash_submissions
  add column if not exists event_claim_id uuid
    references event_fee_claims(id) on delete set null;

-- অ্যাডমিন: ইভেন্ট তালিকা (কে দিল কে বাকি সংখ্যায়)
create or replace function admin_event_fee_list(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  return jsonb_build_object(
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'name', name, 'section', coalesce(section,''))
             order by sort_order, name)
        from classes where madrasa_id = a.madrasa_id), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'title', e.title, 'amount', e.amount,
               'due_date', e.due_date, 'class_id', e.class_id,
               'class_name', coalesce(c.name,''),
               'note', e.note, 'is_open', e.is_open,
               'total', coalesce(x.total,0),
               'paid', coalesce(x.paid,0),
               'pending', coalesce(x.pending,0),
               'due', coalesce(x.due,0),
               'collected', coalesce(x.collected,0))
             order by e.created_at desc)
        from event_fees e
        left join classes c on c.id = e.class_id
        left join (
          select event_fee_id, count(*) as total,
                 count(*) filter (where status = 'paid') as paid,
                 count(*) filter (where status = 'pending') as pending,
                 count(*) filter (where status = 'due') as due,
                 coalesce(sum(amount) filter (where status = 'paid'),0)
                   as collected
            from event_fee_claims group by event_fee_id) x
          on x.event_fee_id = e.id
       where e.madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;
grant execute on function admin_event_fee_list(uuid)
  to anon, authenticated;

-- অ্যাডমিন: ইভেন্ট বানানো/বদলানো। নতুন ইভেন্টে জামাত বাছলে ওই
-- জামাতের সব সক্রিয় ছাত্র, না বাছলে সব ছাত্রের দাবি তৈরি হয়।
-- p.student_ids থাকলে শুধু ওই ছাত্রদের দাবি।
create or replace function admin_event_fee_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; v_title text; v_amount numeric;
  v_class uuid; v_claims int := 0;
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
    update event_fees
       set title = v_title, amount = v_amount,
           due_date = nullif(p->>'due_date','')::date,
           note = coalesce(p->>'note',''),
           is_open = coalesce((p->>'is_open')::boolean, is_open)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ইভেন্ট পাওয়া যায়নি।'; end if;
    return jsonb_build_object('id', v_id, 'claims', 0);
  end if;

  insert into event_fees (madrasa_id, title, amount, due_date,
                          class_id, note, created_by)
  values (a.madrasa_id, v_title, v_amount,
          nullif(p->>'due_date','')::date, v_class,
          coalesce(p->>'note',''), a.id)
  returning id into v_id;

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
  return jsonb_build_object('id', v_id, 'claims', v_claims);
end $$;
grant execute on function admin_event_fee_save(uuid, jsonb)
  to anon, authenticated;

-- অ্যাডমিন: ইভেন্ট মোছা (টাকা ওঠা থাকলে মোছা যাবে না, বন্ধ করুন)
create or replace function admin_event_fee_delete(
  p_token uuid, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  if exists (select 1 from event_fee_claims
              where event_fee_id = p_id and status = 'paid') then
    raise exception 'এই ইভেন্টের টাকা উঠেছে, মোছা যাবে না। বন্ধ করে দিন।';
  end if;
  delete from event_fees
   where id = p_id and madrasa_id = a.madrasa_id;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_event_fee_delete(uuid, uuid)
  to anon, authenticated;

-- অ্যাডমিন: এক ইভেন্টের ছাত্রভিত্তিক তালিকা — কে দিল কে বাকি
create or replace function admin_event_fee_claims(
  p_token uuid, p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', cl.id, 'student_id', cl.student_id,
             'student_name', st.name, 'student_code', st.student_code,
             'roll_no', coalesce(st.roll_no,''),
             'class_name', coalesce(c.name,''),
             'amount', cl.amount, 'status', cl.status,
             'receipt_no', cl.receipt_no, 'paid_on', cl.paid_on,
             'method', cl.method)
           order by c.sort_order, st.roll_no, st.name)
      from event_fee_claims cl
      join students st on st.id = cl.student_id
      left join classes c on c.id = st.class_id
     where cl.event_fee_id = p_event_id
       and cl.madrasa_id = a.madrasa_id), '[]'::jsonb);
end $$;
grant execute on function admin_event_fee_claims(uuid, uuid)
  to anon, authenticated;

-- অ্যাডমিন: নগদে আদায় / মওকুফ / আবার বাকি করা
create or replace function admin_event_fee_collect(
  p_token uuid, p_claim_id uuid, p_action text default 'paid')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; cl event_fee_claims; e event_fees;
        v_receipt text;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  select * into cl from event_fee_claims
   where id = p_claim_id and madrasa_id = a.madrasa_id for update;
  if cl.id is null then raise exception 'দাবিটা পাওয়া যায়নি।'; end if;
  select * into e from event_fees where id = cl.event_fee_id;

  if p_action = 'paid' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no);
    end if;
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount,
                              paid_on, method, receipt_no, received_by)
    values (a.madrasa_id, cl.student_id, e.title, cl.amount,
            current_date, 'cash', v_receipt, a.id);
    update event_fee_claims
       set status = 'paid', receipt_no = v_receipt,
           paid_on = current_date, method = 'cash', decided_by = a.id
     where id = cl.id;
    return jsonb_build_object('status','paid','receipt_no',v_receipt);
  elsif p_action = 'waived' then
    update event_fee_claims set status = 'waived', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','waived');
  elsif p_action = 'due' then
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','due');
  end if;
  raise exception 'কাজটা বোঝা যায়নি।';
end $$;
grant execute on function admin_event_fee_collect(uuid, uuid, text)
  to anon, authenticated;

-- অভিভাবক: সন্তানের ইভেন্ট ফি তালিকা
create or replace function guardian_event_fees(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'claim_id', cl.id, 'event_id', e.id, 'title', e.title,
             'amount', cl.amount, 'due_date', e.due_date,
             'note', e.note, 'is_open', e.is_open,
             'status', cl.status, 'receipt_no', cl.receipt_no,
             'paid_on', cl.paid_on)
           order by e.created_at desc)
      from event_fee_claims cl
      join event_fees e on e.id = cl.event_fee_id
     where cl.student_id = st.id), '[]'::jsonb);
end $$;
grant execute on function guardian_event_fees(uuid, uuid)
  to anon, authenticated;

-- অভিভাবক: ইভেন্ট ফির বিকাশ TrxID জমা (আগের বিকাশ পথেই)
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
grant execute on function guardian_submit_event_bkash(uuid, jsonb)
  to anon, authenticated;

-- বিকাশ মঞ্জুর: ইভেন্টের জমা হলে দাবি পরিশোধ ধরা হয়, রসিদ একই।
-- বাতিল হলে দাবি আবার বাকি হয়ে যায়।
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
    if b.event_claim_id is not null then
      update event_fee_claims
         set status = 'paid', receipt_no = v_receipt,
             paid_on = current_date, method = 'bkash', decided_by = a.id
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
grant execute on function admin_decide_bkash(uuid, uuid, boolean, text)
  to anon, authenticated;

-- যাচাই
select 'step31' as step,
  to_regclass('public.event_fees') is not null as event_fees,
  to_regclass('public.event_fee_claims') is not null as claims,
  to_regprocedure('public.admin_event_fee_save(uuid,jsonb)')
    is not null as save_fn,
  to_regprocedure('public.guardian_event_fees(uuid,uuid)')
    is not null as guardian_fn,
  to_regprocedure('public.guardian_submit_event_bkash(uuid,jsonb)')
    is not null as submit_fn;

-- ============================================================
-- step32: টাকা আদায়ের মাধ্যম — ক্যাশ, নগদ, বিকাশ, ব্যাংক
-- HM ভাইয়ের নির্দেশ 2026-12-28 সন্ধ্যা।
-- ফি আদায়, ইভেন্ট ফি আদায় ও দাতার টাকায় মাধ্যম বাছা যাবে।
-- আগের রেকর্ড যেমন আছে তেমনই থাকবে (মাধ্যম বদলানো হয় না)।
-- ============================================================

-- মাধ্যমের তালিকায় 'nagad' যোগ (আগের check বদলে নতুন)
alter table fee_payments drop constraint if exists fee_payments_method_check;
alter table fee_payments add constraint fee_payments_method_check
  check (method in ('cash','nagad','bkash','bank'));
alter table donations drop constraint if exists donations_method_check;
alter table donations add constraint donations_method_check
  check (method in ('cash','nagad','bkash','bank'));
alter table event_fee_claims drop constraint if exists event_fee_claims_method_check;
alter table event_fee_claims add constraint event_fee_claims_method_check
  check (method in ('','cash','nagad','bkash','bank'));

-- ফি আদায়: p.method-এ cash/nagad/bkash/bank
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
    'photo_data', st.photo_data,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

grant execute on function admin_record_fee_payment(uuid, jsonb)
  to anon, authenticated;

-- দাতার টাকা: p.method-এ cash/nagad/bkash/bank
create or replace function admin_record_donation(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; d donors; v_id uuid; v_receipt text;
        v_amount numeric; v_name text; v_date date;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  if coalesce(p->>'fund','') not in ('zakat','sadaqah','lillah','general') then
    raise exception 'অনুদানের খাত বেছে নিন (যাকাত/সদকা/লিল্লাহ/সাধারণ)।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','nagad','bkash','bank') then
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

grant execute on function admin_record_donation(uuid, jsonb)
  to anon, authenticated;

-- ইভেন্ট ফি আদায়: p_method-এ মাধ্যম (না দিলে cash, আগের ডাকও চলবে)
drop function if exists admin_event_fee_collect(uuid, uuid, text);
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

  if p_action = 'paid' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no,
                                'method', cl.method);
    end if;
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount,
                              paid_on, method, receipt_no, received_by)
    values (a.madrasa_id, cl.student_id, e.title, cl.amount,
            current_date, v_method, v_receipt, a.id);
    update event_fee_claims
       set status = 'paid', receipt_no = v_receipt,
           paid_on = current_date, method = v_method, decided_by = a.id
     where id = cl.id;
    return jsonb_build_object('status','paid','receipt_no',v_receipt,
                              'method', v_method);
  elsif p_action = 'waived' then
    update event_fee_claims set status = 'waived', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','waived');
  elsif p_action = 'due' then
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','due');
  end if;
  raise exception 'কাজটা বোঝা যায়নি।';
end $$;
grant execute on function admin_event_fee_collect(uuid, uuid, text, text)
  to anon, authenticated;

-- অভিভাবকের ইভেন্ট ফি তালিকায় মাধ্যমও যাবে (রসিদে দেখানোর জন্য)
create or replace function guardian_event_fees(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'claim_id', cl.id, 'event_id', e.id, 'title', e.title,
             'amount', cl.amount, 'due_date', e.due_date,
             'note', e.note, 'is_open', e.is_open,
             'status', cl.status, 'receipt_no', cl.receipt_no,
             'paid_on', cl.paid_on, 'method', cl.method)
           order by e.created_at desc)
      from event_fee_claims cl
      join event_fees e on e.id = cl.event_fee_id
     where cl.student_id = st.id), '[]'::jsonb);
end $$;

grant execute on function guardian_event_fees(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step32' as step,
  to_regprocedure('public.admin_record_fee_payment(uuid,jsonb)')
    is not null as fee_fn,
  to_regprocedure('public.admin_record_donation(uuid,jsonb)')
    is not null as donation_fn,
  to_regprocedure('public.admin_event_fee_collect(uuid,uuid,text,text)')
    is not null as collect_fn,
  exists (select 1 from pg_constraint
           where conname = 'fee_payments_method_check'
             and pg_get_constraintdef(oid) like '%nagad%') as fee_nagad,
  exists (select 1 from pg_constraint
           where conname = 'donations_method_check'
             and pg_get_constraintdef(oid) like '%nagad%') as don_nagad;

-- ============================================================
-- step33: হাজিরা কল (সার্ভার অংশ)
-- Rasel-এর সিদ্ধান্ত 2026-12-28 সন্ধ্যা: শিক্ষক হাজিরা জমা
-- দিলে অভিভাবকের অ্যাপে কল বাজবে, রিসিভ করলে আমাদের
-- রেকর্ড করা ভয়েস: "আসসালামু আলাইকুম। <প্রতিষ্ঠান> থেকে
-- বলছি। আজ আপনার ছেলে/মেয়ে <মাদ্রাসা/স্কুলে> উপস্থিত
-- হয়েছে/হয়নি।" ছুটি থাকলে আলাদা "আজ ছুটিতে আছে"।
-- ছাত্রের নাম নয়। অ্যাপে বাজানো HM-side কাজ; এখানে শুধু
-- সার্ভার: on/off সেটিং, ভয়েস ফাইলের তালিকা (একবার বানিয়ে
-- Supabase storage-এ cache), অভিভাবকের আজকের কলের তথ্য।
-- ভয়েস বানায় shop-এর /api/hajira-voice endpoint (Gemini TTS,
-- একই key); নতুন প্রতিষ্ঠান তৈরি হলেই pending সারি তৈরি হয়।
-- ============================================================

-- ছাত্রের লিঙ্গ (ছেলে/মেয়ে বলার জন্য); না বসালে 'সন্তান'
alter table students
  add column if not exists gender text not null default '';
alter table students drop constraint if exists students_gender_check;
alter table students add constraint students_gender_check
  check (gender in ('', 'male', 'female'));

-- প্রতিষ্ঠানপ্রতি হাজিরা কল চালু/বন্ধ (ডিফল্ট চালু)
create table if not exists hajira_call_settings (
  madrasa_id uuid primary key references madrasas(id) on delete cascade,
  is_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table hajira_call_settings enable row level security;

-- ভয়েস ফাইল: প্রতিষ্ঠানপ্রতি ৯টা variant
-- (male/female/child × present/absent/leave), একবার বানিয়ে cache।
-- status: pending = বানানো বাকি, ready = storage-এ আছে,
-- failed = বানাতে গিয়ে ভুল (আবার চেষ্টা করা যাবে)।
create table if not exists hajira_voice_files (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  variant text not null check (variant in (
    'male_present','male_absent','male_leave',
    'female_present','female_absent','female_leave',
    'child_present','child_absent','child_leave')),
  text_content text not null,
  storage_path text not null,
  status text not null default 'pending'
    check (status in ('pending','ready','failed')),
  error text not null default '',
  generated_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (madrasa_id, variant)
);
create index if not exists hajira_voice_pending_idx
  on hajira_voice_files (status, madrasa_id);
alter table hajira_voice_files enable row level security;

-- ভয়েস ফাইলের storage bucket (public read: ফাইলে শুধু
-- প্রতিষ্ঠানের নাম আর উপস্থিতির কথা, ব্যক্তিগত তথ্য নেই;
-- লেখা শুধু endpoint-এর service key দিয়ে হবে)
do $$
begin
  if exists (select 1 from information_schema.schemata
              where schema_name = 'storage') then
    insert into storage.buckets (id, name, public)
    values ('hajira-voice', 'hajira-voice', true)
    on conflict (id) do nothing;
  end if;
end $$;

-- কলের কথাটা (এক জায়গা থেকেই তৈরি হয়, endpoint এটাই পড়বে)
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select 'আসসালামু আলাইকুম। ' || p_name || ' থেকে বলছি। আজ আপনার '
    || case p_gender when 'male' then 'ছেলে'
                     when 'female' then 'মেয়ে'
                     else 'সন্তান' end
    || case when p_type = 'school' then ' স্কুলে' else ' মাদ্রাসায়' end
    || case p_status when 'present' then ' উপস্থিত হয়েছে।'
                     when 'absent' then ' উপস্থিত হয়নি।'
                     else ' ছুটিতে আছে।' end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- প্রতিষ্ঠানের সেটিং + ৯টা variant-এর সারি নিশ্চিত করা।
-- নাম/ধরন বদলালে কথা বদলায়, তাই ওই variant আবার pending হয়
-- (পুরনো ফাইল একই path-এ নতুন করে লেখা হবে)।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare m madrasas; g text; s text; v_variant text; v_text text;
begin
  select * into m from madrasas where id = p_madrasa_id;
  if m.id is null then return; end if;
  insert into hajira_call_settings (madrasa_id) values (m.id)
  on conflict (madrasa_id) do nothing;
  foreach g in array array['male','female','child'] loop
    foreach s in array array['present','absent','leave'] loop
      v_variant := g || '_' || s;
      v_text := hajira_call_text(m.name,
                  coalesce(m.institution_type, 'madrasa'),
                  case g when 'child' then '' else g end, s);
      insert into hajira_voice_files
        (madrasa_id, variant, text_content, storage_path)
      values (m.id, v_variant, v_text,
              m.id::text || '/' || v_variant || '.wav')
      on conflict (madrasa_id, variant) do update
        set text_content = excluded.text_content,
            status = case
              when hajira_voice_files.text_content
                     <> excluded.text_content then 'pending'
              else hajira_voice_files.status end,
            updated_at = now()
        where hajira_voice_files.text_content
                <> excluded.text_content;
    end loop;
  end loop;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- নতুন প্রতিষ্ঠান তৈরি/নাম বদল হলেই ভয়েসের সারি তৈরি
create or replace function hajira_voice_on_madrasa()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  perform hajira_voice_ensure(new.id);
  return new;
end $$;
drop trigger if exists madrasas_hajira_voice on madrasas;
create trigger madrasas_hajira_voice
  after insert or update of name, institution_type on madrasas
  for each row execute function hajira_voice_on_madrasa();

-- আগের সব প্রতিষ্ঠানের জন্যও সারি বানিয়ে রাখা
do $$
declare r record;
begin
  for r in select id from madrasas loop
    perform hajira_voice_ensure(r.id);
  end loop;
end $$;

-- অ্যাডমিন: হাজিরা কলের অবস্থা (চালু/বন্ধ + ভয়েস তৈরি কিনা)
create or replace function admin_hajira_call_get(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant','teacher']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  perform hajira_voice_ensure(a.madrasa_id);
  return jsonb_build_object(
    'is_enabled', coalesce((select is_enabled
                              from hajira_call_settings
                             where madrasa_id = a.madrasa_id), true),
    'attendance_module_on', not exists (
      select 1 from madrasa_modules
       where madrasa_id = a.madrasa_id
         and module_key = 'attendance' and not is_enabled),
    'voice_ready', (select count(*) from hajira_voice_files
                     where madrasa_id = a.madrasa_id
                       and status = 'ready'),
    'voice_total', (select count(*) from hajira_voice_files
                     where madrasa_id = a.madrasa_id),
    'voices', coalesce((
      select jsonb_agg(jsonb_build_object(
               'variant', variant, 'status', status,
               'text', text_content, 'storage_path', storage_path)
             order by variant)
        from hajira_voice_files
       where madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;
grant execute on function admin_hajira_call_get(uuid)
  to anon, authenticated;

-- অ্যাডমিন: হাজিরা কল চালু/বন্ধ (শুধু মুহতামিম)
create or replace function admin_hajira_call_set(
  p_token uuid, p_enabled boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  perform hajira_voice_ensure(a.madrasa_id);
  update hajira_call_settings
     set is_enabled = coalesce(p_enabled, is_enabled),
         updated_at = now()
   where madrasa_id = a.madrasa_id;
  return jsonb_build_object('ok', true,
    'is_enabled', (select is_enabled from hajira_call_settings
                    where madrasa_id = a.madrasa_id));
end $$;
grant execute on function admin_hajira_call_set(uuid, boolean)
  to anon, authenticated;

-- অভিভাবক: আজকের হাজিরা কলের তথ্য (অ্যাপ বাজাবে কিনা,
-- কোন ভয়েস ফাইল বাজবে)। হাজিরা না হলে should_call=false।
-- call_key বদলালেই (নতুন দিন/অবস্থা বদল) অ্যাপ আবার বাজাবে;
-- একই call_key-তে একবারই বাজানো অ্যাপের দায়িত্ব।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text;
  vf hajira_voice_files;
begin
  st := guardian_student(p_token, p_student_id);
  select * into m from madrasas where id = st.madrasa_id;
  perform hajira_voice_ensure(st.madrasa_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_enabled := coalesce((select is_enabled
                           from hajira_call_settings
                          where madrasa_id = st.madrasa_id), true);
  if v_att then
    select status into v_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;
  v_variant := case coalesce(st.gender,'')
                 when 'male' then 'male'
                 when 'female' then 'female'
                 else 'child' end
               || '_' || coalesce(v_status, 'present');
  select * into vf from hajira_voice_files
   where madrasa_id = st.madrasa_id and variant = v_variant;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    'should_call', v_enabled and v_att and v_status is not null,
    'is_enabled', v_enabled,
    'call_key', case when v_status is null then null
                     else st.id::text || ':' || v_today::text
                          || ':' || v_status end,
    'institution_name', m.name,
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'gender', coalesce(st.gender, ''),
    'variant', case when v_status is null then null else v_variant end,
    'text', case when v_status is null then null
                 else hajira_call_text(m.name,
                        coalesce(m.institution_type, 'madrasa'),
                        coalesce(st.gender,''), v_status) end,
    'voice', case when v_status is null then null
                  else jsonb_build_object(
                    'status', coalesce(vf.status, 'pending'),
                    'bucket', 'hajira-voice',
                    'storage_path', vf.storage_path) end);
end $$;
grant execute on function guardian_hajira_call(uuid, uuid)
  to anon, authenticated;

-- ছাত্র সেভে লিঙ্গও যাবে (p.gender: male/female/'' )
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
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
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
grant execute on function admin_save_student(uuid, jsonb)
  to anon, authenticated;

-- যাচাই
select 'step33' as step,
  to_regclass('public.hajira_call_settings') is not null as settings_tbl,
  to_regclass('public.hajira_voice_files') is not null as voice_tbl,
  to_regprocedure('public.guardian_hajira_call(uuid,uuid)')
    is not null as guardian_fn,
  to_regprocedure('public.admin_hajira_call_set(uuid,boolean)')
    is not null as admin_set_fn,
  exists (select 1 from information_schema.columns
           where table_name = 'students'
             and column_name = 'gender') as gender_col;

-- ============================================================
-- step34: হাজিরা সেভ নীরব ব্যর্থতা বন্ধ (2026-12-28 রাত)
-- সমস্যা: admin_save_attendance-এ ছাত্র না মিললে / status
-- ঠিক বানানে না এলে চুপচাপ skip হয়ে saved=0 ফিরত, error
-- আসত না — অ্যাপ "সেভ হয়েছে" ভাবলেও অভিভাবক পর্দায়
-- হাজিরা দেখাত না, হাজিরা কলও যেত না।
-- ঠিক: (১) status বড় হাতের/বাংলা এলেও চলবে,
-- (২) student_id-এর বদলে id এলেও চলবে,
-- (৩) p_class_id ছাত্রের আসল জামাতের সঙ্গে না মিললেও
--     ছাত্রের id ঠিক থাকলে সেভ হবে (শিক্ষকের নিজের
--     জামাতের বাধা আগের মতোই থাকবে),
-- (৪) ভুল status হলে বাংলা error,
-- (৫) একজনও সেভ না হলে (অথচ হাজিরা দেওয়া হয়েছিল)
--     বাংলা error — নীরব saved=0 আর নয়,
-- (৬) উত্তরে saved-এর পাশাপাশি skipped ও date।
-- ============================================================

create or replace function admin_save_attendance(
  p_token uuid, p_class_id uuid, p_date date, p_marks jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users; m jsonb;
  v_saved int := 0; v_skipped int := 0; v_attempted int := 0;
  v_sid uuid; v_status text;
begin
  a := require_user_module(p_token, 'attendance',
         array['muhtamim','teacher']);
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  if p_date is null then raise exception 'তারিখ দিন।'; end if;
  if p_date > (now() at time zone 'Asia/Dhaka')::date then
    raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।';
  end if;
  for m in select * from jsonb_array_elements(
             coalesce(p_marks, '[]'::jsonb)) loop
    v_status := lower(trim(coalesce(m->>'status','')));
    v_status := case v_status
      when 'উপস্থিত' then 'present'
      when 'অনুপস্থিত' then 'absent'
      when 'ছুটি' then 'leave'
      when '' then 'none'
      else v_status end;
    if v_status not in ('present','absent','leave','none') then
      raise exception
        'হাজিরার অবস্থা ঠিক নয়: %। present/absent/leave পাঠান।',
        coalesce(m->>'status','');
    end if;
    begin
      v_sid := coalesce(nullif(m->>'student_id',''),
                        nullif(m->>'id',''))::uuid;
    exception when others then
      v_sid := null;
    end;
    if v_status <> 'none' then
      v_attempted := v_attempted + 1;
    end if;
    if v_sid is null or not exists (
        select 1 from students st
         where st.id = v_sid
           and st.madrasa_id = a.madrasa_id
           and (a.role <> 'teacher' or exists (
             select 1 from teacher_classes tc
              where tc.admin_user_id = a.id
                and tc.class_id = st.class_id))) then
      if v_status <> 'none' then
        v_skipped := v_skipped + 1;
      end if;
      continue;
    end if;
    if v_status in ('present','absent','leave') then
      insert into attendance
        (madrasa_id, student_id, att_date, status, marked_by)
      values (a.madrasa_id, v_sid, p_date, v_status, a.id)
      on conflict (student_id, att_date)
      do update set status = excluded.status,
                    marked_by = excluded.marked_by;
      v_saved := v_saved + 1;
    elsif v_status = 'none' then
      delete from attendance
       where student_id = v_sid and att_date = p_date
         and madrasa_id = a.madrasa_id;
    end if;
  end loop;
  if v_attempted > 0 and v_saved = 0 then
    raise exception
      'কোনো ছাত্রের হাজিরা সংরক্ষণ হয়নি। ছাত্রের তালিকা আবার লোড করে চেষ্টা করুন।';
  end if;
  return jsonb_build_object(
    'saved', v_saved, 'skipped', v_skipped, 'date', p_date);
end $$;
grant execute on function
  admin_save_attendance(uuid, uuid, date, jsonb)
  to anon, authenticated;

-- যাচাই
select 'step34' as step,
  to_regprocedure(
    'public.admin_save_attendance(uuid,uuid,date,jsonb)')
    is not null as save_fn;

-- ============================================================
-- step35: হাজিরা কল সহজ — মাত্র দুইটা ভয়েস
-- Rasel-এর নির্দেশ 2026-12-28 রাত: ছেলে/মেয়ে/ছুটি আলাদা
-- নয়, সবাই "আপনার সন্তান"। ভয়েস মাত্র দুইটা:
-- "আসসালামু আলাইকুম। <প্রতিষ্ঠান> থেকে বলছি। আজ আপনার
-- সন্তান মাদ্রাসায় উপস্থিত হয়েছে।" / "...উপস্থিত হয়নি।"
-- স্কুল হলে "স্কুলে"। ছুটি থাকলে অনুপস্থিতর ভয়েসই বাজবে
-- (status তবু 'leave' ফিরবে, অ্যাপ চাইলে দেখাতে পারবে)।
-- step33-এর ৯ variant-এর পুরনো সারি মুছে যায়।
-- ============================================================

-- কলের কথা: লিঙ্গ আর দেখা হয় না, ছুটি = উপস্থিত হয়নি
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select 'আসসালামু আলাইকুম। ' || p_name || ' থেকে বলছি। '
    || 'আজ আপনার সন্তান'
    || case when p_type = 'school' then ' স্কুলে' else ' মাদ্রাসায়' end
    || case when p_status = 'present' then ' উপস্থিত হয়েছে।'
            else ' উপস্থিত হয়নি।' end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- পুরনো ৯ variant-এর সারি মুছে, variant শুধু present/absent
delete from hajira_voice_files
 where variant not in ('present', 'absent');
alter table hajira_voice_files
  drop constraint if exists hajira_voice_files_variant_check;
alter table hajira_voice_files
  add constraint hajira_voice_files_variant_check
  check (variant in ('present', 'absent'));

-- প্রতিষ্ঠানের সেটিং + দুই variant-এর সারি নিশ্চিত করা।
-- নাম/ধরন বদলালে কথা বদলায়, তাই ওই variant আবার pending হয়
-- (পুরনো ফাইল একই path-এ নতুন করে লেখা হবে)।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare m madrasas; s text; v_text text;
begin
  select * into m from madrasas where id = p_madrasa_id;
  if m.id is null then return; end if;
  insert into hajira_call_settings (madrasa_id) values (m.id)
  on conflict (madrasa_id) do nothing;
  delete from hajira_voice_files
   where madrasa_id = m.id and variant not in ('present', 'absent');
  foreach s in array array['present', 'absent'] loop
    v_text := hajira_call_text(m.name,
                coalesce(m.institution_type, 'madrasa'), '', s);
    insert into hajira_voice_files
      (madrasa_id, variant, text_content, storage_path)
    values (m.id, s, v_text, m.id::text || '/' || s || '.wav')
    on conflict (madrasa_id, variant) do update
      set text_content = excluded.text_content,
          status = case
            when hajira_voice_files.text_content
                   <> excluded.text_content then 'pending'
            else hajira_voice_files.status end,
          updated_at = now()
      where hajira_voice_files.text_content
              <> excluded.text_content;
  end loop;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- সব প্রতিষ্ঠানের দুই variant-এর সারি বানিয়ে/ঠিক করে রাখা
do $$
declare r record;
begin
  for r in select id from madrasas loop
    perform hajira_voice_ensure(r.id);
  end loop;
end $$;

-- অভিভাবক: আজকের হাজিরা কলের তথ্য। variant শুধু
-- present/absent; ছুটি (leave) হলে absent-এর ভয়েস।
-- status আসল অবস্থাই ফেরে (present/absent/leave/not_marked),
-- call_key-তেও আসল status থাকে।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text;
  vf hajira_voice_files;
begin
  st := guardian_student(p_token, p_student_id);
  select * into m from madrasas where id = st.madrasa_id;
  perform hajira_voice_ensure(st.madrasa_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_enabled := coalesce((select is_enabled
                           from hajira_call_settings
                          where madrasa_id = st.madrasa_id), true);
  if v_att then
    select status into v_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;
  v_variant := case when v_status = 'present'
                    then 'present' else 'absent' end;
  select * into vf from hajira_voice_files
   where madrasa_id = st.madrasa_id and variant = v_variant;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    'should_call', v_enabled and v_att and v_status is not null,
    'is_enabled', v_enabled,
    'call_key', case when v_status is null then null
                     else st.id::text || ':' || v_today::text
                          || ':' || v_status end,
    'institution_name', m.name,
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'gender', coalesce(st.gender, ''),
    'variant', case when v_status is null then null else v_variant end,
    'text', case when v_status is null then null
                 else hajira_call_text(m.name,
                        coalesce(m.institution_type, 'madrasa'),
                        '', v_status) end,
    'voice', case when v_status is null then null
                  else jsonb_build_object(
                    'status', coalesce(vf.status, 'pending'),
                    'bucket', 'hajira-voice',
                    'storage_path', vf.storage_path) end);
end $$;
grant execute on function guardian_hajira_call(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step35' as step,
  to_regprocedure('public.guardian_hajira_call(uuid,uuid)')
    is not null as guardian_fn,
  not exists (select 1 from hajira_voice_files
               where variant not in ('present', 'absent'))
    as only_two_variants,
  hajira_call_text('নমুনা মাদ্রাসা', 'madrasa', 'male', 'present')
    = 'আসসালামু আলাইকুম। নমুনা মাদ্রাসা থেকে বলছি। আজ আপনার সন্তান মাদ্রাসায় উপস্থিত হয়েছে।'
    as present_text,
  hajira_call_text('নমুনা স্কুল', 'school', 'female', 'leave')
    = 'আসসালামু আলাইকুম। নমুনা স্কুল থেকে বলছি। আজ আপনার সন্তান স্কুলে উপস্থিত হয়নি।'
    as leave_is_absent_text;

-- ===== step36 =====
-- step36: hajira-voice endpoint-এর service_role অনুমতি
-- সমস্যা: POST /api/hajira-voice 502 দিচ্ছিল —
-- {"error":"upstream","detail":"supabase_403: permission denied
--  for table hajira_voice_files"}
-- কারণ: টেবিলে service_role-এর SELECT/UPDATE grant ছিল না
-- (RLS bypass থাকলেও table privilege লাগে)।
-- শুধু service_role-কে দেওয়া হলো; anon/authenticated আগের মতোই বন্ধ।
grant select, update on hajira_voice_files to service_role;

-- যাচাই
select 'step36' as step,
  has_table_privilege('service_role', 'public.hajira_voice_files', 'select') as sr_select,
  has_table_privilege('service_role', 'public.hajira_voice_files', 'update') as sr_update,
  not has_table_privilege('anon', 'public.hajira_voice_files', 'select') as anon_blocked;

-- ===== step37 =====
-- ============================================================
-- step37: ডায়েরি / হোমওয়ার্ক (Creative EduKit তুলনার পরের ধাপ,
-- রাসেল ভাইয়ের নির্দেশ ২০২৬-১২-২৮ রাত: "tar porer ta koro")
--
-- শিক্ষক নিজের জামাতের জন্য প্রতিদিনের ডায়েরি দেবেন:
--   তারিখ, জামাত, বিষয়, বাড়ির কাজ, নোট।
-- চাইলে নির্দিষ্ট এক ছাত্রের জন্যও (student_id) — তখন শুধু
-- ওই ছাত্রের অভিভাবকই দেখবেন।
-- জামাত না বাছলে (class_id null) সবার জন্য — শুধু মুহতামিম
-- (বা 'diary' দায়িত্ব পাওয়া ব্যক্তি) দিতে পারবেন।
-- অভিভাবক নিজের সন্তানের জামাতের + সবার + সন্তানের নিজের
-- ডায়েরি দেখবেন; অন্য ছাত্রের ব্যক্তিগত ডায়েরি দেখবেন না।
--
-- ডায়েরি মূল অংশ (ছাত্র অংশের মতোই সবসময় চালু, আলাদা
-- মডিউল টগল নেই)। মুহতামিম 'দায়িত্ব দিন' থেকে হিসাবরক্ষক/
-- শিক্ষককে 'diary' দায়িত্ব দিতে পারবেন।
-- ============================================================

create table if not exists diary_entries (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  class_id uuid references classes(id) on delete cascade,
  student_id uuid references students(id) on delete cascade,
  diary_date date not null
    default ((now() at time zone 'Asia/Dhaka')::date),
  subject text not null default '',
  homework text not null default '',
  note text not null default '',
  created_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists diary_entries_madrasa_date_idx
  on diary_entries (madrasa_id, diary_date desc, created_at desc);
create index if not exists diary_entries_class_date_idx
  on diary_entries (class_id, diary_date desc);
create index if not exists diary_entries_student_date_idx
  on diary_entries (student_id, diary_date desc);
alter table diary_entries enable row level security;
revoke all on diary_entries from public, anon, authenticated;

-- ---------- 'diary' দায়িত্ব ----------
alter table user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary'));

create or replace function duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','fees','name','ফি ও রসিদ'),
    jsonb_build_object('key','donors','name','দাতা ও যাকাত'),
    jsonb_build_object('key','accounts','name','আয়-ব্যয়'),
    jsonb_build_object('key','bkash','name','বিকাশ পেমেন্ট'),
    jsonb_build_object('key','exams','name','পরীক্ষা ও ফলাফল'),
    jsonb_build_object('key','routine','name','রুটিন'),
    jsonb_build_object('key','leave','name','ছুটির আবেদন'),
    jsonb_build_object('key','library','name','লাইব্রেরি'),
    jsonb_build_object('key','gallery','name','ছবি গ্যালারি'),
    jsonb_build_object('key','files','name','ফাইল / পিডিএফ'),
    jsonb_build_object('key','notices','name','নোটিশ'))
$$;
revoke execute on function duty_catalog() from public, anon, authenticated;

-- শিক্ষক এই জামাতের ডায়েরি দিতে/দেখতে পারবেন কিনা
create or replace function diary_teacher_class(
  a admin_users, p_class_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select a.role <> 'teacher' or has_duty(a, 'diary') or exists (
    select 1 from teacher_classes tc
     where tc.admin_user_id = a.id and tc.class_id = p_class_id
       and tc.madrasa_id = a.madrasa_id)
$$;
revoke execute on function diary_teacher_class(admin_users, uuid)
  from public, anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: ডায়েরি তালিকা + বাছাইয়ের তালিকা ----------
-- p_class_id দিলে শুধু ওই জামাতের (+ সবার জন্য) ডায়েরি।
-- শিক্ষক শুধু নিজের জামাতের ডায়েরি ও নিজের দেওয়া ডায়েরি দেখবেন।
create or replace function admin_diary_list(
  p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  return jsonb_build_object(
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'name', c.name,
               'section', coalesce(c.section,''))
             order by c.sort_order, c.created_at)
        from classes c
       where c.madrasa_id = a.madrasa_id
         and diary_teacher_class(a, c.id)), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', st.id, 'name', st.name,
               'roll_no', coalesce(st.roll_no,''),
               'class_id', st.class_id)
             order by c.sort_order, st.roll_no, st.name)
        from students st
        left join classes c on c.id = st.class_id
       where st.madrasa_id = a.madrasa_id and st.is_active
         and st.class_id is not null
         and diary_teacher_class(a, st.class_id)), '[]'::jsonb),
    'entries', coalesce((
      select jsonb_agg(x order by x.diary_date desc, x.created_at desc)
        from (
          select d.id, d.class_id, d.student_id, d.diary_date,
                 d.subject, d.homework, d.note, d.created_by,
                 d.created_at,
                 coalesce(c.name,'') as class_name,
                 coalesce(c.section,'') as class_section,
                 coalesce(st.name,'') as student_name,
                 coalesce(u.display_name,'') as teacher_name,
                 (d.created_by = a.id) as mine
            from diary_entries d
            left join classes c on c.id = d.class_id
            left join students st on st.id = d.student_id
            left join admin_users u on u.id = d.created_by
           where d.madrasa_id = a.madrasa_id
             and (p_class_id is null
                  or d.class_id = p_class_id or d.class_id is null)
             and (a.role <> 'teacher' or has_duty(a, 'diary')
                  or d.class_id is null
                  or d.created_by = a.id
                  or (d.class_id is not null
                      and diary_teacher_class(a, d.class_id)))
           order by d.diary_date desc, d.created_at desc
           limit 100) x), '[]'::jsonb));
end $$;
grant execute on function admin_diary_list(uuid, uuid)
  to anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: ডায়েরি সেভ (নতুন/সম্পাদনা) ----------
-- p: {id?, class_id?, student_id?, diary_date?, subject,
--     homework, note}
-- student_id থাকলে ওই ছাত্রের ব্যক্তিগত ডায়েরি (জামাত ছাত্রেরটাই)।
-- শিক্ষক শুধু নিজের জামাতে; সবার জন্য (class_id null) শুধু
-- মুহতামিম বা 'diary' দায়িত্ব পাওয়া ব্যক্তি।
create or replace function admin_diary_save(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  a admin_users; v_id uuid; v_class uuid; v_student uuid;
  v_date date; v_subject text; v_homework text; v_note text;
  v_old diary_entries; st students;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  v_subject := trim(coalesce(p->>'subject',''));
  v_homework := trim(coalesce(p->>'homework',''));
  v_note := trim(coalesce(p->>'note',''));
  if v_homework = '' and v_note = '' then
    raise exception 'বাড়ির কাজ বা নোট অন্তত একটা লিখুন।';
  end if;
  if length(v_subject) > 200 or length(v_homework) > 5000
     or length(v_note) > 5000 then
    raise exception 'লেখা অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;
  v_date := coalesce(nullif(p->>'diary_date','')::date,
                     (now() at time zone 'Asia/Dhaka')::date);
  v_class := nullif(p->>'class_id','')::uuid;
  v_student := nullif(p->>'student_id','')::uuid;

  if v_student is not null then
    select * into st from students
     where id = v_student and madrasa_id = a.madrasa_id and is_active;
    if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
    v_class := st.class_id;
  end if;
  if v_class is not null and not exists (
       select 1 from classes
        where id = v_class and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if v_class is null and a.role = 'teacher'
     and not has_duty(a, 'diary') then
    raise exception 'সবার জন্য ডায়েরি দিতে পারবেন মুহতামিম। নিজের জামাত বেছে দিন।';
  end if;
  if v_class is not null and not diary_teacher_class(a, v_class) then
    raise exception 'এই জামাত আপনার দায়িত্বে নেই।';
  end if;

  if nullif(p->>'id','') is not null then
    select * into v_old from diary_entries
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
     for update;
    if v_old.id is null then raise exception 'ডায়েরিটা পাওয়া যায়নি।'; end if;
    if a.role <> 'muhtamim' and v_old.created_by is distinct from a.id then
      raise exception 'অন্যের দেওয়া ডায়েরি বদলাতে পারবেন না।';
    end if;
    update diary_entries
       set class_id = v_class, student_id = v_student,
           diary_date = v_date, subject = v_subject,
           homework = v_homework, note = v_note, updated_at = now()
     where id = v_old.id
    returning id into v_id;
  else
    insert into diary_entries (madrasa_id, class_id, student_id,
                               diary_date, subject, homework, note,
                               created_by)
    values (a.madrasa_id, v_class, v_student, v_date,
            v_subject, v_homework, v_note, a.id)
    returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;
grant execute on function admin_diary_save(uuid, jsonb)
  to anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: ডায়েরি মোছা (নিজের বা মুহতামিম) ----------
create or replace function admin_diary_delete(p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_deleted int;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  delete from diary_entries
   where id = p_id and madrasa_id = a.madrasa_id
     and (a.role = 'muhtamim' or created_by = a.id);
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'ডায়েরিটা পাওয়া যায়নি বা মোছার অনুমতি নেই।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_diary_delete(uuid, uuid)
  to anon, authenticated;

-- ---------- অভিভাবক: সন্তানের ডায়েরি ----------
-- নিজের জামাতের + সবার জন্য + সন্তানের ব্যক্তিগত ডায়েরি।
-- অন্য ছাত্রের ব্যক্তিগত ডায়েরি আসবে না।
create or replace function guardian_diary(
  p_token uuid, p_student_id uuid, p_limit int default 30)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; v_limit int;
begin
  st := guardian_student(p_token, p_student_id);
  v_limit := least(greatest(coalesce(p_limit, 30), 1), 100);
  return coalesce((
    select jsonb_agg(x order by x.diary_date desc, x.created_at desc)
      from (
        select d.id, d.diary_date, d.subject, d.homework, d.note,
               d.created_at,
               coalesce(c.name,'') as class_name,
               coalesce(u.display_name,'') as teacher_name,
               (d.student_id = st.id) as is_personal
          from diary_entries d
          left join classes c on c.id = d.class_id
          left join admin_users u on u.id = d.created_by
         where d.madrasa_id = st.madrasa_id
           and (d.student_id = st.id
                or (d.student_id is null
                    and (d.class_id is null
                         or d.class_id = st.class_id)))
         order by d.diary_date desc, d.created_at desc
         limit v_limit) x), '[]'::jsonb);
end $$;
grant execute on function guardian_diary(uuid, uuid, int)
  to anon, authenticated;

-- যাচাই
select 'step37' as step,
  to_regclass('public.diary_entries') is not null as diary_tbl,
  to_regprocedure('public.admin_diary_list(uuid,uuid)') is not null
    as list_fn,
  to_regprocedure('public.admin_diary_save(uuid,jsonb)') is not null
    as save_fn,
  to_regprocedure('public.admin_diary_delete(uuid,uuid)') is not null
    as delete_fn,
  to_regprocedure('public.guardian_diary(uuid,uuid,int)') is not null
    as guardian_fn,
  exists (select 1 from jsonb_array_elements(duty_catalog()) d
           where d->>'key' = 'diary') as diary_duty;

-- ============================================================
-- step38: অভিযোগ বাক্স (২০২৬-১২-২৯, রাসেল ভাই: "add koro")
-- অভিভাবক নিজের সন্তানের বিষয়ে অভিযোগ/মতামত জমা দেবেন;
-- মুহতামিম (বা 'complaints' দায়িত্ব পাওয়া ব্যক্তি) দেখবেন,
-- উত্তর দেবেন, অবস্থা বদলাবেন। অভিভাবক শুধু নিজের
-- সন্তানের অভিযোগ ও উত্তর দেখবেন, অন্যেরটা নয়।
-- মূল অংশ (সবসময় চালু, আলাদা মডিউল টগল নেই — ডায়েরির মতো)।
-- ============================================================

create table if not exists complaints (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  guardian_mobile text not null default '',
  subject text not null default '',
  body text not null,
  status text not null default 'new'
    check (status in ('new','seen','resolved')),
  reply text not null default '',
  replied_by uuid references admin_users(id) on delete set null,
  replied_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists complaints_madrasa_status_idx
  on complaints (madrasa_id, status, created_at desc);
create index if not exists complaints_student_idx
  on complaints (student_id, created_at desc);
alter table complaints enable row level security;
revoke all on complaints from public, anon, authenticated;

-- ---------- 'complaints' দায়িত্ব ----------
alter table user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary','complaints'));

create or replace function duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','complaints','name','অভিযোগ বাক্স'),
    jsonb_build_object('key','fees','name','ফি ও রসিদ'),
    jsonb_build_object('key','donors','name','দাতা ও যাকাত'),
    jsonb_build_object('key','accounts','name','আয়-ব্যয়'),
    jsonb_build_object('key','bkash','name','বিকাশ পেমেন্ট'),
    jsonb_build_object('key','exams','name','পরীক্ষা ও ফলাফল'),
    jsonb_build_object('key','routine','name','রুটিন'),
    jsonb_build_object('key','leave','name','ছুটির আবেদন'),
    jsonb_build_object('key','library','name','লাইব্রেরি'),
    jsonb_build_object('key','gallery','name','ছবি গ্যালারি'),
    jsonb_build_object('key','files','name','ফাইল / পিডিএফ'),
    jsonb_build_object('key','notices','name','নোটিশ'))
$$;
revoke execute on function duty_catalog() from public, anon, authenticated;

-- ---------- অভিভাবক: অভিযোগ জমা ----------
-- p: {student_id, subject, body}
create or replace function guardian_complaint_submit(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  st students; v_subject text; v_body text; v_id uuid; v_today int;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  v_subject := trim(coalesce(p->>'subject',''));
  v_body := trim(coalesce(p->>'body',''));
  if v_body = '' then
    raise exception 'অভিযোগের কথা লিখুন।';
  end if;
  if length(v_subject) > 200 or length(v_body) > 2000 then
    raise exception 'লেখা অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;
  select count(*) into v_today from complaints
   where student_id = st.id
     and (created_at at time zone 'Asia/Dhaka')::date
         = (now() at time zone 'Asia/Dhaka')::date;
  if v_today >= 5 then
    raise exception 'আজ অনেকগুলো অভিযোগ জমা হয়েছে। কাল আবার চেষ্টা করুন।';
  end if;
  insert into complaints (madrasa_id, student_id, guardian_mobile,
                          subject, body)
  values (st.madrasa_id, st.id,
          right(normalize_mobile(st.guardian_mobile), 11),
          v_subject, v_body)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'status', 'new');
end $$;
grant execute on function guardian_complaint_submit(uuid, jsonb)
  to anon, authenticated;

-- ---------- অভিভাবক: নিজের সন্তানের অভিযোগ ও উত্তর ----------
create or replace function guardian_complaints(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  return coalesce((
    select jsonb_agg(x order by x.created_at desc)
      from (
        select c.id, c.subject, c.body, c.status, c.reply,
               c.created_at, c.replied_at
          from complaints c
         where c.student_id = st.id and c.madrasa_id = st.madrasa_id
         order by c.created_at desc
         limit 50) x), '[]'::jsonb);
end $$;
grant execute on function guardian_complaints(uuid, uuid)
  to anon, authenticated;

-- ---------- অ্যাডমিন: অভিযোগ তালিকা ----------
-- p_status: null = সব, 'new'/'seen'/'resolved' = ওই অবস্থার
create or replace function admin_complaint_list(
  p_token uuid, p_status text default null)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'complaints', array['muhtamim']);
  return jsonb_build_object(
    'new_count', (select count(*) from complaints
                   where madrasa_id = a.madrasa_id and status = 'new'),
    'complaints', coalesce((
      select jsonb_agg(x order by x.created_at desc)
        from (
          select c.id, c.student_id, c.subject, c.body, c.status,
                 c.reply, c.created_at, c.replied_at,
                 st.name as student_name, st.student_code,
                 st.roll_no, st.photo_data,
                 coalesce(cl.name,'') as class_name,
                 coalesce(st.guardian_name,'') as guardian_name,
                 st.guardian_mobile,
                 coalesce(u.display_name,'') as replied_by_name
            from complaints c
            join students st on st.id = c.student_id
            left join classes cl on cl.id = st.class_id
            left join admin_users u on u.id = c.replied_by
           where c.madrasa_id = a.madrasa_id
             and (p_status is null or p_status = ''
                  or c.status = p_status)
           order by c.created_at desc
           limit 200) x), '[]'::jsonb));
end $$;
grant execute on function admin_complaint_list(uuid, text)
  to anon, authenticated;

-- ---------- অ্যাডমিন: উত্তর + অবস্থা ----------
-- p_status: 'seen' বা 'resolved' (উত্তর দিলে অন্তত 'seen')
create or replace function admin_complaint_reply(
  p_token uuid, p_id uuid, p_reply text, p_status text)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_reply text; v_status text;
begin
  a := require_user_module(p_token, 'complaints', array['muhtamim']);
  v_reply := trim(coalesce(p_reply,''));
  v_status := lower(trim(coalesce(p_status,'')));
  if v_status not in ('new','seen','resolved') then
    raise exception 'অবস্থা ঠিক নয়।';
  end if;
  if length(v_reply) > 2000 then
    raise exception 'উত্তর অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;
  update complaints
     set reply = case when v_reply = '' then reply else v_reply end,
         status = v_status,
         replied_by = a.id,
         replied_at = now(),
         updated_at = now()
   where id = p_id and madrasa_id = a.madrasa_id;
  if not found then
    raise exception 'অভিযোগটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true, 'status', v_status);
end $$;
grant execute on function admin_complaint_reply(uuid, uuid, text, text)
  to anon, authenticated;

-- ---------- অ্যাডমিন: অভিযোগ মোছা (মুহতামিম/দায়িত্বপ্রাপ্ত) ----------
create or replace function admin_complaint_delete(p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_deleted int;
begin
  a := require_user_module(p_token, 'complaints', array['muhtamim']);
  delete from complaints
   where id = p_id and madrasa_id = a.madrasa_id;
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'অভিযোগটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_complaint_delete(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step38' as step,
  to_regclass('public.complaints') is not null as complaints_tbl,
  to_regprocedure('public.guardian_complaint_submit(uuid,jsonb)')
    is not null as submit_fn,
  to_regprocedure('public.guardian_complaints(uuid,uuid)')
    is not null as guardian_fn,
  to_regprocedure('public.admin_complaint_list(uuid,text)')
    is not null as list_fn,
  to_regprocedure('public.admin_complaint_reply(uuid,uuid,text,text)')
    is not null as reply_fn,
  to_regprocedure('public.admin_complaint_delete(uuid,uuid)')
    is not null as delete_fn,
  exists (select 1 from jsonb_array_elements(duty_catalog()) d
           where d->>'key' = 'complaints') as complaints_duty;

-- ============================================================
-- step39: হাজিরার ক্যালেন্ডার (২০২৬-১২-২৯, রাসেল ভাই)
-- অভিভাবক মাসের প্রতিদিনের হাজিরা ক্যালেন্ডারে দেখবেন:
-- উপস্থিত/অনুপস্থিত/ছুটি/হাজিরা হয়নি, মাসের শতকরা হার,
-- আর জামাতে উপস্থিতির হিসাবে সন্তানের অবস্থান।
-- অ্যাডমিন/শিক্ষক জামাতের দিনভিত্তিক মোট দেখবেন
-- (শিক্ষক শুধু নিজের জামাত; জামাত না বাছলে নিজের
-- জামাতগুলোর মোট, মুহতামিমের ক্ষেত্রে পুরো প্রতিষ্ঠান)।
-- পুরনো guardian_attendance আগের মতোই থাকে।
-- ============================================================

-- ---------- অভিভাবক: মাসের ক্যালেন্ডার ----------
create or replace function guardian_attendance_calendar(
  p_token uuid, p_student_id uuid, p_month text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  st students; v_from date; v_to date;
  v_present int; v_absent int; v_leave int; v_marked int;
  v_rank int; v_class_total int;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'attendance');
  begin
    v_from := (trim(coalesce(p_month,'')) || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;

  select count(*) filter (where status = 'present'),
         count(*) filter (where status = 'absent'),
         count(*) filter (where status = 'leave'),
         count(*)
    into v_present, v_absent, v_leave, v_marked
    from attendance
   where student_id = st.id and att_date >= v_from and att_date < v_to;

  -- জামাতে অবস্থান: ওই মাসে উপস্থিত দিনের হিসাবে (বেশি আগে)
  v_rank := null; v_class_total := 0;
  if st.class_id is not null then
    select count(*) into v_class_total
      from students s
     where s.madrasa_id = st.madrasa_id and s.is_active
       and s.class_id = st.class_id;
    select 1 + count(*) into v_rank
      from students s
     where s.madrasa_id = st.madrasa_id and s.is_active
       and s.class_id = st.class_id and s.id <> st.id
       and (select count(*) from attendance a
             where a.student_id = s.id and a.status = 'present'
               and a.att_date >= v_from and a.att_date < v_to)
           > v_present;
  end if;

  return jsonb_build_object(
    'month', to_char(v_from, 'YYYY-MM'),
    'present', v_present, 'absent', v_absent, 'leave', v_leave,
    'marked', v_marked,
    'percent', case when v_marked > 0
                    then round(v_present * 100.0 / v_marked)
                    else null end,
    'class_rank', v_rank,
    'class_total', v_class_total,
    'today', (now() at time zone 'Asia/Dhaka')::date,
    'days', coalesce((
      select jsonb_agg(jsonb_build_object(
               'date', d::date, 'status', a.status)
             order by d)
        from generate_series(v_from, v_to - 1, interval '1 day') d
        left join attendance a
          on a.student_id = st.id and a.att_date = d::date
    ), '[]'::jsonb));
end $$;
grant execute on function
  guardian_attendance_calendar(uuid, uuid, text)
  to anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: জামাতের দিনভিত্তিক মোট ----------
create or replace function admin_attendance_calendar(
  p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users; v_from date; v_to date; v_students int;
begin
  a := require_user_module(p_token, 'attendance',
         array['muhtamim','teacher','accountant']);
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  begin
    v_from := (trim(coalesce(p_month,'')) || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;

  select count(*) into v_students
    from students s
   where s.madrasa_id = a.madrasa_id and s.is_active
     and (p_class_id is null or s.class_id = p_class_id)
     and (a.role <> 'teacher' or p_class_id is not null or exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = s.class_id));

  return jsonb_build_object(
    'month', to_char(v_from, 'YYYY-MM'),
    'students', v_students,
    'today', (now() at time zone 'Asia/Dhaka')::date,
    'days', coalesce((
      select jsonb_agg(x order by x.date)
        from (
          select d::date as date,
                 count(at.id) filter (where at.status = 'present')
                   as present,
                 count(at.id) filter (where at.status = 'absent')
                   as absent,
                 count(at.id) filter (where at.status = 'leave')
                   as leave,
                 count(at.id) as marked
            from generate_series(v_from, v_to - 1,
                                 interval '1 day') d
            left join attendance at
              on at.att_date = d::date
             and at.madrasa_id = a.madrasa_id
             and exists (
               select 1 from students s
                where s.id = at.student_id and s.is_active
                  and (p_class_id is null
                       or s.class_id = p_class_id)
                  and (a.role <> 'teacher'
                       or p_class_id is not null
                       or exists (
                         select 1 from teacher_classes tc
                          where tc.admin_user_id = a.id
                            and tc.class_id = s.class_id)))
           group by d) x), '[]'::jsonb));
end $$;
grant execute on function
  admin_attendance_calendar(uuid, uuid, text)
  to anon, authenticated;

-- যাচাই
select 'step39' as step,
  to_regprocedure(
    'public.guardian_attendance_calendar(uuid,uuid,text)')
    is not null as guardian_fn,
  to_regprocedure(
    'public.admin_attendance_calendar(uuid,uuid,text)')
    is not null as admin_fn;

-- ============================================================
-- step40: QR হাজিরা (২০২৬-১২-২৯, রাসেল ভাই)
-- প্রত্যেক ছাত্রের গোপন QR কোড (students.qr_token)।
-- কার্ডে QR ছাপা থাকবে; শিক্ষক/মুহতামিম স্ক্যান করলেই
-- ওই দিনের হাজিরা উপস্থিত হয়ে যাবে (হাজিরা কলও আগের
-- নিয়মে যাবে, কারণ একই attendance সারি)।
-- শিক্ষক শুধু নিজের জামাতের ছাত্র স্ক্যান করতে পারবেন।
-- কোড ফাঁস হলে মুহতামিম নতুন কোড বানাতে পারবেন
-- (পুরনো কার্ড তখন আর চলবে না)।
-- QR-এর লেখা: PAQR:<qr_token>
-- ============================================================

alter table students
  add column if not exists qr_token uuid not null
  default gen_random_uuid();
create unique index if not exists students_qr_token_idx
  on students (qr_token);

-- ---------- অ্যাডমিন/শিক্ষক: QR স্ক্যানে হাজিরা ----------
-- p_code: 'PAQR:<uuid>' বা শুধু '<uuid>'
-- p_date: null হলে আজ (ঢাকার তারিখ); ভবিষ্যৎ চলবে না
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
grant execute on function admin_qr_attendance(uuid, text, date)
  to anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: ছাত্রের QR কোড (কার্ড ছাপার জন্য) ----------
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
    from classes where id = st.class_id;
  return jsonb_build_object(
    'student_id', st.id,
    'name', st.name,
    'student_code', st.student_code,
    'roll_no', coalesce(st.roll_no,''),
    'class_name', coalesce(v_class_name,''),
    'qr_text', 'PAQR:' || st.qr_token::text);
end $$;
grant execute on function admin_student_qr(uuid, uuid)
  to anon, authenticated;

-- ---------- মুহতামিম: QR কোড বদলে দিন (পুরনো কার্ড বন্ধ) ----------
create or replace function admin_qr_reset(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_token uuid;
begin
  a := require_user_module(p_token, 'attendance', array['muhtamim']);
  update students set qr_token = gen_random_uuid()
   where id = p_student_id and madrasa_id = a.madrasa_id
     and is_active
  returning qr_token into v_token;
  if v_token is null then
    raise exception 'ছাত্র পাওয়া যায়নি।';
  end if;
  return jsonb_build_object(
    'ok', true, 'qr_text', 'PAQR:' || v_token::text);
end $$;
grant execute on function admin_qr_reset(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step40' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'students'
             and column_name = 'qr_token') as qr_col,
  to_regprocedure('public.admin_qr_attendance(uuid,text,date)')
    is not null as scan_fn,
  to_regprocedure('public.admin_student_qr(uuid,uuid)')
    is not null as qr_fn,
  to_regprocedure('public.admin_qr_reset(uuid,uuid)')
    is not null as reset_fn;

-- ============================================================
-- step41: HM-এর ৪ প্রশ্নের উত্তরে (২০২৬-১২-২৯, লোকাল — ডিপ্লয় নয়)
--
-- ১) অভিভাবকের ডায়েরি-মন্তব্য: আগে কোনো RPC ছিল না (step37-তে
--    guardian_diary শুধু পড়ার)। এখানে নতুন diary_comments +
--    guardian_diary_comment_save / guardian_diary_comments /
--    guardian_diary_comment_delete / admin_diary_comments।
-- ২) ইভেন্ট ফি close/open তারিখ: আগে শুধু is_open (boolean) আর
--    due_date (শেষ তারিখ) ছিল, খোলা/বন্ধের সময় ছিল না। এখানে
--    opened_at / closed_at যোগ; due_date পেরোলেই বন্ধ হয় না,
--    is_open-ই আসল সুইচ (guardian_submit_event_bkash তাই দেখে)।
-- ৩) ডায়েরি duty key: 'diary' (step37/38 duty_catalog, বদল নেই)।
-- ৪) personal/everyone: আগে class_id/student_id null দেখে বুঝতে
--    হতো। এখন guardian_diary ও admin_diary_list-এ স্পষ্ট
--    audience ('personal'|'class'|'everyone'), is_personal,
--    is_everyone, class_id, student_id, comment_count আসবে।
--    পুরনো ফিল্ড সব আগের মতোই থাকবে (additive, ভাঙবে না)।
-- ============================================================

-- ---------- ১) ডায়েরি মন্তব্য (অভিভাবক) ----------
create table if not exists diary_comments (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  diary_entry_id uuid not null
    references diary_entries(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  guardian_mobile text not null default '',
  body text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists diary_comments_entry_idx
  on diary_comments (diary_entry_id, created_at);
create index if not exists diary_comments_student_idx
  on diary_comments (student_id, created_at desc);
alter table diary_comments enable row level security;
revoke all on diary_comments from public, anon, authenticated;

-- এই ছাত্রের অভিভাবক এই ডায়েরি দেখতে পান কিনা
-- (guardian_diary-র একই নিয়ম: নিজের ব্যক্তিগত, নিজের জামাত,
--  অথবা সবার জন্য; অন্য ছাত্রের ব্যক্তিগত নয়)
create or replace function diary_visible_to_student(
  d diary_entries, st students) returns boolean
language sql immutable as $$
  select d.madrasa_id = st.madrasa_id
     and (d.student_id = st.id
          or (d.student_id is null
              and (d.class_id is null or d.class_id = st.class_id)))
$$;
revoke execute on function diary_visible_to_student(diary_entries, students)
  from public, anon, authenticated;

-- অভিভাবক: মন্তব্য দেওয়া/বদলানো
-- p: {student_id, diary_entry_id, body, id?}
--    (diary_id/entry_id ও comment নামও চলবে)
create or replace function guardian_diary_comment_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; d diary_entries; v_body text; v_entry uuid;
  v_id uuid; v_today int; r diary_comments;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  v_entry := coalesce(nullif(p->>'diary_entry_id',''),
                      nullif(p->>'diary_id',''),
                      nullif(p->>'entry_id',''))::uuid;
  if v_entry is null then
    raise exception 'কোন ডায়েরিতে মন্তব্য, সেটা পাওয়া যায়নি।';
  end if;
  select * into d from diary_entries where id = v_entry;
  if d.id is null or not diary_visible_to_student(d, st) then
    raise exception 'ডায়েরিটা পাওয়া যায়নি।';
  end if;
  v_body := trim(coalesce(nullif(p->>'body',''), p->>'comment', ''));
  if v_body = '' then raise exception 'মন্তব্য লিখুন।'; end if;
  if length(v_body) > 2000 then
    raise exception 'মন্তব্য অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;

  if nullif(p->>'id','') is not null then
    update diary_comments
       set body = v_body, updated_at = now()
     where id = (p->>'id')::uuid
       and student_id = st.id and diary_entry_id = d.id
    returning * into r;
    if r.id is null then
      raise exception 'মন্তব্যটা পাওয়া যায়নি।';
    end if;
  else
    select count(*) into v_today from diary_comments
     where student_id = st.id
       and (created_at at time zone 'Asia/Dhaka')::date
           = (now() at time zone 'Asia/Dhaka')::date;
    if v_today >= 20 then
      raise exception 'আজ অনেকগুলো মন্তব্য হয়েছে। কাল আবার চেষ্টা করুন।';
    end if;
    insert into diary_comments (madrasa_id, diary_entry_id,
                                student_id, guardian_mobile, body)
    values (st.madrasa_id, d.id, st.id,
            right(normalize_mobile(st.guardian_mobile), 11), v_body)
    returning * into r;
  end if;
  return jsonb_build_object(
    'id', r.id, 'diary_entry_id', r.diary_entry_id,
    'student_id', r.student_id, 'body', r.body,
    'created_at', r.created_at, 'updated_at', r.updated_at);
end $$;
grant execute on function guardian_diary_comment_save(uuid, jsonb)
  to anon, authenticated;

-- অভিভাবক: নিজের সন্তানের মন্তব্য (এক ডায়েরির)
create or replace function guardian_diary_comments(
  p_token uuid, p_student_id uuid, p_diary_entry_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; d diary_entries;
begin
  st := guardian_student(p_token, p_student_id);
  select * into d from diary_entries where id = p_diary_entry_id;
  if d.id is null or not diary_visible_to_student(d, st) then
    raise exception 'ডায়েরিটা পাওয়া যায়নি।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'diary_entry_id', c.diary_entry_id,
             'student_id', c.student_id, 'body', c.body,
             'created_at', c.created_at, 'updated_at', c.updated_at)
           order by c.created_at)
      from diary_comments c
     where c.diary_entry_id = d.id and c.student_id = st.id),
    '[]'::jsonb);
end $$;
grant execute on function guardian_diary_comments(uuid, uuid, uuid)
  to anon, authenticated;

-- অভিভাবক: নিজের মন্তব্য মোছা
create or replace function guardian_diary_comment_delete(
  p_token uuid, p_student_id uuid, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st students; v_deleted int;
begin
  st := guardian_student(p_token, p_student_id);
  delete from diary_comments
   where id = p_id and student_id = st.id;
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'মন্তব্যটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function guardian_diary_comment_delete(uuid, uuid, uuid)
  to anon, authenticated;

-- অ্যাডমিন/শিক্ষক: এক ডায়েরির সব মন্তব্য
-- মুহতামিম সব; শিক্ষক নিজের জামাতের/নিজের দেওয়া ডায়েরির;
-- 'diary' দায়িত্ব থাকলে সব।
create or replace function admin_diary_comments(
  p_token uuid, p_diary_entry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; d diary_entries;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  select * into d from diary_entries
   where id = p_diary_entry_id and madrasa_id = a.madrasa_id;
  if d.id is null then raise exception 'ডায়েরিটা পাওয়া যায়নি।'; end if;
  if a.role = 'teacher' and not has_duty(a, 'diary')
     and d.created_by is distinct from a.id
     and not (d.class_id is not null
              and diary_teacher_class(a, d.class_id)) then
    raise exception 'এই ডায়েরি আপনার দায়িত্বে নেই।';
  end if;
  return jsonb_build_object(
    'entry', jsonb_build_object(
      'id', d.id, 'class_id', d.class_id,
      'student_id', d.student_id, 'diary_date', d.diary_date,
      'subject', d.subject,
      'audience', case when d.student_id is not null then 'personal'
                       when d.class_id is null then 'everyone'
                       else 'class' end),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'diary_entry_id', c.diary_entry_id,
               'student_id', c.student_id,
               'student_name', st.name,
               'class_name', coalesce(cl.name,''),
               'guardian_name', coalesce(st.guardian_name,''),
               'guardian_mobile', c.guardian_mobile,
               'body', c.body,
               'created_at', c.created_at,
               'updated_at', c.updated_at)
             order by c.created_at)
        from diary_comments c
        join students st on st.id = c.student_id
        left join classes cl on cl.id = st.class_id
       where c.diary_entry_id = d.id), '[]'::jsonb));
end $$;
grant execute on function admin_diary_comments(uuid, uuid)
  to anon, authenticated;

-- ---------- ৪) guardian_diary: স্পষ্ট audience + মন্তব্য সংখ্যা ----------
create or replace function guardian_diary(
  p_token uuid, p_student_id uuid, p_limit int default 30)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; v_limit int;
begin
  st := guardian_student(p_token, p_student_id);
  v_limit := least(greatest(coalesce(p_limit, 30), 1), 100);
  return coalesce((
    select jsonb_agg(x order by x.diary_date desc, x.created_at desc)
      from (
        select d.id, d.diary_date, d.subject, d.homework, d.note,
               d.created_at, d.class_id, d.student_id,
               coalesce(c.name,'') as class_name,
               coalesce(u.display_name,'') as teacher_name,
               (d.student_id = st.id) as is_personal,
               (d.student_id is null and d.class_id is null)
                 as is_everyone,
               case when d.student_id is not null then 'personal'
                    when d.class_id is null then 'everyone'
                    else 'class' end as audience,
               (select count(*) from diary_comments dc
                 where dc.diary_entry_id = d.id
                   and dc.student_id = st.id) as my_comment_count
          from diary_entries d
          left join classes c on c.id = d.class_id
          left join admin_users u on u.id = d.created_by
         where diary_visible_to_student(d, st)
         order by d.diary_date desc, d.created_at desc
         limit v_limit) x), '[]'::jsonb);
end $$;
grant execute on function guardian_diary(uuid, uuid, int)
  to anon, authenticated;

-- ---------- ৪) admin_diary_list: স্পষ্ট audience + মন্তব্য সংখ্যা ----------
create or replace function admin_diary_list(
  p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  return jsonb_build_object(
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'name', c.name,
               'section', coalesce(c.section,''))
             order by c.sort_order, c.created_at)
        from classes c
       where c.madrasa_id = a.madrasa_id
         and diary_teacher_class(a, c.id)), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', st.id, 'name', st.name,
               'roll_no', coalesce(st.roll_no,''),
               'class_id', st.class_id)
             order by c.sort_order, st.roll_no, st.name)
        from students st
        left join classes c on c.id = st.class_id
       where st.madrasa_id = a.madrasa_id and st.is_active
         and st.class_id is not null
         and diary_teacher_class(a, st.class_id)), '[]'::jsonb),
    'entries', coalesce((
      select jsonb_agg(x order by x.diary_date desc, x.created_at desc)
        from (
          select d.id, d.class_id, d.student_id, d.diary_date,
                 d.subject, d.homework, d.note, d.created_by,
                 d.created_at,
                 coalesce(c.name,'') as class_name,
                 coalesce(c.section,'') as class_section,
                 coalesce(st.name,'') as student_name,
                 coalesce(u.display_name,'') as teacher_name,
                 (d.created_by = a.id) as mine,
                 (d.student_id is not null) as is_personal,
                 (d.student_id is null and d.class_id is null)
                   as is_everyone,
                 case when d.student_id is not null then 'personal'
                      when d.class_id is null then 'everyone'
                      else 'class' end as audience,
                 (select count(*) from diary_comments dc
                   where dc.diary_entry_id = d.id) as comment_count
            from diary_entries d
            left join classes c on c.id = d.class_id
            left join students st on st.id = d.student_id
            left join admin_users u on u.id = d.created_by
           where d.madrasa_id = a.madrasa_id
             and (p_class_id is null
                  or d.class_id = p_class_id or d.class_id is null)
             and (a.role <> 'teacher' or has_duty(a, 'diary')
                  or d.class_id is null
                  or d.created_by = a.id
                  or (d.class_id is not null
                      and diary_teacher_class(a, d.class_id)))
           order by d.diary_date desc, d.created_at desc
           limit 100) x), '[]'::jsonb));
end $$;
grant execute on function admin_diary_list(uuid, uuid)
  to anon, authenticated;

-- ---------- ২) ইভেন্ট ফি: opened_at / closed_at ----------
alter table event_fees
  add column if not exists opened_at timestamptz,
  add column if not exists closed_at timestamptz;
-- পুরনো খোলা ইভেন্ট: খোলার সময় = তৈরির সময়।
-- পুরনো বন্ধ ইভেন্টের বন্ধের সময় জানা নেই — closed_at null থাকবে।
update event_fees set opened_at = created_at
 where opened_at is null and is_open;

create or replace function admin_event_fee_list(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  return jsonb_build_object(
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'name', name, 'section', coalesce(section,''))
             order by sort_order, name)
        from classes where madrasa_id = a.madrasa_id), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'title', e.title, 'amount', e.amount,
               'due_date', e.due_date, 'class_id', e.class_id,
               'class_name', coalesce(c.name,''),
               'note', e.note, 'is_open', e.is_open,
               'opened_at', e.opened_at, 'closed_at', e.closed_at,
               'created_at', e.created_at,
               'total', coalesce(x.total,0),
               'paid', coalesce(x.paid,0),
               'pending', coalesce(x.pending,0),
               'due', coalesce(x.due,0),
               'collected', coalesce(x.collected,0))
             order by e.created_at desc)
        from event_fees e
        left join classes c on c.id = e.class_id
        left join (
          select event_fee_id, count(*) as total,
                 count(*) filter (where status = 'paid') as paid,
                 count(*) filter (where status = 'pending') as pending,
                 count(*) filter (where status = 'due') as due,
                 coalesce(sum(amount) filter (where status = 'paid'),0)
                   as collected
            from event_fee_claims group by event_fee_id) x
          on x.event_fee_id = e.id
       where e.madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;
grant execute on function admin_event_fee_list(uuid)
  to anon, authenticated;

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
    return jsonb_build_object(
      'id', e.id, 'claims', 0, 'is_open', e.is_open,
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

create or replace function guardian_event_fees(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'claim_id', cl.id, 'event_id', e.id, 'title', e.title,
             'amount', cl.amount, 'due_date', e.due_date,
             'note', e.note, 'is_open', e.is_open,
             'opened_at', e.opened_at, 'closed_at', e.closed_at,
             'status', cl.status, 'receipt_no', cl.receipt_no,
             'paid_on', cl.paid_on, 'method', cl.method)
           order by e.created_at desc)
      from event_fee_claims cl
      join event_fees e on e.id = cl.event_fee_id
     where cl.student_id = st.id), '[]'::jsonb);
end $$;
grant execute on function guardian_event_fees(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step41' as step,
  to_regclass('public.diary_comments') is not null as comments_tbl,
  to_regprocedure('public.guardian_diary_comment_save(uuid,jsonb)')
    is not null as comment_save_fn,
  to_regprocedure('public.guardian_diary_comments(uuid,uuid,uuid)')
    is not null as comment_list_fn,
  to_regprocedure('public.guardian_diary_comment_delete(uuid,uuid,uuid)')
    is not null as comment_delete_fn,
  to_regprocedure('public.admin_diary_comments(uuid,uuid)')
    is not null as admin_comments_fn,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'event_fees'
             and column_name = 'opened_at') as opened_at_col,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'event_fees'
             and column_name = 'closed_at') as closed_at_col,
  exists (select 1 from jsonb_array_elements(duty_catalog()) d
           where d->>'key' = 'diary') as diary_duty;

-- ============================================================
-- step42: হাজিরা কলের নতুন দুই ভয়েস — সব প্রতিষ্ঠানের জন্য একই
-- Rasel-এর নির্দেশ 2026-12-29: প্রতিষ্ঠানের নাম বলা হবে না।
-- মাত্র দুইটা ভয়েস, সব স্কুল/মাদ্রাসার জন্য একই ফাইল:
-- উপস্থিত: "আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে
--   নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য
--   দোয়া করুন।"
-- অনুপস্থিত/ছুটি: "আসসালামু আলাইকুম। আপনার সন্তান আজ
--   প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ
--   বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।"
-- ("মুহতামিম" বলা হয়নি, যাতে স্কুলেও একই ভয়েস চলে।)
-- ফাইল shared/v2/present.wav ও shared/v2/absent.wav —
-- একবার বানালেই সব প্রতিষ্ঠান ওই দুই ফাইলই বাজাবে।
-- লেখা বদলালে ভবিষ্যতে v3 করে নতুন path দিতে হবে,
-- নইলে পুরনো ফাইলই থেকে যাবে।
-- ============================================================

-- কলের কথা: নাম/ধরন/লিঙ্গ আর দেখা হয় না, সবার একই লেখা।
-- ছুটি (leave) হলেও অনুপস্থিতর লেখা (step35-এর নিয়মই আছে)।
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select case when p_status = 'present' then
    'আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য দোয়া করুন।'
  else
    'আসসালামু আলাইকুম। আপনার সন্তান আজ প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।'
  end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- প্রতিষ্ঠানের সেটিং + দুই variant-এর সারি নিশ্চিত করা।
-- storage_path এখন সবার একই shared ফাইল। লেখা বা path
-- বদলালে variant আবার pending হয়; /api/hajira-voice
-- shared ফাইল আগে থেকে থাকলে নতুন করে না বানিয়ে
-- ready করে দেয়, না থাকলে বানিয়ে ওই path-এ রাখে।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare m madrasas; s text; v_text text;
begin
  select * into m from madrasas where id = p_madrasa_id;
  if m.id is null then return; end if;
  insert into hajira_call_settings (madrasa_id) values (m.id)
  on conflict (madrasa_id) do nothing;
  delete from hajira_voice_files
   where madrasa_id = m.id and variant not in ('present', 'absent');
  foreach s in array array['present', 'absent'] loop
    v_text := hajira_call_text('', '', '', s);
    insert into hajira_voice_files
      (madrasa_id, variant, text_content, storage_path)
    values (m.id, s, v_text, 'shared/v2/' || s || '.wav')
    on conflict (madrasa_id, variant) do update
      set text_content = excluded.text_content,
          storage_path = excluded.storage_path,
          status = case
            when hajira_voice_files.text_content
                   <> excluded.text_content
              or hajira_voice_files.storage_path
                   <> excluded.storage_path
            then 'pending'
            else hajira_voice_files.status end,
          updated_at = now()
      where hajira_voice_files.text_content
              <> excluded.text_content
         or hajira_voice_files.storage_path
              <> excluded.storage_path;
  end loop;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- সব প্রতিষ্ঠানের সারি নতুন লেখা/shared path-এ নিয়ে আসা।
-- পুরনো প্রতিষ্ঠানপ্রতি ফাইল আর বাজবে না; নতুন shared
-- ফাইল তৈরি না হওয়া পর্যন্ত status pending থাকবে,
-- অ্যাপ/অ্যাডমিন পেজ endpoint-এ ping দিলেই তৈরি হবে।
do $$
declare r record;
begin
  for r in select id from madrasas loop
    perform hajira_voice_ensure(r.id);
  end loop;
end $$;

-- যাচাই
select 'step42' as step,
  hajira_call_text('নমুনা মাদ্রাসা', 'madrasa', 'male', 'present')
    = 'আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য দোয়া করুন।'
    as present_text,
  hajira_call_text('নমুনা স্কুল', 'school', 'female', 'absent')
    = 'আসসালামু আলাইকুম। আপনার সন্তান আজ প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।'
    as absent_text,
  hajira_call_text('নমুনা স্কুল', 'school', 'female', 'leave')
    = hajira_call_text('', '', '', 'absent')
    as leave_is_absent_text,
  hajira_call_text('নমুনা মাদ্রাসা', 'madrasa', '', 'present')
    not like '%নমুনা%'
    and hajira_call_text('নমুনা স্কুল', 'school', '', 'absent')
    not like '%নমুনা%'
    as no_institution_name,
  not exists (select 1 from hajira_voice_files
               where storage_path not in
                 ('shared/v2/present.wav',
                  'shared/v2/absent.wav'))
    as shared_paths;

-- ============================================================
-- step43: shared হাজিরা ভয়েসের status সারানো
-- step42-তে সব প্রতিষ্ঠান shared/v2/*.wav-এ গেল, কিন্তু
-- endpoint শুধু ডাক দেওয়া প্রতিষ্ঠানের সারি ready করত।
-- ফাইল তৈরি হয়ে গেলেও (2026-12-29 10:45 Dhaka-তে দুটোই
-- তৈরি, যাচাই করা) বাকি প্রতিষ্ঠানের সারি pending থেকে
-- যাওয়ায় অ্যাপ "ভয়েস ফাইল পাওয়া যায়নি" দেখাচ্ছিল।
-- এই step: storage-এ ফাইল সত্যিই থাকলেই ওই path-এর সব
-- pending/failed সারি ready। ফাইল না থাকলে কিছু বদলায় না।
-- endpoint-ও ঠিক করা হয়েছে (markPathReady) যাতে ভবিষ্যতে
-- এক path ready হলে সব প্রতিষ্ঠান একসঙ্গে ready হয়।
-- ============================================================

update hajira_voice_files f
   set status = 'ready', error = '',
       generated_at = coalesce(f.generated_at, now()),
       updated_at = now()
 where f.status in ('pending', 'failed')
   and exists (select 1 from storage.objects o
                where o.bucket_id = 'hajira-voice'
                  and o.name = f.storage_path);

-- যাচাই: ফাইল থাকা path-এ pending/failed আর নেই;
-- shared দুই ফাইল storage-এ আছে কিনা আলাদা করে দেখা।
select 'step43' as step,
  exists (select 1 from storage.objects
           where bucket_id = 'hajira-voice'
             and name = 'shared/v2/present.wav')
    as present_file,
  exists (select 1 from storage.objects
           where bucket_id = 'hajira-voice'
             and name = 'shared/v2/absent.wav')
    as absent_file,
  not exists (select 1 from hajira_voice_files f
               where f.status in ('pending', 'failed')
                 and exists (select 1 from storage.objects o
                              where o.bucket_id = 'hajira-voice'
                                and o.name = f.storage_path))
    as no_stale_pending;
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
-- ============================================================
-- step45: ফি-র হিসাব ঠিক — ইভেন্ট ফি সাধারণ বকেয়া কমাবে না
--
-- পাওয়া ভুল (2026-12-29 অডিট): ইভেন্ট ফি আদায় হলে টাকাটা
-- fee_payments-এও ঢুকত, আর student_fee_paid সব পরিশোধ
-- যোগ করত। কিন্তু ছাত্রের মোট নির্ধারিত (student_fee_total)
-- ইভেন্টের টাকা ধরে না। ফলে ইভেন্টে ৮৫ টাকা দিলে সাধারণ
-- বকেয়া ১৫০০ থেকে ১৪১৫ দেখাত — ছাড়/রাউন্ডিং নয়, এই
-- মেশানো হিসাবই কারণ। বিকাশে ইভেন্ট ফি মঞ্জুর হলেও একই।
--
-- আরও দুই জায়গায় একই ধরনের মেশানো ছিল:
--  * admin_fee_summary-র balance = মোট নির্ধারিত (সক্রিয়
--    ছাত্র) − সব পরিশোধ (নিষ্ক্রিয় ছাত্র + ইভেন্টসহ)।
--    একজনের বেশি দেওয়া টাকা আরেকজনের বকেয়া ঢেকে দিত।
--  * month_remaining = মাসের মাসিক ফি − এই মাসের সব
--    আদায় (ভর্তি/খাত/ইভেন্টসহ)। এখন ছাত্রপ্রতি হিসাব,
--    ইভেন্ট বাদ, একজনের বেশি দেওয়া আরেকজনেরটা কমাবে না।
--    (খাতের নাম মুক্ত লেখা, তাই ভর্তি/খাতের টাকা এই মাসে
--    দিলে তা মাসিকের বাকি থেকে এখনো কমবে — আলাদা খাত
--    চিহ্ন না থাকায় এর বেশি আলাদা করা যায় না।)
--
-- ঠিক:
--  * fee_payments.event_claim_id — ইভেন্টের পরিশোধ চিহ্নিত।
--    পুরনো রেকর্ড রসিদ নম্বর মিলিয়ে পেছন থেকে চিহ্নিত হয়।
--  * student_fee_paid শুধু সাধারণ ফি ধরে (ইভেন্ট বাদ)।
--    তাই ছাত্রের/অভিভাবকের বকেয়া, বকেয়া তালিকা, রসিদের
--    বকেয়া — সব জায়গায় একই ঠিক হিসাব।
--  * ইভেন্ট আদায় (ক্যাশ/বিকাশ দুই রাস্তা) চিহ্নসহ ঢোকে।
--  * ইভেন্টের পরিশোধ মুছলে দাবি আবার 'বাকি' হয়ে যায়
--    (আগে টাকা মুছলেও দাবি 'পরিশোধ' থেকে যেত)।
--  * বেশি দিলে balance ০-র নিচে নামে না, বাড়তি টাকা
--    নতুন 'advance' ঘরে দেখা যায় (আগের ঘর বদলায়নি)।
--  * পরিশোধের তালিকায় নতুন 'is_event' ঘর — ওয়েব/অ্যাপ
--    চাইলে ইভেন্টের রসিদ আলাদা করে দেখাতে পারবে।
-- আয়-ব্যয়ের হিসাবে ইভেন্টের টাকা আয় হিসেবেই থাকে
-- (fee_payments-এ আছে বলেই) — সেখানে বদল নেই।
-- idempotent: আবার চালালেও ক্ষতি নেই।
-- ============================================================

-- ইভেন্টের পরিশোধ চিহ্নিত করার ঘর
alter table fee_payments
  add column if not exists event_claim_id uuid
    references event_fee_claims(id) on delete set null;
create index if not exists fee_payments_event_claim_idx
  on fee_payments (event_claim_id)
  where event_claim_id is not null;

-- পুরনো ইভেন্ট পরিশোধ পেছন থেকে চিহ্নিত (রসিদ নম্বর একই)
update fee_payments fp
   set event_claim_id = cl.id
  from event_fee_claims cl
 where fp.event_claim_id is null
   and cl.receipt_no <> ''
   and cl.receipt_no = fp.receipt_no
   and cl.student_id = fp.student_id
   and cl.madrasa_id = fp.madrasa_id;

-- ছাত্রের সাধারণ ফি পরিশোধ (ইভেন্ট বাদ)
create or replace function student_fee_paid(p_student_id uuid)
returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from fee_payments
   where student_id = p_student_id and event_claim_id is null
$$;
revoke execute on function student_fee_paid(uuid)
  from public, anon, authenticated;

-- ফি সারসংক্ষেপ: ছাত্রপ্রতি বকেয়া, ইভেন্ট আলাদা
create or replace function admin_fee_summary(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_month date := date_trunc('month',
                          (now() at time zone 'Asia/Dhaka')::date)::date;
        v_students int; v_due numeric; v_paid numeric;
        v_balance numeric; v_advance numeric;
        v_today_paid numeric; v_month_paid numeric;
        v_month_fee numeric; v_month_remaining numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select count(*),
         coalesce(sum(student_fee_total(st)), 0),
         coalesce(sum(student_fee_paid(st.id)), 0),
         coalesce(sum(greatest(student_fee_total(st)
                               - student_fee_paid(st.id), 0)), 0),
         coalesce(sum(greatest(student_fee_paid(st.id)
                               - student_fee_total(st), 0)), 0),
         coalesce(sum(st.monthly_fee), 0),
         coalesce(sum(greatest(st.monthly_fee - coalesce((
           select sum(fp.amount) from fee_payments fp
            where fp.student_id = st.id
              and fp.event_claim_id is null
              and fp.paid_on >= v_month
              and fp.paid_on < v_month + interval '1 month'), 0), 0)), 0)
    into v_students, v_due, v_paid, v_balance, v_advance,
         v_month_fee, v_month_remaining
    from students st
   where st.madrasa_id = a.madrasa_id and st.is_active;
  -- আজ/এই মাসের আদায়: সব টাকা (ইভেন্টসহ) — এটা আয়ের হিসাব
  select coalesce(sum(amount) filter (where paid_on = v_today), 0),
         coalesce(sum(amount) filter (where paid_on >= v_month
                                        and paid_on < v_month + interval '1 month'), 0)
    into v_today_paid, v_month_paid
    from fee_payments where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'total_students', v_students,
    'total_due', v_due, 'total_paid', v_paid,
    'balance', v_balance, 'advance', v_advance,
    'today_collected', v_today_paid,
    'month_collected', v_month_paid,
    'month_expected', v_month_fee,
    'month_remaining', v_month_remaining);
end $$;
grant execute on function admin_fee_summary(uuid)
  to anon, authenticated;

-- ছাত্রের ফি হিসাব: বাড়তি টাকা (advance) + ইভেন্ট চিহ্ন
create or replace function admin_student_fees(p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users; st students; v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
        union all
        select 3, title, amount from class_fees
         where madrasa_id = a.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'advance', greatest(v_paid - v_total, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount,
        'paid_on', fp.paid_on, 'method', fp.method,
        'receipt_no', fp.receipt_no,
        'is_event', fp.event_claim_id is not null)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;
grant execute on function admin_student_fees(uuid, uuid)
  to anon, authenticated;

-- অভিভাবকের ফি হিসাব: একই ঠিক হিসাব
create or replace function guardian_fees(p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; v_total numeric; v_paid numeric;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
        union all
        select 3, title, amount from class_fees
         where madrasa_id = st.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'advance', greatest(v_paid - v_total, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no,
        'is_event', fp.event_claim_id is not null)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;
grant execute on function guardian_fees(uuid, uuid)
  to anon, authenticated;

-- ইভেন্ট ফি আদায়: পরিশোধে ইভেন্টের চিহ্ন থাকবে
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
            current_date, v_method, v_receipt, a.id, cl.id);
    update event_fee_claims
       set status = 'paid', receipt_no = v_receipt,
           paid_on = current_date, method = v_method, decided_by = a.id
     where id = cl.id;
    return jsonb_build_object('status','paid','receipt_no',v_receipt,
                              'method', v_method);
  elsif p_action = 'waived' then
    update event_fee_claims set status = 'waived', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','waived');
  elsif p_action = 'due' then
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','due');
  end if;
  raise exception 'কাজটা বোঝা যায়নি।';
end $$;
grant execute on function admin_event_fee_collect(uuid, uuid, text, text)
  to anon, authenticated;

-- বিকাশ মঞ্জুর: ইভেন্টের জমা হলে পরিশোধেও ইভেন্টের চিহ্ন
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
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount, paid_on,
                              method, receipt_no, received_by, event_claim_id)
    values (a.madrasa_id, b.student_id,
            coalesce(nullif(b.fee_title,''), 'বিকাশ ফি'), b.amount,
            current_date, 'bkash', v_receipt, a.id, b.event_claim_id);
    update bkash_submissions set status = 'approved', decided_by = a.id,
           decided_at = now(), receipt_no = v_receipt,
           decision_note = coalesce(p_note,''), screenshot_data = null
     where id = b.id;
    if b.event_claim_id is not null then
      update event_fee_claims
         set status = 'paid', receipt_no = v_receipt,
             paid_on = current_date, method = 'bkash', decided_by = a.id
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
grant execute on function admin_decide_bkash(uuid, uuid, boolean, text)
  to anon, authenticated;

-- পরিশোধ মোছা: ইভেন্টের হলে দাবি আবার বাকি হবে
create or replace function admin_delete_fee_payment(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare a admin_users; fp fee_payments;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim']);
  select * into fp from fee_payments
   where id = p_id and madrasa_id = a.madrasa_id for update;
  if fp.id is null then return; end if;
  delete from fee_payments where id = fp.id;
  if fp.event_claim_id is not null then
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = fp.event_claim_id and status = 'paid';
  end if;
end $$;
grant execute on function admin_delete_fee_payment(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step45' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'fee_payments'
             and column_name = 'event_claim_id') as event_claim_col,
  to_regprocedure('public.student_fee_paid(uuid)') is not null
    as paid_fn,
  to_regprocedure('public.admin_fee_summary(uuid)') is not null
    as summary_fn,
  to_regprocedure('public.admin_event_fee_collect(uuid,uuid,text,text)')
    is not null as collect_fn,
  to_regprocedure('public.admin_decide_bkash(uuid,uuid,boolean,text)')
    is not null as bkash_fn,
  to_regprocedure('public.admin_delete_fee_payment(uuid,uuid)')
    is not null as delete_fn,
  not exists (select 1 from fee_payments fp
               join event_fee_claims cl
                 on cl.receipt_no <> '' and cl.receipt_no = fp.receipt_no
                and cl.student_id = fp.student_id
              where fp.event_claim_id is null) as old_event_marked;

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
-- step48: company-settings school-system থেকে madrasa-system-এ আনা
-- শুধু টেবিল তৈরি হয়; আসল row কোড প্রথম load-এ পুরোনো জায়গা থেকে
-- কপি করবে। school-system এখানে মোছা/বদলানো হয় না।
create table if not exists public.company_settings (
  id text primary key check (id = 'company-settings'),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.company_settings enable row level security;
revoke all on table public.company_settings from anon, authenticated;
grant select, insert, update, delete
  on table public.company_settings to service_role;

-- যাচাই: সব true হতে হবে
select 'step48' as step,
  to_regclass('public.company_settings') is not null as table_exists,
  (select relrowsecurity from pg_class
    where oid = 'public.company_settings'::regclass) as rls_on,
  has_table_privilege('service_role',
    'public.company_settings', 'select') as service_select,
  has_table_privilege('service_role',
    'public.company_settings', 'insert') as service_insert,
  has_table_privilege('service_role',
    'public.company_settings', 'update') as service_update,
  not has_table_privilege('anon',
    'public.company_settings', 'select') as anon_blocked,
  not has_table_privilege('authenticated',
    'public.company_settings', 'select') as authenticated_blocked;

-- ===== step49 =====
-- step49: lead anon insert বন্ধ; শুধু service_role
alter table public.pathangon_leads enable row level security;
drop policy if exists "website can insert lead" on public.pathangon_leads;
revoke all on table public.pathangon_leads from anon, authenticated;
grant select, insert, update, delete on table public.pathangon_leads to service_role;
select 'step49' as step,
 not has_table_privilege('anon','public.pathangon_leads','insert') as anon_insert_blocked,
 not has_table_privilege('authenticated','public.pathangon_leads','insert') as authenticated_insert_blocked,
 has_table_privilege('service_role','public.pathangon_leads','insert') as service_insert,
 (select relrowsecurity from pg_class where oid='public.pathangon_leads'::regclass) as rls_on;
