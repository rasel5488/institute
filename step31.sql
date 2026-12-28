-- ============================================================
-- step31: আজকের উপস্থিতি অভিভাবকের সারসংক্ষেপে + ইভেন্ট ফি
-- HM ভাইয়ের অনুমতি 2026-12-28 সন্ধ্যা।
-- ১) guardian_summary-তে today: আজ উপস্থিত/অনুপস্থিত/ছুটি/
--    এখনো হাজিরা হয়নি — প্রতি সন্তানের জন্য এক লাইনে।
-- ২) ইভেন্ট ফি: ইভেন্ট (নাম, টাকা, শেষ তারিখ, জামাত বা
--    নির্দিষ্ট ছাত্র), ছাত্রভিত্তিক দাবি, কে দিল কে বাকি,
--    অভিভাবক বিকাশ TrxID জমা দেবেন, মঞ্জুরে রসিদ।
--    টাকা/মেয়াদ প্রতিষ্ঠান বসায়, নির্দিষ্ট অঙ্ক ধরা হয়নি।
-- ============================================================

-- ---------- ১) guardian_summary: আজকের অবস্থা ----------
create or replace function guardian_summary(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  st students; v_month date; v_today date; v_exam jsonb;
  v_att boolean; v_fees boolean; v_exams boolean;
  v_today_status text;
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
                           - student_fee_paid(st.id), 0))
      end,
    'latest_exam', v_exam);
end $$;
grant execute on function guardian_summary(uuid, uuid)
  to anon, authenticated;

-- ---------- ২) ইভেন্ট ফি ----------
create table if not exists event_fees (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  title text not null,
  amount numeric(12,2) not null check (amount > 0),
  due_date date,
  class_id uuid references classes(id) on delete set null,
  note text not null default '',
  is_open boolean not null default true,
  created_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists event_fees_madrasa_idx
  on event_fees (madrasa_id, created_at desc);

create table if not exists event_fee_claims (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  event_fee_id uuid not null references event_fees(id) on delete cascade,
  student_id uuid not null references students(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  status text not null default 'due'
    check (status in ('due','pending','paid','waived')),
  receipt_no text not null default '',
  paid_on date,
  method text not null default '',
  decided_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (event_fee_id, student_id)
);
create index if not exists event_fee_claims_student_idx
  on event_fee_claims (student_id, status);

alter table bkash_submissions
  add column if not exists event_claim_id uuid
    references event_fee_claims(id) on delete set null;

-- অ্যাডমিন: ইভেন্ট তালিকা (কে দিল কে বাকি সংখ্যায়)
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

-- অ্যাডমিন: ইভেন্ট বানানো/বদলানো। নতুন ইভেন্টে জামাত বাছলে ওই
-- জামাতের সব সক্রিয় ছাত্র, না বাছলে সব ছাত্রের দাবি তৈরি হয়।
-- p.student_ids থাকলে শুধু ওই ছাত্রদের দাবি।
create or replace function admin_event_fee_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; v_title text; v_amount numeric;
  v_class uuid; v_claims int := 0;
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
    update event_fees
       set title = v_title, amount = v_amount,
           due_date = nullif(p->>'due_date','')::date,
           note = coalesce(p->>'note',''),
           is_open = coalesce((p->>'is_open')::boolean, is_open)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ইভেন্ট পাওয়া যায়নি।'; end if;
    return jsonb_build_object('id', v_id, 'claims', 0);
  end if;

  insert into event_fees (madrasa_id, title, amount, due_date,
                          class_id, note, created_by)
  values (a.madrasa_id, v_title, v_amount,
          nullif(p->>'due_date','')::date, v_class,
          coalesce(p->>'note',''), a.id)
  returning id into v_id;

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
  return jsonb_build_object('id', v_id, 'claims', v_claims);
end $$;
grant execute on function admin_event_fee_save(uuid, jsonb)
  to anon, authenticated;

-- অ্যাডমিন: ইভেন্ট মোছা (টাকা ওঠা থাকলে মোছা যাবে না, বন্ধ করুন)
create or replace function admin_event_fee_delete(
  p_token uuid, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  if exists (select 1 from event_fee_claims
              where event_fee_id = p_id and status = 'paid') then
    raise exception 'এই ইভেন্টের টাকা উঠেছে, মোছা যাবে না। বন্ধ করে দিন।';
  end if;
  delete from event_fees
   where id = p_id and madrasa_id = a.madrasa_id;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function admin_event_fee_delete(uuid, uuid)
  to anon, authenticated;

-- অ্যাডমিন: এক ইভেন্টের ছাত্রভিত্তিক তালিকা — কে দিল কে বাকি
create or replace function admin_event_fee_claims(
  p_token uuid, p_event_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', cl.id, 'student_id', cl.student_id,
             'student_name', st.name, 'student_code', st.student_code,
             'roll_no', coalesce(st.roll_no,''),
             'class_name', coalesce(c.name,''),
             'amount', cl.amount, 'status', cl.status,
             'receipt_no', cl.receipt_no, 'paid_on', cl.paid_on,
             'method', cl.method)
           order by c.sort_order, st.roll_no, st.name)
      from event_fee_claims cl
      join students st on st.id = cl.student_id
      left join classes c on c.id = st.class_id
     where cl.event_fee_id = p_event_id
       and cl.madrasa_id = a.madrasa_id), '[]'::jsonb);
end $$;
grant execute on function admin_event_fee_claims(uuid, uuid)
  to anon, authenticated;

-- অ্যাডমিন: নগদে আদায় / মওকুফ / আবার বাকি করা
create or replace function admin_event_fee_collect(
  p_token uuid, p_claim_id uuid, p_action text default 'paid')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users; cl event_fee_claims; e event_fees;
        v_receipt text;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  select * into cl from event_fee_claims
   where id = p_claim_id and madrasa_id = a.madrasa_id for update;
  if cl.id is null then raise exception 'দাবিটা পাওয়া যায়নি।'; end if;
  select * into e from event_fees where id = cl.event_fee_id;

  if p_action = 'paid' then
    if cl.status = 'paid' then
      return jsonb_build_object('status','paid',
                                'receipt_no', cl.receipt_no);
    end if;
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount,
                              paid_on, method, receipt_no, received_by)
    values (a.madrasa_id, cl.student_id, e.title, cl.amount,
            current_date, 'cash', v_receipt, a.id);
    update event_fee_claims
       set status = 'paid', receipt_no = v_receipt,
           paid_on = current_date, method = 'cash', decided_by = a.id
     where id = cl.id;
    return jsonb_build_object('status','paid','receipt_no',v_receipt);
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
grant execute on function admin_event_fee_collect(uuid, uuid, text)
  to anon, authenticated;

-- অভিভাবক: সন্তানের ইভেন্ট ফি তালিকা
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
             'paid_on', cl.paid_on)
           order by e.created_at desc)
      from event_fee_claims cl
      join event_fees e on e.id = cl.event_fee_id
     where cl.student_id = st.id), '[]'::jsonb);
end $$;
grant execute on function guardian_event_fees(uuid, uuid)
  to anon, authenticated;

-- অভিভাবক: ইভেন্ট ফির বিকাশ TrxID জমা (আগের বিকাশ পথেই)
create or replace function guardian_submit_event_bkash(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; cl event_fee_claims; e event_fees;
  v_id uuid; v_trx text;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  perform require_module(st.madrasa_id, 'bkash');
  select * into cl from event_fee_claims
   where id = nullif(p->>'claim_id','')::uuid
     and student_id = st.id for update;
  if cl.id is null then raise exception 'দাবিটা পাওয়া যায়নি।'; end if;
  if cl.status = 'paid' then
    raise exception 'এই ফি আগেই পরিশোধ হয়েছে।';
  end if;
  if cl.status = 'pending' then
    raise exception 'আপনার জমা যাচাই হচ্ছে, অপেক্ষা করুন।';
  end if;
  select * into e from event_fees where id = cl.event_fee_id;
  if not e.is_open then
    raise exception 'এই ইভেন্টের ফি নেওয়া বন্ধ আছে।';
  end if;
  v_trx := upper(trim(coalesce(p->>'trx_id','')));
  if length(v_trx) < 6 then
    raise exception 'Transaction ID ঠিকমতো লিখুন।';
  end if;
  if coalesce(p->>'screenshot_data','') not like 'data:image/%' then
    raise exception 'বিকাশের স্ক্রিনশটের ছবি দিন।';
  end if;
  if length(p->>'screenshot_data') > 500000 then
    raise exception 'স্ক্রিনশটটা অনেক বড়। আরেকবার ছোট করে দিন।';
  end if;
  if exists (select 1 from bkash_submissions
              where madrasa_id = st.madrasa_id and upper(trx_id) = v_trx
                and status in ('pending','approved')) then
    raise exception 'এই Transaction ID আগেই জমা হয়েছে।';
  end if;
  insert into bkash_submissions (madrasa_id, student_id, amount, trx_id,
                                 screenshot_data, fee_title, event_claim_id)
  values (st.madrasa_id, st.id, cl.amount, v_trx,
          p->>'screenshot_data', e.title, cl.id)
  returning id into v_id;
  update event_fee_claims set status = 'pending' where id = cl.id;
  return jsonb_build_object('id', v_id, 'status', 'pending');
end $$;
grant execute on function guardian_submit_event_bkash(uuid, jsonb)
  to anon, authenticated;

-- বিকাশ মঞ্জুর: ইভেন্টের জমা হলে দাবি পরিশোধ ধরা হয়, রসিদ একই।
-- বাতিল হলে দাবি আবার বাকি হয়ে যায়।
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
                              method, receipt_no, received_by)
    values (a.madrasa_id, b.student_id,
            coalesce(nullif(b.fee_title,''), 'বিকাশ ফি'), b.amount,
            current_date, 'bkash', v_receipt, a.id);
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

-- যাচাই
select 'step31' as step,
  to_regclass('public.event_fees') is not null as event_fees,
  to_regclass('public.event_fee_claims') is not null as claims,
  to_regprocedure('public.admin_event_fee_save(uuid,jsonb)')
    is not null as save_fn,
  to_regprocedure('public.guardian_event_fees(uuid,uuid)')
    is not null as guardian_fn,
  to_regprocedure('public.guardian_submit_event_bkash(uuid,jsonb)')
    is not null as submit_fn;
