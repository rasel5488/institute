-- ============================================================
-- step75: ডায়েরি frame (শিক্ষক + অভিভাবক) — HM-এর app sample
-- অনুযায়ী website-এও এক পেজে রঙিন frame: বিষয় সারি সারি,
-- আগামী দিনের পড়া ঘরের ভিতরে, শিক্ষকের স্বাক্ষর, অভিভাবকের
-- মন্তব্য, আর বন্ধ/খোলার তারিখ।
-- রাসেল ভাইয়ের অনুমোদন ২০২৬-১২-৩১ রাত।
--
-- Backend-এ শুধু দুটি নতুন ঘর: holiday_closed / holiday_open।
-- admin_diary_save এখন p-তে holiday_closed / holiday_open
-- নেয় (না পাঠালে আগের মান থাকে — app-এর পুরনো save ভাঙবে না)।
-- admin_diary_list ও guardian_diary দুটোতেই ঘর দুটি ফেরত যায়।
-- বাকি নিয়ম (কে দিতে/দেখতে পারবে) আগের মতোই।
-- ============================================================

alter table diary_entries
  add column if not exists holiday_closed date,
  add column if not exists holiday_open date;

create or replace function admin_diary_save(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  a admin_users; v_id uuid; v_class uuid; v_student uuid;
  v_date date; v_subject text; v_homework text; v_note text;
  v_closed date; v_open date;
  v_old diary_entries; st students;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  v_subject := trim(coalesce(p->>'subject',''));
  v_homework := trim(coalesce(p->>'homework',''));
  v_note := trim(coalesce(p->>'note',''));
  v_closed := nullif(p->>'holiday_closed','')::date;
  v_open := nullif(p->>'holiday_open','')::date;
  if v_closed is not null and v_open is not null
     and v_open < v_closed then
    raise exception 'খোলার তারিখ বন্ধের তারিখের আগে হতে পারে না।';
  end if;
  if v_homework = '' and v_note = ''
     and v_closed is null and v_open is null then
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
           homework = v_homework, note = v_note,
           holiday_closed = case when p ? 'holiday_closed'
             then v_closed else holiday_closed end,
           holiday_open = case when p ? 'holiday_open'
             then v_open else holiday_open end,
           updated_at = now()
     where id = v_old.id
    returning id into v_id;
  else
    insert into diary_entries (madrasa_id, class_id, student_id,
                               diary_date, subject, homework, note,
                               holiday_closed, holiday_open, created_by)
    values (a.madrasa_id, v_class, v_student, v_date,
            v_subject, v_homework, v_note, v_closed, v_open, a.id)
    returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;
grant execute on function admin_diary_save(uuid, jsonb)
  to anon, authenticated;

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
               d.holiday_closed, d.holiday_open,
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
                 d.subject, d.homework, d.note, d.holiday_closed,
                 d.holiday_open, d.created_by,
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

-- যাচাই
select 'step75' as step,
  exists (select 1 from information_schema.columns
           where table_name = 'diary_entries'
             and column_name = 'holiday_closed') as closed_col,
  exists (select 1 from information_schema.columns
           where table_name = 'diary_entries'
             and column_name = 'holiday_open') as open_col,
  pg_get_functiondef('public.admin_diary_save(uuid,jsonb)'
    ::regprocedure) like '%holiday_closed%' as save_holiday,
  pg_get_functiondef('public.admin_diary_list(uuid,uuid)'
    ::regprocedure) like '%holiday_open%' as list_holiday,
  pg_get_functiondef('public.guardian_diary(uuid,uuid,int)'
    ::regprocedure) like '%holiday_closed%' as guardian_holiday;
