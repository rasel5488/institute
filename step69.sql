-- step69: পরীক্ষা ও ফলাফল আলাদা point।
-- পরীক্ষা = পরীক্ষা তৈরি/বিষয়/রুটিন (বিষয়ভিত্তিক তারিখ+সময়),
-- ফলাফল = নম্বর/প্রকাশ/মেধাক্রম/মার্কশিট। পুরনো RPC/route অক্ষত।

alter table exam_subjects add column if not exists exam_date date;
alter table exam_subjects add column if not exists start_time time;
alter table exam_subjects add column if not exists end_time time;

-- বিষয় সংরক্ষণ: রুটিনের তারিখ/সময়সহ। পুরনো app এই key না
-- পাঠালে আগের মান থাকবে (মুছবে না)।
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
  if (p ? 'start_time') and (p ? 'end_time')
     and nullif(p->>'start_time','') is not null
     and nullif(p->>'end_time','') is not null
     and (p->>'end_time')::time <= (p->>'start_time')::time then
    raise exception 'শেষের সময় শুরুর সময়ের পরে দিন।';
  end if;
  if exists (select 1 from exam_subjects
              where exam_id = e.id and lower(subject) = lower(trim(p->>'subject'))
                and id is distinct from nullif(p->>'id','')::uuid) then
    raise exception 'এই বিষয় আগেই আছে।';
  end if;
  if nullif(p->>'id','') is null then
    insert into exam_subjects (madrasa_id, exam_id, class_id, subject, full_marks,
                               sort_order, exam_date, start_time, end_time)
    values (a.madrasa_id, e.id, e.class_id, trim(p->>'subject'), v_full,
            coalesce((select max(sort_order)+1 from exam_subjects where exam_id = e.id), 0),
            nullif(p->>'exam_date','')::date,
            nullif(p->>'start_time','')::time,
            nullif(p->>'end_time','')::time)
    returning id into v_id;
  else
    if exists (select 1 from marks
                where exam_subject_id = (p->>'id')::uuid and obtained > v_full) then
      raise exception 'কোনো ছাত্রের নম্বর নতুন পূর্ণমানের চেয়ে বেশি আছে। আগে নম্বর ঠিক করুন।';
    end if;
    update exam_subjects set
      subject = trim(p->>'subject'), full_marks = v_full,
      exam_date = case when p ? 'exam_date'
                       then nullif(p->>'exam_date','')::date else exam_date end,
      start_time = case when p ? 'start_time'
                        then nullif(p->>'start_time','')::time else start_time end,
      end_time = case when p ? 'end_time'
                      then nullif(p->>'end_time','')::time else end_time end
     where id = (p->>'id')::uuid and exam_id = e.id and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'বিষয় পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- পরীক্ষার বিস্তারিত: বিষয়ে রুটিনের তারিখ/সময়ও আসবে
-- (step30-এর can_enter নিয়ম অক্ষত)।
create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams; v jsonb;
begin
  a := require_user_module(p_token, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  perform require_teacher_class(a, e.class_id);
  v := jsonb_build_object('exam', exam_json(e)
         || jsonb_build_object('is_published', coalesce(e.is_published, true)))
       || exam_result_rows(e);
  return jsonb_set(v, '{subjects}', coalesce((
    select jsonb_agg(s || jsonb_build_object(
             'can_enter',
               teacher_can_enter_subject(a, e.class_id, s->>'subject'),
             'exam_date', es.exam_date,
             'start_time', es.start_time,
             'end_time', es.end_time)
             order by ord)
      from jsonb_array_elements(coalesce(v->'subjects','[]'::jsonb))
             with ordinality as t(s, ord)
      left join exam_subjects es on es.id = (s->>'id')::uuid
  ), '[]'::jsonb));
end $$;

-- অভিভাবক: পরীক্ষার রুটিন (নিজের সন্তানের জামাতের পরীক্ষা,
-- প্রকাশের অপেক্ষা নয় — রুটিন আগেই জানা দরকার)।
create or replace function guardian_exam_routine(p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare st students; v_out jsonb := '[]'::jsonb; e exams;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'exams');
  if st.class_id is null then return v_out; end if;
  for e in select * from exams
            where madrasa_id = st.madrasa_id and class_id = st.class_id
            order by exam_date desc nulls last, created_at desc
            limit 20 loop
    v_out := v_out || jsonb_build_object(
      'exam', exam_json(e),
      'subjects', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', es.id, 'subject', es.subject, 'full_marks', es.full_marks,
          'exam_date', es.exam_date, 'start_time', es.start_time,
          'end_time', es.end_time)
          order by es.exam_date nulls last, es.start_time nulls last,
                   es.sort_order, es.subject)
        from exam_subjects es where es.exam_id = e.id), '[]'::jsonb));
  end loop;
  return v_out;
end $$;

revoke execute on function public.guardian_exam_routine(uuid, uuid) from public;
grant execute on function public.guardian_exam_routine(uuid, uuid)
  to anon, authenticated;
grant execute on function public.admin_save_exam_subject(uuid, jsonb)
  to anon, authenticated;
grant execute on function public.admin_exam_results(uuid, uuid)
  to anon, authenticated;

notify pgrst, 'reload schema';

select 'step69_exam_results_split' as step,
  exists (select 1 from information_schema.columns
           where table_name = 'exam_subjects' and column_name = 'exam_date')
    as routine_date_ok,
  exists (select 1 from information_schema.columns
           where table_name = 'exam_subjects' and column_name = 'start_time')
    as routine_time_ok,
  to_regprocedure('public.guardian_exam_routine(uuid,uuid)') is not null
    as guardian_routine_ok,
  pg_get_functiondef('public.admin_save_exam_subject(uuid,jsonb)'::regprocedure)
    like '%start_time%' as save_subject_routine_ok,
  pg_get_functiondef('public.admin_exam_results(uuid,uuid)'::regprocedure)
    like '%can_enter%' as can_enter_kept,
  to_regprocedure('public.guardian_results(uuid,uuid)') is not null
    as old_guardian_results_kept;
