-- ============================================================
-- পাঠাঙ্গন — ধাপ ১০: SMS-ডিটেক্ট পেমেন্ট (বিকাশ/নগদ)
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না। step9 আগে চালানো
-- থাকতে হবে (require_admin, super_audit_log সেখান থেকে আসে)।
--
-- যা যা যোগ হলো:
--  * পেমেন্ট অর্ডার (pathangon_payment_orders) — দাম সার্ভারেই হিসাব,
--    ক্লায়েন্টের পাঠানো amount বিশ্বাস করা হয় না
--  * মালিকের ফোন থেকে ফরোয়ার্ড হওয়া পেমেন্ট SMS
--    (pathangon_payment_sms) — শুধু অফিসিয়াল sender (bKash/16247/
--    Nagad/16167) হলেই অর্ডারের সঙ্গে মেলানো হয়
--  * SMS ফরোয়ার্ড করা ডিভাইস (pathangon_payment_devices) —
--    সিক্রেট শুধু hash (sha256) আকারে থাকে, একবারই দেখানো হয়
--  * মেলানো হয় তিনটা জিনিস একসঙ্গে: যে নম্বর থেকে টাকা পাঠানো
--    হয়েছে (কাস্টমার TrxID-এর সঙ্গে দেয়) + TrxID + পরিমাণ;
--    অন্যের TrxID বসালে নম্বর মিলবে না বলে আটকে যাবে
--  * anon RPC: payment_create_order, payment_submit_trx,
--    payment_order_status, payment_ingest_sms (ডিভাইস সিক্রেট লাগে)
--  * সুপার অ্যাডমিন RPC: super_payment_list, super_payment_decide,
--    super_payment_device_create (ভিতরে super_admin যাচাই হয়)
--  * প্রত্যেক প্রতিষ্ঠানের নির্দিষ্ট আইডি madrasas.public_code
--    (PA-1001 ধাঁচ; পুরনোগুলোতে backfill, নতুনে trigger-এ অটো)
--  * অর্ডারে product (website/app/both) ও order_type (new/renewal);
--    কোড দিয়ে renewal অর্ডার, matched/approve হলে সাবস্ক্রিপশনের
--    মেয়াদ একবারই অটো বাড়ে (monthly ১ মাস / yearly ১ বছর)
--  * anon RPC payment_lookup_institution (কোড দিয়ে নাম/ধরন),
--    প্রতিষ্ঠান অ্যাডমিনের admin_subscription_status ও
--    admin_payment_create_order (শুধু muhtamim, অর্থাৎ প্রতিষ্ঠান অ্যাডমিন)
-- টেবিলে anon/authenticated-এর সরাসরি অ্যাক্সেস নেই (RLS চালু,
-- কোনো policy নেই) — সব কাজ security definer RPC দিয়ে।
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- প্রতিষ্ঠানের নির্দিষ্ট আইডি (public_code, PA-1001 ধাঁচ) ----------
alter table madrasas add column if not exists public_code text;
create sequence if not exists pathangon_institution_code_seq start with 1001;

-- নতুন প্রতিষ্ঠান তৈরিতে (super_create_institution হোক বা অন্য পথ)
-- public_code খালি থাকলে trigger অটো বসিয়ে দেয়
create or replace function institution_public_code_assign()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare v_code text;
begin
  if new.public_code is null or trim(new.public_code) = '' then
    loop
      v_code := 'PA-' || nextval('pathangon_institution_code_seq');
      exit when not exists (select 1 from madrasas
                             where public_code = v_code and id <> new.id);
    end loop;
    new.public_code := v_code;
  else
    new.public_code := upper(trim(new.public_code));
  end if;
  return new;
end $$;
drop trigger if exists madrasas_public_code_trigger on madrasas;
create trigger madrasas_public_code_trigger
  before insert or update of public_code on madrasas
  for each row execute function institution_public_code_assign();

-- পুরনো প্রতিষ্ঠানগুলোতে backfill (তৈরির ক্রমে PA-1001 থেকে);
-- sequence-কে বিদ্যমান সর্বোচ্চ কোডের পরে বসানো হয়, যাতে
-- নতুন কোড পুরনোর সঙ্গে না মেলে। আবার চালালে কিছু বদলায় না।
do $$
declare
  r record;
  v_base int;
  v_seq_last bigint;
  v_seq_called boolean;
begin
  select coalesce(max(substring(public_code from 4)::int), 1000)
    into v_base from madrasas where public_code ~ '^PA-[0-9]+$';
  select last_value, is_called into v_seq_last, v_seq_called
    from pathangon_institution_code_seq;
  perform setval('pathangon_institution_code_seq',
                 greatest(v_base,
                          case when v_seq_called then v_seq_last
                               else v_seq_last - 1 end),
                 true);
  for r in select id from madrasas
            where public_code is null or trim(public_code) = ''
            order by created_at, id
  loop
    update madrasas
       set public_code = 'PA-' || nextval('pathangon_institution_code_seq')
     where id = r.id;
  end loop;
end $$;
create unique index if not exists madrasas_public_code_key
  on madrasas (public_code);
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'madrasas'::regclass and contype = 'c'
       and conname = 'madrasas_public_code_check'
  loop
    execute format('alter table madrasas drop constraint %I', c.conname);
  end loop;
end $$;
alter table madrasas
  add constraint madrasas_public_code_check
  check (public_code ~ '^PA-[0-9]+$');
alter table madrasas alter column public_code set not null;
revoke all on sequence pathangon_institution_code_seq
  from public, anon, authenticated;

-- ---------- টেবিল: ডিভাইস ----------
create table if not exists pathangon_payment_devices (
  id uuid primary key default gen_random_uuid(),
  name text not null default '',
  secret_hash text not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz
);
alter table pathangon_payment_devices
  add column if not exists name text not null default '';
alter table pathangon_payment_devices
  add column if not exists secret_hash text;
alter table pathangon_payment_devices
  add column if not exists active boolean not null default true;
alter table pathangon_payment_devices
  add column if not exists created_at timestamptz not null default now();
alter table pathangon_payment_devices
  add column if not exists last_seen_at timestamptz;
create unique index if not exists pathangon_payment_devices_secret_hash_key
  on pathangon_payment_devices (secret_hash);

-- ---------- টেবিল: SMS ----------
-- matched_order_id-র foreign key অর্ডার টেবিল তৈরির পর যোগ হয় (নিচে),
-- কারণ দুই টেবিল একে অপরকে নির্দেশ করে।
create table if not exists pathangon_payment_sms (
  id uuid primary key default gen_random_uuid(),
  sender text not null default '',
  body text not null default '',
  parsed_amount int,
  parsed_trx_id text,
  parsed_sender_number text,
  is_official boolean not null default false,
  received_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  matched_order_id uuid
);
alter table pathangon_payment_sms
  add column if not exists sender text not null default '';
alter table pathangon_payment_sms
  add column if not exists body text not null default '';
alter table pathangon_payment_sms add column if not exists parsed_amount int;
alter table pathangon_payment_sms add column if not exists parsed_trx_id text;
alter table pathangon_payment_sms
  add column if not exists parsed_sender_number text;
alter table pathangon_payment_sms
  add column if not exists is_official boolean not null default false;
alter table pathangon_payment_sms
  add column if not exists received_at timestamptz not null default now();
alter table pathangon_payment_sms
  add column if not exists created_at timestamptz not null default now();
alter table pathangon_payment_sms add column if not exists matched_order_id uuid;

-- একই TrxID-র অফিসিয়াল SMS দুইবার নয় (ডুপ্লিকেট ফরোয়ার্ড আটকায়)।
-- ব্যক্তিগত নম্বর থেকে আসা ভুয়া SMS এই index-এর বাইরে রাখা হয়েছে,
-- যাতে ভুয়া SMS আগে এসে আসল অফিসিয়াল SMS-কে আটকে দিতে না পারে।
create unique index if not exists pathangon_payment_sms_official_trx_key
  on pathangon_payment_sms (parsed_trx_id)
  where parsed_trx_id is not null and is_official;
create index if not exists pathangon_payment_sms_trx_idx
  on pathangon_payment_sms (parsed_trx_id)
  where parsed_trx_id is not null;
create index if not exists pathangon_payment_sms_received_idx
  on pathangon_payment_sms (received_at desc);

-- ---------- টেবিল: অর্ডার ----------
create table if not exists pathangon_payment_orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique,
  institution_id uuid
    constraint pathangon_payment_orders_institution_fk
    references madrasas(id) on delete set null,
  institution_name text not null default '',
  contact_name text not null default '',
  -- লগইন করা অ্যাডমিনের renewal অর্ডারে ফোন নাও থাকতে পারে (null)
  phone text check (phone is null or phone ~ '^01[0-9]{9}$'),
  product text not null default 'both'
    check (product in ('website', 'app', 'both')),
  order_type text not null default 'new'
    check (order_type in ('new', 'renewal')),
  package text not null check (package in ('small', 'medium', 'large')),
  billing text not null check (billing in ('monthly', 'yearly')),
  amount int not null check (amount > 0),
  trx_id text,
  -- যে নম্বর থেকে টাকা পাঠানো হয়েছে (কাস্টমার TrxID-এর সঙ্গে দেয়)
  sender_number text
    check (sender_number is null or sender_number ~ '^01[0-9]{9}$'),
  status text not null default 'created'
    check (status in ('created', 'submitted', 'matched',
                      'amount_mismatch', 'sender_mismatch',
                      'rejected', 'approved')),
  matched_sms_id uuid
    constraint pathangon_payment_orders_matched_sms_fk
    references pathangon_payment_sms(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  decided_by uuid
    constraint pathangon_payment_orders_decided_by_fk
    references admin_users(id) on delete set null,
  decided_at timestamptz,
  note text,
  subscription_applied_at timestamptz,
  subscription_extended_until date
);
alter table pathangon_payment_orders
  add column if not exists order_code text;
alter table pathangon_payment_orders
  add column if not exists institution_name text not null default '';
alter table pathangon_payment_orders
  add column if not exists contact_name text not null default '';
alter table pathangon_payment_orders add column if not exists phone text;
alter table pathangon_payment_orders add column if not exists package text;
alter table pathangon_payment_orders add column if not exists billing text;
alter table pathangon_payment_orders add column if not exists amount int;
alter table pathangon_payment_orders add column if not exists trx_id text;
alter table pathangon_payment_orders
  add column if not exists sender_number text;
alter table pathangon_payment_orders
  add column if not exists status text not null default 'created';
alter table pathangon_payment_orders add column if not exists matched_sms_id uuid;
alter table pathangon_payment_orders
  add column if not exists created_at timestamptz not null default now();
alter table pathangon_payment_orders
  add column if not exists updated_at timestamptz not null default now();
alter table pathangon_payment_orders add column if not exists decided_by uuid;
alter table pathangon_payment_orders add column if not exists decided_at timestamptz;
alter table pathangon_payment_orders add column if not exists note text;
alter table pathangon_payment_orders add column if not exists institution_id uuid;
alter table pathangon_payment_orders
  add column if not exists product text not null default 'both';
alter table pathangon_payment_orders
  add column if not exists order_type text not null default 'new';
alter table pathangon_payment_orders
  add column if not exists subscription_applied_at timestamptz;
alter table pathangon_payment_orders
  add column if not exists subscription_extended_until date;
alter table pathangon_payment_orders alter column phone drop not null;

create unique index if not exists pathangon_payment_orders_order_code_key
  on pathangon_payment_orders (order_code);
create index if not exists pathangon_payment_orders_trx_idx
  on pathangon_payment_orders (trx_id) where trx_id is not null;
create index if not exists pathangon_payment_orders_status_idx
  on pathangon_payment_orders (status, created_at desc);
create index if not exists pathangon_payment_orders_phone_idx
  on pathangon_payment_orders (phone, created_at desc);
create index if not exists pathangon_payment_orders_institution_idx
  on pathangon_payment_orders (institution_id)
  where institution_id is not null;

-- চেকগুলো নাম ধরে আবার বসানো (আগের আংশিক চালানো থাকলেও ঠিক থাকে)
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'pathangon_payment_orders'::regclass and contype = 'c'
       and conname in ('pathangon_payment_orders_phone_check',
                       'pathangon_payment_orders_package_check',
                       'pathangon_payment_orders_billing_check',
                       'pathangon_payment_orders_amount_check',
                       'pathangon_payment_orders_status_check',
                       'pathangon_payment_orders_sender_number_check',
                       'pathangon_payment_orders_product_check',
                       'pathangon_payment_orders_order_type_check')
  loop
    execute format('alter table pathangon_payment_orders drop constraint %I',
                   c.conname);
  end loop;
end $$;
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_phone_check
  check (phone is null or phone ~ '^01[0-9]{9}$');
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_product_check
  check (product in ('website', 'app', 'both'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_order_type_check
  check (order_type in ('new', 'renewal'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_package_check
  check (package in ('small', 'medium', 'large'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_billing_check
  check (billing in ('monthly', 'yearly'));
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_amount_check
  check (amount > 0);
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_sender_number_check
  check (sender_number is null or sender_number ~ '^01[0-9]{9}$');
alter table pathangon_payment_orders
  add constraint pathangon_payment_orders_status_check
  check (status in ('created', 'submitted', 'matched',
                    'amount_mismatch', 'sender_mismatch',
                    'rejected', 'approved'));

-- দুই টেবিলের পারস্পরিক foreign key (না থাকলে যোগ)
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_orders_matched_sms_fk'
                    and conrelid = 'pathangon_payment_orders'::regclass) then
    alter table pathangon_payment_orders
      add constraint pathangon_payment_orders_matched_sms_fk
      foreign key (matched_sms_id)
      references pathangon_payment_sms(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_sms_matched_order_fk'
                    and conrelid = 'pathangon_payment_sms'::regclass) then
    alter table pathangon_payment_sms
      add constraint pathangon_payment_sms_matched_order_fk
      foreign key (matched_order_id)
      references pathangon_payment_orders(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_orders_institution_fk'
                    and conrelid = 'pathangon_payment_orders'::regclass) then
    alter table pathangon_payment_orders
      add constraint pathangon_payment_orders_institution_fk
      foreign key (institution_id)
      references madrasas(id) on delete set null;
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'pathangon_payment_orders_decided_by_fk'
                    and conrelid = 'pathangon_payment_orders'::regclass) then
    alter table pathangon_payment_orders
      add constraint pathangon_payment_orders_decided_by_fk
      foreign key (decided_by)
      references admin_users(id) on delete set null;
  end if;
end $$;

-- ---------- RLS: সরাসরি টেবিল অ্যাক্সেস কারো নয় ----------
alter table pathangon_payment_orders enable row level security;
alter table pathangon_payment_sms enable row level security;
alter table pathangon_payment_devices enable row level security;
revoke all on pathangon_payment_orders from public, anon, authenticated;
revoke all on pathangon_payment_sms from public, anon, authenticated;
revoke all on pathangon_payment_devices from public, anon, authenticated;

-- ---------- সাহায্যকারী (বাইরে থেকে ডাকা যাবে না) ----------

-- মোবাইল নম্বর স্বাভাবিক করা: +8801… / 8801… / ফাঁক-ড্যাশসহ এলে
-- 01… আকারে; ঠিক আকার না হলে null
create or replace function payment_normalize_number(p_number text)
returns text language plpgsql immutable as $$
declare
  v text := regexp_replace(coalesce(p_number, ''), '[^0-9+]', '', 'g');
begin
  if v like '+880%' then
    v := '0' || substr(v, 5);
  elsif v like '8801%' and length(v) = 13 then
    v := '0' || substr(v, 4);
  end if;
  return case when v ~ '^01[0-9]{9}$' then v end;
end $$;

-- দাম সার্ভারেই ঠিক হয়; package/billing ভুল হলে null
create or replace function payment_package_amount(p_package text, p_billing text)
returns int language sql immutable as $$
  select case
    when p_package = 'small'  and p_billing = 'monthly' then 590
    when p_package = 'small'  and p_billing = 'yearly'  then 5000
    when p_package = 'medium' and p_billing = 'monthly' then 890
    when p_package = 'medium' and p_billing = 'yearly'  then 8000
    when p_package = 'large'  and p_billing = 'monthly' then 1390
    when p_package = 'large'  and p_billing = 'yearly'  then 13000
  end
$$;

create or replace function payment_status_message(p_status text)
returns text language sql immutable as $$
  select case p_status
    when 'created' then
      'অর্ডার তৈরি হয়েছে। টাকা পাঠিয়ে পাঠানো নম্বর ও TrxID দিন।'
    when 'submitted' then
      'নম্বর ও TrxID পাওয়া গেছে। পেমেন্টের SMS এলে যাচাই সম্পন্ন হবে, একটু অপেক্ষা করুন।'
    when 'matched' then
      'পেমেন্ট যাচাই সম্পন্ন হয়েছে। ধন্যবাদ!'
    when 'amount_mismatch' then
      'পাঠানো টাকার পরিমাণ অর্ডারের পরিমাণের সঙ্গে মেলেনি। আমাদের সঙ্গে যোগাযোগ করুন।'
    when 'sender_mismatch' then
      'যে নম্বর থেকে টাকা পাঠানো হয়েছে, সেই নম্বরটি মেলেনি। সঠিক নম্বর ও TrxID দিয়ে আবার জমা দিন, অথবা আমাদের সঙ্গে যোগাযোগ করুন।'
    when 'rejected' then
      'এই অর্ডারটি বাতিল করা হয়েছে। আমাদের সঙ্গে যোগাযোগ করুন।'
    when 'approved' then
      'পেমেন্ট অনুমোদন করা হয়েছে। ধন্যবাদ!'
    else 'অর্ডারের অবস্থা জানা যায়নি।'
  end
$$;

-- renewal অর্ডার matched/approved হলে প্রতিষ্ঠানের সাবস্ক্রিপশনের
-- মেয়াদ একবারই বাড়ে: max(আজ, বর্তমান মেয়াদ) থেকে monthly ১ মাস,
-- yearly ১ বছর (ঢাকার তারিখ অনুযায়ী)। subscription_applied_at
-- পতাকা দুইবার বাড়া আটকায় (matched-এর পর approve হলেও নয়)।
create or replace function payment_apply_subscription(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_until date;
begin
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null or o.order_type <> 'renewal'
     or o.institution_id is null
     or o.subscription_applied_at is not null
     or o.status not in ('matched', 'approved') then
    return;
  end if;
  update madrasas
     set subscription_until =
           (greatest(v_today, coalesce(subscription_until, v_today))
            + case when o.billing = 'yearly'
                   then interval '1 year' else interval '1 month' end)::date,
         subscription_status = 'active'
   where id = o.institution_id
   returning subscription_until into v_until;
  if v_until is null then
    return;
  end if;
  update pathangon_payment_orders
     set subscription_applied_at = now(),
         subscription_extended_until = v_until,
         updated_at = now()
   where id = o.id;
end $$;

-- অর্ডার বসানোর সাধারণ অংশ (পাবলিক ও অ্যাডমিন দুই পথেই);
-- দাম এখানেই সার্ভারে হিসাব হয়, অর্ডার কোডও এখানে তৈরি হয়
create or replace function payment_insert_order(
  p_institution_id uuid, p_institution_name text, p_contact text,
  p_phone text, p_package text, p_billing text, p_product text,
  p_order_type text, p_public_code text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_amount int := payment_package_amount(p_package, p_billing);
  v_code text;
  v_id uuid;
  v_alphabet text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  i int;
begin
  if v_amount is null then
    raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।';
  end if;
  for attempt in 1..20 loop
    v_code := 'PA-';
    for i in 1..6 loop
      v_code := v_code || substr(v_alphabet,
        1 + (get_byte(gen_random_bytes(1), 0) % length(v_alphabet)), 1);
    end loop;
    begin
      insert into pathangon_payment_orders
        (order_code, institution_id, institution_name, contact_name,
         phone, package, billing, product, order_type, amount)
      values (v_code, p_institution_id, p_institution_name, p_contact,
              p_phone, p_package, p_billing, p_product, p_order_type,
              v_amount)
      returning id into v_id;
      exit;
    exception when unique_violation then
      v_id := null;
    end;
  end loop;
  if v_id is null then
    raise exception 'অর্ডার তৈরি করা যায়নি। আবার চেষ্টা করুন।';
  end if;
  return jsonb_build_object(
    'order_id', v_id,
    'order_code', v_code,
    'amount', v_amount,
    'package', p_package,
    'billing', p_billing,
    'product', p_product,
    'order_type', p_order_type,
    'institution_id', p_institution_id,
    'public_code', p_public_code,
    'status', 'created',
    'message_bn', payment_status_message('created'));
end $$;

-- অর্ডারের trx_id দিয়ে অফিসিয়াল SMS খুঁজে মেলানোর চেষ্টা।
-- তিনটা জিনিস একসঙ্গে মিলতে হবে: পাঠানো নম্বর (অর্ডারের
-- sender_number = SMS-এর parsed_sender_number) + TrxID + পরিমাণ।
-- SMS না থাকলে 'submitted' (অপেক্ষা), নম্বর না মিললে
-- 'sender_mismatch' (SMS এই অর্ডারে বাঁধা হয় না, যাতে অন্যের
-- TrxID বসিয়ে আসল মালিককে আটকানো না যায়), পরিমাণ না মিললে
-- 'amount_mismatch', তিনটাই মিললে 'matched'।
-- অর্ডারের নতুন status ফেরত দেয়।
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
       set status = v_status, matched_sms_id = null, updated_at = now()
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
       set status = v_status, matched_sms_id = null, updated_at = now()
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
     set status = v_status, matched_sms_id = s.id, updated_at = now()
   where id = o.id;
  if v_status = 'matched' then
    perform payment_apply_subscription(o.id);
  end if;
  return v_status;
end $$;

-- সুপার অ্যাডমিনের কাজের রেকর্ড (super_audit থাকলেই লেখা হয়)
create or replace function payment_audit(p_admin admin_users, p_action text,
                                         p_details jsonb)
returns void language plpgsql security definer
set search_path = public, extensions as $$
begin
  if to_regprocedure('super_audit(admin_users,text,jsonb)') is not null then
    execute 'select super_audit($1, $2, $3)'
      using p_admin, p_action, coalesce(p_details, '{}'::jsonb);
  end if;
end $$;

-- ---------- পাবলিক RPC: অর্ডার তৈরি ----------
-- p_product: website/app/both (default both)।
-- p_institution_code দিলে renewal অর্ডার: প্রতিষ্ঠান মিলিয়ে
-- institution_id ও প্রতিষ্ঠানের আসল নাম বসে; কোড ভুল হলে এরর।
-- পুরনো ৫-প্যারামিটার ডাকও চলবে (বাকি দুটোর default আছে)।
drop function if exists
  payment_create_order(text, text, text, text, text);
create or replace function payment_create_order(
  p_institution text, p_contact text, p_phone text,
  p_package text, p_billing text,
  p_product text default 'both',
  p_institution_code text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_institution text := trim(coalesce(p_institution, ''));
  v_contact text := trim(coalesce(p_contact, ''));
  v_phone text := payment_normalize_number(p_phone);
  v_package text := lower(trim(coalesce(p_package, '')));
  v_billing text := lower(trim(coalesce(p_billing, '')));
  v_product text := lower(trim(coalesce(nullif(p_product, ''), 'both')));
  v_code text := upper(trim(coalesce(p_institution_code, '')));
  m madrasas;
begin
  if v_code <> '' then
    select * into m from madrasas where public_code = v_code;
    if m.id is null then
      raise exception 'প্রতিষ্ঠানের আইডি ঠিক নয়। আইডি যাচাই করে আবার দিন।';
    end if;
    v_institution := m.name;
  end if;
  if v_institution = '' or length(v_institution) > 200 then
    raise exception 'প্রতিষ্ঠানের নাম দিন।';
  end if;
  if v_contact = '' or length(v_contact) > 200 then
    raise exception 'যোগাযোগের ব্যক্তির নাম দিন।';
  end if;
  if v_phone is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if payment_package_amount(v_package, v_billing) is null then
    raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।';
  end if;
  if v_product not in ('website', 'app', 'both') then
    raise exception 'পণ্য ঠিক বেছে নিন (website/app/both)।';
  end if;
  return payment_insert_order(
    m.id, v_institution, v_contact, v_phone, v_package, v_billing,
    v_product,
    case when m.id is not null then 'renewal' else 'new' end,
    m.public_code);
end $$;

-- ---------- পাবলিক RPC: কোড দিয়ে প্রতিষ্ঠান খোঁজা ----------
-- শুধু নাম/ধরন/কোড; ফোন বা অন্য তথ্য নয়। ভুল কোডে found=false।
create or replace function payment_lookup_institution(p_code text)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  v_code text := upper(trim(coalesce(p_code, '')));
  m madrasas;
begin
  if v_code !~ '^PA-[0-9]+$' then
    return jsonb_build_object('found', false, 'institution_name', null,
                              'institution_type', null, 'public_code', null);
  end if;
  select * into m from madrasas where public_code = v_code;
  if m.id is null then
    return jsonb_build_object('found', false, 'institution_name', null,
                              'institution_type', null, 'public_code', null);
  end if;
  return jsonb_build_object(
    'found', true,
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code);
end $$;

-- ---------- প্রতিষ্ঠান অ্যাডমিন: সাবস্ক্রিপশনের অবস্থা ----------
-- শুধু muhtamim (প্রতিষ্ঠান অ্যাডমিন); accountant, teacher,
-- guardian ও super_admin আটকাবে
-- (require_admin সেশন ও ভূমিকা দুটোই যাচাই করে)
create or replace function admin_subscription_status(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_status text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  v_status := case
    when m.subscription_status = 'expired'
         or (m.subscription_until is not null
             and m.subscription_until < v_today)
    then 'expired' else 'active' end;
  return jsonb_build_object(
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code,
    'subscription_expires_at', m.subscription_until,
    'days_left', case when m.subscription_until is null then null
                      else m.subscription_until - v_today end,
    'status', v_status,
    'message_bn', case when v_status = 'expired'
                       then 'সাবস্ক্রিপশনের মেয়াদ শেষ। নবায়ন করুন।'
                       else 'সাবস্ক্রিপশন চালু আছে।' end);
end $$;

-- ---------- প্রতিষ্ঠান অ্যাডমিন: renewal অর্ডার ----------
create or replace function admin_payment_create_order(
  p_token uuid, p_package text, p_billing text,
  p_product text default 'both')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  v_package text := lower(trim(coalesce(p_package, '')));
  v_billing text := lower(trim(coalesce(p_billing, '')));
  v_product text := lower(trim(coalesce(nullif(p_product, ''), 'both')));
  v_phone text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  if payment_package_amount(v_package, v_billing) is null then
    raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।';
  end if;
  if v_product not in ('website', 'app', 'both') then
    raise exception 'পণ্য ঠিক বেছে নিন (website/app/both)।';
  end if;
  -- প্রতিষ্ঠানের সেটিংসে ঠিক ফোন থাকলে অর্ডারে যাবে, না হলে null
  select payment_normalize_number(phone) into v_phone
    from institution_settings where madrasa_id = m.id;
  return payment_insert_order(
    m.id, m.name,
    coalesce(nullif(trim(a.display_name), ''), a.username),
    v_phone, v_package, v_billing, v_product, 'renewal', m.public_code);
end $$;

-- ---------- পাবলিক RPC: পাঠানো নম্বর + TrxID জমা ও মেলানো ----------
-- কাস্টমার যে নম্বর থেকে টাকা পাঠিয়েছে সেই নম্বর আর TrxID দুটোই
-- দেয়; SMS-এর সঙ্গে নম্বর + TrxID + পরিমাণ তিনটাই মিললেই matched।
-- পুরনো ২-প্যারামিটার রূপ ফেলে দেওয়া হয়, যাতে নম্বর ছাড়া ডাক
-- কোনোভাবেই মেলাতে না পারে।
drop function if exists payment_submit_trx(uuid, text);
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
      'message_bn', payment_status_message(o.status));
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
    'message_bn', payment_status_message(v_status));
end $$;

-- ---------- পাবলিক RPC: অর্ডারের অবস্থা (ব্যক্তিগত তথ্য নয়) ----------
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
    'message_bn', payment_status_message(o.status));
end $$;

-- ---------- ডিভাইস RPC: SMS জমা ও মেলানো ----------
-- বিকাশ: "You have received Tk 590.00 from 01XXXXXXXXX. Fee Tk 0.00.
--         Balance Tk ... TrxID ABC123XYZ at ..."
-- নগদ:  "Money Received. Amount: Tk 590.00 Sender: 01... TxnID: ..."
create or replace function payment_ingest_sms(
  p_secret text, p_sender text, p_body text,
  p_received_at timestamptz default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_sender text := trim(coalesce(p_sender, ''));
  v_body text := coalesce(p_body, '');
  v_official boolean;
  v_amount_text text;
  v_amount numeric;
  v_parsed_amount int;
  v_trx text;
  v_sender_number text;
  v_sms_id uuid;
  o pathangon_payment_orders;
  v_status text;
  v_matched boolean := false;
  v_is_received boolean;
begin
  -- ডিভাইস সিক্রেট যাচাই (hash মিলিয়ে; active ডিভাইসই শুধু)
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

  if v_sender = '' or trim(v_body) = '' or length(v_body) > 4000 then
    raise exception 'SMS ঠিকমতো পাওয়া যায়নি।';
  end if;

  -- অফিসিয়াল sender whitelist; ব্যক্তিগত নম্বর অফিসিয়াল নয়
  v_official := lower(regexp_replace(v_sender, '[^a-zA-Z0-9]', '', 'g'))
                in ('bkash', '16247', '88016247',
                    'nagad', '16167', '88016167');

  -- পরিমাণ parse (আগে নির্দিষ্ট ধাঁচ, শেষে প্রথম Tk পরিমাণ)
  v_amount_text := coalesce(
    substring(v_body from
      '(?i)received[[:space:]]+Tk\.?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)'),
    substring(v_body from
      '(?i)amount[[:space:]]*[:\-]?[[:space:]]*Tk\.?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)'),
    substring(v_body from
      '(?i)amount[[:space:]]*[:\-]?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)[[:space:]]*Tk'),
    substring(v_body from
      '(?i)Tk\.?[[:space:]]*([0-9,]+(?:\.[0-9]{1,2})?)'));
  if v_amount_text is not null then
    v_amount := replace(v_amount_text, ',', '')::numeric;
    -- পয়সাসহ পরিমাণ পুরো টাকায় না মিললে -1, যাতে ভুল করে matched না হয়
    v_parsed_amount := case when v_amount = trunc(v_amount)
                            then v_amount::int else -1 end;
  end if;

  -- TrxID / TxnID parse
  v_trx := upper(coalesce(
    substring(v_body from
      '(?i)TrxID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})'),
    substring(v_body from
      '(?i)TxnID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})'),
    substring(v_body from
      '(?i)Transaction[[:space:]]*ID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})'),
    substring(v_body from
      '(?i)Trx[[:space:]]*ID[[:space:]]*[:\-]?[[:space:]]*([A-Za-z0-9]{6,20})')));

  -- পাঠানো নম্বর parse
  v_sender_number := coalesce(
    substring(v_body from
      '(?i)from[[:space:]]*(\+?8801[0-9]{9}|01[0-9]{9})'),
    substring(v_body from
      '(?i)sender[[:space:]]*[:\-]?[[:space:]]*(\+?8801[0-9]{9}|01[0-9]{9})'),
    substring(v_body from '(01[0-9]{9})'));
  v_sender_number := payment_normalize_number(v_sender_number);

  -- SMS জমা; একই TrxID-র অফিসিয়াল SMS আবার এলে ডুপ্লিকেট,
  -- নতুন করে মেলানো হবে না
  insert into pathangon_payment_sms
    (sender, body, parsed_amount, parsed_trx_id, parsed_sender_number,
     is_official, received_at)
  values (v_sender, v_body, v_parsed_amount, v_trx, v_sender_number,
          v_official, coalesce(p_received_at, now()))
  on conflict (parsed_trx_id)
    where parsed_trx_id is not null and is_official
    do nothing
  returning id into v_sms_id;

  if v_sms_id is null then
    select id into v_sms_id from pathangon_payment_sms
     where is_official and parsed_trx_id = v_trx;
    return jsonb_build_object(
      'ok', true, 'duplicate', true, 'sms_id', v_sms_id,
      'is_official', v_official, 'parsed_amount', v_parsed_amount,
      'parsed_trx_id', v_trx, 'parsed_sender_number', v_sender_number,
      'matched', false, 'order_id', null, 'status', null,
      'message_bn', 'এই SMS আগেই জমা হয়েছে।');
  end if;

  -- শুধু অফিসিয়াল ও টাকা-পাওয়ার (received / cash in) SMS-ই মেলে;
  -- মালিকের নিজের পাঠানো টাকার (send money/payment) SMS দিয়ে
  -- যাতে কেউ পেমেন্ট দেখাতে না পারে
  v_is_received := v_body ~* '(received|cash[[:space:]]*in)';
  if v_official and v_is_received and v_trx is not null then
    select * into o from pathangon_payment_orders
     where trx_id = v_trx and status = 'submitted'
     order by created_at
     limit 1
     for update;
    if o.id is not null then
      v_status := payment_try_match(o.id);
      v_matched := v_status = 'matched';
    end if;
  end if;

  return jsonb_build_object(
    'ok', true, 'duplicate', false, 'sms_id', v_sms_id,
    'is_official', v_official, 'parsed_amount', v_parsed_amount,
    'parsed_trx_id', v_trx, 'parsed_sender_number', v_sender_number,
    'matched', v_matched,
    'order_id', o.id,
    'status', v_status,
    'message_bn', case
      when not v_official then 'অফিসিয়াল নম্বর থেকে আসেনি, মেলানো হয়নি।'
      when not v_is_received then 'টাকা পাওয়ার SMS নয়, মেলানো হয়নি।'
      when v_status is not null then payment_status_message(v_status)
      else 'SMS জমা হয়েছে।' end);
end $$;

-- ---------- সুপার অ্যাডমিন: অর্ডার + SMS + ডিভাইস তালিকা ----------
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
        'subscription_applied_at', x.subscription_applied_at,
        'subscription_extended_until', x.subscription_extended_until,
        'matched_sms_id', x.matched_sms_id,
        'matched_sms_amount', s.parsed_amount,
        'matched_sms_sender_number', s.parsed_sender_number,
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
        'is_official', x.is_official,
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

-- ---------- সুপার অ্যাডমিন: হাতে অনুমোদন / বাতিল ----------
create or replace function super_payment_decide(
  p_token uuid, p_order_id uuid, p_decision text,
  p_note text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  o pathangon_payment_orders;
  v_decision text := lower(trim(coalesce(p_decision, '')));
  v_status text;
begin
  a := require_admin(p_token, array['super_admin']);
  if v_decision not in ('approve', 'reject') then
    raise exception 'সিদ্ধান্ত ঠিক বেছে নিন (approve/reject)।';
  end if;
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;

  v_status := case when v_decision = 'approve'
                   then 'approved' else 'rejected' end;

  if v_decision = 'reject' then
    -- বাতিল হলে SMS-এর বাঁধন ছাড়িয়ে দেওয়া হয়, যাতে আসল
    -- ক্রেতা একই TrxID দিয়ে নতুন অর্ডারে মেলাতে পারেন;
    -- রেকর্ড audit log-এ থাকে
    if o.matched_sms_id is not null then
      update pathangon_payment_sms set matched_order_id = null
       where id = o.matched_sms_id and matched_order_id = o.id;
    end if;
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           decided_by = a.id, decided_at = now(),
           note = coalesce(nullif(trim(coalesce(p_note, '')), ''), note),
           updated_at = now()
     where id = o.id;
  else
    update pathangon_payment_orders
       set status = v_status,
           decided_by = a.id, decided_at = now(),
           note = coalesce(nullif(trim(coalesce(p_note, '')), ''), note),
           updated_at = now()
     where id = o.id;
    -- অফিসিয়াল SMS থাকলে অনুমোদনের সঙ্গে বেঁধে দেওয়া হয়
    if o.trx_id is not null and o.matched_sms_id is null then
      update pathangon_payment_sms s
         set matched_order_id = o.id
       where s.is_official and s.parsed_trx_id = o.trx_id
         and s.matched_order_id is null;
      update pathangon_payment_orders x
         set matched_sms_id = s.id
        from pathangon_payment_sms s
       where x.id = o.id and s.is_official
         and s.parsed_trx_id = o.trx_id and s.matched_order_id = o.id;
    end if;
    -- renewal হলে মেয়াদ বাড়বে (আগে matched-এ বেড়ে থাকলে আর নয়)
    perform payment_apply_subscription(o.id);
  end if;

  perform payment_audit(a,
    case when v_decision = 'approve'
         then 'payment_approve' else 'payment_reject' end,
    jsonb_build_object(
      'order_id', o.id, 'order_code', o.order_code,
      'institution_name', o.institution_name, 'phone', o.phone,
      'package', o.package, 'billing', o.billing,
      'product', o.product, 'order_type', o.order_type,
      'institution_id', o.institution_id,
      'amount', o.amount, 'trx_id', o.trx_id,
      'sender_number', o.sender_number,
      'from_status', o.status, 'to_status', v_status,
      'matched_sms_id', o.matched_sms_id,
      'note', nullif(trim(coalesce(p_note, '')), '')));

  return jsonb_build_object(
    'ok', true, 'order_id', o.id, 'status', v_status,
    'message_bn', payment_status_message(v_status));
end $$;

-- ---------- সুপার অ্যাডমিন: ডিভাইস তৈরি (সিক্রেট একবারই) ----------
create or replace function super_payment_device_create(
  p_token uuid, p_name text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_name text := trim(coalesce(p_name, ''));
  v_secret text;
  v_id uuid;
begin
  a := require_admin(p_token, array['super_admin']);
  if v_name = '' or length(v_name) > 200 then
    raise exception 'ডিভাইসের নাম দিন।';
  end if;
  v_secret := 'pa_' || encode(gen_random_bytes(32), 'hex');
  insert into pathangon_payment_devices (name, secret_hash)
  values (v_name, encode(digest(v_secret, 'sha256'), 'hex'))
  returning id into v_id;

  perform payment_audit(a, 'payment_device_create',
    jsonb_build_object('device_id', v_id, 'name', v_name));

  return jsonb_build_object(
    'device_id', v_id, 'name', v_name, 'secret', v_secret,
    'message_bn',
      'সিক্রেটটি এখনই কপি করে রাখুন, পরে আর দেখা যাবে না।');
end $$;

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের তালিকায় public_code ----------
-- step9-এর super_list_madrasas হুবহু, শুধু public_code যোগ
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
      'public_code', m.public_code,
      'institution_type', m.institution_type,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status,
      'subscription_effective', case
        when m.subscription_status = 'expired'
             or (m.subscription_until is not null and m.subscription_until < current_date)
        then 'expired' else 'active' end,
      'students', (select count(*) from students st where st.madrasa_id = m.id),
      'admins', (select count(*) from admin_users au where au.madrasa_id = m.id),
      'site_template', coalesce((select site_template from institution_settings
                                  where madrasa_id = m.id),
                                 case when m.institution_type = 'school'
                                      then 'school-1' else 'madrasa-1' end),
      'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                            from madrasa_modules where madrasa_id = m.id), '{}'::jsonb))
      order by m.created_at)
    from madrasas m), '[]'::jsonb);
end $$;

-- ---------- অনুমতি: শুধু RPC execute, সাহায্যকারী নয় ----------
revoke execute on function payment_normalize_number(text)
  from public, anon, authenticated;
revoke execute on function payment_package_amount(text, text)
  from public, anon, authenticated;
revoke execute on function payment_status_message(text)
  from public, anon, authenticated;
revoke execute on function payment_try_match(uuid)
  from public, anon, authenticated;
revoke execute on function payment_audit(admin_users, text, jsonb)
  from public, anon, authenticated;
revoke execute on function payment_apply_subscription(uuid)
  from public, anon, authenticated;
revoke execute on function payment_insert_order(
  uuid, text, text, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function institution_public_code_assign()
  from public, anon, authenticated;

revoke execute on function
  payment_create_order(text, text, text, text, text, text, text)
  from public;
revoke execute on function payment_lookup_institution(text) from public;
revoke execute on function admin_subscription_status(uuid) from public;
revoke execute on function
  admin_payment_create_order(uuid, text, text, text) from public;
revoke execute on function super_list_madrasas(uuid) from public;
revoke execute on function
  payment_submit_trx(uuid, text, text) from public;
revoke execute on function payment_order_status(uuid) from public;
revoke execute on function
  payment_ingest_sms(text, text, text, timestamptz) from public;
revoke execute on function super_payment_list(uuid) from public;
revoke execute on function
  super_payment_decide(uuid, uuid, text, text) from public;
revoke execute on function
  super_payment_device_create(uuid, text) from public;

grant execute on function
  payment_create_order(text, text, text, text, text, text, text)
  to anon, authenticated;
grant execute on function payment_lookup_institution(text)
  to anon, authenticated;
grant execute on function admin_subscription_status(uuid)
  to anon, authenticated;
grant execute on function
  admin_payment_create_order(uuid, text, text, text)
  to anon, authenticated;
grant execute on function super_list_madrasas(uuid)
  to anon, authenticated;
grant execute on function payment_submit_trx(uuid, text, text)
  to anon, authenticated;
grant execute on function payment_order_status(uuid)
  to anon, authenticated;
grant execute on function
  payment_ingest_sms(text, text, text, timestamptz)
  to anon, authenticated;
grant execute on function super_payment_list(uuid)
  to anon, authenticated;
grant execute on function
  super_payment_decide(uuid, uuid, text, text)
  to anon, authenticated;
grant execute on function
  super_payment_device_create(uuid, text)
  to anon, authenticated;
