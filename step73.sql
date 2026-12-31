-- step73: মাসিক বেতন প্রতি মাসে (রাসেল ভাইয়ের নিয়ম)
-- ১) প্রতি মাসের বেতন আলাদা charge, মাসের নামসহ
--    (student_monthly_fee_charges, ছাত্র+মাস unique —
--    দুইবার যোগ হবে না)।
-- ২) Running মাসের বেতন আলাদা দেখাবে (running_month)।
-- ৩) Admin timing control: মাসের কোন তারিখে বেতন উঠবে
--    admin ঠিক করবেন (institution_settings.
--    monthly_fee_due_day, default ১, ১–২৮)।
--    RPC: admin_set_monthly_fee_day(p_token, p_day)।
-- ৪) Advance: বেশি দেওয়া টাকা পরের মাসের charge-এ নিজে
--    থেকে সমন্বয় হবে (paid − total হিসাব আগের মতোই)।
-- ৫) পুরনো হিসাব ভাঙবে না: বসানোর সময় চলতি মাসের
--    charge একবার বসে (আগের একবারের monthly_fee-র
--    জায়গায়), আগের মাসগুলোর বকেয়া বানানো হয় না।
--    মোট নির্ধারিত = ভর্তি ফি + জামাতের খাত + সব মাসের
--    charge-এর যোগফল।
-- ৬) Charge বসে: প্রতিদিনের cron (০০:১০ ঢাকা) + ফি-র
--    যেকোনো পেজ/RPC খুললেই ensure (lazy)। কয়েক মাস
--    কেউ না খুললেও মাঝের মাসগুলো বসে যাবে।
-- ৭) Guardian-ও দেখবে কোন মাসের কত বাকি
--    (guardian_fees/guardian_summary-তে monthly_fees +
--    running_month)।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।

-- ---------- ১) টেবিল ও setting ----------
create table if not exists student_monthly_fee_charges (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  fee_month date not null,
  amount numeric(12,2) not null check (amount > 0),
  due_day int not null default 1,
  created_at timestamptz not null default now(),
  unique (student_id, fee_month)
);
create index if not exists monthly_fee_charges_madrasa_idx
  on student_monthly_fee_charges (madrasa_id, fee_month);
alter table student_monthly_fee_charges enable row level security;
revoke all on student_monthly_fee_charges
  from public, anon, authenticated;

alter table institution_settings
  add column if not exists monthly_fee_due_day int not null default 1;
-- শুরুর মাস: এর আগের মাসের charge কখনো বানানো হবে না
-- (পুরনো হিসাব ভাঙবে না)। বসানোর মাসটাই default।
alter table institution_settings
  add column if not exists monthly_fee_start_month date not null
  default date_trunc('month',
    (now() at time zone 'Asia/Dhaka')::date)::date;
do $$
begin
  alter table institution_settings
    drop constraint if exists institution_settings_fee_due_day_chk;
  alter table institution_settings
    add constraint institution_settings_fee_due_day_chk
    check (monthly_fee_due_day between 1 and 28);
exception when others then
  raise notice 'step73: due_day constraint বসেনি (%)', sqlerrm;
end $$;

-- ---------- ২) মাসের বাংলা নাম ----------
create or replace function monthly_fee_month_label(p_month date)
returns text language sql immutable set search_path = public as $$
  select (array['জানুয়ারি','ফেব্রুয়ারি','মার্চ','এপ্রিল','মে','জুন',
                'জুলাই','আগস্ট','সেপ্টেম্বর','অক্টোবর','নভেম্বর',
                'ডিসেম্বর'])[extract(month from p_month)::int]
      || ' ' || translate(to_char(p_month, 'YYYY'),
                           '0123456789', '০১২৩৪৫৬৭৮৯')
$$;
revoke execute on function monthly_fee_month_label(date)
  from public, anon, authenticated;

-- ---------- ৩) charge বসানো (ensure) ----------
-- p_madrasa_id null হলে সব প্রতিষ্ঠান (cron)।
create or replace function monthly_fee_ensure(p_madrasa_id uuid default null)
returns int language plpgsql security definer
set search_path = public as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_month date := date_trunc('month', v_today)::date;
  v_count int := 0;
begin
  insert into student_monthly_fee_charges
    (madrasa_id, student_id, fee_month, amount, due_day)
  select st.madrasa_id, st.id, m.fee_month::date, st.monthly_fee,
         coalesce(s.monthly_fee_due_day, 1)
    from students st
    left join institution_settings s on s.madrasa_id = st.madrasa_id
    cross join lateral generate_series(
      greatest(date_trunc('month',
                 (st.created_at at time zone 'Asia/Dhaka')::date)::date,
               coalesce(s.monthly_fee_start_month, v_month),
               v_month - interval '23 months'),
      v_month, interval '1 month') as m(fee_month)
   where st.is_active
     and coalesce(st.monthly_fee, 0) > 0
     and (p_madrasa_id is null or st.madrasa_id = p_madrasa_id)
     and v_today >= m.fee_month::date
                    + (coalesce(s.monthly_fee_due_day, 1) - 1)
  on conflict (student_id, fee_month) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function monthly_fee_ensure(uuid)
  from public, anon, authenticated;
grant execute on function monthly_fee_ensure(uuid) to service_role;

-- বসানোর সময় চলতি মাসের charge (পুরনো একবারের
-- monthly_fee-র জায়গায়; due_day যাই হোক, এই মাসটা আগের
-- হিসাবেই ছিল)। আগের মাস বানানো হয় না।
insert into student_monthly_fee_charges
  (madrasa_id, student_id, fee_month, amount, due_day)
select st.madrasa_id, st.id,
       date_trunc('month',
         (now() at time zone 'Asia/Dhaka')::date)::date,
       st.monthly_fee,
       coalesce(s.monthly_fee_due_day, 1)
  from students st
  left join institution_settings s on s.madrasa_id = st.madrasa_id
 where st.is_active and coalesce(st.monthly_fee, 0) > 0
on conflict (student_id, fee_month) do nothing;

-- প্রতিদিনের cron (১৮:১০ UTC = ০০:১০ ঢাকা)
do $$
begin
  if to_regclass('cron.job') is null then
    raise notice 'pg_cron নেই: monthly fee cron বসেনি, ফি পেজ খুললেই charge বসবে';
    return;
  end if;
  begin
    execute 'select cron.unschedule(jobid) from cron.job'
         || ' where jobname = $1'
      using 'pathangon_monthly_fee';
    execute 'select cron.schedule($1, $2, $3)'
      using 'pathangon_monthly_fee', '10 18 * * *',
            'select public.monthly_fee_ensure(null)';
  exception when others then
    raise notice 'monthly fee cron বসেনি (%): ফি পেজ খুললেই charge বসবে', sqlerrm;
  end;
end $$;

-- ---------- ৪) মোট নির্ধারিত: মাসের charge-সহ ----------
create or replace function student_fee_total(p_student students)
returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(amount) from class_fees
                    where madrasa_id = p_student.madrasa_id
                      and (class_id is null
                           or class_id = p_student.class_id)), 0)
       + coalesce(p_student.admission_fee, 0)
       + coalesce((select sum(amount)
                     from student_monthly_fee_charges
                    where student_id = p_student.id), 0)
$$;
revoke execute on function student_fee_total(students)
  from public, anon, authenticated;

-- ---------- ৫) মাসভিত্তিক হিসাব (কোন মাসের কত বাকি) ----------
-- পরিশোধের টাকা আগে ভর্তি ফিতে, তারপর পুরনো মাস থেকে
-- নতুন মাসে সমন্বয় হয়; বাড়তি টাকা advance।
create or replace function student_monthly_fee_breakdown(p_student students)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_month date := date_trunc('month', v_today)::date;
  v_due_day int;
  v_pool numeric;
  v_rows jsonb := '[]'::jsonb;
  v_running jsonb;
  r record;
  v_paid numeric;
begin
  select coalesce(monthly_fee_due_day, 1) into v_due_day
    from institution_settings where madrasa_id = p_student.madrasa_id;
  v_due_day := coalesce(v_due_day, 1);
  v_pool := greatest(student_fee_paid(p_student.id)
                     - coalesce(p_student.admission_fee, 0), 0);
  for r in
    select fee_month, amount from student_monthly_fee_charges
     where student_id = p_student.id
     order by fee_month
  loop
    v_paid := least(v_pool, r.amount);
    v_pool := v_pool - v_paid;
    v_rows := v_rows || jsonb_build_object(
      'month', to_char(r.fee_month, 'YYYY-MM'),
      'month_label', monthly_fee_month_label(r.fee_month),
      'title', monthly_fee_month_label(r.fee_month) || ' মাসের বেতন',
      'amount', r.amount,
      'paid_amount', v_paid,
      'due_amount', r.amount - v_paid,
      'status', case when v_paid >= r.amount then 'paid'
                     when v_paid > 0 then 'partial'
                     else 'due' end,
      'is_running', r.fee_month = v_month);
    if r.fee_month = v_month then
      v_running := jsonb_build_object(
        'month', to_char(r.fee_month, 'YYYY-MM'),
        'month_label', monthly_fee_month_label(r.fee_month),
        'amount', r.amount, 'paid_amount', v_paid,
        'due_amount', r.amount - v_paid,
        'charged', true, 'due_day', v_due_day,
        'status', case when v_paid >= r.amount then 'paid'
                       when v_paid > 0 then 'partial'
                       else 'due' end);
    end if;
  end loop;
  if v_running is null then
    v_running := jsonb_build_object(
      'month', to_char(v_month, 'YYYY-MM'),
      'month_label', monthly_fee_month_label(v_month),
      'amount', coalesce(p_student.monthly_fee, 0),
      'paid_amount', 0, 'due_amount', 0,
      'charged', false, 'due_day', v_due_day,
      'status', case when coalesce(p_student.monthly_fee, 0) > 0
                     then 'upcoming' else 'none' end);
  end if;
  return jsonb_build_object(
    'monthly_fees', v_rows,
    'running_month', v_running,
    'monthly_fee_due_day', v_due_day);
end $$;
revoke execute on function student_monthly_fee_breakdown(students)
  from public, anon, authenticated;

-- ---------- ৬) admin timing control ----------
create or replace function admin_set_monthly_fee_day(
  p_token uuid, p_day int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  if p_day is null or p_day < 1 or p_day > 28 then
    raise exception 'তারিখ ১ থেকে ২৮-এর মধ্যে দিন।';
  end if;
  insert into institution_settings (madrasa_id, monthly_fee_due_day)
  values (a.madrasa_id, p_day)
  on conflict (madrasa_id) do update
    set monthly_fee_due_day = excluded.monthly_fee_due_day;
  perform monthly_fee_ensure(a.madrasa_id);
  return jsonb_build_object('ok', true,
    'monthly_fee_due_day', p_day,
    'message_bn', 'প্রতি মাসের '
      || translate(p_day::text, '0123456789', '০১২৩৪৫৬৭৮৯')
      || ' তারিখে মাসিক বেতন উঠবে।');
end $$;
grant execute on function admin_set_monthly_fee_day(uuid, int)
  to anon, authenticated;

-- ---------- ৭) ফি সারসংক্ষেপ ----------
create or replace function admin_fee_summary(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_month date := date_trunc('month', v_today)::date;
        v_students int; v_due numeric; v_paid numeric;
        v_balance numeric; v_advance numeric;
        v_today_paid numeric; v_month_paid numeric;
        v_month_fee numeric; v_month_remaining numeric;
        v_due_day int;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  perform monthly_fee_ensure(a.madrasa_id);
  select coalesce(monthly_fee_due_day, 1) into v_due_day
    from institution_settings where madrasa_id = a.madrasa_id;
  select count(*),
         coalesce(sum(student_fee_total(st)), 0),
         coalesce(sum(student_fee_paid(st.id)), 0),
         coalesce(sum(greatest(student_fee_total(st)
                               - student_fee_paid(st.id), 0)), 0),
         coalesce(sum(greatest(student_fee_paid(st.id)
                               - student_fee_total(st), 0)), 0)
    into v_students, v_due, v_paid, v_balance, v_advance
    from students st
   where st.madrasa_id = a.madrasa_id and st.is_active;
  -- running মাস: charge বসে থাকলে সেটা, না বসলে প্রত্যাশিত
  select coalesce(sum(coalesce(ch.amount, st.monthly_fee)), 0),
         coalesce(sum(case when ch.id is null then 0
           else greatest(ch.amount - greatest(
                  student_fee_paid(st.id)
                  - coalesce(st.admission_fee, 0)
                  - coalesce((select sum(c2.amount)
                                from student_monthly_fee_charges c2
                               where c2.student_id = st.id
                                 and c2.fee_month < v_month), 0),
                  0), 0) end), 0)
    into v_month_fee, v_month_remaining
    from students st
    left join student_monthly_fee_charges ch
      on ch.student_id = st.id and ch.fee_month = v_month
   where st.madrasa_id = a.madrasa_id and st.is_active;
  select coalesce(sum(amount) filter (where paid_on = v_today), 0),
         coalesce(sum(amount) filter (where paid_on >= v_month
                                        and paid_on < v_month
                                            + interval '1 month'), 0)
    into v_today_paid, v_month_paid
    from fee_payments where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'total_students', v_students,
    'total_due', v_due, 'total_paid', v_paid,
    'balance', v_balance, 'advance', v_advance,
    'today_collected', v_today_paid,
    'month_collected', v_month_paid,
    'month_expected', v_month_fee,
    'month_remaining', v_month_remaining,
    'monthly_fee_due_day', coalesce(v_due_day, 1),
    'running_month', jsonb_build_object(
      'month', to_char(v_month, 'YYYY-MM'),
      'month_label', monthly_fee_month_label(v_month),
      'amount', v_month_fee, 'due_amount', v_month_remaining,
      'due_day', coalesce(v_due_day, 1)));
end $$;
grant execute on function admin_fee_summary(uuid)
  to anon, authenticated;

-- ---------- ৮) ছাত্রের ফি হিসাব (admin + guardian) ----------
create or replace function admin_student_fees(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; st students; v_total numeric;
        v_paid numeric; v_bd jsonb;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  perform monthly_fee_ensure(a.madrasa_id);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  v_bd := student_monthly_fee_breakdown(st);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name,
      'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name
          || case when coalesce(section,'')<>''
                  then ' ('||section||')' else '' end
        from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee,
    'monthly_fee', st.monthly_fee,
    'monthly_fees', v_bd->'monthly_fees',
    'running_month', v_bd->'running_month',
    'monthly_fee_due_day', v_bd->'monthly_fee_due_day',
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'title', title, 'amount', amount)
               order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title,
               st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, x->>'title', (x->>'amount')::numeric
          from jsonb_array_elements(v_bd->'monthly_fees') x
        union all
        select 3, title, amount from class_fees
         where madrasa_id = a.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'advance', greatest(v_paid - v_total, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount,
        'paid_on', fp.paid_on, 'method', fp.method,
        'receipt_no', fp.receipt_no,
        'is_event', fp.event_claim_id is not null)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id),
      '[]'::jsonb));
end $$;
grant execute on function admin_student_fees(uuid, uuid)
  to anon, authenticated;

create or replace function guardian_fees(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare st students; v_total numeric; v_paid numeric; v_bd jsonb;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  perform monthly_fee_ensure(st.madrasa_id);
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  v_bd := student_monthly_fee_breakdown(st);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name,
      'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name
          || case when coalesce(section,'')<>''
                  then ' ('||section||')' else '' end
        from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee,
    'monthly_fee', st.monthly_fee,
    'monthly_fees', v_bd->'monthly_fees',
    'running_month', v_bd->'running_month',
    'monthly_fee_due_day', v_bd->'monthly_fee_due_day',
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'title', title, 'amount', amount)
               order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title,
               st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, x->>'title', (x->>'amount')::numeric
          from jsonb_array_elements(v_bd->'monthly_fees') x
        union all
        select 3, title, amount from class_fees
         where madrasa_id = st.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'advance', greatest(v_paid - v_total, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'title', fp.title, 'amount', fp.amount,
        'paid_on', fp.paid_on, 'method', fp.method,
        'receipt_no', fp.receipt_no,
        'is_event', fp.event_claim_id is not null)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id),
      '[]'::jsonb));
end $$;
grant execute on function guardian_fees(uuid, uuid)
  to anon, authenticated;

-- ---------- ৯) বকেয়া তালিকা: running মাস আলাদা ----------
create or replace function admin_fee_dues(
  p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users;
        v_month date := date_trunc('month',
          (now() at time zone 'Asia/Dhaka')::date)::date;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  perform monthly_fee_ensure(a.madrasa_id);
  return coalesce((
    select jsonb_agg(t.x order by t.class_sort,
                     t.roll_sort nulls last, t.name)
    from (
      select jsonb_build_object(
        'id', st.id, 'name', st.name,
        'student_code', st.student_code,
        'roll_no', st.roll_no,
        'guardian_mobile', st.guardian_mobile,
        'photo_data', st.photo_data,
        'class_name', coalesce(c.name,'') ||
          case when coalesce(c.section,'')<>''
               then ' ('||c.section||')' else '' end,
        'total_due', student_fee_total(st),
        'total_paid', student_fee_paid(st.id),
        'balance', greatest(student_fee_total(st)
                            - student_fee_paid(st.id), 0),
        'advance', greatest(student_fee_paid(st.id)
                            - student_fee_total(st), 0),
        'monthly_fees',
          student_monthly_fee_breakdown(st)->'monthly_fees',
        'running_month',
          student_monthly_fee_breakdown(st)->'running_month')
        as x,
        coalesce(c.sort_order, 9999) as class_sort,
        (case when st.roll_no ~ '^[0-9]+$'
              then st.roll_no::int end) as roll_sort,
        st.name as name
      from students st
      left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
    ) t
  ), '[]'::jsonb);
end $$;
grant execute on function admin_fee_dues(uuid, uuid)
  to anon, authenticated;

-- ---------- ১০) guardian summary: running মাস ----------
-- step72-র guardian_summary হুবহু, শুধু fees-এ
-- running_month/monthly_fees যোগ ও ensure।
create or replace function guardian_summary(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  st students; v_month date; v_today date; v_exam jsonb;
  v_att boolean; v_fees boolean; v_exams boolean;
  v_today_status text; v_bd jsonb;
begin
  st := guardian_student(p_token, p_student_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_month := date_trunc('month', v_today)::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_fees := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'fees'
      and not is_enabled);
  v_exams := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'exams'
      and not is_enabled);
  if v_fees then
    perform monthly_fee_ensure(st.madrasa_id);
    v_bd := student_monthly_fee_breakdown(st);
  end if;
  if v_att then
    select status into v_today_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;
  if v_exams then
    select jsonb_build_object(
      'name', e.name, 'exam_date', e.exam_date,
      'obtained', coalesce((select sum(m.obtained) from marks m
                             join exam_subjects es
                               on es.id = m.exam_subject_id
                            where es.exam_id = e.id
                              and m.student_id = st.id), 0),
      'full_total', coalesce((select sum(es.full_marks)
                                from exam_subjects es
                               where es.exam_id = e.id), 0),
      'subjects', (select count(*) from exam_subjects es
                    where es.exam_id = e.id))
      into v_exam
      from exams e
     where e.madrasa_id = st.madrasa_id and e.is_published
       and (e.class_id = st.class_id or e.class_id is null)
     order by coalesce(e.exam_date, e.created_at::date) desc,
              e.created_at desc
     limit 1;
  end if;
  return jsonb_build_object(
    'month', to_char(v_month, 'YYYY-MM'),
    'today', case when v_att then jsonb_build_object(
      'date', v_today,
      'status', coalesce(v_today_status, 'not_marked'),
      'label', case coalesce(v_today_status, 'not_marked')
                 when 'present' then 'আজ উপস্থিত'
                 when 'absent' then 'আজ অনুপস্থিত'
                 when 'leave' then 'আজ ছুটিতে'
                 else 'আজ এখনো হাজিরা হয়নি' end)
      end,
    'attendance', case when v_att then jsonb_build_object(
      'present', (select count(*) from attendance
                   where student_id = st.id and status = 'present'
                     and att_date >= v_month
                     and att_date < v_month + interval '1 month'),
      'absent', (select count(*) from attendance
                  where student_id = st.id and status = 'absent'
                    and att_date >= v_month
                    and att_date < v_month + interval '1 month'),
      'leave', (select count(*) from attendance
                 where student_id = st.id and status = 'leave'
                   and att_date >= v_month
                   and att_date < v_month + interval '1 month'))
      end,
    'fees', case when v_fees then jsonb_build_object(
      'total_due', student_fee_total(st),
      'total_paid', student_fee_paid(st.id),
      'balance', greatest(student_fee_total(st)
                           - student_fee_paid(st.id), 0),
      'advance', greatest(student_fee_paid(st.id)
                           - student_fee_total(st), 0),
      'monthly_fees', v_bd->'monthly_fees',
      'running_month', v_bd->'running_month',
      'monthly_fee_due_day', v_bd->'monthly_fee_due_day')
      end,
    'latest_exam', v_exam);
end $$;
grant execute on function guardian_summary(uuid, uuid)
  to anon, authenticated;

-- ---------- ১১) পরিশোধ নেওয়া: ensure + running মাস ----------
-- step72-র admin_record_fee_payment হুবহু, শুধু ensure ও
-- ফেরতে running_month/monthly_fees যোগ।
create or replace function admin_record_fee_payment(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text;
        v_amount numeric; v_total numeric; v_paid numeric;
        v_bd jsonb;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  perform monthly_fee_ensure(a.madrasa_id);
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid
     and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'title'),'') = '' then
    raise exception 'কোন খাতে টাকা নিচ্ছেন লিখুন।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then
    raise exception 'টাকার পরিমাণ ঠিক দিন।';
  end if;
  if coalesce(p->>'method','cash')
     not in ('cash','nagad','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  perform pg_advisory_xact_lock(
    hashtext('fee_student:' || st.id::text));
  if exists (select 1 from bkash_submissions
              where madrasa_id = a.madrasa_id
                and student_id = st.id
                and status = 'pending'
                and lower(trim(coalesce(fee_title, '')))
                    = lower(trim(p->>'title'))) then
    raise exception 'এই খাতে বিকাশ জমা যাচাই বাকি আছে। আগে বিকাশ তালিকা থেকে সেটার সিদ্ধান্ত নিন, তারপর প্রয়োজনে এখানে রেকর্ড করুন।';
  end if;
  v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
  insert into fee_payments (madrasa_id, student_id, title, amount,
                            paid_on, method, receipt_no, received_by)
  values (a.madrasa_id, st.id, trim(p->>'title'), v_amount,
          coalesce(nullif(p->>'paid_on','')::date,
                    (now() at time zone 'Asia/Dhaka')::date),
          coalesce(p->>'method','cash'), v_receipt, a.id)
  returning id into v_id;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  v_bd := student_monthly_fee_breakdown(st);
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt,
    'student_name', st.name, 'student_code', st.student_code,
    'photo_data', st.photo_data,
    'class_name', coalesce((select name
        || case when coalesce(section,'')<>''
                then ' ('||section||')' else '' end
      from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date,
                    (now() at time zone 'Asia/Dhaka')::date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'advance', greatest(v_paid - v_total, 0),
    'monthly_fees', v_bd->'monthly_fees',
    'running_month', v_bd->'running_month');
end $$;
grant execute on function admin_record_fee_payment(uuid, jsonb)
  to anon, authenticated;

notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select
  'step73' as step,
  to_regclass('public.student_monthly_fee_charges') is not null
    as charges_table,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'institution_settings'
             and column_name = 'monthly_fee_due_day')
    as due_day_column,
  to_regprocedure('public.monthly_fee_ensure(uuid)') is not null
    as ensure_fn,
  not has_function_privilege('anon',
    'public.monthly_fee_ensure(uuid)', 'execute')
    as ensure_anon_blocked,
  to_regprocedure('public.admin_set_monthly_fee_day(uuid,int)')
    is not null as set_day_fn,
  pg_get_functiondef('public.student_fee_total(students)'
    ::regprocedure) like '%student_monthly_fee_charges%'
    as total_uses_charges,
  pg_get_functiondef('public.admin_fee_summary(uuid)'
    ::regprocedure) like '%running_month%'
    as summary_running_month,
  pg_get_functiondef('public.guardian_fees(uuid,uuid)'
    ::regprocedure) like '%monthly_fees%'
    as guardian_monthly_fees,
  pg_get_functiondef('public.guardian_summary(uuid,uuid)'
    ::regprocedure) like '%running_month%'
    as guardian_summary_running,
  pg_get_functiondef('public.admin_fee_dues(uuid,uuid)'
    ::regprocedure) like '%running_month%'
    as dues_running_month,
  not exists (
    select 1 from student_monthly_fee_charges
     group by student_id, fee_month having count(*) > 1)
    as no_duplicate_charge;
