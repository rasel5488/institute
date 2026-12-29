-- ============================================================
-- step45: ফি-র হিসাব ঠিক — ইভেন্ট ফি সাধারণ বকেয়া কমাবে না
--
-- পাওয়া ভুল (2026-12-29 অডিট): ইভেন্ট ফি আদায় হলে টাকাটা
-- fee_payments-এও ঢুকত, আর student_fee_paid সব পরিশোধ
-- যোগ করত। কিন্তু ছাত্রের মোট নির্ধারিত (student_fee_total)
-- ইভেন্টের টাকা ধরে না। ফলে ইভেন্টে ৮৫ টাকা দিলে সাধারণ
-- বকেয়া ১৫০০ থেকে ১৪১৫ দেখাত — ছাড়/রাউন্ডিং নয়, এই
-- মেশানো হিসাবই কারণ। বিকাশে ইভেন্ট ফি মঞ্জুর হলেও একই।
--
-- আরও দুই জায়গায় একই ধরনের মেশানো ছিল:
--  * admin_fee_summary-র balance = মোট নির্ধারিত (সক্রিয়
--    ছাত্র) − সব পরিশোধ (নিষ্ক্রিয় ছাত্র + ইভেন্টসহ)।
--    একজনের বেশি দেওয়া টাকা আরেকজনের বকেয়া ঢেকে দিত।
--  * month_remaining = মাসের মাসিক ফি − এই মাসের সব
--    আদায় (ভর্তি/খাত/ইভেন্টসহ)। এখন ছাত্রপ্রতি হিসাব,
--    ইভেন্ট বাদ, একজনের বেশি দেওয়া আরেকজনেরটা কমাবে না।
--    (খাতের নাম মুক্ত লেখা, তাই ভর্তি/খাতের টাকা এই মাসে
--    দিলে তা মাসিকের বাকি থেকে এখনো কমবে — আলাদা খাত
--    চিহ্ন না থাকায় এর বেশি আলাদা করা যায় না।)
--
-- ঠিক:
--  * fee_payments.event_claim_id — ইভেন্টের পরিশোধ চিহ্নিত।
--    পুরনো রেকর্ড রসিদ নম্বর মিলিয়ে পেছন থেকে চিহ্নিত হয়।
--  * student_fee_paid শুধু সাধারণ ফি ধরে (ইভেন্ট বাদ)।
--    তাই ছাত্রের/অভিভাবকের বকেয়া, বকেয়া তালিকা, রসিদের
--    বকেয়া — সব জায়গায় একই ঠিক হিসাব।
--  * ইভেন্ট আদায় (ক্যাশ/বিকাশ দুই রাস্তা) চিহ্নসহ ঢোকে।
--  * ইভেন্টের পরিশোধ মুছলে দাবি আবার 'বাকি' হয়ে যায়
--    (আগে টাকা মুছলেও দাবি 'পরিশোধ' থেকে যেত)।
--  * বেশি দিলে balance ০-র নিচে নামে না, বাড়তি টাকা
--    নতুন 'advance' ঘরে দেখা যায় (আগের ঘর বদলায়নি)।
--  * পরিশোধের তালিকায় নতুন 'is_event' ঘর — ওয়েব/অ্যাপ
--    চাইলে ইভেন্টের রসিদ আলাদা করে দেখাতে পারবে।
-- আয়-ব্যয়ের হিসাবে ইভেন্টের টাকা আয় হিসেবেই থাকে
-- (fee_payments-এ আছে বলেই) — সেখানে বদল নেই।
-- idempotent: আবার চালালেও ক্ষতি নেই।
-- ============================================================

-- ইভেন্টের পরিশোধ চিহ্নিত করার ঘর
alter table fee_payments
  add column if not exists event_claim_id uuid
    references event_fee_claims(id) on delete set null;
create index if not exists fee_payments_event_claim_idx
  on fee_payments (event_claim_id)
  where event_claim_id is not null;

-- পুরনো ইভেন্ট পরিশোধ পেছন থেকে চিহ্নিত (রসিদ নম্বর একই)
update fee_payments fp
   set event_claim_id = cl.id
  from event_fee_claims cl
 where fp.event_claim_id is null
   and cl.receipt_no <> ''
   and cl.receipt_no = fp.receipt_no
   and cl.student_id = fp.student_id
   and cl.madrasa_id = fp.madrasa_id;

-- ছাত্রের সাধারণ ফি পরিশোধ (ইভেন্ট বাদ)
create or replace function student_fee_paid(p_student_id uuid)
returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from fee_payments
   where student_id = p_student_id and event_claim_id is null
$$;
revoke execute on function student_fee_paid(uuid)
  from public, anon, authenticated;

-- ফি সারসংক্ষেপ: ছাত্রপ্রতি বকেয়া, ইভেন্ট আলাদা
create or replace function admin_fee_summary(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_month date := date_trunc('month',
                          (now() at time zone 'Asia/Dhaka')::date)::date;
        v_students int; v_due numeric; v_paid numeric;
        v_balance numeric; v_advance numeric;
        v_today_paid numeric; v_month_paid numeric;
        v_month_fee numeric; v_month_remaining numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select count(*),
         coalesce(sum(student_fee_total(st)), 0),
         coalesce(sum(student_fee_paid(st.id)), 0),
         coalesce(sum(greatest(student_fee_total(st)
                               - student_fee_paid(st.id), 0)), 0),
         coalesce(sum(greatest(student_fee_paid(st.id)
                               - student_fee_total(st), 0)), 0),
         coalesce(sum(st.monthly_fee), 0),
         coalesce(sum(greatest(st.monthly_fee - coalesce((
           select sum(fp.amount) from fee_payments fp
            where fp.student_id = st.id
              and fp.event_claim_id is null
              and fp.paid_on >= v_month
              and fp.paid_on < v_month + interval '1 month'), 0), 0)), 0)
    into v_students, v_due, v_paid, v_balance, v_advance,
         v_month_fee, v_month_remaining
    from students st
   where st.madrasa_id = a.madrasa_id and st.is_active;
  -- আজ/এই মাসের আদায়: সব টাকা (ইভেন্টসহ) — এটা আয়ের হিসাব
  select coalesce(sum(amount) filter (where paid_on = v_today), 0),
         coalesce(sum(amount) filter (where paid_on >= v_month
                                        and paid_on < v_month + interval '1 month'), 0)
    into v_today_paid, v_month_paid
    from fee_payments where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'total_students', v_students,
    'total_due', v_due, 'total_paid', v_paid,
    'balance', v_balance, 'advance', v_advance,
    'today_collected', v_today_paid,
    'month_collected', v_month_paid,
    'month_expected', v_month_fee,
    'month_remaining', v_month_remaining);
end $$;
grant execute on function admin_fee_summary(uuid)
  to anon, authenticated;

-- ছাত্রের ফি হিসাব: বাড়তি টাকা (advance) + ইভেন্ট চিহ্ন
create or replace function admin_student_fees(p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users; st students; v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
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
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;
grant execute on function admin_student_fees(uuid, uuid)
  to anon, authenticated;

-- অভিভাবকের ফি হিসাব: একই ঠিক হিসাব
create or replace function guardian_fees(p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; v_total numeric; v_paid numeric;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'fees');
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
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
        'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no,
        'is_event', fp.event_claim_id is not null)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;
grant execute on function guardian_fees(uuid, uuid)
  to anon, authenticated;

-- ইভেন্ট ফি আদায়: পরিশোধে ইভেন্টের চিহ্ন থাকবে
create or replace function admin_event_fee_collect(
  p_token uuid, p_claim_id uuid, p_action text default 'paid',
  p_method text default 'cash')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; cl event_fee_claims; e event_fees;
        v_receipt text; v_method text;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  v_method := coalesce(nullif(trim(p_method),''), 'cash');
  if v_method not in ('cash','nagad','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  select * into cl from event_fee_claims
   where id = p_claim_id and madrasa_id = a.madrasa_id for update;
  if cl.id is null then raise exception 'দাবিটা পাওয়া যায়নি।'; end if;
  select * into e from event_fees where id = cl.event_fee_id;

  if p_action = 'paid' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no,
                                'method', cl.method);
    end if;
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount,
                              paid_on, method, receipt_no, received_by,
                              event_claim_id)
    values (a.madrasa_id, cl.student_id, e.title, cl.amount,
            current_date, v_method, v_receipt, a.id, cl.id);
    update event_fee_claims
       set status = 'paid', receipt_no = v_receipt,
           paid_on = current_date, method = v_method, decided_by = a.id
     where id = cl.id;
    return jsonb_build_object('status','paid','receipt_no',v_receipt,
                              'method', v_method);
  elsif p_action = 'waived' then
    update event_fee_claims set status = 'waived', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','waived');
  elsif p_action = 'due' then
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = cl.id and status <> 'paid';
    return jsonb_build_object('status','due');
  end if;
  raise exception 'কাজটা বোঝা যায়নি।';
end $$;
grant execute on function admin_event_fee_collect(uuid, uuid, text, text)
  to anon, authenticated;

-- বিকাশ মঞ্জুর: ইভেন্টের জমা হলে পরিশোধেও ইভেন্টের চিহ্ন
create or replace function admin_decide_bkash(p_token uuid, p_id uuid,
                                              p_approve boolean,
                                              p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; b bkash_submissions; v_receipt text;
begin
  a := require_user_module(p_token, 'bkash', array['muhtamim','accountant']);
  select * into b from bkash_submissions
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending'
   for update;
  if b.id is null then
    raise exception 'জমাটা পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।';
  end if;
  if p_approve then
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount, paid_on,
                              method, receipt_no, received_by, event_claim_id)
    values (a.madrasa_id, b.student_id,
            coalesce(nullif(b.fee_title,''), 'বিকাশ ফি'), b.amount,
            current_date, 'bkash', v_receipt, a.id, b.event_claim_id);
    update bkash_submissions set status = 'approved', decided_by = a.id,
           decided_at = now(), receipt_no = v_receipt,
           decision_note = coalesce(p_note,''), screenshot_data = null
     where id = b.id;
    if b.event_claim_id is not null then
      update event_fee_claims
         set status = 'paid', receipt_no = v_receipt,
             paid_on = current_date, method = 'bkash', decided_by = a.id
       where id = b.event_claim_id and status <> 'paid';
    end if;
    return jsonb_build_object('status','approved','receipt_no',v_receipt);
  else
    update bkash_submissions set status = 'rejected', decided_by = a.id,
           decided_at = now(), decision_note = coalesce(p_note,''),
           screenshot_data = null
     where id = b.id;
    if b.event_claim_id is not null then
      update event_fee_claims set status = 'due'
       where id = b.event_claim_id and status = 'pending';
    end if;
    return jsonb_build_object('status','rejected');
  end if;
end $$;
grant execute on function admin_decide_bkash(uuid, uuid, boolean, text)
  to anon, authenticated;

-- পরিশোধ মোছা: ইভেন্টের হলে দাবি আবার বাকি হবে
create or replace function admin_delete_fee_payment(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare a admin_users; fp fee_payments;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim']);
  select * into fp from fee_payments
   where id = p_id and madrasa_id = a.madrasa_id for update;
  if fp.id is null then return; end if;
  delete from fee_payments where id = fp.id;
  if fp.event_claim_id is not null then
    update event_fee_claims
       set status = 'due', receipt_no = '', paid_on = null,
           method = '', decided_by = a.id
     where id = fp.event_claim_id and status = 'paid';
  end if;
end $$;
grant execute on function admin_delete_fee_payment(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step45' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'fee_payments'
             and column_name = 'event_claim_id') as event_claim_col,
  to_regprocedure('public.student_fee_paid(uuid)') is not null
    as paid_fn,
  to_regprocedure('public.admin_fee_summary(uuid)') is not null
    as summary_fn,
  to_regprocedure('public.admin_event_fee_collect(uuid,uuid,text,text)')
    is not null as collect_fn,
  to_regprocedure('public.admin_decide_bkash(uuid,uuid,boolean,text)')
    is not null as bkash_fn,
  to_regprocedure('public.admin_delete_fee_payment(uuid,uuid)')
    is not null as delete_fn,
  not exists (select 1 from fee_payments fp
               join event_fee_claims cl
                 on cl.receipt_no <> '' and cl.receipt_no = fp.receipt_no
                and cl.student_id = fp.student_id
              where fp.event_claim_id is null) as old_event_marked;
