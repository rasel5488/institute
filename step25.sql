-- ============================================================
-- ধাপ ২৫: নোটিশ আলাদা দল বেছে পাঠানো (রাসেলের নির্দেশ
-- ২০২৬-১২-২৮ সকাল)
--
-- নোটিশ দেওয়ার সময় বেছে নেওয়া যাবে কারা পাবে:
--   public    = সবার জন্য (ওয়েবসাইটসহ)
--   teachers  = সব শিক্ষক
--   teacher   = নির্দিষ্ট শিক্ষক (audience_teacher_id)
--   guardians = সব অভিভাবক (শিক্ষকরা দেখবেন না, ওয়েবসাইটেও নয়)
--   class     = নির্দিষ্ট ক্লাস/জামাতের অভিভাবক (audience_class_id)
--   student   = নির্দিষ্ট ছাত্রের অভিভাবক (audience_student_id)
--
-- যার জন্য নয় সে দেখতে পাবে না — সার্ভারেই আটকানো:
--   * ওয়েবসাইটে শুধু public (is_public শুধু তখনই true থাকে,
--     তাই পাবলিক পেজের পুরনো হিসাব বদলাতে হয়নি)
--   * অভিভাবক প্যানেলে public/guardians + নিজের সন্তানের
--     ক্লাসের + নিজের সন্তানের নোটিশ
--   * শিক্ষক প্যানেলে public/teachers + নিজের নামে পাঠানো +
--     নিজে যেগুলো দিয়েছেন (created_by) সেগুলো
--   * মুহতামিম সব দেখবেন; হিসাবরক্ষক শুধু public
-- পুরনো নোটিশ আগের মতোই: is_public true -> public,
-- false -> guardians।
--
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js ও css/app.css।
-- ============================================================

alter table notices add column if not exists audience text;
alter table notices add column if not exists
  audience_teacher_id uuid references teachers(id) on delete set null;
alter table notices add column if not exists
  audience_class_id uuid references classes(id) on delete set null;
alter table notices add column if not exists
  audience_student_id uuid references students(id) on delete set null;
alter table notices add column if not exists
  created_by uuid references admin_users(id) on delete set null;

-- পুরনো নোটিশ: আগের আচরণই থাকবে
update notices
   set audience = case when is_public then 'public' else 'guardians' end
 where audience is null;

alter table notices alter column audience set default 'public';
alter table notices alter column audience set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'notices_audience_check'
       and conrelid = 'notices'::regclass
  ) then
    alter table notices add constraint notices_audience_check
      check (audience in
        ('public','teachers','teacher','guardians','class','student'));
  end if;
end $$;

create index if not exists notices_madrasa_audience_idx
  on notices (madrasa_id, audience, notice_date desc, created_at desc);

-- ---------- নোটিশের তালিকা: ভূমিকা অনুযায়ী ছাঁকা ----------
create or replace function admin_list_notices(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', n.id, 'title', n.title, 'body', n.body,
      'notice_date', n.notice_date,
      'is_public', n.is_public, 'created_at', n.created_at,
      'audience', n.audience,
      'audience_teacher_id', n.audience_teacher_id,
      'audience_class_id', n.audience_class_id,
      'audience_student_id', n.audience_student_id,
      'teacher_name', t.name,
      'class_name', case when c.id is null then null
        else c.name || case when coalesce(c.section,'') <> ''
          then ' (' || c.section || ')' else '' end end,
      'student_name', st.name)
      order by n.notice_date desc, n.created_at desc)
    from notices n
    left join teachers t on t.id = n.audience_teacher_id
    left join classes c on c.id = n.audience_class_id
    left join students st on st.id = n.audience_student_id
    where n.madrasa_id = a.madrasa_id
      and (
        a.role = 'muhtamim'
        or n.created_by = a.id
        or n.audience = 'public'
        or (a.role = 'teacher' and (
              n.audience = 'teachers'
              or (n.audience = 'teacher' and exists (
                    select 1 from teachers tt
                     where tt.id = n.audience_teacher_id
                       and tt.admin_user_id = a.id))
            ))
      )
  ), '[]'::jsonb);
end $$;
grant execute on function admin_list_notices(uuid) to anon, authenticated;

-- ---------- নোটিশের লক্ষ্য বাছাইয়ের তালিকা ----------
-- শুধু দরকার হলে ডাকা হবে (নির্দিষ্ট শিক্ষক/ক্লাস/ছাত্র বাছলে)।
-- শিক্ষক হলে ক্লাস/ছাত্র শুধু নিজের দায়িত্বের ক্লাসের।
create or replace function admin_notice_targets(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  return jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name, 'designation', t.designation,
        'has_login', t.admin_user_id is not null)
        order by t.sort_order, t.created_at)
      from teachers t
      where t.madrasa_id = a.madrasa_id and t.is_active
    ), '[]'::jsonb),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'section', c.section)
        order by c.sort_order, c.created_at)
      from classes c
      where c.madrasa_id = a.madrasa_id
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id and tc.class_id = c.id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'roll_no', st.roll_no,
        'class_id', st.class_id,
        'class_name', case when c.id is null then ''
          else c.name || case when coalesce(c.section,'') <> ''
            then ' (' || c.section || ')' else '' end end)
        order by c.sort_order, c.created_at, st.roll_no, st.name)
      from students st
      left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id
                 and tc.class_id = st.class_id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb));
end $$;
grant execute on function admin_notice_targets(uuid) to anon, authenticated;

-- ---------- নোটিশ সেভ: দল বেছে ----------
create or replace function admin_save_notice(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users; v_id uuid; v_audience text;
  v_teacher uuid; v_class uuid; v_student uuid;
  v_old notices;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  if coalesce(trim(p->>'title'),'') = '' then
    raise exception 'নোটিশের শিরোনাম দিন।';
  end if;

  -- audience না এলে পুরনো is_public হিসাব (আগের ফর্মের সঙ্গে মিল)
  v_audience := nullif(trim(coalesce(p->>'audience','')), '');
  if v_audience is null then
    v_audience := case when coalesce((p->>'is_public')::boolean, true)
      then 'public' else 'guardians' end;
  end if;
  if v_audience not in
      ('public','teachers','teacher','guardians','class','student') then
    raise exception 'নোটিশ কারা পাবে ঠিক করে বেছে দিন।';
  end if;

  v_teacher := case when v_audience = 'teacher'
    then nullif(p->>'audience_teacher_id','')::uuid end;
  v_class := case when v_audience = 'class'
    then nullif(p->>'audience_class_id','')::uuid end;
  v_student := case when v_audience = 'student'
    then nullif(p->>'audience_student_id','')::uuid end;

  if v_audience = 'teacher' then
    if v_teacher is null or not exists (
      select 1 from teachers
       where id = v_teacher and madrasa_id = a.madrasa_id) then
      raise exception 'কোন শিক্ষক পাবেন বেছে দিন।';
    end if;
  elsif v_audience = 'class' then
    if v_class is null or not exists (
      select 1 from classes
       where id = v_class and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ক্লাস/জামাতের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' then
      perform require_teacher_class(a, v_class);
    end if;
  elsif v_audience = 'student' then
    if v_student is null or not exists (
      select 1 from students
       where id = v_student and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ছাত্রের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' then
      perform require_teacher_class(a,
        (select class_id from students where id = v_student));
    end if;
  end if;

  if nullif(p->>'id','') is null then
    insert into notices (madrasa_id, title, body, notice_date,
                         is_public, audience, audience_teacher_id,
                         audience_class_id, audience_student_id,
                         created_by)
    values (a.madrasa_id, trim(p->>'title'), coalesce(p->>'body',''),
            coalesce(nullif(p->>'notice_date','')::date, current_date),
            v_audience = 'public', v_audience,
            v_teacher, v_class, v_student, a.id)
    returning id into v_id;
  else
    select * into v_old from notices
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id;
    if v_old.id is null then raise exception 'নোটিশ পাওয়া যায়নি।'; end if;
    -- শিক্ষক শুধু নিজের দেওয়া বা নিজের দেখার নোটিশ বদলাতে পারবেন
    if a.role = 'teacher' and not (
         v_old.created_by = a.id
         or v_old.audience in ('public','teachers')
         or (v_old.audience = 'teacher' and exists (
               select 1 from teachers tt
                where tt.id = v_old.audience_teacher_id
                  and tt.admin_user_id = a.id))) then
      raise exception 'নোটিশ পাওয়া যায়নি।';
    end if;
    update notices
       set title = trim(p->>'title'),
           body = coalesce(p->>'body',''),
           notice_date = coalesce(nullif(p->>'notice_date','')::date,
                                  notice_date),
           is_public = v_audience = 'public',
           audience = v_audience,
           audience_teacher_id = v_teacher,
           audience_class_id = v_class,
           audience_student_id = v_student
     where id = v_old.id
    returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id, 'audience', v_audience);
end $$;
grant execute on function admin_save_notice(uuid, jsonb)
  to anon, authenticated;

-- ---------- নোটিশ মোছা: শিক্ষকও পারবেন, তবে নিজের দেখারটাই ----------
create or replace function admin_delete_notice(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_old notices;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  select * into v_old from notices
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_old.id is null then return; end if;
  if a.role = 'teacher' and not (
       v_old.created_by = a.id
       or v_old.audience in ('public','teachers')
       or (v_old.audience = 'teacher' and exists (
             select 1 from teachers tt
              where tt.id = v_old.audience_teacher_id
                and tt.admin_user_id = a.id))) then
    raise exception 'নোটিশ পাওয়া যায়নি।';
  end if;
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;
grant execute on function admin_delete_notice(uuid, uuid)
  to anon, authenticated;

-- ---------- অভিভাবকের নোটিশ: শুধু তার জন্য যেগুলো ----------
create or replace function guardian_notices(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare s sessions;
begin
  s := require_guardian(p_token);
  perform require_module(s.madrasa_id, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'title', title, 'body', body, 'notice_date', notice_date)
      order by notice_date desc, created_at desc)
    from (select n.* from notices n
           where n.madrasa_id = s.madrasa_id
             and (
               n.audience in ('public','guardians')
               or (n.audience = 'class' and exists (
                     select 1 from students st
                      where st.madrasa_id = s.madrasa_id
                        and st.is_active
                        and st.class_id = n.audience_class_id
                        and right(normalize_mobile(st.guardian_mobile), 11)
                            = s.guardian_mobile))
               or (n.audience = 'student' and exists (
                     select 1 from students st
                      where st.id = n.audience_student_id
                        and st.madrasa_id = s.madrasa_id
                        and st.is_active
                        and right(normalize_mobile(st.guardian_mobile), 11)
                            = s.guardian_mobile))
             )
          order by n.notice_date desc, n.created_at desc limit 30) n
  ), '[]'::jsonb);
end $$;
grant execute on function guardian_notices(uuid) to anon, authenticated;

-- যাচাই
select 'step25' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'notices'
             and column_name = 'audience') as notice_audience,
  to_regprocedure('public.admin_notice_targets(uuid)') is not null
    as notice_targets,
  to_regprocedure('public.guardian_notices(uuid)') is not null
    as guardian_notices,
  to_regprocedure('public.admin_save_notice(uuid,jsonb)') is not null
    as save_notice;
