-- ============================================================
-- step38: অভিযোগ বাক্স (২০২৬-১২-২৯, রাসেল ভাই: "add koro")
-- অভিভাবক নিজের সন্তানের বিষয়ে অভিযোগ/মতামত জমা দেবেন;
-- মুহতামিম (বা 'complaints' দায়িত্ব পাওয়া ব্যক্তি) দেখবেন,
-- উত্তর দেবেন, অবস্থা বদলাবেন। অভিভাবক শুধু নিজের
-- সন্তানের অভিযোগ ও উত্তর দেখবেন, অন্যেরটা নয়।
-- মূল অংশ (সবসময় চালু, আলাদা মডিউল টগল নেই — ডায়েরির মতো)।
-- ============================================================

create table if not exists complaints (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  guardian_mobile text not null default '',
  subject text not null default '',
  body text not null,
  status text not null default 'new'
    check (status in ('new','seen','resolved')),
  reply text not null default '',
  replied_by uuid references admin_users(id) on delete set null,
  replied_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists complaints_madrasa_status_idx
  on complaints (madrasa_id, status, created_at desc);
create index if not exists complaints_student_idx
  on complaints (student_id, created_at desc);
alter table complaints enable row level security;
revoke all on complaints from public, anon, authenticated;

-- ---------- 'complaints' দায়িত্ব ----------
alter table user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary','complaints'));

create or replace function duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','complaints','name','অভিযোগ বাক্স'),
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

-- ---------- অভিভাবক: অভিযোগ জমা ----------
-- p: {student_id, subject, body}
create or replace function guardian_complaint_submit(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  st students; v_subject text; v_body text; v_id uuid; v_today int;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  v_subject := trim(coalesce(p->>'subject',''));
  v_body := trim(coalesce(p->>'body',''));
  if v_body = '' then
    raise exception 'অভিযোগের কথা লিখুন।';
  end if;
  if length(v_subject) > 200 or length(v_body) > 2000 then
    raise exception 'লেখা অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;
  select count(*) into v_today from complaints
   where student_id = st.id
     and (created_at at time zone 'Asia/Dhaka')::date
         = (now() at time zone 'Asia/Dhaka')::date;
  if v_today >= 5 then
    raise exception 'আজ অনেকগুলো অভিযোগ জমা হয়েছে। কাল আবার চেষ্টা করুন।';
  end if;
  insert into complaints (madrasa_id, student_id, guardian_mobile,
                          subject, body)
  values (st.madrasa_id, st.id,
          right(normalize_mobile(st.guardian_mobile), 11),
          v_subject, v_body)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'status', 'new');
end $$;
grant execute on function guardian_complaint_submit(uuid, jsonb)
  to anon, authenticated;

-- ---------- অভিভাবক: নিজের সন্তানের অভিযোগ ও উত্তর ----------
create or replace function guardian_complaints(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  return coalesce((
    select jsonb_agg(x order by x.created_at desc)
      from (
        select c.id, c.subject, c.body, c.status, c.reply,
               c.created_at, c.replied_at
          from complaints c
         where c.student_id = st.id and c.madrasa_id = st.madrasa_id
         order by c.created_at desc
         limit 50) x), '[]'::jsonb);
end $$;
grant execute on function guardian_complaints(uuid, uuid)
  to anon, authenticated;

-- ---------- অ্যাডমিন: অভিযোগ তালিকা ----------
-- p_status: null = সব, 'new'/'seen'/'resolved' = ওই অবস্থার
create or replace function admin_complaint_list(
  p_token uuid, p_status text default null)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'complaints', array['muhtamim']);
  return jsonb_build_object(
    'new_count', (select count(*) from complaints
                   where madrasa_id = a.madrasa_id and status = 'new'),
    'complaints', coalesce((
      select jsonb_agg(x order by x.created_at desc)
        from (
          select c.id, c.student_id, c.subject, c.body, c.status,
                 c.reply, c.created_at, c.replied_at,
                 st.name as student_name, st.student_code,
                 st.roll_no, st.photo_data,
                 coalesce(cl.name,'') as class_name,
                 coalesce(st.guardian_name,'') as guardian_name,
                 st.guardian_mobile,
                 coalesce(u.display_name,'') as replied_by_name
            from complaints c
            join students st on st.id = c.student_id
            left join classes cl on cl.id = st.class_id
            left join admin_users u on u.id = c.replied_by
           where c.madrasa_id = a.madrasa_id
             and (p_status is null or p_status = ''
                  or c.status = p_status)
           order by c.created_at desc
           limit 200) x), '[]'::jsonb));
end $$;
grant execute on function admin_complaint_list(uuid, text)
  to anon, authenticated;

-- ---------- অ্যাডমিন: উত্তর + অবস্থা ----------
-- p_status: 'seen' বা 'resolved' (উত্তর দিলে অন্তত 'seen')
create or replace function admin_complaint_reply(
  p_token uuid, p_id uuid, p_reply text, p_status text)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_reply text; v_status text;
begin
  a := require_user_module(p_token, 'complaints', array['muhtamim']);
  v_reply := trim(coalesce(p_reply,''));
  v_status := lower(trim(coalesce(p_status,'')));
  if v_status not in ('new','seen','resolved') then
    raise exception 'অবস্থা ঠিক নয়।';
  end if;
  if length(v_reply) > 2000 then
    raise exception 'উত্তর অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;
  update complaints
     set reply = case when v_reply = '' then reply else v_reply end,
         status = v_status,
         replied_by = a.id,
         replied_at = now(),
         updated_at = now()
   where id = p_id and madrasa_id = a.madrasa_id;
  if not found then
    raise exception 'অভিযোগটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true, 'status', v_status);
end $$;
grant execute on function admin_complaint_reply(uuid, uuid, text, text)
  to anon, authenticated;

-- ---------- অ্যাডমিন: অভিযোগ মোছা (মুহতামিম/দায়িত্বপ্রাপ্ত) ----------
create or replace function admin_complaint_delete(p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; v_deleted int;
begin
  a := require_user_module(p_token, 'complaints', array['muhtamim']);
  delete from complaints
   where id = p_id and madrasa_id = a.madrasa_id;
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'অভিযোগটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_complaint_delete(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step38' as step,
  to_regclass('public.complaints') is not null as complaints_tbl,
  to_regprocedure('public.guardian_complaint_submit(uuid,jsonb)')
    is not null as submit_fn,
  to_regprocedure('public.guardian_complaints(uuid,uuid)')
    is not null as guardian_fn,
  to_regprocedure('public.admin_complaint_list(uuid,text)')
    is not null as list_fn,
  to_regprocedure('public.admin_complaint_reply(uuid,uuid,text,text)')
    is not null as reply_fn,
  to_regprocedure('public.admin_complaint_delete(uuid,uuid)')
    is not null as delete_fn,
  exists (select 1 from jsonb_array_elements(duty_catalog()) d
           where d->>'key' = 'complaints') as complaints_duty;
