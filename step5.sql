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
