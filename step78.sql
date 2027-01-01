-- ============================================================
-- step78: ফাঁকফোকর check (২০২৭-০১-০১) backend ঠিক
-- রিপোর্টের নম্বর অনুযায়ী:
--  ৫) Coupon used_count অর্ডার তৈরিতে নয়, পেমেন্ট মিললেই
--     (matched/approved) একবারই বাড়বে। মাঝখানে ২৪ ঘণ্টার
--     reservation ধরা হয়, যাতে সীমিত coupon একসঙ্গে অনেক
--     অর্ডারে ছাড় না পায়; ভুয়া অর্ডারের reservation নিজে
--     থেকে শেষ হয়ে যায়।
--  ৬) Anon RPC rate-limit: coupon check / অর্ডার তৈরি /
--     TrxID জমা / registration আবেদন (IP + ফোন/অর্ডারভিত্তিক)।
--  ৭) Manual approve যাচাই: SMS থাকলে sender/amount/method
--     মিলতেই হবে; SMS না মিললে কারণ (note) ছাড়া approve নয়;
--     অমিল SMS থাকলে override: দিয়ে কারণসহ তবেই।
--  ৮) payment_pending / বন্ধ / trial-শেষ প্রতিষ্ঠানে monthly
--     fee charge বসবে না (write-block তালিকায়ও যোগ)।
-- ১০) Diary/complaints module gate guardian-এর সব পথে;
--     প্রতিষ্ঠান তৈরিতে checkbox-এর modules মানা হবে।
-- ১১) Monthly fee হিসাব: ফি খাত বাদ দিয়ে মাসের পরিশোধ;
--     "মাসিক বেতন" খাতে double-count সতর্কতা; নিষ্ক্রিয়
--     ছাত্র/প্রতিষ্ঠানের মাসের backfill বন্ধ; due-day শুধু
--     মুহতামিম/হিসাবরক্ষক।
-- ১২) Group বার্তা পড়ার পথে ৭ দিনের filter (cron ছাড়াও)।
-- ১৬) Diary frame এক RPC-তে atomic save, holiday সব সারিতে;
--     guardian মন্তব্য দিনের সব সারি মিলিয়ে।
-- ১৭) Version guard: পুরনো step আবার চালালে আটকাবে
--     (step2–step77 ফাইলের মাথায়ও guard বসানো হয়েছে)।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।
-- ============================================================

-- ---------- ১৭) version guard ----------
create table if not exists pathangon_schema_version (
  id int primary key check (id = 1),
  version int not null,
  updated_at timestamptz not null default now()
);
alter table pathangon_schema_version enable row level security;
revoke all on pathangon_schema_version
  from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pathangon_schema_version
              where version > 78) then
    raise exception 'এই ডাটাবেসে আরও নতুন step চালানো আছে। পুরনো step78 আবার চালানো যাবে না।';
  end if;
end $$;

-- ---------- ৬) rate-limit-এর হিসাব ----------
create table if not exists pathangon_rpc_rate_limits (
  bucket text not null,
  key_hash text not null,
  window_start timestamptz not null,
  hit_count int not null default 0,
  primary key (bucket, key_hash, window_start)
);
create index if not exists rpc_rate_limits_window_idx
  on pathangon_rpc_rate_limits (window_start);
alter table pathangon_rpc_rate_limits enable row level security;
revoke all on pathangon_rpc_rate_limits
  from public, anon, authenticated;

-- PostgREST header থেকে client IP। x-forwarded-for-এর শেষ
-- ঠিকানাটা proxy-র বসানো, প্রথমটা client বানাতে পারে —
-- তাই শেষটাই ধরা হয়। Header না থাকলে (SQL Editor/service)
-- null, তখন IP-সীমা বসে না (সরাসরি DB access এমনিতেই
-- বিশ্বস্ত পথ; anon RPC সবসময় PostgREST দিয়েই আসে)।
create or replace function rpc_client_key()
returns text language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_headers jsonb; v_xff text; v_ip text;
begin
  begin
    v_headers := nullif(current_setting(
      'request.headers', true), '')::jsonb;
  exception when others then
    return null;
  end;
  if v_headers is null then return null; end if;
  v_xff := coalesce(v_headers->>'x-forwarded-for', '');
  if trim(v_xff) <> '' then
    v_ip := trim(split_part(v_xff, ',',
      array_length(string_to_array(v_xff, ','), 1)));
  else
    v_ip := trim(coalesce(v_headers->>'cf-connecting-ip', ''));
  end if;
  return nullif(v_ip, '');
end $$;
revoke execute on function rpc_client_key()
  from public, anon, authenticated;

create or replace function rpc_rate_limit(
  p_bucket text, p_key text, p_max int, p_window_seconds int)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare v_window timestamptz; v_count int;
begin
  if p_key is null or trim(p_key) = '' then return; end if;
  v_window := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds)
    * p_window_seconds);
  insert into pathangon_rpc_rate_limits
    (bucket, key_hash, window_start, hit_count)
  values (p_bucket, md5(p_bucket || ':' || p_key), v_window, 1)
  on conflict (bucket, key_hash, window_start)
  do update set hit_count =
    pathangon_rpc_rate_limits.hit_count + 1
  returning hit_count into v_count;
  if v_count = 1 then
    delete from pathangon_rpc_rate_limits
     where window_start < now() - interval '2 days';
  end if;
  if v_count > p_max then
    raise exception 'অনেকবার চেষ্টা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।';
  end if;
end $$;
revoke execute on function rpc_rate_limit(text, text, int, int)
  from public, anon, authenticated;

-- registration আবেদন spam: এক IP থেকে ঘণ্টায় ৫টির বেশি নয়
-- (আবেদনপ্রতি code পাঠানোর সীমা আগের মতোই আছে)।
create or replace function registration_rate_limit_guard()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
begin
  perform rpc_rate_limit('registration_ip', rpc_client_key(),
                         5, 3600);
  return new;
end $$;
revoke execute on function registration_rate_limit_guard()
  from public, anon, authenticated;
drop trigger if exists trg_registration_rate_limit
  on institution_registrations;
create trigger trg_registration_rate_limit
  before insert on institution_registrations
  for each row execute function registration_rate_limit_guard();

-- ---------- ৫) coupon: পেমেন্ট মিললেই used_count ----------
-- coupon_counted_at: এই অর্ডারের জন্য used_count বাড়ানো
-- হয়ে গেছে কিনা। Column প্রথমবার বসানোর সময় পুরনো
-- অর্ডারগুলোতে চিহ্ন বসে (ওগুলো তৈরির সময়ই গোনা হয়েছিল,
-- আবার গুনলে দ্বিগুণ হবে)। আবার চালালে backfill হবে না।
do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public'
                    and table_name = 'pathangon_payment_orders'
                    and column_name = 'coupon_counted_at') then
    alter table pathangon_payment_orders
      add column coupon_counted_at timestamptz;
    update pathangon_payment_orders
       set coupon_counted_at = created_at
     where coupon_code is not null;
  end if;
end $$;

-- সীমিত coupon-এর বাকি জায়গা: used_count + গত ২৪ ঘণ্টার
-- অপেক্ষমাণ অর্ডারের reservation।
create or replace function payment_coupon_reserved(p_code text)
returns int language sql stable security definer
set search_path = public, extensions as $$
  select count(*)::int from pathangon_payment_orders
   where coupon_code = p_code
     and coupon_counted_at is null
     and status in ('created', 'submitted',
                    'amount_mismatch', 'sender_mismatch')
     and created_at > now() - interval '24 hours'
$$;
revoke execute on function payment_coupon_reserved(text)
  from public, anon, authenticated;

-- পেমেন্ট মিললে (matched/approved) একবারই গোনা হবে।
-- Test অর্ডারে coupon পুড়বে না।
create or replace function payment_coupon_consume(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare v_code text;
begin
  update pathangon_payment_orders
     set coupon_counted_at = now()
   where id = p_order_id
     and coupon_code is not null
     and coupon_counted_at is null
     and status in ('matched', 'approved')
     and not coalesce(is_test, false)
  returning coupon_code into v_code;
  if v_code is not null then
    update pathangon_coupons
       set used_count = used_count + 1
     where code = v_code;
  end if;
end $$;
revoke execute on function payment_coupon_consume(uuid)
  from public, anon, authenticated;

-- matched অর্ডার reject হলে (subscription যোগ না হয়ে
-- থাকলে) গোনা ফেরত যাবে।
create or replace function payment_coupon_release(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare v_code text;
begin
  update pathangon_payment_orders
     set coupon_counted_at = null
   where id = p_order_id
     and coupon_code is not null
     and coupon_counted_at is not null
     and subscription_applied_at is null
  returning coupon_code into v_code;
  if v_code is not null then
    update pathangon_coupons
       set used_count = greatest(used_count - 1, 0)
     where code = v_code;
  end if;
end $$;
revoke execute on function payment_coupon_release(uuid)
  from public, anon, authenticated;

-- coupon যাচাই: rate-limit + reservation-সহ সীমা
-- (আগের payment_coupon_check হুবহু, শুধু এই দুটি যোগ)
create or replace function payment_coupon_check(p_code text,p_package text,p_billing text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c pathangon_coupons; v_code text:=upper(trim(coalesce(p_code,'')));
begin
 perform rpc_rate_limit('coupon_check_ip', rpc_client_key(), 30, 600);
 if payment_package_amount(p_package,p_billing) is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 select * into c from pathangon_coupons where code=v_code;
 if c.id is null or not c.active then return jsonb_build_object('ok',false,'message_bn','Coupon ঠিক নয়।'); end if;
 if c.expires_at<=now() then return jsonb_build_object('ok',false,'message_bn','Coupon-এর মেয়াদ শেষ।'); end if;
 if c.max_uses is not null and c.used_count + payment_coupon_reserved(c.code) >= c.max_uses then return jsonb_build_object('ok',false,'message_bn','Coupon ব্যবহার শেষ।'); end if;
 if c.package is not null and c.package<>p_package then return jsonb_build_object('ok',false,'message_bn','এই coupon এই package-এর জন্য নয়।'); end if;
 return jsonb_build_object('ok',true,'code',c.code,'amount',payment_coupon_amount(p_package,p_billing,c.discount_percent),'discount_percent',c.discount_percent,'base_amount',payment_package_amount(p_package,p_billing),'expires_at',c.expires_at,'message_bn','Coupon চালু হয়েছে।');
end $$;
grant execute on function payment_coupon_check(text,text,text) to anon,authenticated;

-- অর্ডার তৈরি: used_count আর এখানে বাড়বে না
-- (আগের payment_insert_order হুবহু, শুধু reservation-সহ
--  সীমা যাচাই আর শেষের used_count বাড়ানো বাদ)
create or replace function payment_insert_order(p_institution_id uuid,p_institution_name text,p_contact text,p_phone text,p_package text,p_billing text,p_product text,p_order_type text,p_public_code text,p_coupon text default null)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_base int:=payment_package_amount(p_package,p_billing); v_amount int; v_code text; v_id uuid; v_alphabet text:='ABCDEFGHJKMNPQRSTUVWXYZ23456789'; i int; v_coupon text:=upper(trim(coalesce(p_coupon,''))); c pathangon_coupons;
begin
 if v_base is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 v_amount:=v_base;
 if v_coupon<>'' then
  select * into c from pathangon_coupons where code=v_coupon for update;
  if c.id is null or not c.active or c.expires_at<=now() or (c.max_uses is not null and c.used_count + payment_coupon_reserved(c.code) >= c.max_uses) or (c.package is not null and c.package<>p_package) then raise exception 'Coupon ঠিক নয় বা মেয়াদ শেষ।'; end if;
  v_amount:=payment_coupon_amount(p_package,p_billing,c.discount_percent);
 end if;
 if p_institution_id is not null then
  declare v_students int; v_needed text; v_rank int:=case p_package when 'small' then 1 when 'medium' then 2 else 3 end; v_need_rank int;
  begin
   select greatest((select count(*) from students st where st.madrasa_id=p_institution_id and st.is_active),coalesce(m.student_count,0)) into v_students from madrasas m where m.id=p_institution_id;
   v_needed:=suggested_package(v_students); v_need_rank:=case v_needed when 'small' then 1 when 'medium' then 2 else 3 end;
   if v_students is not null and v_rank<v_need_rank then raise exception 'আপনার প্রতিষ্ঠানে ছাত্রসংখ্যা % জন — বড় প্যাকেজ বেছে নিন।',v_students; end if;
  end;
 end if;
 for attempt in 1..20 loop
  v_code:='PA-'; for i in 1..6 loop v_code:=v_code||substr(v_alphabet,1+(get_byte(gen_random_bytes(1),0)%length(v_alphabet)),1); end loop;
  begin
   insert into pathangon_payment_orders(order_code,institution_id,institution_name,contact_name,phone,package,billing,product,order_type,amount,base_amount,coupon_code)
   values(v_code,p_institution_id,p_institution_name,p_contact,p_phone,p_package,p_billing,p_product,p_order_type,v_amount,v_base,nullif(v_coupon,'')) returning id into v_id; exit;
  exception when unique_violation then v_id:=null; end;
 end loop;
 if v_id is null then raise exception 'অর্ডার তৈরি করা যায়নি। আবার চেষ্টা করুন।'; end if;
 return jsonb_build_object('order_id',v_id,'order_code',v_code,'amount',v_amount,'base_amount',v_base,'coupon_code',nullif(v_coupon,''),'package',p_package,'billing',p_billing,'product',p_product,'order_type',p_order_type,'institution_id',p_institution_id,'public_code',p_public_code,'status','created','message_bn',payment_status_message('created'));
end $$;
revoke execute on function payment_insert_order(uuid,text,text,text,text,text,text,text,text,text) from public,anon,authenticated;

-- public অর্ডার: rate-limit (IP ঘণ্টায় ২০, ফোন ঘণ্টায় ১০)
create or replace function payment_create_order(p_institution text,p_contact text,p_phone text,p_package text,p_billing text,p_product text default 'both',p_institution_code text default null,p_coupon text default null)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_institution text:=trim(coalesce(p_institution,'')); v_contact text:=trim(coalesce(p_contact,'')); v_phone text:=payment_normalize_number(p_phone); v_package text:=lower(trim(coalesce(p_package,''))); v_billing text:=lower(trim(coalesce(p_billing,''))); v_product text:=lower(trim(coalesce(nullif(p_product,''),'both'))); v_code text:=upper(trim(coalesce(p_institution_code,''))); m madrasas;
begin
 perform rpc_rate_limit('order_create_ip', rpc_client_key(), 20, 3600);
 if v_phone is not null then
  perform rpc_rate_limit('order_create_phone', v_phone, 10, 3600);
 end if;
 if v_code<>'' then select * into m from madrasas where public_code=v_code; if m.id is null then raise exception 'প্রতিষ্ঠানের আইডি ঠিক নয়।'; end if; v_institution:=m.name; end if;
 if v_institution='' or length(v_institution)>200 then raise exception 'প্রতিষ্ঠানের নাম দিন।'; end if;
 if v_contact='' or length(v_contact)>200 then raise exception 'যোগাযোগের ব্যক্তির নাম দিন।'; end if;
 if v_phone is null then raise exception 'সঠিক মোবাইল নম্বর দিন।'; end if;
 if payment_package_amount(v_package,v_billing) is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 if v_product not in ('website','app','both') then raise exception 'পণ্য ঠিক বেছে নিন।'; end if;
 return payment_insert_order(m.id,v_institution,v_contact,v_phone,v_package,v_billing,v_product,case when m.id is not null then 'renewal' else 'new' end,m.public_code,p_coupon);
end $$;
grant execute on function payment_create_order(text,text,text,text,text,text,text,text) to anon,authenticated;

-- SMS মিললে coupon গোনা (আগের payment_try_match হুবহু,
-- শুধু matched-এ payment_coupon_consume যোগ)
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

  if not s.is_received or s.method is null
     or (o.payment_method is not null and s.method <> o.payment_method)
     or s.received_at < o.created_at - interval '48 hours'
     or s.received_at < now() - interval '30 days'
     or s.received_at > now() + interval '10 minutes' then
    v_status := 'submitted';
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           is_test = false, updated_at = now()
     where id = o.id;
    return v_status;
  end if;

  if s.matched_order_id is not null and s.matched_order_id <> o.id then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;

  if o.sender_number is null or s.parsed_sender_number is null
     or s.parsed_sender_number <> o.sender_number then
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
    perform payment_coupon_consume(o.id);
    perform payment_apply_subscription(o.id);
  end if;
  return v_status;
end $$;
revoke execute on function payment_try_match(uuid)
  from public, anon, authenticated;

-- TrxID জমা: rate-limit (অর্ডারপ্রতি ঘণ্টায় ২০, IP ঘণ্টায় ৬০)
-- আগের payment_submit_trx হুবহু, শুধু সীমা দুটি যোগ।
create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text, p_method text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  m madrasas;
  v_trx text := upper(regexp_replace(coalesce(p_trx_id, ''),
                                     '[^A-Za-z0-9]', '', 'g'));
  v_sender text := payment_normalize_number(p_sender_number);
  v_method text := nullif(lower(trim(coalesce(p_method, ''))), '');
  v_status text;
begin
  perform rpc_rate_limit('submit_trx_order',
                         p_order_id::text, 20, 3600);
  perform rpc_rate_limit('submit_trx_ip',
                         rpc_client_key(), 60, 3600);
  if v_trx !~ '^[A-Z0-9]{6,20}$' then
    raise exception 'সঠিক TrxID দিন।';
  end if;
  if v_method is not null and v_method not in ('bkash', 'nagad') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন (বিকাশ/নগদ)।';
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

  if o.trx_id = v_trx and o.sender_number = v_sender
     and o.payment_method is not distinct from v_method
     and o.status in ('matched', 'approved',
                      'amount_mismatch', 'sender_mismatch') then
    if o.institution_id is not null then
      select * into m from madrasas where id = o.institution_id;
    end if;
    return jsonb_build_object(
      'order_id', o.id, 'status', o.status, 'amount', o.amount,
      'sender_number', o.sender_number,
      'payment_method', o.payment_method,
      'activation_status', case when m.id is null then null
        else coalesce(m.activation_status, 'live') end,
      'payment_pending', m.id is not null
        and coalesce(m.activation_status, 'live')
            = 'payment_pending',
      'website_enabled', case when m.id is null then null
        else coalesce(m.website_enabled, true) end,
      'subscription_until', case when m.id is null then null
        else m.subscription_until end,
      'subscription_extended_until', o.subscription_extended_until,
      'message_bn', payment_order_message(o.id));
  end if;
  if o.status in ('matched', 'approved') then
    raise exception 'এই অর্ডারের পেমেন্ট ইতিমধ্যে যাচাই হয়ে গেছে।';
  end if;
  if o.status = 'rejected' then
    raise exception 'এই অর্ডারটি বাতিল করা হয়েছে। নতুন অর্ডার করুন।';
  end if;

  if exists (select 1 from pathangon_payment_orders
              where trx_id = v_trx and id <> o.id
                and status in ('submitted', 'matched',
                               'amount_mismatch', 'approved')) then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;
  if exists (select 1 from pathangon_payment_sms
              where is_official and parsed_trx_id = v_trx
                and matched_order_id is not null
                and matched_order_id <> o.id) then
    raise exception 'এই TrxID ইতিমধ্যে অন্য অর্ডারে ব্যবহৃত হয়েছে।';
  end if;

  if o.matched_sms_id is not null then
    update pathangon_payment_sms set matched_order_id = null
     where id = o.matched_sms_id and matched_order_id = o.id;
  end if;
  update pathangon_payment_orders
     set trx_id = v_trx, sender_number = v_sender,
         payment_method = v_method,
         status = 'submitted', matched_sms_id = null,
         updated_at = now()
   where id = o.id;

  v_status := payment_try_match(o.id);
  select * into o from pathangon_payment_orders where id = o.id;
  if o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
  end if;
  return jsonb_build_object(
    'order_id', o.id, 'status', v_status, 'amount', o.amount,
    'sender_number', v_sender,
    'payment_method', v_method,
    'activation_status', case when m.id is null then null
      else coalesce(m.activation_status, 'live') end,
    'payment_pending', m.id is not null
      and coalesce(m.activation_status, 'live')
          = 'payment_pending',
    'website_enabled', case when m.id is null then null
      else coalesce(m.website_enabled, true) end,
    'subscription_until', case when m.id is null then null
      else m.subscription_until end,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;
revoke execute on function
  payment_submit_trx(uuid, text, text, text) from public;
grant execute on function
  payment_submit_trx(uuid, text, text, text)
  to anon, authenticated;

-- ---------- ৭) manual approve যাচাই ----------
-- আগের super_payment_decide হুবহু, বদল:
--  * approve-এ অফিসিয়াল SMS থাকলে sender/amount/method
--    তিনটাই মিলতে হবে; মিললে SMS বাঁধা হবে।
--  * SMS অমিল হলে approve আটকাবে — সত্যিই ব্যতিক্রম হলে
--    note-এ "override: কারণ" লিখলে তবেই চলবে (audit-এ থাকবে,
--    অমিল SMS বাঁধা হবে না)।
--  * SMS-ই না থাকলে/TrxID না থাকলে কারণ (note) ছাড়া
--    approve নয় — বিকাশ অ্যাপ দেখে নিশ্চিত হলে কারণ লিখুন।
--  * approve-এ coupon গোনা, reject-এ (subscription যোগ না
--    হলে) coupon গোনা ফেরত।
create or replace function super_payment_decide(
  p_token uuid, p_order_id uuid, p_decision text,
  p_note text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  o pathangon_payment_orders;
  m madrasas;
  s pathangon_payment_sms;
  v_decision text := lower(trim(coalesce(p_decision, '')));
  v_status text;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_override boolean := false;
  v_verified boolean := false;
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
  if v_decision = 'reject'
     and o.subscription_applied_at is not null then
    raise exception 'এই পেমেন্টে সাবস্ক্রিপশনের মেয়াদ ইতিমধ্যে যোগ হয়ে গেছে, তাই reject করা যাবে না। ভুল হয়ে থাকলে সাবস্ক্রিপশনের মেয়াদ হাতে ঠিক করুন।';
  end if;
  if v_decision = 'reject' and o.status = 'approved' then
    raise exception 'এই অর্ডার আগেই অনুমোদন করা হয়েছে, এখন reject করা যাবে না।';
  end if;
  if v_decision = 'reject' and o.status = 'rejected' then
    raise exception 'এই অর্ডার আগেই বাতিল করা হয়েছে।';
  end if;
  if v_decision = 'approve' and o.status = 'rejected' then
    raise exception 'বাতিল করা অর্ডার অনুমোদন করা যাবে না। নতুন অর্ডার করতে বলুন।';
  end if;

  v_status := case when v_decision = 'approve'
                   then 'approved' else 'rejected' end;
  v_override := v_note is not null
    and lower(v_note) like 'override:%'
    and length(trim(substr(v_note, 10))) >= 3;

  if v_decision = 'approve' and o.status <> 'approved' then
    -- যাচাইয়ের SMS: বাঁধা থাকলে সেটা, নইলে TrxID দিয়ে খোঁজা
    if o.matched_sms_id is not null then
      select * into s from pathangon_payment_sms
       where id = o.matched_sms_id for update;
    elsif o.trx_id is not null then
      select * into s from pathangon_payment_sms
       where is_official and parsed_trx_id = o.trx_id
       order by received_at desc limit 1 for update;
    end if;
    if s.id is not null then
      if s.matched_order_id is not null
         and s.matched_order_id <> o.id then
        raise exception 'এই TrxID-এর SMS অন্য অর্ডারে বাঁধা আছে। সেই অর্ডারটা আগে দেখুন।';
      end if;
      v_verified := s.is_official and s.is_received
        and s.parsed_trx_id is not distinct from o.trx_id
        and s.parsed_amount is not distinct from o.amount
        and (o.sender_number is null
             or s.parsed_sender_number = o.sender_number)
        and (o.payment_method is null or s.method is null
             or s.method = o.payment_method);
      if not v_verified and not v_override then
        raise exception 'SMS-এর সঙ্গে অর্ডার মেলেনি (পরিমাণ/নম্বর/মাধ্যম)। মিলিয়ে দেখুন; সত্যিই ব্যতিক্রম হলে নোটে override: লিখে কারণ দিন।';
      end if;
    elsif v_note is null then
      raise exception 'এই অর্ডারের কোনো SMS মেলেনি। বিকাশ/নগদে টাকা পাওয়া নিশ্চিত হলে নোটে কারণ লিখে অনুমোদন করুন।';
    end if;
  end if;

  if v_decision = 'reject' then
    if o.matched_sms_id is not null then
      update pathangon_payment_sms set matched_order_id = null
       where id = o.matched_sms_id and matched_order_id = o.id;
    end if;
    update pathangon_payment_orders
       set status = v_status, matched_sms_id = null,
           decided_by = a.id, decided_at = now(),
           note = coalesce(v_note, note),
           updated_at = now()
     where id = o.id;
    perform payment_coupon_release(o.id);
  else
    update pathangon_payment_orders
       set status = v_status,
           decided_by = a.id, decided_at = now(),
           note = coalesce(v_note, note),
           updated_at = now()
     where id = o.id;
    if v_verified and s.id is not null then
      update pathangon_payment_sms
         set matched_order_id = o.id
       where id = s.id and matched_order_id is null;
      update pathangon_payment_orders
         set matched_sms_id = s.id,
             is_test = coalesce(s.is_test, false),
             sender_number = coalesce(sender_number,
                                      s.parsed_sender_number),
             payment_method = coalesce(payment_method, s.method)
       where id = o.id;
    end if;
    perform payment_coupon_consume(o.id);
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
      'sms_verified', v_verified,
      'override', v_override,
      'note', v_note));

  select * into o from pathangon_payment_orders where id = o.id;
  if o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
  end if;
  return jsonb_build_object(
    'ok', true, 'order_id', o.id, 'status', v_status,
    'is_test', coalesce(o.is_test, false),
    'activation_status', case when m.id is null then null
      else coalesce(m.activation_status, 'live') end,
    'payment_pending', m.id is not null
      and coalesce(m.activation_status, 'live')
          = 'payment_pending',
    'website_enabled', case when m.id is null then null
      else coalesce(m.website_enabled, true) end,
    'subscription_until', case when m.id is null then null
      else m.subscription_until end,
    'subscription_extended_until', o.subscription_extended_until,
    'message_bn', payment_order_message(o.id));
end $$;
revoke execute on function
  super_payment_decide(uuid, uuid, text, text) from public;
grant execute on function
  super_payment_decide(uuid, uuid, text, text)
  to anon, authenticated;

-- ---------- ৮+১১) monthly fee ----------
-- charge টেবিল write-block তালিকায়: payment_pending
-- প্রতিষ্ঠানে কোনো পথেই charge বসবে না।
drop trigger if exists trg_block_pending_write
  on student_monthly_fee_charges;
create trigger trg_block_pending_write
  before insert or update or delete
  on student_monthly_fee_charges
  for each row execute function public.block_pending_write();

-- ছাত্র আবার সক্রিয় হলে নিষ্ক্রিয় মাসগুলোর charge backfill
-- হবে না: হিসাব চলতি মাস থেকে আবার শুরু।
alter table students
  add column if not exists monthly_fee_from_month date;
create or replace function student_monthly_fee_reactivate()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  if coalesce(old.is_active, false) = false
     and coalesce(new.is_active, false) = true then
    new.monthly_fee_from_month := date_trunc('month',
      (now() at time zone 'Asia/Dhaka')::date)::date;
  end if;
  return new;
end $$;
revoke execute on function student_monthly_fee_reactivate()
  from public, anon, authenticated;
drop trigger if exists trg_student_monthly_fee_reactivate
  on students;
create trigger trg_student_monthly_fee_reactivate
  before update of is_active on students
  for each row execute function student_monthly_fee_reactivate();

-- প্রতিষ্ঠান আবার চালু হলে (পেমেন্ট মিললে/সুপার চালু করলে)
-- বন্ধ থাকা মাস বাদ দিয়ে চলতি মাস থেকে charge শুরু।
create or replace function monthly_fee_activation_reset(
  p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare v_prev text := coalesce(current_setting(
  'pathangon.allow_pending_write', true), '');
begin
  if p_madrasa_id is null then return; end if;
  perform set_config('pathangon.allow_pending_write', '1', true);
  update institution_settings
     set monthly_fee_start_month = least(
       monthly_fee_start_month,
       date_trunc('month',
         (now() at time zone 'Asia/Dhaka')::date)::date)
   where madrasa_id = p_madrasa_id;
  perform set_config('pathangon.allow_pending_write', v_prev, true);
end $$;
revoke execute on function monthly_fee_activation_reset(uuid)
  from public, anon, authenticated;

-- charge বসানো: payment_pending / বন্ধ / trial-শেষ
-- প্রতিষ্ঠান বাদ; ওই সময়ের মাস পরে backfill-ও হবে না
-- (start_month এগিয়ে রাখা হয়, চালু হলে reset চলতি মাসে
-- ফেরায়)। বাকি নিয়ম আগের monthly_fee_ensure হুবহু।
create or replace function monthly_fee_ensure(
  p_madrasa_id uuid default null)
returns int language plpgsql security definer
set search_path = public as $$
declare
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_month date := date_trunc('month', v_today)::date;
  v_count int := 0;
  v_prev text := coalesce(current_setting(
    'pathangon.allow_pending_write', true), '');
begin
  -- বন্ধ থাকা প্রতিষ্ঠানের start_month পরের মাসে এগিয়ে রাখা
  perform set_config('pathangon.allow_pending_write', '1', true);
  update institution_settings s
     set monthly_fee_start_month = greatest(
       s.monthly_fee_start_month,
       (v_month + interval '1 month')::date)
    from madrasas m
   where s.madrasa_id = m.id
     and (p_madrasa_id is null or m.id = p_madrasa_id)
     and (coalesce(m.activation_status, 'live')
            = 'payment_pending'
          or not coalesce(m.is_active, true)
          or institution_trial_expired(m));
  perform set_config('pathangon.allow_pending_write', v_prev, true);

  insert into student_monthly_fee_charges
    (madrasa_id, student_id, fee_month, amount, due_day)
  select st.madrasa_id, st.id, m.fee_month::date, st.monthly_fee,
         coalesce(s.monthly_fee_due_day, 1)
    from students st
    join madrasas md on md.id = st.madrasa_id
    left join institution_settings s on s.madrasa_id = st.madrasa_id
    cross join lateral generate_series(
      greatest(date_trunc('month',
                 (st.created_at at time zone 'Asia/Dhaka')::date)::date,
               coalesce(s.monthly_fee_start_month, v_month),
               coalesce(st.monthly_fee_from_month,
                        date '1900-01-01'),
               v_month - interval '23 months'),
      v_month, interval '1 month') as m(fee_month)
   where st.is_active
     and coalesce(st.monthly_fee, 0) > 0
     and (p_madrasa_id is null or st.madrasa_id = p_madrasa_id)
     and coalesce(md.activation_status, 'live')
           <> 'payment_pending'
     and coalesce(md.is_active, true)
     and not institution_trial_expired(md)
     and v_today >= m.fee_month::date
                    + (coalesce(s.monthly_fee_due_day, 1) - 1)
  on conflict (student_id, fee_month) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke execute on function monthly_fee_ensure(uuid)
  from public, anon, authenticated;
grant execute on function monthly_fee_ensure(uuid) to service_role;

-- পেমেন্ট মিলে live হলে চলতি মাসের charge যেন বসতে পারে
-- (আগের payment_apply_subscription হুবহু, শুধু reset যোগ)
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
  if coalesce(o.is_test, false)
     or exists (select 1 from pathangon_payment_sms s
                 where s.id = o.matched_sms_id
                   and coalesce(s.is_test, false)) then
    return;
  end if;
  update madrasas
     set subscription_until =
           (greatest(v_today, coalesce(subscription_until, v_today))
            + case o.billing when 'yearly' then interval '1 year' when 'half_yearly' then interval '6 months' else interval '1 month' end)::date,
         subscription_status = 'active',
         is_trial = false,
         activation_status = 'live',
         website_enabled = case
           when coalesce(activation_status, 'live')
                  = 'payment_pending'
           then o.product in ('website', 'both')
           else website_enabled end
   where id = o.institution_id
   returning subscription_until into v_until;
  if v_until is null then
    return;
  end if;
  perform monthly_fee_activation_reset(o.institution_id);
  update pathangon_payment_orders
     set subscription_applied_at = now(),
         subscription_extended_until = v_until,
         updated_at = now()
   where id = o.id;
end $$;
revoke execute on function payment_apply_subscription(uuid)
  from public, anon, authenticated;

-- মাসভিত্তিক হিসাব: পরিশোধ আগে ভর্তি ফি ও ফি খাতে, তারপর
-- পুরনো মাস থেকে নতুন মাসে (আগে ফি খাত বাদ যেত, দুই
-- হিসাব মিলত না)। বাকি আগের breakdown হুবহু।
create or replace function student_monthly_fee_breakdown(
  p_student students)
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
                     - coalesce(p_student.admission_fee, 0)
                     - coalesce((select sum(amount) from class_fees
                                  where madrasa_id = p_student.madrasa_id
                                    and (class_id is null
                                         or class_id = p_student.class_id)), 0),
                     0);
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

-- সারসংক্ষেপের চলতি মাস বাকি: ফি খাত বাদ দিয়ে হিসাব
-- (আগের admin_fee_summary হুবহু, শুধু ওই অংশ বদল)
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
  select coalesce(sum(coalesce(ch.amount, st.monthly_fee)), 0),
         coalesce(sum(case when ch.id is null then 0
           else greatest(ch.amount - greatest(
                  student_fee_paid(st.id)
                  - coalesce(st.admission_fee, 0)
                  - coalesce((select sum(cf.amount) from class_fees cf
                               where cf.madrasa_id = st.madrasa_id
                                 and (cf.class_id is null
                                      or cf.class_id = st.class_id)), 0)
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

-- due-day: শুধু মুহতামিম/হিসাবরক্ষক (শিক্ষকের fees দায়িত্ব
-- থাকলেও তারিখ বদল নয়; panel-এ form-ও দেখানো হবে না)
create or replace function admin_set_monthly_fee_day(
  p_token uuid, p_day int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  if a.role not in ('muhtamim', 'accountant') then
    raise exception 'মাসিক বেতনের তারিখ শুধু মুহতামিম বা হিসাবরক্ষক বদলাতে পারবেন।';
  end if;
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

-- "মাসিক বেতন" জাতীয় ফি খাত: ছাত্রের মাসিক ফি আলাদা করে
-- প্রতি মাসে যোগ হয়, একই নামে খাত বানালে double-count।
-- সতর্কতা দিয়ে আটকানো হয়; নিশ্চিত হলে confirm_double_count
-- পাঠালে চলবে (panel confirm নিয়ে আবার পাঠায়)।
-- বাকি আগের admin_save_class_fee হুবহু।
create or replace function admin_save_class_fee(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
        v_class uuid := nullif(p->>'class_id','')::uuid;
begin
  a := require_user_module(p_token, 'fees',
         array['muhtamim','accountant']);
  if coalesce(trim(p->>'title'),'') = '' then
    raise exception 'ফি খাতের নাম দিন।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount < 0 then
    raise exception 'টাকার পরিমাণ ঠিক দিন।';
  end if;
  if v_class is not null and not exists (
       select 1 from classes
        where id = v_class and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if trim(p->>'title') ~* '(মাসিক\s*বেতন|মাসের\s*বেতন|monthly\s*fee)'
     and not coalesce((p->>'confirm_double_count')::boolean, false)
     and exists (select 1 from students st
                  where st.madrasa_id = a.madrasa_id
                    and st.is_active
                    and coalesce(st.monthly_fee, 0) > 0
                    and (v_class is null or st.class_id = v_class)) then
    raise exception 'সতর্কতা: ছাত্রদের মাসিক বেতন প্রতি মাসে আলাদা করে হিসাবেই যোগ হয়। এই নামে ফি খাত বানালে বেতন double-count হবে। তবু বানাতে চাইলে নিশ্চিত করুন।';
  end if;
  if nullif(p->>'id','') is null then
    insert into class_fees (madrasa_id, class_id, title, amount, sort_order)
    values (a.madrasa_id, v_class, trim(p->>'title'), v_amount,
            coalesce((select max(sort_order)+1 from class_fees
                       where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update class_fees set class_id = v_class,
           title = trim(p->>'title'), amount = v_amount
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ফি খাত পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;
grant execute on function admin_save_class_fee(uuid, jsonb)
  to anon, authenticated;

-- ---------- ১০+১৬) diary/complaints gate + atomic frame ----------
-- guardian diary: module বন্ধ থাকলে পড়া যাবে না
-- (আগের guardian_diary হুবহু, শুধু gate যোগ)
create or replace function guardian_diary(
  p_token uuid, p_student_id uuid, p_limit int default 30)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; v_limit int;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'diary');
  v_limit := least(greatest(coalesce(p_limit, 30), 1), 100);
  return coalesce((
    select jsonb_agg(x order by x.diary_date desc, x.created_at desc)
      from (
        select d.id, d.diary_date, d.subject, d.homework, d.note,
               d.holiday_closed, d.holiday_open,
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

-- guardian মন্তব্য: gate + দিনের সব সারির মন্তব্য একসঙ্গে
-- (আগে শুধু প্রথম সারির মন্তব্য দেখা যেত)
create or replace function guardian_diary_comment_save(
  p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; d diary_entries; v_body text; v_entry uuid;
  v_id uuid; v_today int; r diary_comments;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  perform require_module(st.madrasa_id, 'diary');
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
    -- বদলানো: মন্তব্য ওই দিনের যেকোনো সারিতে থাকলেও চলবে
    update diary_comments dc
       set body = v_body, updated_at = now()
      from diary_entries de
     where dc.id = (p->>'id')::uuid
       and dc.student_id = st.id
       and de.id = dc.diary_entry_id
       and de.madrasa_id = st.madrasa_id
       and de.diary_date = d.diary_date
       and diary_visible_to_student(de, st)
    returning dc.* into r;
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

create or replace function guardian_diary_comments(
  p_token uuid, p_student_id uuid, p_diary_entry_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students; d diary_entries;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'diary');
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
      join diary_entries de on de.id = c.diary_entry_id
     where c.student_id = st.id
       and de.madrasa_id = st.madrasa_id
       and de.diary_date = d.diary_date
       and diary_visible_to_student(de, st)),
    '[]'::jsonb);
end $$;
grant execute on function guardian_diary_comments(uuid, uuid, uuid)
  to anon, authenticated;

create or replace function guardian_diary_comment_delete(
  p_token uuid, p_student_id uuid, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st students; v_deleted int;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'diary');
  delete from diary_comments
   where id = p_id and student_id = st.id;
  get diagnostics v_deleted = row_count;
  if v_deleted = 0 then
    raise exception 'মন্তব্যটা পাওয়া যায়নি।';
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function
  guardian_diary_comment_delete(uuid, uuid, uuid)
  to anon, authenticated;

-- guardian অভিযোগ: module বন্ধ থাকলে জমা/পড়া নয়
-- (আগের দুটি function হুবহু, শুধু gate যোগ)
create or replace function guardian_complaint_submit(
  p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  st students; v_subject text; v_body text; v_id uuid; v_today int;
begin
  st := guardian_student(p_token, nullif(p->>'student_id','')::uuid);
  perform require_module(st.madrasa_id, 'complaints');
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

create or replace function guardian_complaints(
  p_token uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare st students;
begin
  st := guardian_student(p_token, p_student_id);
  perform require_module(st.madrasa_id, 'complaints');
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

-- diary frame atomic save: সব সারি + মোছা এক RPC-তে,
-- মাঝপথে fail হলে কিছুই save হবে না। Holiday তারিখ সব
-- সারিতেই বসবে (আগে শুধু প্রথম সারিতে যেত, প্রথম সারি
-- মুছলে তারিখ হারাত)। p: {class_id, student_id, diary_date,
-- holiday_closed, holiday_open, rows:[{id,subject,homework,
-- note}], delete_ids:[...]}
create or replace function admin_diary_save_frame(
  p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  a admin_users; r jsonb; v_ids jsonb := '[]'::jsonb;
  v_saved jsonb; v_del text;
begin
  a := require_user_module(p_token, 'diary',
         array['muhtamim','teacher']);
  if jsonb_typeof(coalesce(p->'rows', '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p->'rows', '[]'::jsonb)) = 0 then
    raise exception 'অন্তত একটা বিষয়ে আগামী দিনের পড়া লিখুন।';
  end if;
  if jsonb_array_length(p->'rows') > 30 then
    raise exception 'একবারে অনেকগুলো বিষয় দেওয়া যাবে না।';
  end if;
  for r in select * from jsonb_array_elements(p->'rows') loop
    v_saved := admin_diary_save(p_token, jsonb_build_object(
      'id', r->'id',
      'class_id', p->'class_id',
      'student_id', p->'student_id',
      'diary_date', p->'diary_date',
      'subject', coalesce(r->>'subject', ''),
      'homework', coalesce(r->>'homework', ''),
      'note', coalesce(r->>'note', ''),
      'holiday_closed', p->'holiday_closed',
      'holiday_open', p->'holiday_open'));
    v_ids := v_ids || (v_saved->'id');
  end loop;
  if jsonb_typeof(coalesce(p->'delete_ids', '[]'::jsonb)) = 'array' then
    for v_del in
      select * from jsonb_array_elements_text(p->'delete_ids')
    loop
      if v_del is not null and v_del <> '' then
        perform admin_diary_delete(p_token, v_del::uuid);
      end if;
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'ids', v_ids);
end $$;
grant execute on function admin_diary_save_frame(uuid, jsonb)
  to anon, authenticated;

-- ---------- ১২) group ৭ দিন read filter ----------
-- cron বন্ধ থাকলেও ৭ দিনের পুরনো বার্তা পড়া/unread/
-- last_message-এ আসবে না (আগের দুটি function হুবহু,
-- শুধু created_at filter যোগ)। মোছার কাজ cron-এরই থাকল।
create or replace function public.app_jamaat_groups(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v jsonb; v_madrasa uuid; v_kind text;
begin
  v := public.jamaat_group_identity(p_token);
  v_madrasa := (v->>'madrasa_id')::uuid;
  v_kind := v->>'kind';
  perform public.require_module(v_madrasa, 'jamaat_group');
  return coalesce((
    select jsonb_agg(g order by g->>'sort_order', g->>'name')
    from (
      select jsonb_build_object(
        'class_id', c.id, 'name', c.name,
        'section', coalesce(c.section,''),
        'sort_order', c.sort_order,
        'is_enabled', coalesce(gs.is_enabled, true),
        'guardians_can_post', coalesce(gs.guardians_can_post, true),
        'can_post', coalesce(gs.is_enabled, true)
          and (v_kind <> 'guardian'
               or coalesce(gs.guardians_can_post, true)),
        'member_count',
          (select count(distinct
                    right(public.normalize_mobile(st.guardian_mobile),11))
             from public.students st
            where st.madrasa_id = v_madrasa and st.is_active
              and st.class_id = c.id)
          + (select count(*) from public.teacher_classes tc
              join public.admin_users au
                on au.id = tc.admin_user_id and au.is_active
             where tc.class_id = c.id and tc.madrasa_id = v_madrasa)
          + (select count(*) from public.admin_users au
              where au.madrasa_id = v_madrasa and au.is_active
                and au.role = 'muhtamim'),
        'unread_count', (
          select count(*) from public.jamaat_group_messages msg
           where msg.class_id = c.id and msg.deleted_at is null
             and msg.created_at >= now() - interval '7 days'
             and msg.created_at > coalesce(
               (select r.last_read_at
                  from public.jamaat_group_reads r
                 where r.madrasa_id = v_madrasa
                   and r.class_id = c.id
                   and r.reader_key = v->>'reader_key'),
               '-infinity'::timestamptz)
             and not (v->>'reader_key' = case
               when msg.sender_kind = 'guardian'
                 then 'guardian:' || msg.sender_guardian_mobile
               else 'admin:' || msg.sender_admin_user_id::text end)),
        'last_message', (
          select public.jamaat_group_message_json(msg, v->>'reader_key')
            from public.jamaat_group_messages msg
           where msg.class_id = c.id
             and msg.created_at >= now() - interval '7 days'
           order by msg.created_at desc, msg.id desc limit 1)
      ) as g
      from public.classes c
      left join public.jamaat_group_settings gs
        on gs.madrasa_id = v_madrasa and gs.class_id = c.id
      where c.madrasa_id = v_madrasa
        and (coalesce(gs.is_enabled, true) or v_kind = 'muhtamim')
        and case
          when v_kind = 'muhtamim' then true
          when v_kind = 'guardian' then exists (
            select 1 from public.students st
             where st.madrasa_id = v_madrasa and st.is_active
               and st.class_id = c.id
               and right(public.normalize_mobile(st.guardian_mobile),11)
                   = v->>'guardian_mobile')
          when v_kind = 'teacher' then exists (
            select 1 from public.teacher_classes tc
             where tc.admin_user_id = (v->>'admin_user_id')::uuid
               and tc.class_id = c.id
               and tc.madrasa_id = v_madrasa)
            or exists (select 1 from public.user_module_permissions
                        where admin_user_id
                                = (v->>'admin_user_id')::uuid
                          and module_key = 'jamaat_group')
          else exists (select 1 from public.user_module_permissions
                        where admin_user_id
                                = (v->>'admin_user_id')::uuid
                          and module_key = 'jamaat_group')
        end
    ) x), '[]'::jsonb);
end $$;
grant execute on function public.app_jamaat_groups(uuid)
  to anon, authenticated;

-- ---------- বার্তা পড়া (পেছনের দিকে পেজ) ----------
-- p_before_id দিলে তার আগেরগুলো; উত্তর পুরোনো->নতুন ক্রমে।
create or replace function public.app_jamaat_messages(
  p_token uuid, p_class_id uuid,
  p_before_id uuid default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v jsonb; v_before timestamptz; v_limit int;
begin
  v := public.jamaat_group_require(p_token, p_class_id);
  v_limit := greatest(1, least(coalesce(p_limit, 50), 100));
  if p_before_id is not null then
    select created_at into v_before
      from public.jamaat_group_messages
     where id = p_before_id and class_id = p_class_id;
    if v_before is null then
      raise exception 'বার্তা পাওয়া যায়নি।';
    end if;
  end if;
  return coalesce((
    select jsonb_agg(
             public.jamaat_group_message_json(m, v->>'reader_key')
             order by m.created_at, m.id)
    from (
      select * from public.jamaat_group_messages
       where class_id = p_class_id
         and created_at >= now() - interval '7 days'
         and (v_before is null
              or (created_at, id) < (v_before, p_before_id))
       order by created_at desc, id desc
       limit v_limit
    ) m), '[]'::jsonb);
end $$;
grant execute on function
  public.app_jamaat_messages(uuid, uuid, uuid, int)
  to anon, authenticated;


-- ---------- ১০) তৈরি: checkbox modules মানা হবে ----------
-- আগের super_create_institution / super_save_madrasa হুবহু,
-- শুধু modules বাছাই মানা আর চালু করলে monthly fee reset।
create or replace function super_create_institution(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; k text;
  v_type text := coalesce(nullif(p->>'institution_type',''), 'madrasa');
  v_name text := trim(coalesce(p->>'name',''));
  v_slug text := lower(trim(coalesce(p->>'slug','')));
  v_tpl text := coalesce(nullif(p->>'site_template',''),
                         case when v_type = 'school' then 'school-1' else 'madrasa-1' end);
  v_user text := lower(trim(coalesce(p->>'admin_username','')));
  v_pin text := normalize_pin(coalesce(p->>'admin_pin',''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_type not in ('school', 'madrasa') then
    raise exception 'প্রতিষ্ঠানের ধরন ঠিক বেছে নিন (স্কুল/মাদ্রাসা)।';
  end if;
  if v_name = '' then raise exception 'প্রতিষ্ঠানের নাম দিন।'; end if;
  if v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
    raise exception 'slug ইংরেজি ছোট হাতের অক্ষর, সংখ্যা আর হাইফেন দিয়ে দিন (যেমন: darul-ulum)।';
  end if;
  if not valid_site_template(v_type, v_tpl) then
    raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  if v_user !~ '^[a-z0-9._-]{3,}$' then
    raise exception 'অ্যাডমিনের ব্যবহারকারীর নাম ইংরেজিতে কমপক্ষে ৩ অক্ষরের দিন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then
    raise exception 'অ্যাডমিনের PIN কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  insert into madrasas (slug, name, institution_type,
                        subscription_until, subscription_status, is_trial)
  values (v_slug, v_name, v_type,
          case when coalesce((p->>'is_trial')::boolean, false)
               then (now() at time zone 'Asia/Dhaka')::date + 6
               else nullif(p->>'subscription_until','')::date end,
          case when coalesce((p->>'is_trial')::boolean, false) then 'active'
               when p->>'subscription_status' in ('active','expired')
               then p->>'subscription_status' else 'active' end,
          coalesce((p->>'is_trial')::boolean, false))
  returning id into v_id;
  insert into institution_settings (madrasa_id, name, site_template)
  values (v_id, v_name, v_tpl);
  insert into sms_settings (madrasa_id) values (v_id)
  on conflict (madrasa_id) do nothing;
  foreach k in array all_module_keys() loop
    insert into madrasa_modules values (
      v_id, k,
      -- step47: CORE মডিউল সবসময় চালু (ফর্মে fees বাদ গেলেও
      -- নতুন প্রতিষ্ঠানে ফি বন্ধ হয়ে তৈরি হবে না)
      -- step78: ফর্মে checkbox-এ যা বাছা হয়েছে তাই হবে
      -- (diary/complaints-সহ); modules না পাঠালে আগের
      -- default (মূল অংশ + diary/complaints চালু)
      case when (p->'modules') ? k
             then coalesce((p->'modules'->>k)::boolean, false)
           when k in ('attendance','fees','notices','teachers',
                      'diary','complaints') then true
           else false end);
  end loop;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (v_id, v_user, coalesce(nullif(trim(p->>'admin_display_name'),''), v_name),
          'muhtamim', crypt(v_pin, gen_salt('bf')));
  perform super_audit(a, 'institution_create', jsonb_build_object(
    'madrasa_id', v_id, 'slug', v_slug, 'name', v_name,
    'institution_type', v_type, 'site_template', v_tpl, 'admin_username', v_user));
  return jsonb_build_object('id', v_id, 'slug', v_slug);
exception when unique_violation then
  raise exception 'এই slug বা ব্যবহারকারীর নাম আগেই আছে। অন্য slug/নাম দিন।';
end $$;
grant execute on function super_create_institution(uuid, jsonb)
  to anon, authenticated;

create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; k text; v_type text; v_tpl text; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  perform set_config('pathangon.allow_pending_write', '1', true);
  if nullif(p->>'id','') is null then
    -- পুরনো পথে তৈরি: মূল অংশ চালু, বাকি বন্ধ
    v_type := coalesce(nullif(p->>'institution_type',''), 'madrasa');
    if v_type not in ('school', 'madrasa') then
      raise exception 'প্রতিষ্ঠানের ধরন ঠিক বেছে নিন (স্কুল/মাদ্রাসা)।';
    end if;
    v_tpl := coalesce(nullif(p->>'site_template',''),
                      case when v_type = 'school' then 'school-1' else 'madrasa-1' end);
    if not valid_site_template(v_type, v_tpl) then
      raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
    end if;
    if trim(coalesce(p->>'name','')) = '' then raise exception 'প্রতিষ্ঠানের নাম দিন।'; end if;
    if lower(trim(coalesce(p->>'slug',''))) !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then
      raise exception 'slug ইংরেজি ছোট হাতের অক্ষর, সংখ্যা আর হাইফেন দিয়ে দিন।';
    end if;
    insert into madrasas (slug, name, institution_type)
    values (lower(trim(p->>'slug')), trim(p->>'name'), v_type)
    returning id into v_id;
    insert into institution_settings (madrasa_id, name, site_template)
    values (v_id, trim(p->>'name'), v_tpl);
    insert into sms_settings (madrasa_id) values (v_id)
    on conflict (madrasa_id) do nothing;
    foreach k in array all_module_keys() loop
      insert into madrasa_modules values (v_id, k,
        case when (p->'modules') ? k
               then coalesce((p->'modules'->>k)::boolean, false)
             else k in ('attendance','fees','notices','teachers',
                        'diary','complaints') end);
    end loop;
    perform super_audit(a, 'institution_create', jsonb_build_object(
      'madrasa_id', v_id, 'slug', lower(trim(p->>'slug')),
      'name', trim(p->>'name'), 'institution_type', v_type, 'site_template', v_tpl));
  else
    v_id := (p->>'id')::uuid;
    select * into m from madrasas where id = v_id;
    if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
    if (p ? 'institution_type') and coalesce(p->>'institution_type','') not in ('school','madrasa') then
      raise exception 'প্রতিষ্ঠানের ধরন ঠিক বেছে নিন (স্কুল/মাদ্রাসা)।';
    end if;
    if (p ? 'subscription_status')
       and coalesce(p->>'subscription_status','') not in ('active','expired') then
      raise exception 'সাবস্ক্রিপশনের অবস্থা ঠিক বেছে নিন।';
    end if;
    update madrasas set
      name = coalesce(nullif(trim(p->>'name'),''), name),
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      institution_type = coalesce(nullif(p->>'institution_type',''), institution_type),
      subscription_until = case
                                when coalesce((p->>'is_trial')::boolean, false)
                                then (now() at time zone 'Asia/Dhaka')::date + 6
                                when p ? 'subscription_until'
                                then nullif(p->>'subscription_until','')::date
                                else subscription_until end,
      subscription_status = case
                                when coalesce((p->>'is_trial')::boolean, false)
                                then 'active'
                                else coalesce(nullif(p->>'subscription_status',''), subscription_status) end,
      is_trial = case when p ? 'is_trial'
                      then coalesce((p->>'is_trial')::boolean, false)
                      when p ? 'subscription_until' then false
                      else is_trial end
     where id = v_id
     returning * into m;
    if nullif(trim(p->>'name'),'') is not null then
      update institution_settings set name = trim(p->>'name'), updated_at = now()
       where madrasa_id = v_id;
    end if;
    if p ? 'site_template' then
      if not valid_site_template(m.institution_type, p->>'site_template') then
        raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
      end if;
      insert into institution_settings (madrasa_id, site_template)
      values (v_id, p->>'site_template')
      on conflict (madrasa_id) do update
        set site_template = excluded.site_template, updated_at = now();
    elsif (p ? 'institution_type') then
      -- ধরন বদলালে আগের টেমপ্লেট না মিললে ওই ধরনের টেমপ্লেট ১ বসবে
      update institution_settings
         set site_template = case when m.institution_type = 'school'
                                  then 'school-1' else 'madrasa-1' end,
             updated_at = now()
       where madrasa_id = v_id
         and not valid_site_template(m.institution_type, site_template);
    end if;
    if not m.is_active then
      delete from sessions where madrasa_id = v_id;
    end if;
    if m.is_active
       and coalesce(m.activation_status, 'live')
             <> 'payment_pending' then
      perform monthly_fee_activation_reset(v_id);
    end if;
    perform super_audit(a, 'institution_update', jsonb_build_object(
      'madrasa_id', v_id, 'slug', m.slug, 'name', m.name,
      'institution_type', m.institution_type, 'is_active', m.is_active,
      'subscription_until', m.subscription_until,
      'subscription_status', m.subscription_status));
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;
revoke execute on function super_save_madrasa(uuid, jsonb) from public;
grant execute on function super_save_madrasa(uuid, jsonb)
  to anon, authenticated;

-- ---------- version বসানো + যাচাই ----------
insert into pathangon_schema_version (id, version)
values (1, 78)
on conflict (id) do update
  set version = greatest(pathangon_schema_version.version, 78),
      updated_at = now();

notify pgrst, 'reload schema';

select 'step78' as step,
  (select version from pathangon_schema_version where id = 1) >= 78
    as version_78,
  exists (select 1 from information_schema.columns
           where table_name = 'pathangon_payment_orders'
             and column_name = 'coupon_counted_at')
    as coupon_counted_col,
  pg_get_functiondef('public.payment_insert_order(uuid,text,text,text,text,text,text,text,text,text)'
    ::regprocedure) not like '%used_count=used_count+1%'
    as coupon_not_burned_on_order,
  pg_get_functiondef('public.payment_try_match(uuid)'
    ::regprocedure) like '%payment_coupon_consume%'
    as coupon_consume_on_match,
  pg_get_functiondef('public.payment_coupon_check(text,text,text)'
    ::regprocedure) like '%rpc_rate_limit%'
    as coupon_rate_limit,
  pg_get_functiondef('public.payment_create_order(text,text,text,text,text,text,text,text)'
    ::regprocedure) like '%rpc_rate_limit%'
    as order_rate_limit,
  pg_get_functiondef('public.super_payment_decide(uuid,uuid,text,text)'
    ::regprocedure) like '%override:%'
    as manual_approve_verify,
  exists (select 1 from pg_trigger
           where tgname = 'trg_block_pending_write'
             and tgrelid = 'public.student_monthly_fee_charges'::regclass
             and not tgisinternal)
    as pending_charge_block,
  pg_get_functiondef('public.monthly_fee_ensure(uuid)'
    ::regprocedure) like '%payment_pending%'
    as ensure_skips_pending,
  pg_get_functiondef('public.guardian_diary(uuid,uuid,int)'
    ::regprocedure) like '%require_module%diary%'
    as guardian_diary_gate,
  pg_get_functiondef('public.guardian_complaint_submit(uuid,jsonb)'
    ::regprocedure) like '%require_module%complaints%'
    as guardian_complaint_gate,
  to_regprocedure('public.admin_diary_save_frame(uuid,jsonb)')
    is not null as diary_frame_fn,
  pg_get_functiondef('public.app_jamaat_messages(uuid,uuid,uuid,int)'
    ::regprocedure) like '%7 days%'
    as group_read_filter,
  pg_get_functiondef('public.admin_save_class_fee(uuid,jsonb)'
    ::regprocedure) like '%double-count%'
    as fee_double_count_warn,
  not has_function_privilege('anon',
    'public.rpc_rate_limit(text,text,int,int)', 'execute')
    as rate_limit_helper_blocked,
  not has_function_privilege('anon',
    'public.payment_coupon_consume(uuid)', 'execute')
    as coupon_consume_blocked;
