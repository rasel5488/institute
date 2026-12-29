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
