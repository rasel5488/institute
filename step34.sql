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
