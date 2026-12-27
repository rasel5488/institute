-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৫: পরিমাণ না মিললে সঠিক হিসাব জানানো
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step14.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়: amount_mismatch হলে কাস্টমার শুধু "মেলেনি" নয়,
-- অর্ডারের পরিমাণ, আসলে পাঠানো পরিমাণ (TrxID + পাঠানো নম্বর
-- মিলে যাওয়া অফিসিয়াল SMS থেকে) আর কত টাকা কম/বেশি —
-- সবই বার্তায় দেখতে পায়। অন্য সব অবস্থার বার্তা আগের মতোই।
-- ============================================================

-- অর্ডার অনুযায়ী বার্তা: amount_mismatch হলে হিসাবসহ,
-- না হলে আগের payment_status_message-ই।
create or replace function payment_order_message(p_order_id uuid)
returns text language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_sent int;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    return payment_status_message(null);
  end if;
  if o.status <> 'amount_mismatch' then
    return payment_status_message(o.status);
  end if;
  -- পাঠানো পরিমাণ: বাঁধা SMS থেকে; না থাকলে TrxID + নম্বর মিলিয়ে
  select s.parsed_amount into v_sent
    from pathangon_payment_sms s
   where s.id = o.matched_sms_id;
  if v_sent is null and o.trx_id is not null then
    select s.parsed_amount into v_sent
      from pathangon_payment_sms s
     where s.is_official and s.parsed_trx_id = o.trx_id
       and s.parsed_sender_number = o.sender_number;
  end if;
  if v_sent is null then
    return 'পাঠানো টাকার পরিমাণ অর্ডারের পরিমাণের সঙ্গে মেলেনি। '
      || 'অর্ডারের পরিমাণ ৳' || o.amount || '। আমাদের সঙ্গে যোগাযোগ করুন।';
  end if;
  if v_sent < o.amount then
    return 'পাঠানো টাকার পরিমাণ মেলেনি। অর্ডারের পরিমাণ ৳' || o.amount
      || ', আপনি পাঠিয়েছেন ৳' || v_sent
      || ' — ৳' || (o.amount - v_sent) || ' কম পাঠানো হয়েছে। '
      || 'বাকি টাকা পাঠিয়ে নতুন TrxID জমা দিন, অথবা আমাদের সঙ্গে যোগাযোগ করুন।';
  elsif v_sent > o.amount then
    return 'পাঠানো টাকার পরিমাণ মেলেনি। অর্ডারের পরিমাণ ৳' || o.amount
      || ', আপনি পাঠিয়েছেন ৳' || v_sent
      || ' — ৳' || (v_sent - o.amount) || ' বেশি পাঠানো হয়েছে। '
      || 'আমাদের সঙ্গে যোগাযোগ করুন, আমরা চালু করে দেব।';
  else
    return payment_status_message(o.status);
  end if;
end $$;

revoke execute on function payment_order_message(uuid)
  from public, anon, authenticated;

-- ---------- পাবলিক RPC: TrxID জমা (বার্তা হিসাবসহ) ----------
create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_trx text := upper(regexp_replace(coalesce(p_trx_id, ''),
                                     '[^A-Za-z0-9]', '', 'g'));
  v_sender text := payment_normalize_number(p_sender_number);
  v_status text;
begin
  if v_trx !~ '^[A-Z0-9]{6,20}$' then
    raise exception 'সঠিক TrxID দিন।';
  end if;
  if v_sender is null then
    raise exception
      'যে নম্বর থেকে টাকা পাঠিয়েছেন সেই সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;

  -- একই নম্বর + একই TrxID আবার দিলে আগের অবস্থাই ফেরত
  -- (নতুন করে কিছু হয় না); নম্বর বদলে আবার জমা দেওয়া যায়
  if o.trx_id = v_trx and o.sender_number = v_sender
     and o.status in ('matched', 'approved',
                      'amount_mismatch', 'sender_mismatch') then
    return jsonb_build_object(
      'order_id', o.id, 'status', o.status, 'amount', o.amount,
      'sender_number', o.sender_number,
      'message_bn', payment_order_message(o.id));
  end if;
  if o.status in ('matched', 'approved') then
    raise exception 'এই অর্ডারের পেমেন্ট ইতিমধ্যে যাচাই হয়ে গেছে।';
  end if;
  if o.status = 'rejected' then
    raise exception 'এই অর্ডারটি বাতিল করা হয়েছে। নতুন অর্ডার করুন।';
  end if;

  -- একই TrxID অন্য অর্ডারে চলমান/মিলে যাওয়া/অনুমোদিত থাকলে নয়।
  -- sender_mismatch অর্ডার এই তালিকায় নেই: অন্যের TrxID ভুল নম্বরে
  -- বসানো অর্ডার আসল মালিকের জমা আটকাতে পারবে না।
  if exists (select 1 from pathangon_payment_orders
              where trx_id = v_trx and id <> o.id
                and status in ('submitted', 'matched',
                               'amount_mismatch', 'approved')) then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;
  -- অফিসিয়াল SMS-টা অন্য অর্ডারে বাঁধা থাকলেও নয়
  if exists (select 1 from pathangon_payment_sms
              where is_official and parsed_trx_id = v_trx
                and matched_order_id is not null
                and matched_order_id <> o.id) then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;

  -- আগের ভুল TrxID বদলে নতুনটা বসানো যায় (submitted/amount_mismatch
  -- অবস্থায়); আগের SMS-এর বাঁধন ছাড়িয়ে দেওয়া হয়
  if o.matched_sms_id is not null then
    update pathangon_payment_sms set matched_order_id = null
     where id = o.matched_sms_id and matched_order_id = o.id;
  end if;
  update pathangon_payment_orders
     set trx_id = v_trx, sender_number = v_sender,
         status = 'submitted', matched_sms_id = null,
         updated_at = now()
   where id = o.id;

  v_status := payment_try_match(o.id);
  select subscription_extended_until into o.subscription_extended_until
    from pathangon_payment_orders where id = o.id;
  return jsonb_build_object(
    'order_id', o.id, 'status', v_status, 'amount', o.amount,
    'sender_number', v_sender,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;

-- ---------- পাবলিক RPC: অর্ডারের অবস্থা (বার্তা হিসাবসহ) ----------
create or replace function payment_order_status(p_order_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare o pathangon_payment_orders;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;
  return jsonb_build_object(
    'order_id', o.id,
    'order_code', o.order_code,
    'status', o.status,
    'amount', o.amount,
    'package', o.package,
    'billing', o.billing,
    'product', o.product,
    'order_type', o.order_type,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;

revoke execute on function payment_submit_trx(uuid, text, text) from public;
revoke execute on function payment_order_status(uuid) from public;
grant execute on function payment_submit_trx(uuid, text, text)
  to anon, authenticated;
grant execute on function payment_order_status(uuid)
  to anon, authenticated;
