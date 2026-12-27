-- ============================================================
-- পাঠাঙ্গন — ধাপ ১১: পেমেন্ট টেস্ট লেনদেন (APK থেকে)
-- step10.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- কী হয়:
--  * APK-র টেস্ট অংশ থেকে পাঠানো নম্বর + পরিমাণ দিলে সার্ভার
--    আসল বিকাশ SMS-এর ধাঁচে একটা টেস্ট SMS তৈরি করে জমা রাখে
--    এবং একটা TrxID ফেরত দেয়। পেমেন্ট পেজে সেই নম্বর + TrxID
--    বসালে অর্ডারের পরিমাণ মিললেই matched — ঠিক আসলের মতো।
--    নম্বর বা পরিমাণ এদিক-সেদিক হলে মিলবে না।
--  * নিরাপত্তা: টেস্ট লেনদেন শুধু ডিভাইস সিক্রেট দিয়ে তৈরি হয়
--    (সিক্রেট শুধু মালিকের ফোনে)। টেস্ট SMS ও টেস্টে মেলা
--    অর্ডারে is_test = true চিহ্ন থাকে, সুপার অ্যাডমিন তালিকায়
--    "টেস্ট" দেখা যায়। আসল SMS কখনো টেস্ট বলে চিহ্নিত হয় না,
--    কারণ চিহ্নটা শুধু এই RPC-ই বসায়।
-- ============================================================

-- ---------- টেস্ট চিহ্নের কলাম ----------
alter table pathangon_payment_sms
  add column if not exists is_test boolean not null default false;
alter table pathangon_payment_orders
  add column if not exists is_test boolean not null default false;

-- ---------- মেলানো: টেস্ট SMS-এ মিললে অর্ডারেও টেস্ট চিহ্ন ----------
-- step10-এর payment_try_match হুবহু, শুধু is_test বসানো যোগ।
create or replace function payment_try_match(p_order_id uuid)
returns text language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  s pathangon_payment_sms;
  v_status text;
begin
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null or o.trx_id is null then
    return o.status;
  end if;
  if o.status in ('matched', 'approved', 'rejected') then
    return o.status;
  end if;

  select * into s from pathangon_payment_sms
   where is_official and parsed_trx_id = o.trx_id
   for update;
  if s.id is null then
    v_status := 'submitted';
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           is_test = false, updated_at = now()
     where id = o.id;
    return v_status;
  end if;

  -- এই SMS ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হলে আর মেলানো যাবে না
  if s.matched_order_id is not null and s.matched_order_id <> o.id then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;

  if o.sender_number is null or s.parsed_sender_number is null
     or s.parsed_sender_number <> o.sender_number then
    -- নম্বর মেলেনি: SMS বাঁধা হয় না, matched_sms_id-ও বসে না
    v_status := 'sender_mismatch';
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           is_test = false, updated_at = now()
     where id = o.id;
    return v_status;
  end if;

  if s.parsed_amount is not null and s.parsed_amount = o.amount then
    v_status := 'matched';
  else
    v_status := 'amount_mismatch';
  end if;
  update pathangon_payment_sms set matched_order_id = o.id where id = s.id;
  update pathangon_payment_orders
     set status = v_status, matched_sms_id = s.id,
         is_test = s.is_test, updated_at = now()
   where id = o.id;
  if v_status = 'matched' then
    perform payment_apply_subscription(o.id);
  end if;
  return v_status;
end $$;

-- ---------- ডিভাইস RPC: টেস্ট লেনদেন তৈরি ----------
-- APK-র টেস্ট অংশ ডাকে। ডিভাইস সিক্রেট যাচাই ছাড়া কিছুই হয় না।
-- সার্ভার নিজে TrxID বানায় (TEST দিয়ে শুরু, যাতে চেনা যায়) এবং
-- আসল বিকাশ SMS-এর ধাঁচে body লিখে is_test চিহ্নসহ জমা রাখে।
-- অর্ডার আগে জমা থাকলে (submitted) সঙ্গে সঙ্গে মেলানোর চেষ্টা হয়।
create or replace function payment_create_test_transaction(
  p_secret text, p_sender_number text, p_amount int)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_number text := payment_normalize_number(p_sender_number);
  v_trx text;
  v_body text;
  v_sms_id uuid;
  o pathangon_payment_orders;
  v_status text;
  v_try int := 0;
begin
  if coalesce(p_secret, '') = '' then
    raise exception 'ডিভাইস যাচাই ব্যর্থ।';
  end if;
  select * into d from pathangon_payment_devices
   where secret_hash = encode(digest(p_secret, 'sha256'), 'hex')
     and active;
  if d.id is null then
    raise exception 'ডিভাইস যাচাই ব্যর্থ।';
  end if;
  update pathangon_payment_devices set last_seen_at = now() where id = d.id;

  if v_number is null then
    raise exception
      'যে নম্বর থেকে টাকা পাঠানো হবে সেই সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 1000000 then
    raise exception 'সঠিক পরিমাণ দিন (টাকায়, ১ থেকে ১০,০০,০০০)।';
  end if;

  -- অনন্য TrxID: TEST + ৮টি অক্ষর/সংখ্যা (মোট ১২, আসল ধাঁচের মতো)
  loop
    v_try := v_try + 1;
    v_trx := 'TEST' || upper(substr(
      encode(gen_random_bytes(8), 'hex'), 1, 8));
    exit when not exists (select 1 from pathangon_payment_sms
                           where is_official and parsed_trx_id = v_trx)
          and not exists (select 1 from pathangon_payment_orders
                           where trx_id = v_trx);
    if v_try >= 20 then
      raise exception 'টেস্ট লেনদেন তৈরি করা যায়নি, আবার চেষ্টা করুন।';
    end if;
  end loop;

  v_body := '[TEST] You have received Tk '
    || to_char(p_amount, 'FM999,999,990') || '.00 from ' || v_number
    || '. Fee Tk 0.00. Balance Tk '
    || to_char(p_amount, 'FM999,999,990') || '.00. TrxID ' || v_trx
    || ' at ' || to_char(now() at time zone 'Asia/Dhaka',
                         'DD/MM/YYYY HH24:MI')
    || ' (PathAngon test transaction)';

  insert into pathangon_payment_sms
    (sender, body, parsed_amount, parsed_trx_id, parsed_sender_number,
     is_official, is_test, received_at)
  values ('bKash', v_body, p_amount, v_trx, v_number,
          true, true, now())
  returning id into v_sms_id;

  -- অর্ডার আগে জমা থাকলে এখনই মেলানোর চেষ্টা (আসল SMS-এর মতোই)
  select * into o from pathangon_payment_orders
   where trx_id = v_trx and status = 'submitted'
   order by created_at
   limit 1
   for update;
  if o.id is not null then
    v_status := payment_try_match(o.id);
  end if;

  return jsonb_build_object(
    'ok', true, 'is_test', true, 'sms_id', v_sms_id,
    'trx_id', v_trx, 'sender_number', v_number, 'amount', p_amount,
    'matched', coalesce(v_status = 'matched', false),
    'order_id', o.id, 'status', v_status,
    'message_bn',
      'টেস্ট লেনদেন তৈরি হয়েছে। পেমেন্ট পেজে এই নম্বর ও TrxID বসান; '
      || 'অর্ডারের পরিমাণ হুবহু মিললেই মিলবে।');
end $$;

-- ---------- সুপার অ্যাডমিন তালিকা: is_test যোগ ----------
-- step10-এর super_payment_list হুবহু, শুধু is_test ফিল্ড যোগ।
create or replace function super_payment_list(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return jsonb_build_object(
    'orders', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'order_code', x.order_code,
        'institution_name', x.institution_name,
        'contact_name', x.contact_name, 'phone', x.phone,
        'package', x.package, 'billing', x.billing,
        'product', x.product, 'order_type', x.order_type,
        'institution_id', x.institution_id,
        'institution_public_code', pm.public_code,
        'amount', x.amount, 'trx_id', x.trx_id,
        'sender_number', x.sender_number, 'status', x.status,
        'is_test', x.is_test,
        'subscription_applied_at', x.subscription_applied_at,
        'subscription_extended_until', x.subscription_extended_until,
        'matched_sms_id', x.matched_sms_id,
        'matched_sms_amount', s.parsed_amount,
        'matched_sms_sender_number', s.parsed_sender_number,
        'matched_sms_is_test', s.is_test,
        'created_at', x.created_at, 'updated_at', x.updated_at,
        'decided_by', x.decided_by,
        'decided_by_username', au.username,
        'decided_at', x.decided_at, 'note', x.note)
        order by x.created_at desc)
      from (select * from pathangon_payment_orders
             order by created_at desc limit 200) x
      left join pathangon_payment_sms s on s.id = x.matched_sms_id
      left join madrasas pm on pm.id = x.institution_id
      left join admin_users au on au.id = x.decided_by),
      '[]'::jsonb),
    'sms', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'sender', x.sender, 'body', x.body,
        'parsed_amount', x.parsed_amount,
        'parsed_trx_id', x.parsed_trx_id,
        'parsed_sender_number', x.parsed_sender_number,
        'is_official', x.is_official, 'is_test', x.is_test,
        'received_at', x.received_at, 'created_at', x.created_at,
        'matched_order_id', x.matched_order_id)
        order by x.received_at desc)
      from (select * from pathangon_payment_sms
             order by received_at desc limit 200) x),
      '[]'::jsonb),
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'active', x.active,
        'created_at', x.created_at, 'last_seen_at', x.last_seen_at)
        order by x.created_at desc)
      from pathangon_payment_devices x),
      '[]'::jsonb));
end $$;

-- ---------- অনুমতি ----------
revoke execute on function
  payment_create_test_transaction(text, text, int) from public;
grant execute on function
  payment_create_test_transaction(text, text, int)
  to anon, authenticated;
revoke execute on function super_payment_list(uuid) from public;
grant execute on function super_payment_list(uuid)
  to anon, authenticated;
revoke execute on function payment_try_match(uuid)
  from public, anon, authenticated;
