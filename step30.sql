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
