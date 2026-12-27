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
