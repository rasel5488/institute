-- ============================================================
-- step37: ডায়েরি / হোমওয়ার্ক (Creative EduKit তুলনার পরের ধাপ,
-- রাসেল ভাইয়ের নির্দেশ ২০২৬-১২-২৮ রাত: "tar porer ta koro")
--
-- শিক্ষক নিজের জামাতের জন্য প্রতিদিনের ডায়েরি দেবেন:
--   তারিখ, জামাত, বিষয়, বাড়ির কাজ, নোট।
-- চাইলে নির্দিষ্ট এক ছাত্রের জন্যও (student_id) — তখন শুধু
-- ওই ছাত্রের অভিভাবকই দেখবেন।
-- জামাত না বাছলে (class_id null) সবার জন্য — শুধু মুহতামিম
-- (বা 'diary' দায়িত্ব পাওয়া ব্যক্তি) দিতে পারবেন।
-- অভিভাবক নিজের সন্তানের জামাতের + সবার + সন্তানের নিজের
-- ডায়েরি দেখবেন; অন্য ছাত্রের ব্যক্তিগত ডায়েরি দেখবেন না।
--
-- ডায়েরি মূল অংশ (ছাত্র অংশের মতোই সবসময় চালু, আলাদা
-- মডিউল টগল নেই)। মুহতামিম 'দায়িত্ব দিন' থেকে হিসাবরক্ষক/
-- শিক্ষককে 'diary' দায়িত্ব দিতে পারবেন।
-- ============================================================

create table if not exists diary_entries (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  class_id uuid references classes(id) on delete cascade,
  student_id uuid references students(id) on delete cascade,
  diary_date date not null
    default ((now() at time zone 'Asia/Dhaka')::date),
  subject text not null default '',
  homework text not null default '',
  note text not null default '',
  created_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists diary_entries_madrasa_date_idx
  on diary_entries (madrasa_id, diary_date desc, created_at desc);
create index if not exists diary_entries_class_date_idx
  on diary_entries (class_id, diary_date desc);
create index if not exists diary_entries_student_date_idx
  on diary_entries (student_id, diary_date desc);
alter table diary_entries enable row level security;
revoke all on diary_entries from public, anon, authenticated;

-- ---------- 'diary' দায়িত্ব ----------
alter table user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary'));

create or replace function duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','fees','name','ফি ও রসিদ'),
    jsonb_build_object('key','donors','name','দাতা ও যাকাত'),
    jsonb_build_object('key','accounts','name','আয়-ব্যয়'),
    jsonb_build_object('key','bkash','name','বিকাশ পেমেন্ট'),
    jsonb_build_object('key','exams','name','পরীক্ষা ও ফলাফল'),
    jsonb_build_object('key','routine','name','রুটিন'),
    jsonb_build_object('key','leave','name','ছুটির আবেদন'),
    jsonb_build_object('key','library','name','লাইব্রেরি'),
    jsonb_build_object('key','gallery','name','ছবি গ্যালারি'),
    jsonb_build_object('key','files','name','ফাইল / পিডিএফ'),
    jsonb_build_object('key','notices','name','নোটিশ'))
$$;
revoke execute on function duty_catalog() from public, anon, authenticated;

-- শিক্ষক এই জামাতের ডায়েরি দিতে/দেখতে পারবেন কিনা
create or replace function diary_teacher_class(
  a admin_users, p_class_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select a.role <> 'teacher' or has_duty(a, 'diary') or exists (
    select 1 from teacher_classes tc
     where tc.admin_user_id = a.id and tc.class_id = p_class_id
       and tc.madrasa_id = a.madrasa_id)
$$;
revoke execute on function diary_teacher_class(admin_users, uuid)
  from public, anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: ডায়েরি তালিকা + বাছাইয়ের তালিকা ----------
-- p_class_id দিলে শুধু ওই জামাতের (+ সবার জন্য) ডায়েরি।
-- শিক্ষক শুধু নিজের জামাতের ডায়েরি ও নিজের দেওয়া ডায়েরি দেখবেন।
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
                 d.subject, d.homework, d.note, d.created_by,
                 d.created_at,
                 coalesce(c.name,'') as class_name,
                 coalesce(c.section,'') as class_section,
                 coalesce(st.name,'') as student_name,
                 coalesce(u.display_name,'') as teacher_name,
                 (d.created_by = a.id) as mine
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

-- ---------- অ্যাডমিন/শিক্ষক: ডায়েরি সেভ (নতুন/সম্পাদনা) ----------
-- p: {id?, class_id?, student_id?, diary_date?, subject,
--     homework, note}
-- student_id থাকলে ওই ছাত্রের ব্যক্তিগত ডায়েরি (জামাত ছাত্রেরটাই)।
-- শিক্ষক শুধু নিজের জামাতে; সবার জন্য (class_id null) শুধু
-- মুহতামিম বা 'diary' দায়িত্ব পাওয়া ব্যক্তি।
create or replace function admin_diary_save(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  a admin_users; v_id uuid; v_class uuid; v_student uuid;
  v_date date; v_subject text; v_homework text; v_note text;
  v_old diary_entries; st students;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  v_subject := trim(coalesce(p->>'subject',''));
  v_homework := trim(coalesce(p->>'homework',''));
  v_note := trim(coalesce(p->>'note',''));
  if v_homework = '' and v_note = '' then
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
           homework = v_homework, note = v_note, updated_at = now()
     where id = v_old.id
    returning id into v_id;
  else
    insert into diary_entries (madrasa_id, class_id, student_id,
                               diary_date, subject, homework, note,
                               created_by)
    values (a.madrasa_id, v_class, v_student, v_date,
            v_subject, v_homework, v_note, a.id)
    returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;
grant execute on function admin_diary_save(uuid, jsonb)
  to anon, authenticated;

-- ---------- অ্যাডমিন/শিক্ষক: ডায়েরি মোছা (নিজের বা মুহতামিম) ----------
create or replace function admin_diary_delete(p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_deleted int;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  delete from diary_entries
   where id = p_id and madrasa_id = a.madrasa_id
     and (a.role = 'muhtamim' or created_by = a.id);
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'ডায়েরিটা পাওয়া যায়নি বা মোছার অনুমতি নেই।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_diary_delete(uuid, uuid)
  to anon, authenticated;

-- ---------- অভিভাবক: সন্তানের ডায়েরি ----------
-- নিজের জামাতের + সবার জন্য + সন্তানের ব্যক্তিগত ডায়েরি।
-- অন্য ছাত্রের ব্যক্তিগত ডায়েরি আসবে না।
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
               d.created_at,
               coalesce(c.name,'') as class_name,
               coalesce(u.display_name,'') as teacher_name,
               (d.student_id = st.id) as is_personal
          from diary_entries d
          left join classes c on c.id = d.class_id
          left join admin_users u on u.id = d.created_by
         where d.madrasa_id = st.madrasa_id
           and (d.student_id = st.id
                or (d.student_id is null
                    and (d.class_id is null
                         or d.class_id = st.class_id)))
         order by d.diary_date desc, d.created_at desc
         limit v_limit) x), '[]'::jsonb);
end $$;
grant execute on function guardian_diary(uuid, uuid, int)
  to anon, authenticated;

-- যাচাই
select 'step37' as step,
  to_regclass('public.diary_entries') is not null as diary_tbl,
  to_regprocedure('public.admin_diary_list(uuid,uuid)') is not null
    as list_fn,
  to_regprocedure('public.admin_diary_save(uuid,jsonb)') is not null
    as save_fn,
  to_regprocedure('public.admin_diary_delete(uuid,uuid)') is not null
    as delete_fn,
  to_regprocedure('public.guardian_diary(uuid,uuid,int)') is not null
    as guardian_fn,
  exists (select 1 from jsonb_array_elements(duty_catalog()) d
           where d->>'key' = 'diary') as diary_duty;
