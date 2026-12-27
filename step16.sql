-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৬: নিজের সিম থেকে SMS পাঠানো (আউটবক্স)
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step15.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * pathangon_sms_outbox টেবিলে পাঠানোর SMS জমে (queued)।
--  * পেমেন্ট ফোনের অ্যাপ (v1.2) ডিভাইস সিক্রেট দিয়ে sms_claim
--    ডেকে ব্যাচে SMS নেয়, নিজের সিম (Cirkle প্যাক) থেকে পাঠায়,
--    তারপর sms_report দিয়ে সফল/ব্যর্থ জানায়।
--  * sms_enqueue শুধু লগইন করা অ্যাডমিন/সুপার অ্যাডমিনের সেশন
--    টোকেন দিয়ে ডাকা যায় — anon-এর জন্য খোলা নয়।
--  * sms_enqueue_test ডিভাইস সিক্রেট দিয়ে শুধু পরীক্ষার SMS
--    কিউতে রাখে (দিনে সর্বোচ্চ ১০টি), যাতে অ্যাপ থেকেই
--    পাঠানো পরীক্ষা করা যায়।
--  * টেবিলে সরাসরি অ্যাক্সেস কারো নয় (RLS + revoke), RPC only।
-- ============================================================

-- ---------- টেবিল: SMS আউটবক্স ----------
create table if not exists pathangon_sms_outbox (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid references madrasas(id) on delete set null,
  to_number text not null,
  body text not null,
  status text not null default 'queued'
    check (status in ('queued', 'sending', 'sent', 'failed')),
  purpose text not null default 'general',
  attempts int not null default 0,
  error text,
  device_id uuid references pathangon_payment_devices(id) on delete set null,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  sent_at timestamptz
);
alter table pathangon_sms_outbox
  add column if not exists institution_id uuid
    references madrasas(id) on delete set null;
alter table pathangon_sms_outbox
  add column if not exists purpose text not null default 'general';
alter table pathangon_sms_outbox
  add column if not exists attempts int not null default 0;
alter table pathangon_sms_outbox
  add column if not exists error text;
alter table pathangon_sms_outbox
  add column if not exists device_id uuid
    references pathangon_payment_devices(id) on delete set null;
alter table pathangon_sms_outbox
  add column if not exists claimed_at timestamptz;
alter table pathangon_sms_outbox
  add column if not exists sent_at timestamptz;
create index if not exists pathangon_sms_outbox_queue_idx
  on pathangon_sms_outbox (status, created_at);

alter table pathangon_sms_outbox enable row level security;
revoke all on pathangon_sms_outbox from public, anon, authenticated;

-- ---------- সাহায্যকারী: ডিভাইস সিক্রেট যাচাই ----------
-- পেমেন্ট SMS-এর মতোই hash মিলিয়ে; active ডিভাইসই শুধু।
-- বাইরে থেকে ডাকা যাবে না।
create or replace function sms_device_by_secret(p_secret text)
returns pathangon_payment_devices
language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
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
  return d;
end $$;
revoke execute on function sms_device_by_secret(text)
  from public, anon, authenticated;

-- ---------- SMS কিউতে রাখা (অ্যাডমিন/সুপার অ্যাডমিন সেশন) ----------
-- সুপার অ্যাডমিন যেকোনো প্রতিষ্ঠানের (বা প্রতিষ্ঠান ছাড়া) SMS
-- রাখতে পারবে; প্রতিষ্ঠানের অ্যাডমিন (muhtamim) শুধু নিজের
-- প্রতিষ্ঠানের। অন্য ভূমিকা পারবে না।
create or replace function sms_enqueue(
  p_token uuid, p_to text, p_body text,
  p_institution uuid default null, p_purpose text default 'general')
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_to text := payment_normalize_number(p_to);
  v_body text := trim(coalesce(p_body, ''));
  v_inst uuid := p_institution;
  v_id uuid;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if a.role = 'super_admin' then
    null; -- যেকোনো প্রতিষ্ঠান বা প্রতিষ্ঠান ছাড়া
  elsif a.role = 'muhtamim' then
    if v_inst is not null and v_inst <> a.madrasa_id then
      raise exception 'শুধু নিজের প্রতিষ্ঠানের SMS পাঠানো যাবে।';
    end if;
    v_inst := a.madrasa_id;
  else
    raise exception 'SMS পাঠানোর অনুমতি নেই।';
  end if;
  if v_to is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if v_body = '' or length(v_body) > 1000 then
    raise exception 'SMS-এর লেখা ঠিক নেই।';
  end if;
  insert into pathangon_sms_outbox
    (institution_id, to_number, body, purpose)
  values (v_inst, v_to, v_body,
          coalesce(nullif(trim(coalesce(p_purpose, '')), ''), 'general'))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'to_number', v_to, 'status', 'queued');
end $$;

-- ---------- পরীক্ষার SMS কিউতে রাখা (ডিভাইস সিক্রেট) ----------
-- অ্যাপ থেকে পাঠানো পরীক্ষার জন্য। দিনে সর্বোচ্চ ১০টি টেস্ট SMS,
-- যাতে সিক্রেট ফাঁস হলেও সিমের ব্যালান্স শেষ না হয়।
create or replace function sms_enqueue_test(
  p_secret text, p_to text, p_body text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_to text := payment_normalize_number(p_to);
  v_body text := trim(coalesce(p_body, ''));
  v_today int;
  v_id uuid;
begin
  d := sms_device_by_secret(p_secret);
  if v_to is null then
    raise exception 'সঠিক মোবাইল নম্বর দিন (01 দিয়ে শুরু, ১১ সংখ্যা)।';
  end if;
  if v_body = '' or length(v_body) > 1000 then
    raise exception 'SMS-এর লেখা ঠিক নেই।';
  end if;
  select count(*) into v_today from pathangon_sms_outbox
   where purpose = 'test'
     and (created_at at time zone 'Asia/Dhaka')::date
         = (now() at time zone 'Asia/Dhaka')::date;
  if v_today >= 10 then
    raise exception 'আজকের টেস্ট SMS-এর সীমা (১০টি) শেষ। কাল আবার চেষ্টা করুন।';
  end if;
  insert into pathangon_sms_outbox (to_number, body, purpose)
  values (v_to, v_body, 'test')
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'to_number', v_to, 'status', 'queued');
end $$;

-- ---------- অ্যাপের জন্য ব্যাচে SMS নেওয়া (ডিভাইস সিক্রেট) ----------
-- queued SMS সর্বোচ্চ p_limitটি (১–৫০, ডিফল্ট ২০) sending করে
-- ফেরত দেয়। ৫ মিনিটের বেশি sending পড়ে থাকলে (অ্যাপ মরে
-- গেলে/নেট গেলে) আবার queued হয়ে যায়, যাতে SMS হারিয়ে না যায়।
create or replace function sms_claim(
  p_secret text, p_limit int default 20)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_items jsonb;
begin
  d := sms_device_by_secret(p_secret);

  update pathangon_sms_outbox
     set status = 'queued', claimed_at = null, device_id = null
   where status = 'sending'
     and claimed_at < now() - interval '5 minutes';

  with picked as (
    select id from pathangon_sms_outbox
     where status = 'queued'
     order by created_at
     limit v_limit
     for update skip locked
  ), claimed as (
    update pathangon_sms_outbox o
       set status = 'sending', claimed_at = now(),
           device_id = d.id, attempts = o.attempts + 1
      from picked p
     where o.id = p.id
    returning o.id, o.to_number, o.body, o.created_at
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id, 'to_number', to_number, 'body', body)
           order by created_at), '[]'::jsonb)
    into v_items
    from claimed;

  return jsonb_build_object('items', v_items);
end $$;

-- ---------- পাঠানোর ফল জানানো (ডিভাইস সিক্রেট) ----------
create or replace function sms_report(
  p_secret text, p_id uuid, p_ok boolean, p_error text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  o pathangon_sms_outbox;
begin
  d := sms_device_by_secret(p_secret);
  select * into o from pathangon_sms_outbox where id = p_id;
  if o.id is null then
    raise exception 'SMS পাওয়া যায়নি।';
  end if;
  if o.status in ('sent', 'failed') then
    -- আগেই ফল জানানো হয়েছে; আবার জানালে আগেরটাই থাকবে
    return jsonb_build_object('id', o.id, 'status', o.status);
  end if;
  if coalesce(p_ok, false) then
    update pathangon_sms_outbox
       set status = 'sent', sent_at = now(), error = null,
           device_id = d.id
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'sent');
  else
    update pathangon_sms_outbox
       set status = 'failed',
           error = left(coalesce(nullif(trim(coalesce(p_error, '')), ''),
                                 'পাঠানো যায়নি'), 500),
           device_id = d.id
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'failed');
  end if;
end $$;

-- ---------- আউটবক্সের অবস্থা (সুপার অ্যাডমিন) ----------
create or replace function sms_outbox_status(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null or a.role <> 'super_admin' then
    raise exception 'অনুমতি নেই।';
  end if;
  return jsonb_build_object(
    'queued',  (select count(*) from pathangon_sms_outbox where status = 'queued'),
    'sending', (select count(*) from pathangon_sms_outbox where status = 'sending'),
    'sent_today', (select count(*) from pathangon_sms_outbox
                    where status = 'sent'
                      and (sent_at at time zone 'Asia/Dhaka')::date
                          = (now() at time zone 'Asia/Dhaka')::date),
    'failed_today', (select count(*) from pathangon_sms_outbox
                      where status = 'failed'
                        and (created_at at time zone 'Asia/Dhaka')::date
                            = (now() at time zone 'Asia/Dhaka')::date));
end $$;

-- ---------- অনুমতি: RPC ডাকা যাবে, ভেতরে টোকেন/সিক্রেট যাচাই ----------
revoke execute on function
  sms_enqueue(uuid, text, text, uuid, text) from public;
revoke execute on function sms_enqueue_test(text, text, text) from public;
revoke execute on function sms_claim(text, int) from public;
revoke execute on function sms_report(text, uuid, boolean, text) from public;
revoke execute on function sms_outbox_status(uuid) from public;

grant execute on function
  sms_enqueue(uuid, text, text, uuid, text) to anon, authenticated;
grant execute on function sms_enqueue_test(text, text, text)
  to anon, authenticated;
grant execute on function sms_claim(text, int) to anon, authenticated;
grant execute on function sms_report(text, uuid, boolean, text)
  to anon, authenticated;
grant execute on function sms_outbox_status(uuid) to anon, authenticated;
