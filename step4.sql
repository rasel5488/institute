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
