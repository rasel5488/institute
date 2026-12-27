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
