-- ============================================================
-- step41: HM-এর ৪ প্রশ্নের উত্তরে (২০২৬-১২-২৯, লোকাল — ডিপ্লয় নয়)
--
-- ১) অভিভাবকের ডায়েরি-মন্তব্য: আগে কোনো RPC ছিল না (step37-তে
--    guardian_diary শুধু পড়ার)। এখানে নতুন diary_comments +
--    guardian_diary_comment_save / guardian_diary_comments /
--    guardian_diary_comment_delete / admin_diary_comments।
-- ২) ইভেন্ট ফি close/open তারিখ: আগে শুধু is_open (boolean) আর
--    due_date (শেষ তারিখ) ছিল, খোলা/বন্ধের সময় ছিল না। এখানে
--    opened_at / closed_at যোগ; due_date পেরোলেই বন্ধ হয় না,
--    is_open-ই আসল সুইচ (guardian_submit_event_bkash তাই দেখে)।
-- ৩) ডায়েরি duty key: 'diary' (step37/38 duty_catalog, বদল নেই)।
-- ৪) personal/everyone: আগে class_id/student_id null দেখে বুঝতে
--    হতো। এখন guardian_diary ও admin_diary_list-এ স্পষ্ট
--    audience ('personal'|'class'|'everyone'), is_personal,
--    is_everyone, class_id, student_id, comment_count আসবে।
--    পুরনো ফিল্ড সব আগের মতোই থাকবে (additive, ভাঙবে না)।
-- ============================================================

-- ---------- ১) ডায়েরি মন্তব্য (অভিভাবক) ----------
create table if not exists diary_comments (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  diary_entry_id uuid not null
    references diary_entries(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  guardian_mobile text not null default '',
  body text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists diary_comments_entry_idx
  on diary_comments (diary_entry_id, created_at);
create index if not exists diary_comments_student_idx
  on diary_comments (student_id, created_at desc);
alter table diary_comments enable row level security;
revoke all on diary_comments from public, anon, authenticated;

-- এই ছাত্রের অভিভাবক এই ডায়েরি দেখতে পান কিনা
-- (guardian_diary-র একই নিয়ম: নিজের ব্যক্তিগত, নিজের জামাত,
--  অথবা সবার জন্য; অন্য ছাত্রের ব্যক্তিগত নয়)
create or replace function diary_visible_to_student(
  d diary_entries, st students) returns boolean
language sql immutable as $$
  select d.madrasa_id = st.madrasa_id
     and (d.student_id = st.id
          or (d.student_id is null
              and (d.class_id is null or d.class_id = st.class_id)))
$$;
revoke execute on function diary_visible_to_student(diary_entries, students)
  from public, anon, authenticated;

-- অভিভাবক: মন্তব্য দেওয়া/বদলানো
-- p: {student_id, diary_entry_id, body, id?}
--    (diary_id/entry_id ও comment নামও চলবে)
create or replace function guardian_diary_comment_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; d diary_entries; v_body text; v_entry uuid;
  v_id uuid; v_today int; r diary_comments;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  v_entry := coalesce(nullif(p->>'diary_entry_id',''),
                      nullif(p->>'diary_id',''),
                      nullif(p->>'entry_id',''))::uuid;
  if v_entry is null then
    raise exception 'কোন ডায়েরিতে মন্তব্য, সেটা পাওয়া যায়নি।';
  end if;
  select * into d from diary_entries where id = v_entry;
  if d.id is null or not diary_visible_to_student(d, st) then
    raise exception 'ডায়েরিটা পাওয়া যায়নি।';
  end if;
  v_body := trim(coalesce(nullif(p->>'body',''), p->>'comment', ''));
  if v_body = '' then raise exception 'মন্তব্য লিখুন।'; end if;
  if length(v_body) > 2000 then
    raise exception 'মন্তব্য অনেক বড় হয়ে গেছে। ছোট করে লিখুন।';
  end if;

  if nullif(p->>'id','') is not null then
    update diary_comments
       set body = v_body, updated_at = now()
     where id = (p->>'id')::uuid
       and student_id = st.id and diary_entry_id = d.id
    returning * into r;
    if r.id is null then
      raise exception 'মন্তব্যটা পাওয়া যায়নি।';
    end if;
  else
    select count(*) into v_today from diary_comments
     where student_id = st.id
       and (created_at at time zone 'Asia/Dhaka')::date
           = (now() at time zone 'Asia/Dhaka')::date;
    if v_today >= 20 then
      raise exception 'আজ অনেকগুলো মন্তব্য হয়েছে। কাল আবার চেষ্টা করুন।';
    end if;
    insert into diary_comments (madrasa_id, diary_entry_id,
                                student_id, guardian_mobile, body)
    values (st.madrasa_id, d.id, st.id,
            right(normalize_mobile(st.guardian_mobile), 11), v_body)
    returning * into r;
  end if;
  return jsonb_build_object(
    'id', r.id, 'diary_entry_id', r.diary_entry_id,
    'student_id', r.student_id, 'body', r.body,
    'created_at', r.created_at, 'updated_at', r.updated_at);
end $$;
grant execute on function guardian_diary_comment_save(uuid, jsonb)
  to anon, authenticated;

-- অভিভাবক: নিজের সন্তানের মন্তব্য (এক ডায়েরির)
create or replace function guardian_diary_comments(
  p_token uuid, p_student_id uuid, p_diary_entry_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; d diary_entries;
begin
  st := guardian_student(p_token, p_student_id);
  select * into d from diary_entries where id = p_diary_entry_id;
  if d.id is null or not diary_visible_to_student(d, st) then
    raise exception 'ডায়েরিটা পাওয়া যায়নি।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id, 'diary_entry_id', c.diary_entry_id,
             'student_id', c.student_id, 'body', c.body,
             'created_at', c.created_at, 'updated_at', c.updated_at)
           order by c.created_at)
      from diary_comments c
     where c.diary_entry_id = d.id and c.student_id = st.id),
    '[]'::jsonb);
end $$;
grant execute on function guardian_diary_comments(uuid, uuid, uuid)
  to anon, authenticated;

-- অভিভাবক: নিজের মন্তব্য মোছা
create or replace function guardian_diary_comment_delete(
  p_token uuid, p_student_id uuid, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st students; v_deleted int;
begin
  st := guardian_student(p_token, p_student_id);
  delete from diary_comments
   where id = p_id and student_id = st.id;
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'মন্তব্যটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function guardian_diary_comment_delete(uuid, uuid, uuid)
  to anon, authenticated;

-- অ্যাডমিন/শিক্ষক: এক ডায়েরির সব মন্তব্য
-- মুহতামিম সব; শিক্ষক নিজের জামাতের/নিজের দেওয়া ডায়েরির;
-- 'diary' দায়িত্ব থাকলে সব।
create or replace function admin_diary_comments(
  p_token uuid, p_diary_entry_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; d diary_entries;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  select * into d from diary_entries
   where id = p_diary_entry_id and madrasa_id = a.madrasa_id;
  if d.id is null then raise exception 'ডায়েরিটা পাওয়া যায়নি।'; end if;
  if a.role = 'teacher' and not has_duty(a, 'diary')
     and d.created_by is distinct from a.id
     and not (d.class_id is not null
              and diary_teacher_class(a, d.class_id)) then
    raise exception 'এই ডায়েরি আপনার দায়িত্বে নেই।';
  end if;
  return jsonb_build_object(
    'entry', jsonb_build_object(
      'id', d.id, 'class_id', d.class_id,
      'student_id', d.student_id, 'diary_date', d.diary_date,
      'subject', d.subject,
      'audience', case when d.student_id is not null then 'personal'
                       when d.class_id is null then 'everyone'
                       else 'class' end),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'diary_entry_id', c.diary_entry_id,
               'student_id', c.student_id,
               'student_name', st.name,
               'class_name', coalesce(cl.name,''),
               'guardian_name', coalesce(st.guardian_name,''),
               'guardian_mobile', c.guardian_mobile,
               'body', c.body,
               'created_at', c.created_at,
               'updated_at', c.updated_at)
             order by c.created_at)
        from diary_comments c
        join students st on st.id = c.student_id
        left join classes cl on cl.id = st.class_id
       where c.diary_entry_id = d.id), '[]'::jsonb));
end $$;
grant execute on function admin_diary_comments(uuid, uuid)
  to anon, authenticated;

-- ---------- ৪) guardian_diary: স্পষ্ট audience + মন্তব্য সংখ্যা ----------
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

-- ---------- ৪) admin_diary_list: স্পষ্ট audience + মন্তব্য সংখ্যা ----------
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

-- ---------- ২) ইভেন্ট ফি: opened_at / closed_at ----------
alter table event_fees
  add column if not exists opened_at timestamptz,
  add column if not exists closed_at timestamptz;
-- পুরনো খোলা ইভেন্ট: খোলার সময় = তৈরির সময়।
-- পুরনো বন্ধ ইভেন্টের বন্ধের সময় জানা নেই — closed_at null থাকবে।
update event_fees set opened_at = created_at
 where opened_at is null and is_open;

create or replace function admin_event_fee_list(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  return jsonb_build_object(
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'name', name, 'section', coalesce(section,''))
             order by sort_order, name)
        from classes where madrasa_id = a.madrasa_id), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'title', e.title, 'amount', e.amount,
               'due_date', e.due_date, 'class_id', e.class_id,
               'class_name', coalesce(c.name,''),
               'note', e.note, 'is_open', e.is_open,
               'opened_at', e.opened_at, 'closed_at', e.closed_at,
               'created_at', e.created_at,
               'total', coalesce(x.total,0),
               'paid', coalesce(x.paid,0),
               'pending', coalesce(x.pending,0),
               'due', coalesce(x.due,0),
               'collected', coalesce(x.collected,0))
             order by e.created_at desc)
        from event_fees e
        left join classes c on c.id = e.class_id
        left join (
          select event_fee_id, count(*) as total,
                 count(*) filter (where status = 'paid') as paid,
                 count(*) filter (where status = 'pending') as pending,
                 count(*) filter (where status = 'due') as due,
                 coalesce(sum(amount) filter (where status = 'paid'),0)
                   as collected
            from event_fee_claims group by event_fee_id) x
          on x.event_fee_id = e.id
       where e.madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;
grant execute on function admin_event_fee_list(uuid)
  to anon, authenticated;

create or replace function admin_event_fee_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; v_title text; v_amount numeric;
  v_class uuid; v_claims int := 0; e event_fees; v_open boolean;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  v_title := trim(coalesce(p->>'title',''));
  if v_title = '' then raise exception 'ইভেন্টের নাম লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  v_class := nullif(p->>'class_id','')::uuid;
  if v_class is not null and not exists (
       select 1 from classes
        where id = v_class and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;

  if nullif(p->>'id','') is not null then
    select * into e from event_fees
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
     for update;
    if e.id is null then raise exception 'ইভেন্ট পাওয়া যায়নি।'; end if;
    v_open := coalesce((p->>'is_open')::boolean, e.is_open);
    update event_fees
       set title = v_title, amount = v_amount,
           due_date = nullif(p->>'due_date','')::date,
           note = coalesce(p->>'note',''),
           is_open = v_open,
           opened_at = case when v_open and not e.is_open then now()
                            else opened_at end,
           closed_at = case when not v_open and e.is_open then now()
                            when v_open then null
                            else closed_at end
     where id = e.id
    returning * into e;
    return jsonb_build_object(
      'id', e.id, 'claims', 0, 'is_open', e.is_open,
      'due_date', e.due_date,
      'opened_at', e.opened_at, 'closed_at', e.closed_at);
  end if;

  insert into event_fees (madrasa_id, title, amount, due_date,
                          class_id, note, created_by, opened_at)
  values (a.madrasa_id, v_title, v_amount,
          nullif(p->>'due_date','')::date, v_class,
          coalesce(p->>'note',''), a.id, now())
  returning * into e;
  v_id := e.id;

  if p ? 'student_ids'
     and jsonb_typeof(p->'student_ids') = 'array'
     and jsonb_array_length(p->'student_ids') > 0 then
    insert into event_fee_claims
      (madrasa_id, event_fee_id, student_id, amount)
    select a.madrasa_id, v_id, st.id, v_amount
      from students st
     where st.madrasa_id = a.madrasa_id and st.is_active
       and st.id in (select (x)::uuid
                       from jsonb_array_elements_text(p->'student_ids') x)
    on conflict (event_fee_id, student_id) do nothing;
  else
    insert into event_fee_claims
      (madrasa_id, event_fee_id, student_id, amount)
    select a.madrasa_id, v_id, st.id, v_amount
      from students st
     where st.madrasa_id = a.madrasa_id and st.is_active
       and (v_class is null or st.class_id = v_class)
    on conflict (event_fee_id, student_id) do nothing;
  end if;
  get diagnostics v_claims = row_count;
  return jsonb_build_object(
    'id', e.id, 'claims', v_claims, 'is_open', e.is_open,
    'due_date', e.due_date,
    'opened_at', e.opened_at, 'closed_at', e.closed_at);
end $$;
grant execute on function admin_event_fee_save(uuid, jsonb)
  to anon, authenticated;

create or replace function guardian_event_fees(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'claim_id', cl.id, 'event_id', e.id, 'title', e.title,
             'amount', cl.amount, 'due_date', e.due_date,
             'note', e.note, 'is_open', e.is_open,
             'opened_at', e.opened_at, 'closed_at', e.closed_at,
             'status', cl.status, 'receipt_no', cl.receipt_no,
             'paid_on', cl.paid_on, 'method', cl.method)
           order by e.created_at desc)
      from event_fee_claims cl
      join event_fees e on e.id = cl.event_fee_id
     where cl.student_id = st.id), '[]'::jsonb);
end $$;
grant execute on function guardian_event_fees(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step41' as step,
  to_regclass('public.diary_comments') is not null as comments_tbl,
  to_regprocedure('public.guardian_diary_comment_save(uuid,jsonb)')
    is not null as comment_save_fn,
  to_regprocedure('public.guardian_diary_comments(uuid,uuid,uuid)')
    is not null as comment_list_fn,
  to_regprocedure('public.guardian_diary_comment_delete(uuid,uuid,uuid)')
    is not null as comment_delete_fn,
  to_regprocedure('public.admin_diary_comments(uuid,uuid)')
    is not null as admin_comments_fn,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'event_fees'
             and column_name = 'opened_at') as opened_at_col,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'event_fees'
             and column_name = 'closed_at') as closed_at_col,
  exists (select 1 from jsonb_array_elements(duty_catalog()) d
           where d->>'key' = 'diary') as diary_duty;
