-- ============================================================
-- step32: টাকা আদায়ের মাধ্যম — ক্যাশ, নগদ, বিকাশ, ব্যাংক
-- HM ভাইয়ের নির্দেশ 2026-12-28 সন্ধ্যা।
-- ফি আদায়, ইভেন্ট ফি আদায় ও দাতার টাকায় মাধ্যম বাছা যাবে।
-- আগের রেকর্ড যেমন আছে তেমনই থাকবে (মাধ্যম বদলানো হয় না)।
-- ============================================================

-- মাধ্যমের তালিকায় 'nagad' যোগ (আগের check বদলে নতুন)
alter table fee_payments drop constraint if exists fee_payments_method_check;
alter table fee_payments add constraint fee_payments_method_check
  check (method in ('cash','nagad','bkash','bank'));
alter table donations drop constraint if exists donations_method_check;
alter table donations add constraint donations_method_check
  check (method in ('cash','nagad','bkash','bank'));
alter table event_fee_claims drop constraint if exists event_fee_claims_method_check;
alter table event_fee_claims add constraint event_fee_claims_method_check
  check (method in ('','cash','nagad','bkash','bank'));

-- ফি আদায়: p.method-এ cash/nagad/bkash/bank
create or replace function admin_record_fee_payment(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text; v_amount numeric;
        v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'কোন খাতে টাকা নিচ্ছেন লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','nagad','bkash','bank') then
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
    'photo_data', st.photo_data,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

grant execute on function admin_record_fee_payment(uuid, jsonb)
  to anon, authenticated;

-- দাতার টাকা: p.method-এ cash/nagad/bkash/bank
create or replace function admin_record_donation(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; d donors; v_id uuid; v_receipt text;
        v_amount numeric; v_name text; v_date date;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  if coalesce(p->>'fund','') not in ('zakat','sadaqah','lillah','general') then
    raise exception 'অনুদানের খাত বেছে নিন (যাকাত/সদকা/লিল্লাহ/সাধারণ)।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','nagad','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  if nullif(p->>'donor_id','') is not null then
    select * into d from donors
     where id = (p->>'donor_id')::uuid and madrasa_id = a.madrasa_id;
    if d.id is null then raise exception 'দাতা পাওয়া যায়নি।'; end if;
    v_name := d.name;
  else
    v_name := coalesce(nullif(trim(p->>'donor_name'),''), 'নাম প্রকাশে অনিচ্ছুক');
  end if;
  v_date := coalesce(nullif(p->>'donated_on','')::date, current_date);
  v_receipt := 'D-' || lpad(nextval('donation_receipt_seq')::text, 6, '0');
  insert into donations (madrasa_id, donor_id, donor_name, fund, amount, donated_on,
                         receipt_no, method, note, received_by)
  values (a.madrasa_id, d.id, v_name, p->>'fund', v_amount, v_date,
          v_receipt, coalesce(p->>'method','cash'), coalesce(p->>'note',''), a.id)
  returning id into v_id;
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt, 'donor_name', v_name,
    'donor_mobile', coalesce(d.mobile,''),
    'fund', p->>'fund', 'amount', v_amount, 'donated_on', v_date,
    'method', coalesce(p->>'method','cash'), 'note', coalesce(p->>'note',''));
end $$;

grant execute on function admin_record_donation(uuid, jsonb)
  to anon, authenticated;

-- ইভেন্ট ফি আদায়: p_method-এ মাধ্যম (না দিলে cash, আগের ডাকও চলবে)
drop function if exists admin_event_fee_collect(uuid, uuid, text);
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
                              paid_on, method, receipt_no, received_by)
    values (a.madrasa_id, cl.student_id, e.title, cl.amount,
            current_date, v_method, v_receipt, a.id);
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

-- অভিভাবকের ইভেন্ট ফি তালিকায় মাধ্যমও যাবে (রসিদে দেখানোর জন্য)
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
select 'step32' as step,
  to_regprocedure('public.admin_record_fee_payment(uuid,jsonb)')
    is not null as fee_fn,
  to_regprocedure('public.admin_record_donation(uuid,jsonb)')
    is not null as donation_fn,
  to_regprocedure('public.admin_event_fee_collect(uuid,uuid,text,text)')
    is not null as collect_fn,
  exists (select 1 from pg_constraint
           where conname = 'fee_payments_method_check'
             and pg_get_constraintdef(oid) like '%nagad%') as fee_nagad,
  exists (select 1 from pg_constraint
           where conname = 'donations_method_check'
             and pg_get_constraintdef(oid) like '%nagad%') as don_nagad;
