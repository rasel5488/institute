-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ২: হাজিরা + ফি/রসিদ/বকেয়া
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
-- ============================================================

-- রসিদ নম্বরের ক্রম (সব মাদ্রাসায় অনন্য)
create sequence if not exists fee_receipt_seq;

-- ---------- সাহায্যকারী: মডিউল ও অভিভাবক যাচাই ----------
create or replace function require_module(p_madrasa uuid, p_key text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if exists (select 1 from madrasa_modules
              where madrasa_id = p_madrasa and module_key = p_key and not is_enabled) then
    raise exception 'এই অংশ এখন বন্ধ আছে।';
  end if;
end $$;

create or replace function require_guardian(p_token uuid) returns sessions
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  select * into s from sessions
   where token = p_token and kind = 'guardian' and expires_at > now();
  if s.token is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  return s;
end $$;

-- অভিভাবক শুধু নিজের সন্তানের তথ্যই দেখতে পারবেন
create or replace function guardian_student(p_token uuid, p_student_id uuid) returns students
language plpgsql stable security definer set search_path = public as $$
declare s sessions; st students;
begin
  s := require_guardian(p_token);
  select * into st from students
   where id = p_student_id and madrasa_id = s.madrasa_id and is_active
     and right(normalize_mobile(guardian_mobile), 11) = s.guardian_mobile;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return st;
end $$;

-- ছাত্রের মোট নির্ধারিত ফি: নিজের জামাতের খাত + সবার জন্য খাত (class_id null)
create or replace function student_fee_total(p_student students) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from class_fees
   where madrasa_id = p_student.madrasa_id
     and (class_id is null or class_id = p_student.class_id)
$$;

create or replace function student_fee_paid(p_student_id uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from fee_payments where student_id = p_student_id
$$;

-- ---------- অ্যাডমিন: হাজিরা ----------
-- জামাত + তারিখ অনুযায়ী ছাত্র তালিকা, ওই দিনের হাজিরাসহ
create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  return jsonb_build_object(
    'date', p_date,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'photo_data', st.photo_data,
        'status', at.status)
        order by (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) nulls last, st.name)
      from students st
      left join attendance at on at.student_id = st.id and at.att_date = p_date
      where st.madrasa_id = a.madrasa_id and st.is_active and st.class_id = p_class_id
    ), '[]'::jsonb));
end $$;

-- একবারে পুরো জামাতের হাজিরা সেভ; status 'none' হলে ওই দিনের হাজিরা মুছে যাবে
create or replace function admin_save_attendance(p_token uuid, p_class_id uuid, p_date date, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'attendance');
  if p_date is null then raise exception 'তারিখ দিন।'; end if;
  if p_date > current_date then raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।'; end if;
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    -- ছাত্র এই মাদ্রাসার ও এই জামাতেরই হতে হবে
    if not exists (select 1 from students
                    where id = (m->>'student_id')::uuid
                      and madrasa_id = a.madrasa_id and class_id = p_class_id) then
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

-- মাসিক হাজিরা রিপোর্ট: ছাত্রপ্রতি উপস্থিত/অনুপস্থিত/ছুটি
create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'days_marked', (select count(distinct att_date) from attendance
                     where madrasa_id = a.madrasa_id
                       and att_date >= v_from and att_date < v_to
                       and student_id in (select id from students
                                           where madrasa_id = a.madrasa_id
                                             and class_id = p_class_id)),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code, 'roll_no', x.roll_no,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active and st.class_id = p_class_id
        group by st.id, st.name, st.student_code, st.roll_no
      ) x
    ), '[]'::jsonb));
end $$;

-- ---------- অ্যাডমিন: ফি খাত (জামাতভিত্তিক) ----------
create or replace function admin_list_class_fees(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id, 'class_id', f.class_id, 'title', f.title, 'amount', f.amount,
      'class_name', case when f.class_id is null then 'সব জামাত'
                         else coalesce(c.name,'') ||
                              case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end end)
      order by c.sort_order nulls first, f.sort_order, f.title)
    from class_fees f left join classes c on c.id = f.class_id
    where f.madrasa_id = a.madrasa_id
      and (p_class_id is null or f.class_id = p_class_id or f.class_id is null)
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_class_fee(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'ফি খাতের নাম দিন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount < 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if nullif(p->>'class_id','') is not null and not exists (
       select 1 from classes where id = (p->>'class_id')::uuid and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if nullif(p->>'id','') is null then
    insert into class_fees (madrasa_id, class_id, title, amount, sort_order)
    values (a.madrasa_id, nullif(p->>'class_id','')::uuid, trim(p->>'title'), v_amount,
            coalesce((select max(sort_order)+1 from class_fees where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update class_fees set class_id = nullif(p->>'class_id','')::uuid,
           title = trim(p->>'title'), amount = v_amount
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id returning id into v_id;
    if v_id is null then raise exception 'ফি খাত পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_class_fee(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  delete from class_fees where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ফি পরিশোধ ও রসিদ ----------
create or replace function admin_record_fee_payment(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text; v_amount numeric;
        v_total numeric; v_paid numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'কোন খাতে টাকা নিচ্ছেন লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
  insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method,
                            receipt_no, received_by)
  values (a.madrasa_id, st.id, trim(p->>'title'), v_amount,
          coalesce(nullif(p->>'paid_on','')::date, current_date),
          coalesce(p->>'method','cash'), v_receipt, a.id)
  returning id into v_id;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt,
    'student_name', st.name, 'student_code', st.student_code,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

-- ভুল পরিশোধ মোছা: শুধু মুহতামিম
create or replace function admin_delete_fee_payment(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'fees');
  delete from fee_payments where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ছাত্রপ্রতি ফি হিসাব: নির্ধারিত খাত, পরিশোধ ইতিহাস, বকেয়া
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
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by sort_order, title)
      from class_fees where madrasa_id = a.madrasa_id
        and (class_id is null or class_id = st.class_id)), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- জামাত অনুযায়ী বকেয়া তালিকা (p_class_id null হলে সব জামাত)
create or replace function admin_fee_dues(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(t.x order by t.class_sort, t.roll_sort nulls last, t.name)
    from (
      select jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'guardian_mobile', st.guardian_mobile,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'total_due', student_fee_total(st),
        'total_paid', student_fee_paid(st.id),
        'balance', greatest(student_fee_total(st) - student_fee_paid(st.id), 0)) as x,
        coalesce(c.sort_order, 9999) as class_sort,
        (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) as roll_sort, st.name as name
      from students st left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
    ) t
  ), '[]'::jsonb);
end $$;

-- ---------- অভিভাবক: হাজিরা ও ফি ----------
create or replace function guardian_attendance(p_token uuid, p_student_id uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st students; v_from date; v_to date;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'attendance');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'present', (select count(*) from attendance where student_id = st.id
                  and status = 'present' and att_date >= v_from and att_date < v_to),
    'absent',  (select count(*) from attendance where student_id = st.id
                  and status = 'absent' and att_date >= v_from and att_date < v_to),
    'leave',   (select count(*) from attendance where student_id = st.id
                  and status = 'leave' and att_date >= v_from and att_date < v_to),
    'recent', coalesce((
      select jsonb_agg(jsonb_build_object('date', att_date, 'status', status)
                       order by att_date desc)
      from (select att_date, status from attendance
             where student_id = st.id order by att_date desc limit 31) r
    ), '[]'::jsonb));
end $$;

create or replace function guardian_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st students; v_total numeric; v_paid numeric;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by sort_order, title)
      from class_fees where madrasa_id = st.madrasa_id
        and (class_id is null or class_id = st.class_id)), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;
