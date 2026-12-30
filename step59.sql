-- step59: registration ধাপ ৪ — পেমেন্ট মিললে প্রতিষ্ঠান live,
-- ওয়েবসাইট চালু/বন্ধ ও টেমপ্লেট বাছাই
-- (local তৈরি; live চালানো হয়নি)
-- নিয়ম: payment_pending প্রতিষ্ঠানের মোহতামিম নিজের token দিয়ে
-- renewal অর্ডার করবেন (admin_payment_create_order আগের মতোই
-- প্রতিষ্ঠান-বাঁধা)। অফিসিয়াল SMS-এর সঙ্গে পাঠানো নম্বর + TrxID
-- + পরিমাণ তিনটাই মিললে (matched) অথবা সুপার অ্যাডমিন হাতে
-- অনুমোদন করলে (approved) একবারই সাবস্ক্রিপশনের মেয়াদ বাড়বে,
-- activation_status='live' হবে, আর পণ্য অনুযায়ী ওয়েবসাইট
-- চালু/বন্ধ বসবে (website/both = চালু, app = বন্ধ)।
-- পরিমাণ/নম্বর না মিললে বা একই TrxID অন্য অর্ডারে থাকলে আগের
-- আটকই থাকবে, প্রতিষ্ঠান payment_pending-ই থাকবে।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।

-- ---------- নতুন column: ওয়েবসাইট চালু কিনা ----------
alter table public.madrasas
  add column if not exists website_enabled boolean
    not null default true;

-- ---------- পেমেন্ট মিললে: মেয়াদ + live + ওয়েবসাইট ----------
-- আগের payment_apply_subscription হুবহু, শুধু activation
-- live করা, is_trial তোলা ও পণ্য অনুযায়ী website_enabled
-- বসানো যোগ। subscription_applied_at পতাকা দুইবার মেয়াদ
-- বাড়া আটকায় (matched-এর পর approve হলেও নয়)।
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
         subscription_status = 'active',
         is_trial = false,
         activation_status = 'live',
         website_enabled = o.product in ('website', 'both')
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
revoke execute on function payment_apply_subscription(uuid)
  from public, anon, authenticated;

-- ---------- অর্ডারের বার্তা: সফল হলে live + মেয়াদ ----------
-- আগের payment_order_message হুবহু (amount_mismatch-এর হিসাব
-- সহ), শুধু matched/approved হলে সফল বার্তায় প্রতিষ্ঠান চালু
-- (live) ও মেয়াদের তারিখ যোগ। প্রতিষ্ঠান বাঁধা না থাকলে
-- (পুরনো public অর্ডার) আগের বার্তাই।
create or replace function payment_order_message(p_order_id uuid)
returns text language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  m madrasas;
  v_sent int;
  v_until date;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    return payment_status_message(null);
  end if;
  if o.status in ('matched', 'approved')
     and o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
    v_until := coalesce(o.subscription_extended_until,
                        m.subscription_until);
    return 'পেমেন্ট সফল হয়েছে। আপনার প্রতিষ্ঠান চালু হয়ে গেছে।'
      || case when v_until is not null
              then ' সাবস্ক্রিপশনের মেয়াদ '
                   || translate(to_char(v_until, 'DD-MM-YYYY'),
                                '0123456789', '০১২৩৪৫৬৭৮৯')
                   || ' পর্যন্ত।'
              else '' end
      || case when coalesce(m.website_enabled, true)
              then ' ওয়েবসাইটও চালু আছে।'
              else ' ওয়েবসাইট বন্ধ আছে — শুধু অ্যাপ চালু।'
                   || ' ওয়েবসাইট চালু করতে চাইলে সাবস্ক্রিপশন'
                   || ' পেজের ওয়েবসাইট অংশ থেকে চালু করুন।' end;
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

-- ---------- মোহতামিম: ওয়েবসাইট চালু/বন্ধ + টেমপ্লেট ----------
-- শুধু মোহতামিম। payment_pending ও live — দুই অবস্থাতেই
-- চলবে (পেমেন্টের আগে বেছে রাখা যাবে, শুধু অ্যাপ কিনলে পরে
-- এখান থেকে চালু করা যাবে)। টেমপ্লেট প্রতিষ্ঠানের ধরন
-- অনুযায়ী valid_site_template দিয়ে যাচাই; না দিলে আগেরটাই।
create or replace function admin_set_website(
  p_token uuid, p_enabled boolean, p_template text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  v_tpl text := nullif(lower(trim(coalesce(p_template, ''))), '');
  v_current text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  select * into m from madrasas where id = a.madrasa_id for update;
  if m.id is null then
    raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।';
  end if;
  if v_tpl is not null
     and not valid_site_template(m.institution_type, v_tpl) then
    raise exception 'ওয়েবসাইটের টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  select site_template into v_current
    from institution_settings where madrasa_id = m.id;
  v_tpl := coalesce(v_tpl, v_current,
                    case when m.institution_type = 'school'
                         then 'school-1' else 'madrasa-1' end);
  insert into institution_settings (madrasa_id, name, site_template)
  values (m.id, m.name, v_tpl)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template,
        updated_at = now();
  update madrasas
     set website_enabled = coalesce(p_enabled, website_enabled)
   where id = m.id
   returning * into m;
  return jsonb_build_object(
    'ok', true,
    'website_enabled', coalesce(m.website_enabled, true),
    'template', v_tpl,
    'site_template', v_tpl,
    'slug', m.slug,
    'website_url', 'https://pathangon.com/' || m.slug,
    'activation_status', coalesce(m.activation_status, 'live'),
    'payment_pending',
      coalesce(m.activation_status, 'live') = 'payment_pending',
    'message_bn', case when coalesce(m.website_enabled, true)
      then 'ওয়েবসাইট চালু করা হয়েছে।'
      else 'ওয়েবসাইট বন্ধ করা হয়েছে। অ্যাপ আগের মতোই চলবে।' end);
end $$;
revoke execute on function admin_set_website(uuid, boolean, text)
  from public;
grant execute on function admin_set_website(uuid, boolean, text)
  to anon, authenticated;

-- ---------- সাবস্ক্রিপশন অবস্থা: ওয়েবসাইটের তথ্য যোগ ----------
-- step58-এর admin_subscription_status হুবহু, শুধু
-- website_enabled / site_template / website_url /
-- subscription_until যোগ।
create or replace function admin_subscription_status(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  o pathangon_payment_orders;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_status text;
  v_tpl text;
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
    when coalesce(m.activation_status, 'live') = 'payment_pending'
    then 'payment_pending'
    when m.subscription_status = 'expired'
         or (m.subscription_until is not null
             and m.subscription_until < v_today)
    then 'expired' else 'active' end;
  select * into o from pathangon_payment_orders
   where institution_id = m.id and status in ('matched', 'approved')
   order by updated_at desc, created_at desc limit 1;
  select site_template into v_tpl
    from institution_settings where madrasa_id = m.id;
  v_tpl := coalesce(v_tpl,
                    case when m.institution_type = 'school'
                         then 'school-1' else 'madrasa-1' end);
  return jsonb_build_object(
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code,
    'slug', m.slug,
    'website_url', 'https://pathangon.com/' || m.slug,
    'website_enabled', coalesce(m.website_enabled, true),
    'site_template', v_tpl,
    'template', v_tpl,
    'activation_status', coalesce(m.activation_status, 'live'),
    'payment_pending',
      coalesce(m.activation_status, 'live') = 'payment_pending',
    'student_count', m.student_count,
    'suggested_package', suggested_package(m.student_count),
    'subscription_expires_at', m.subscription_until,
    'subscription_until', m.subscription_until,
    'days_left', case when m.subscription_until is null then null
                      else m.subscription_until - v_today end,
    'status', v_status,
    'is_trial', coalesce(m.is_trial, false),
    'has_package', o.id is not null,
    'package', o.package,
    'billing', o.billing,
    'product', o.product,
    'amount', o.amount,
    'last_payment_at', case when o.id is null then null else o.updated_at end,
    'message_bn', case
      when coalesce(m.activation_status, 'live') = 'payment_pending'
        then 'পেমেন্ট সম্পন্ন হয়নি। প্যাকেজের পেমেন্ট সম্পন্ন করলেই সব চালু হবে।'
      when coalesce(m.is_trial, false) and o.id is null
        then 'ফ্রি ট্রায়াল চলছে। এখনো কোনো প্যাকেজ নেওয়া হয়নি।'
      when o.id is null
        then 'এখনো কোনো প্যাকেজ নেওয়া হয়নি।'
      when v_status = 'expired'
        then 'সাবস্ক্রিপশনের মেয়াদ শেষ। নবায়ন করুন।'
      else 'সাবস্ক্রিপশন চালু আছে।' end);
end $$;
revoke execute on function admin_subscription_status(uuid) from public;
grant execute on function admin_subscription_status(uuid)
  to anon, authenticated;

-- ---------- পাবলিক RPC: অর্ডারের অবস্থা (activation সহ) ----------
-- আগের payment_order_status হুবহু, শুধু activation_status /
-- payment_pending / subscription_until / website_enabled যোগ।
create or replace function payment_order_status(p_order_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare o pathangon_payment_orders; m madrasas;
begin
  select * into o from pathangon_payment_orders where id = p_order_id;
  if o.id is null then
    raise exception 'অর্ডার পাওয়া যায়নি।';
  end if;
  if o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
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
end $$;
revoke execute on function payment_order_status(uuid) from public;
grant execute on function payment_order_status(uuid)
  to anon, authenticated;

-- ---------- পাবলিক RPC: TrxID জমা (মাধ্যমসহ, activation সহ) ----------
-- সর্বশেষ ৪-আর্গুমেন্ট payment_submit_trx (step46) হুবহু,
-- শুধু ফেরতে activation_status / payment_pending /
-- subscription_until / website_enabled যোগ। একই TrxID অন্য
-- অর্ডারে, পরিমাণ/নম্বর অমিল — আগের আটক সব বজায়।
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

  -- একই নম্বর + একই TrxID আবার দিলে আগের অবস্থাই ফেরত
  -- (নতুন করে কিছু হয় না); নম্বর বদলে আবার জমা দেওয়া যায়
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

  -- একই TrxID অন্য অর্ডারে চলমান/মিলে যাওয়া/অনুমোদিত থাকলে নয়।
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

  -- আগের ভুল TrxID বদলে নতুনটা বসানো যায়; আগের SMS-এর
  -- বাঁধন ছাড়িয়ে দেওয়া হয়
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

-- পুরনো ৩-আর্গুমেন্ট ডাক আগের মতোই ৪-আর্গুমেন্টে যাবে
create or replace function payment_submit_trx(
  p_order_id uuid, p_trx_id text, p_sender_number text default null)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select payment_submit_trx(p_order_id, p_trx_id, p_sender_number, null::text)
$$;
revoke execute on function payment_submit_trx(uuid, text, text) from public;
revoke execute on function payment_submit_trx(uuid, text, text, text) from public;
grant execute on function payment_submit_trx(uuid, text, text)
  to anon, authenticated;
grant execute on function payment_submit_trx(uuid, text, text, text)
  to anon, authenticated;

-- ---------- পাবলিক ওয়েবসাইট: বন্ধ থাকলে বন্ধ বার্তা ----------
-- সর্বশেষ public_site (step22) হুবহু, শুধু website_enabled
-- false হলে আগের আকারেই (found/active/name/slug/type +
-- settings/modules/classes/teachers/notices/files/gallery)
-- খালি তথ্য ও বন্ধ বার্তা ফেরত; চালু থাকলে আগের মতোই পুরো
-- তথ্য, সঙ্গে website_enabled/activation_status যোগ।
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type,
                              'website_enabled',
                                coalesce(m.website_enabled, true),
                              'activation_status',
                                coalesce(m.activation_status, 'live'));
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  if not coalesce(m.website_enabled, true) then
    return jsonb_build_object(
      'found', true, 'active', false,
      'website_enabled', false, 'website_closed', true,
      'message_bn', 'এই প্রতিষ্ঠানের ওয়েবসাইট এখন বন্ধ আছে।',
      'name', m.name,
      'slug', m.slug, 'institution_type', m.institution_type,
      'activation_status', coalesce(m.activation_status, 'live'),
      'settings', jsonb_build_object(
        'name', coalesce(s.name, m.name),
        'site_template', coalesce(s.site_template,
          case when m.institution_type = 'school'
               then 'school-1' else 'madrasa-1' end)),
      'modules', '{}'::jsonb,
      'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
      'notices', '[]'::jsonb, 'files', '[]'::jsonb,
      'gallery', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'found', true, 'active', true,
    'website_enabled', true, 'website_closed', false,
    'activation_status', coalesce(m.activation_status, 'live'),
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id'
                - 'opening_balance' - 'opening_zakat_balance',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'designation', designation,
                                          'photo_data', photo_data)
                       order by sort_order, created_at)
        from teachers where madrasa_id = m.id and is_active), '[]'::jsonb)
      else '[]'::jsonb end,
    'notices', case when module_enabled(m.id, 'notices') then coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'body', body,
                                          'notice_date', notice_date, 'created_at', created_at)
                       order by notice_date desc, created_at desc)
        from (select * from notices where madrasa_id = m.id and is_public
              order by notice_date desc, created_at desc limit 20) n), '[]'::jsonb)
      else '[]'::jsonb end,
    'files', case when module_enabled(m.id, 'files') then coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'file_url', file_url,
                                          'file_name', file_name,
                                          'category_name', coalesce(c.name,''))
                       order by f.sort_order, f.created_at)
        from files f left join categories c on c.id = f.category_id
       where f.madrasa_id = m.id and f.is_public), '[]'::jsonb)
      else '[]'::jsonb end,
    'gallery', case when module_enabled(m.id, 'gallery') then coalesce((
      select jsonb_agg(jsonb_build_object('photo_data', photo_data, 'caption', caption)
                       order by sort_order, created_at)
        from (select * from gallery_photos where madrasa_id = m.id
              order by sort_order, created_at limit 60) g), '[]'::jsonb)
      else '[]'::jsonb end
  );
end $$;

-- ---------- হালকা সাইট তথ্য: ওয়েবসাইট বন্ধ থাকলেও প্যানেল চলবে ----------
-- সর্বশেষ site_core (step22) হুবহু, শুধু website_enabled /
-- activation_status যোগ। ওয়েবসাইট বন্ধ হলেও অ্যাডমিন/লগইন
-- পেজের সেটিংস আগের মতোই আসবে (প্যানেল বন্ধ হবে না)।
create or replace function site_core(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type,
                              'website_enabled',
                                coalesce(m.website_enabled, true),
                              'activation_status',
                                coalesce(m.activation_status, 'live'));
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true, 'core', true,
    'website_enabled', coalesce(m.website_enabled, true),
    'activation_status', coalesce(m.activation_status, 'live'),
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id'
                - 'opening_balance' - 'opening_zakat_balance',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
    'notices', '[]'::jsonb, 'files', '[]'::jsonb, 'gallery', '[]'::jsonb);
end $$;

-- ---------- সুপার অ্যাডমিন: পেমেন্ট তালিকায় activation ----------
-- সর্বশেষ super_payment_list (step11) হুবহু, শুধু প্রতিটি
-- অর্ডারে activation_status / payment_pending /
-- website_enabled / institution_slug যোগ।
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
        'institution_slug', pm.slug,
        'activation_status', case when pm.id is null then null
          else coalesce(pm.activation_status, 'live') end,
        'payment_pending', pm.id is not null
          and coalesce(pm.activation_status, 'live')
              = 'payment_pending',
        'website_enabled', case when pm.id is null then null
          else coalesce(pm.website_enabled, true) end,
        'subscription_until', pm.subscription_until,
        'amount', x.amount, 'trx_id', x.trx_id,
        'sender_number', x.sender_number, 'status', x.status,
        'payment_method', x.payment_method,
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
revoke execute on function super_payment_list(uuid) from public;
grant execute on function super_payment_list(uuid)
  to anon, authenticated;

-- ---------- সুপার অ্যাডমিন: হাতে অনুমোদনে activation ফেরত ----------
-- আগের super_payment_decide হুবহু, শুধু ফেরতে
-- activation_status / payment_pending / website_enabled /
-- subscription_until যোগ, বার্তা অর্ডার অনুযায়ী।
create or replace function super_payment_decide(
  p_token uuid, p_order_id uuid, p_decision text,
  p_note text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  o pathangon_payment_orders;
  m madrasas;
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
    -- renewal হলে মেয়াদ + live (আগে matched-এ হয়ে থাকলে আর নয়)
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

  select * into o from pathangon_payment_orders where id = o.id;
  if o.institution_id is not null then
    select * into m from madrasas where id = o.institution_id;
  end if;
  return jsonb_build_object(
    'ok', true, 'order_id', o.id, 'status', v_status,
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

-- ---------- আবেদনের আকারে পেমেন্ট অবস্থা ----------
-- step58-এর registration_json হুবহু, শুধু payment_pending /
-- website_enabled / subscription_until যোগ (super-admin
-- আবেদন তালিকা ও বিস্তারিতে badge দেখানোর জন্য)।
create or replace function public.registration_json(
  r public.institution_registrations)
returns jsonb language sql stable security definer
set search_path = public, extensions as $$
  select jsonb_build_object(
    'id', r.id,
    'institution_name', r.institution_name,
    'institution_type', r.institution_type,
    'district', r.district,
    'upazila', r.upazila,
    'address', r.address,
    'student_count', r.student_count,
    'suggested_package', suggested_package(r.student_count),
    'head_name', r.head_name,
    'mobile', r.mobile,
    'email', r.email,
    'template_choice', r.template_choice,
    'template', r.institution_type || '-' || r.template_choice,
    'status', r.status,
    'email_verified_at', r.email_verified_at,
    'submitted_at', r.submitted_at,
    'madrasa_id', r.madrasa_id,
    'institution_id', r.madrasa_id,
    'slug', (select m.slug from madrasas m
              where m.id = r.madrasa_id),
    'activation_status', (select m.activation_status
                            from madrasas m
                           where m.id = r.madrasa_id),
    'payment_pending', coalesce(
      (select m.activation_status = 'payment_pending'
         from madrasas m where m.id = r.madrasa_id), false),
    'website_enabled', (select m.website_enabled
                          from madrasas m
                         where m.id = r.madrasa_id),
    'subscription_until', (select m.subscription_until
                             from madrasas m
                            where m.id = r.madrasa_id),
    'decided_by', r.decided_by,
    'decided_at', r.decided_at,
    'reject_reason', r.reject_reason,
    'created_at', r.created_at,
    'updated_at', r.updated_at)
$$;
revoke execute on function
  public.registration_json(public.institution_registrations)
  from public, anon, authenticated;

notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select
  'step59' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'madrasas'
             and column_name = 'website_enabled'
             and is_nullable = 'NO'
             and column_default = 'true')
    as website_enabled_column,
  to_regprocedure('public.payment_apply_subscription(uuid)')
    is not null as apply_fn,
  to_regprocedure('public.admin_set_website(uuid,boolean,text)')
    is not null as set_website_fn,
  to_regprocedure('public.admin_subscription_status(uuid)')
    is not null as subscription_fn,
  to_regprocedure('public.payment_order_status(uuid)')
    is not null as order_status_fn,
  to_regprocedure('public.payment_submit_trx(uuid,text,text,text)')
    is not null as submit_trx_4arg_fn,
  to_regprocedure('public.payment_submit_trx(uuid,text,text)')
    is not null as submit_trx_3arg_fn,
  to_regprocedure('public.public_site(text)')
    is not null as public_site_fn,
  to_regprocedure('public.site_core(text)')
    is not null as site_core_fn,
  to_regprocedure('public.super_payment_list(uuid)')
    is not null as super_payment_list_fn,
  to_regprocedure('public.super_payment_decide(uuid,uuid,text,text)')
    is not null as super_payment_decide_fn,
  has_function_privilege('anon',
    'public.admin_set_website(uuid,boolean,text)', 'execute')
    as set_website_anon_ok,
  has_function_privilege('anon',
    'public.payment_order_status(uuid)', 'execute')
    as order_status_anon_ok,
  has_function_privilege('anon',
    'public.payment_submit_trx(uuid,text,text,text)', 'execute')
    as submit_trx_anon_ok,
  not has_function_privilege('anon',
    'public.payment_apply_subscription(uuid)', 'execute')
    as apply_blocked,
  not has_function_privilege('anon',
    'public.payment_order_message(uuid)', 'execute')
    as order_message_blocked,
  not has_function_privilege('anon',
    'public.registration_json(public.institution_registrations)',
    'execute') as registration_json_blocked;
