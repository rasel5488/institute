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
