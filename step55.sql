-- ============================================================
-- step55: AI স্ক্যান backend (SQL অংশ) + অভিভাবকের অস্থায়ী PIN
--         + অভিভাবকের নিজের সন্তানের ছবি বদল
-- তারিখ: ২০২৬-১২-৩০। নির্ভরতা: step29 (দায়িত্ব), step44/47
-- (2FA/লগইন key), step51 (jamaat_group দায়িত্ব)।
--
-- যা যা আছে:
--   ১) students.guardian_must_change_pin — AI স্ক্যানে তৈরি
--      অস্থায়ী PIN প্রথম লগইনে বদলাতে হবে কিনা।
--   ২) 'ai_scan' দায়িত্ব ('দায়িত্ব দিন' তালিকায় 'AI স্ক্যান') ও
--      'ai_scan' module (ঐচ্ছিক/paid, default OFF: madrasa_modules-এ
--      enabled সারি না থাকলে বন্ধ)। all_module_keys-এ ai_scan ও
--      jamaat_group দুটোই — jamaat_group super-admin toggle-এর
--      জানা ফাঁক ছিল। অন্য module-এর default-true আচরণ অপরিবর্তিত।
--      super_create/save-এর loop all_module_keys ধরে চলে; ai_scan
--      ও jamaat_group core নয়, তাই নতুন প্রতিষ্ঠানে বন্ধই তৈরি হবে
--      (super_create-এ modules-এ স্পষ্ট true দিলে তবেই চালু)।
--   ৩) ai_scan_usage (প্রতিষ্ঠানপ্রতি দিনে ৫০ স্ক্যানের হিসাব) ও
--      ai_scan_batches (কে কখন কতজন যোগ করলেন তার record)।
--      স্ক্যানের ছবি DB-তে রাখা হয় না।
--   ৪) admin_ai_scan_status / ai_scan_consume (শুধু service_role —
--      scan API server থেকে ডাকবে) / admin_ai_scan_import
--      (যাচাই করা সারি এক transaction-এ; সারি ধরে ফলাফল;
--      admin_ai_scan_bulk_add একই কাজের alias)।
--      consume-এর উত্তরে প্রতিষ্ঠানের slug-ও থাকে।
--   ৫) app_login / login_guardian-এ must_change_pin (অভিভাবক হলে
--      আসল মান, অ্যাডমিন হলে false); guardian_change_pin-এ নতুন
--      PIN পুরনোটার সমান হলে আটকাবে, সফল হলে flag false।
--   ৬) guardian_update_student_photo — অভিভাবক শুধু নিজের সক্রিয়
--      সন্তানের ছবি সরাসরি বদলাতে পারবেন (app-এর আকার:
--      p_token/p_student_id/p_photo_data/p; alias
--      guardian_student_photo_save)।
--
-- জানা সীমা: অ্যাডমিন নিজে PIN বসালে (admin_save_student /
-- admission decide) guardian_must_change_pin ছোঁয়া হয় না —
-- ওই পথে অ্যাডমিন নিজে PIN বসান, পুরনো আচরণ অপরিবর্তিত।
-- ফলে bulk-এর পর অ্যাডমিন PIN বদলে দিলেও flag true থেকে যেতে
-- পারে; তখন অভিভাবককে পরের লগইনে আবার PIN বদলাতে হবে
-- (নিরাপত্তার দিক থেকে ক্ষতি নেই, এক ধাপ বাড়তি কাজ মাত্র)।
--
-- আবার চালালেও ক্ষতি নেই (idempotent): PIN/usage নষ্ট হয় না।
-- pgcrypto ফাংশনে search_path public, extensions।
-- ============================================================

-- ---------- ১) অস্থায়ী PIN বদলের চিহ্ন ----------
alter table public.students
  add column if not exists guardian_must_change_pin
    boolean not null default false;

-- ---------- ২) 'ai_scan' দায়িত্ব ----------
alter table public.user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table public.user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary','complaints','jamaat_group','ai_scan'));

create or replace function public.duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','complaints','name','অভিযোগ বাক্স'),
    jsonb_build_object('key','jamaat_group','name','জামাত গ্রুপ'),
    jsonb_build_object('key','ai_scan','name','AI স্ক্যান'),
    jsonb_build_object('key','fees','name','ফি ও রসিদ'),
    jsonb_build_object('key','donors','name','দাতা ও যাকাত'),
    jsonb_build_object('key','accounts','name','আয়-ব্যয়'),
    jsonb_build_object('key','bkash','name','বিকাশ পেমেন্ট'),
    jsonb_build_object('key','exams','name','পরীক্ষা ও ফলাফল'),
    jsonb_build_object('key','routine','name','রুটিন'),
    jsonb_build_object('key','leave','name','ছুটির আবেদন'),
    jsonb_build_object('key','library','name','লাইব্রেরি'),
    jsonb_build_object('key','gallery','name','ছবি গ্যালারি'),
    jsonb_build_object('key','files','name','ফাইল / পিডিএফ'),
    jsonb_build_object('key','notices','name','নোটিশ'))
$$;
revoke execute on function public.duty_catalog()
  from public, anon, authenticated;

-- ---------- ৩) module তালিকা: ai_scan + jamaat_group ----------
-- ai_scan core নয়: super_create-এর loop-এ modules-এ স্পষ্ট
-- true না দিলে বন্ধ সারি তৈরি হবে; super_save-এর পুরনো পথেও
-- core তালিকায় নেই বলে বন্ধই থাকবে।
create or replace function public.all_module_keys() returns text[]
language sql immutable as $$
  select array['attendance','fees','donors','accounts','files','notices','gallery',
               'exams','routine','leave','library','bkash','sms','reports','id_card',
               'teachers','diary','complaints','jamaat_group','ai_scan']
$$;
revoke execute on function public.all_module_keys()
  from public, anon, authenticated;

-- ai_scan-এর জন্য explicit-enabled নিয়ম: enabled সারি না
-- থাকলে বন্ধ। অন্য module আগের মতোই (সারি না থাকলে চালু,
-- বন্ধ সারি থাকলে বন্ধ)।
create or replace function public.require_module(
  p_madrasa uuid, p_key text) returns void
language plpgsql stable security definer
set search_path = public, extensions as $$
begin
  if p_key = 'ai_scan' then
    if not exists (select 1 from madrasa_modules
                    where madrasa_id = p_madrasa
                      and module_key = 'ai_scan' and is_enabled) then
      raise exception 'AI স্ক্যান এখন বন্ধ আছে।';
    end if;
    return;
  end if;
  if exists (select 1 from madrasa_modules
              where madrasa_id = p_madrasa and module_key = p_key
                and not is_enabled) then
    raise exception 'এই অংশ এখন বন্ধ আছে।';
  end if;
end $$;
revoke execute on function public.require_module(uuid, text)
  from public, anon, authenticated;

create or replace function public.module_enabled(
  p_madrasa uuid, p_key text) returns boolean
language sql stable security definer
set search_path = public, extensions as $$
  select case when p_key = 'ai_scan' then
           exists (select 1 from madrasa_modules
                    where madrasa_id = p_madrasa
                      and module_key = 'ai_scan' and is_enabled)
         else
           not exists (select 1 from madrasa_modules
                        where madrasa_id = p_madrasa
                          and module_key = p_key
                          and not is_enabled)
         end
$$;
revoke execute on function public.module_enabled(uuid, text)
  from public, anon, authenticated;

-- প্রতিষ্ঠানের সব module-এর অবস্থা: ai_scan সারি না থাকলে
-- false, বাকি সব আগের মতো সারি না থাকলে true।
create or replace function public.institution_modules_json(
  p_madrasa uuid)
returns jsonb language sql stable security definer
set search_path = public, extensions as $$
  select coalesce(jsonb_object_agg(k,
           case when k = 'ai_scan'
                then coalesce(mm.is_enabled, false)
                else coalesce(mm.is_enabled, true) end),
         '{}'::jsonb)
    from unnest(all_module_keys()) as k
    left join madrasa_modules mm
      on mm.madrasa_id = p_madrasa and mm.module_key = k
$$;
revoke execute on function public.institution_modules_json(uuid)
  from public, anon, authenticated;

-- ---------- ৪) স্ক্যানের হিসাবের টেবিল ----------
create table if not exists public.ai_scan_usage (
  madrasa_id uuid not null references public.madrasas(id)
    on delete cascade,
  usage_date date not null,
  scan_count int not null default 0 check (scan_count >= 0),
  updated_at timestamptz not null default now(),
  primary key (madrasa_id, usage_date)
);
alter table public.ai_scan_usage enable row level security;
revoke all on table public.ai_scan_usage
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.ai_scan_usage to service_role;

create table if not exists public.ai_scan_batches (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references public.madrasas(id)
    on delete cascade,
  actor_admin_id uuid references public.admin_users(id)
    on delete set null,
  total_rows int not null check (total_rows >= 0),
  added_count int not null check (added_count >= 0),
  skipped_count int not null check (skipped_count >= 0),
  created_at timestamptz not null default now()
);
create index if not exists ai_scan_batches_madrasa_idx
  on public.ai_scan_batches (madrasa_id, created_at desc);
alter table public.ai_scan_batches enable row level security;
revoke all on table public.ai_scan_batches
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.ai_scan_batches to service_role;

-- ---------- ৫) অনুমতি যাচাই (ভেতরের) ----------
-- ফেরত: {ok, code?, error?, madrasa_id?, actor_admin_id?, role?}
-- নিয়ম: muhtamim/teacher/accountant, প্রতিষ্ঠান থাকতে হবে,
-- ai_scan module explicit চালু, muhtamim অথবা ai_scan দায়িত্ব।
-- super admin নয় (madrasa_id null / ভূমিকা তালিকায় নেই)।
create or replace function public.ai_scan_authorize(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_slug text;
begin
  a := session_admin(p_token);
  if a.madrasa_id is not null then
    select slug into v_slug from madrasas where id = a.madrasa_id;
  end if;
  if a.id is null or a.madrasa_id is null
     or a.role not in ('muhtamim','teacher','accountant') then
    return jsonb_build_object('ok', false, 'code', 'unauthorized',
      'error', 'লগইন মেয়াদ শেষ বা এই কাজের অনুমতি আপনার নেই। আবার লগইন করুন।');
  end if;
  if not exists (select 1 from madrasa_modules
                  where madrasa_id = a.madrasa_id
                    and module_key = 'ai_scan' and is_enabled) then
    return jsonb_build_object('ok', false, 'code', 'module_off',
      'error', 'AI স্ক্যান এখন বন্ধ আছে।',
      'madrasa_id', a.madrasa_id, 'slug', v_slug,
      'actor_admin_id', a.id, 'role', a.role);
  end if;
  if a.role <> 'muhtamim' and not exists (
       select 1 from user_module_permissions
        where admin_user_id = a.id and madrasa_id = a.madrasa_id
          and module_key = 'ai_scan') then
    return jsonb_build_object('ok', false, 'code', 'duty_required',
      'error', 'AI স্ক্যানের দায়িত্ব আপনার দেওয়া হয়নি। মোহতামিমের কাছ থেকে দায়িত্ব নিন।',
      'madrasa_id', a.madrasa_id, 'slug', v_slug,
      'actor_admin_id', a.id, 'role', a.role);
  end if;
  return jsonb_build_object('ok', true,
    'madrasa_id', a.madrasa_id, 'slug', v_slug,
    'actor_admin_id', a.id, 'role', a.role);
end $$;
revoke execute on function public.ai_scan_authorize(uuid)
  from public, anon, authenticated;

-- অনুমতি না থাকলে বাংলা exception (status/bulk-এর জন্য)
create or replace function public.ai_scan_require(p_token uuid)
returns admin_users language plpgsql stable security definer
set search_path = public, extensions as $$
declare v jsonb; a admin_users;
begin
  v := ai_scan_authorize(p_token);
  if not coalesce((v->>'ok')::boolean, false) then
    raise exception '%', coalesce(v->>'error',
      'এই কাজের অনুমতি আপনার নেই।');
  end if;
  a := session_admin(p_token);
  return a;
end $$;
revoke execute on function public.ai_scan_require(uuid)
  from public, anon, authenticated;

-- আজকের ব্যবহার (Asia/Dhaka তারিখ)
create or replace function public.ai_scan_used_today(p_madrasa uuid)
returns int language sql stable security definer
set search_path = public, extensions as $$
  select coalesce((select scan_count from ai_scan_usage
                    where madrasa_id = p_madrasa
                      and usage_date =
                        (now() at time zone 'Asia/Dhaka')::date), 0)
$$;
revoke execute on function public.ai_scan_used_today(uuid)
  from public, anon, authenticated;

-- ---------- ৬) স্ক্যান পর্দার অবস্থা ----------
create or replace function public.admin_ai_scan_status(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_used int;
begin
  a := ai_scan_require(p_token);
  v_used := ai_scan_used_today(a.madrasa_id);
  return jsonb_build_object(
    'ok', true,
    'module_enabled', true,
    'daily_limit', 50,
    'used_today', v_used,
    'remaining', greatest(50 - v_used, 0),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', c.id, 'name', c.name,
               'section', coalesce(c.section, ''))
             order by c.sort_order, c.created_at)
        from classes c
       where c.madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;
revoke execute on function public.admin_ai_scan_status(uuid)
  from public;
grant execute on function public.admin_ai_scan_status(uuid)
  to anon, authenticated;

-- ---------- ৭) স্ক্যান গোনা (শুধু server/API) ----------
-- দিনে ৫০; একসঙ্গে অনেক call এলেও সীমা ছাড়াবে না
-- (upsert-এর where শর্ত + সারি lock)। ব্যর্থ হলে exception
-- নয়, {ok:false, code, error, ...} ফেরত।
create or replace function public.ai_scan_consume(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v jsonb; v_madrasa uuid; v_used int;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
begin
  v := ai_scan_authorize(p_token);
  v_madrasa := nullif(v->>'madrasa_id', '')::uuid;
  if not coalesce((v->>'ok')::boolean, false) then
    v_used := case when v_madrasa is null then 0
                   else ai_scan_used_today(v_madrasa) end;
    return jsonb_build_object(
      'ok', false, 'code', v->>'code', 'error', v->>'error',
      'slug', v->>'slug',
      'used_today', v_used,
      'remaining', greatest(50 - v_used, 0),
      'daily_limit', 50);
  end if;
  insert into ai_scan_usage (madrasa_id, usage_date, scan_count,
                             updated_at)
  values (v_madrasa, v_today, 1, now())
  on conflict (madrasa_id, usage_date) do update
    set scan_count = ai_scan_usage.scan_count + 1,
        updated_at = now()
    where ai_scan_usage.scan_count < 50
  returning scan_count into v_used;
  if v_used is null then
    v_used := ai_scan_used_today(v_madrasa);
    return jsonb_build_object(
      'ok', false, 'code', 'daily_limit',
      'error', 'আজকের AI স্ক্যানের সীমা (৫০টি) শেষ। কাল আবার চেষ্টা করুন।',
      'slug', v->>'slug',
      'used_today', v_used,
      'remaining', greatest(50 - v_used, 0),
      'daily_limit', 50);
  end if;
  return jsonb_build_object(
    'ok', true,
    'used_today', v_used,
    'remaining', greatest(50 - v_used, 0),
    'daily_limit', 50,
    'madrasa_id', v_madrasa,
    'slug', v->>'slug',
    'actor_admin_id', (v->>'actor_admin_id')::uuid,
    'role', v->>'role');
end $$;
revoke execute on function public.ai_scan_consume(uuid)
  from public, anon, authenticated;
grant execute on function public.ai_scan_consume(uuid)
  to service_role;

-- ---------- ৮) যাচাই করা সারি একসঙ্গে যোগ ----------
-- p = {students:[{name, class_id?, class_name?, roll?, roll_no?,
--       mobile?, guardian_mobile?, guardian_name?}]}
-- সর্বোচ্চ ২০০ সারি। এক transaction; সারি ধরে যাচাই —
-- ভুল/duplicate সারি skipped, বাকিগুলো যোগ হবে (আংশিক সফল)।
-- নতুন অভিভাবক: ৬ সংখ্যার random অস্থায়ী PIN (gen_random_bytes,
-- rejection sampling), hash-ই DB-তে, plain শুধু এই উত্তরে একবার,
-- প্রথম লগইনে বদল বাধ্যতামূলক। একই batch-এ একই নতুন মোবাইলের
-- সব সন্তান একই PIN/hash। পুরনো অভিভাবকের hash/flag অপরিবর্তিত।
create or replace function public.admin_ai_scan_import(
  p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  v_rows jsonb;
  v_total int;
  v_added int := 0;
  v_skipped int := 0;
  v_results jsonb := '[]'::jsonb;
  v_batch uuid;
  -- এই batch-এ তৈরি নতুন অভিভাবক: মোবাইল -> {pin, guardian_name,
  -- student_names}; ক্রম রাখতে মোবাইলের তালিকা আলাদা
  v_new_guardians jsonb := '{}'::jsonb;
  v_new_order text[] := '{}'::text[];
  v_guardians jsonb := '[]'::jsonb;
  i int;
  r jsonb;
  v_name text;
  v_name_key text;
  v_mobile_raw text;
  v_mobile text;
  v_class_id_text text;
  v_class_id uuid;
  v_class_name_in text;
  v_class_name text;
  v_class_count int;
  v_roll_raw text;
  v_roll text;
  v_guardian_name text;
  v_code text;
  v_reason text;
  v_student_id uuid;
  v_student_code text;
  v_hash text;
  v_must_change boolean;
  v_is_new boolean;
  v_temp_pin text;
  v_bytes bytea;
  v_val int;
  v_g jsonb;
  v_mob text;
begin
  a := ai_scan_require(p_token);
  if p is null or jsonb_typeof(p) <> 'object'
     or jsonb_typeof(p->'students') is distinct from 'array' then
    raise exception 'শিক্ষার্থীর তালিকা ঠিকমতো পাঠান।';
  end if;
  v_rows := p->'students';
  v_total := jsonb_array_length(v_rows);
  if v_total = 0 then
    raise exception 'কোনো শিক্ষার্থীর সারি নেই। অন্তত একজন দিন।';
  end if;
  if v_total > 200 then
    raise exception 'একবারে সর্বোচ্চ ২০০ জন শিক্ষার্থী যোগ করা যাবে। ভাগ করে পাঠান।';
  end if;
  -- একই প্রতিষ্ঠানে একসঙ্গে দুটি bulk চললে duplicate/code
  -- সংঘর্ষ নয় (transaction শেষে lock ছাড়বে)
  perform pg_advisory_xact_lock(
    hashtext('ai_scan_bulk:' || a.madrasa_id::text));

  for i in 0 .. v_total - 1 loop
    r := v_rows -> i;
    v_name := regexp_replace(
      trim(coalesce(r->>'name', '')), '\s+', ' ', 'g');
    v_name_key := lower(v_name);
    v_mobile_raw := trim(coalesce(
      nullif(trim(coalesce(r->>'guardian_mobile', '')), ''),
      nullif(trim(coalesce(r->>'mobile', '')), ''), ''));
    v_mobile := translate(v_mobile_raw, '০১২৩৪৫৬৭৮৯', '0123456789');
    v_mobile := regexp_replace(v_mobile, '[\s\-()]', '', 'g');
    if v_mobile like '+880%' then
      v_mobile := '0' || substr(v_mobile, 5);
    elsif v_mobile like '8801%' and length(v_mobile) = 13 then
      v_mobile := '0' || substr(v_mobile, 4);
    end if;
    v_class_id_text := nullif(trim(coalesce(r->>'class_id', '')), '');
    v_class_name_in := trim(coalesce(r->>'class_name', ''));
    v_roll_raw := trim(coalesce(
      nullif(trim(coalesce(r->>'roll', '')), ''),
      nullif(trim(coalesce(r->>'roll_no', '')), ''), ''));
    v_roll := translate(v_roll_raw, '০১২৩৪৫৬৭৮৯', '0123456789');
    v_guardian_name := trim(coalesce(r->>'guardian_name', ''));
    v_class_id := null;
    v_class_name := v_class_name_in;
    v_code := null;
    v_reason := null;
    v_student_id := null;
    v_student_code := null;
    v_hash := null;
    v_must_change := false;
    v_is_new := false;
    v_temp_pin := null;

    begin
      -- নাম: ২–১২০ অক্ষর
      if char_length(v_name) < 2 or char_length(v_name) > 120 then
        v_code := 'invalid_name';
        v_reason := 'নাম ২ থেকে ১২০ অক্ষরের মধ্যে হতে হবে।';
      -- মোবাইল: 01[3-9] দিয়ে শুরু ১১ সংখ্যা
      elsif v_mobile !~ '^01[3-9][0-9]{8}$' then
        v_code := 'invalid_mobile';
        v_reason := 'অভিভাবকের মোবাইল নম্বর ঠিক নেই (01 দিয়ে শুরু ১১ সংখ্যা)।';
      -- রোল: খালি চলবে, থাকলে শুধু সংখ্যা
      elsif v_roll <> '' and v_roll !~ '^[0-9]{1,20}$' then
        v_code := 'invalid_roll';
        v_reason := 'রোল শুধু সংখ্যায় দিন, নইলে খালি রাখুন।';
      end if;

      -- জামাত: class_id থাকলে এই প্রতিষ্ঠানেরই হতে হবে;
      -- না থাকলে class_name exact match একটাই হলে সেটাই
      if v_code is null then
        if v_class_id_text is not null then
          if v_class_id_text !~
             '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
            v_code := 'invalid_class';
            v_reason := 'জামাত ঠিক বেছে দিন।';
          else
            select c.id, c.name into v_class_id, v_class_name
              from classes c
             where c.id = v_class_id_text::uuid
               and c.madrasa_id = a.madrasa_id;
            if v_class_id is null then
              v_code := 'invalid_class';
              v_reason := 'এই জামাত এই প্রতিষ্ঠানের নয়। ঠিক জামাত বেছে দিন।';
              v_class_name := v_class_name_in;
            end if;
          end if;
        elsif v_class_name_in = '' then
          v_code := 'invalid_class';
          v_reason := 'জামাত বেছে দিন।';
        else
          select count(*) into v_class_count
            from classes c
           where c.madrasa_id = a.madrasa_id
             and c.name = v_class_name_in;
          if v_class_count <> 1 then
            v_code := 'invalid_class';
            v_reason := case when v_class_count = 0
              then 'এই নামের জামাত পাওয়া যায়নি। তালিকা থেকে বেছে দিন।'
              else 'একই নামে একাধিক জামাত আছে। তালিকা থেকে ঠিকটা বেছে দিন।' end;
          else
            select c.id, c.name into v_class_id, v_class_name
              from classes c
             where c.madrasa_id = a.madrasa_id
               and c.name = v_class_name_in;
          end if;
        end if;
      end if;

      -- duplicate: একই মোবাইল + একই নাম (সক্রিয় শিক্ষার্থী;
      -- এই batch-এ যোগ হওয়ারাও ধরা পড়বে, একই transaction)
      if v_code is null and exists (
           select 1 from students st
            where st.madrasa_id = a.madrasa_id and st.is_active
              and right(normalize_mobile(st.guardian_mobile), 11)
                  = v_mobile
              and lower(regexp_replace(trim(st.name), '\s+', ' ', 'g'))
                  = v_name_key) then
        v_code := 'duplicate_student';
        v_reason := 'এই নাম ও মোবাইল নম্বরের শিক্ষার্থী আগেই আছে।';
      end if;

      -- duplicate: একই জামাতে একই রোল (রোল থাকলে; আগের
      -- শূন্য ধরা হয় না — ০১ আর 1 একই রোল)
      if v_code is null and v_roll <> '' and exists (
           select 1 from students st
            where st.madrasa_id = a.madrasa_id and st.is_active
              and st.class_id = v_class_id
              and coalesce(trim(st.roll_no), '') <> ''
              and translate(trim(st.roll_no),
                    '০১২৩৪৫৬৭৮৯', '0123456789') ~ '^[0-9]+$'
              and ltrim(translate(trim(st.roll_no),
                    '০১২৩৪৫৬৭৮৯', '0123456789'), '0')
                  = ltrim(v_roll, '0')) then
        v_code := 'duplicate_roll';
        v_reason := 'এই জামাতে এই রোলের শিক্ষার্থী আগেই আছে।';
      end if;

      if v_code is null then
        -- অভিভাবক: এই batch-এ নতুন তৈরি হলে একই PIN/hash;
        -- আগে থেকে থাকলে (সক্রিয় + PIN hash আছে) অপরিবর্তিত;
        -- নইলে নতুন অস্থায়ী PIN
        if v_new_guardians ? v_mobile then
          v_is_new := true;
          v_temp_pin := v_new_guardians -> v_mobile ->> 'pin';
          v_hash := v_new_guardians -> v_mobile ->> 'hash';
          v_must_change := true;
        else
          select st.guardian_pin_hash, st.guardian_must_change_pin
            into v_hash, v_must_change
            from students st
           where st.madrasa_id = a.madrasa_id and st.is_active
             and right(normalize_mobile(st.guardian_mobile), 11)
                 = v_mobile
             and st.guardian_pin_hash is not null
           order by st.created_at limit 1;
          if v_hash is null then
            v_is_new := true;
            loop
              v_bytes := gen_random_bytes(3);
              v_val := (get_byte(v_bytes, 0) << 12)
                     | (get_byte(v_bytes, 1) << 4)
                     | (get_byte(v_bytes, 2) >> 4);
              exit when v_val < 1000000;
            end loop;
            v_temp_pin := lpad(v_val::text, 6, '0');
            v_hash := crypt(v_temp_pin, gen_salt('bf'));
            v_must_change := true;
          end if;
        end if;

        v_student_code := next_student_code(a.madrasa_id);
        insert into students (
          madrasa_id, student_code, name, class_id, roll_no,
          guardian_name, guardian_mobile, guardian_pin_hash,
          guardian_must_change_pin, is_active)
        values (
          a.madrasa_id, v_student_code, v_name, v_class_id, v_roll,
          v_guardian_name, v_mobile, v_hash,
          v_must_change, true)
        returning id into v_student_id;

        if v_is_new then
          if v_new_guardians ? v_mobile then
            v_g := v_new_guardians -> v_mobile;
            v_g := jsonb_set(v_g, '{student_names}',
              (v_g -> 'student_names')
                || jsonb_build_array(v_name));
            if coalesce(v_g ->> 'guardian_name', '') = ''
               and v_guardian_name <> '' then
              v_g := jsonb_set(v_g, '{guardian_name}',
                to_jsonb(v_guardian_name));
            end if;
            v_new_guardians := jsonb_set(
              v_new_guardians, array[v_mobile], v_g);
          else
            v_new_guardians := jsonb_set(
              v_new_guardians, array[v_mobile],
              jsonb_build_object(
                'pin', v_temp_pin, 'hash', v_hash,
                'guardian_name', v_guardian_name,
                'student_names', jsonb_build_array(v_name)));
            v_new_order := v_new_order || v_mobile;
            -- এই মোবাইলের পুরনো সক্রিয় সারিতে PIN না থাকলে
            -- একই অস্থায়ী PIN বসবে (একটাই অভিভাবক পরিচয়)
            update students
               set guardian_pin_hash = v_hash,
                   guardian_must_change_pin = true
             where madrasa_id = a.madrasa_id and is_active
               and right(normalize_mobile(guardian_mobile), 11)
                   = v_mobile
               and guardian_pin_hash is null
               and id <> v_student_id;
          end if;
        end if;
        v_code := 'added';
        v_reason := 'যোগ হয়েছে।';
      end if;
    exception when others then
      -- সারির অপ্রত্যাশিত সমস্যা: পুরো batch নয়, এই সারিই বাদ
      v_code := 'error';
      v_reason := 'এই সারিটি যোগ করা যায়নি। তথ্য যাচাই করে আবার চেষ্টা করুন।';
      v_student_id := null;
      v_student_code := null;
      v_is_new := false;
      v_temp_pin := null;
    end;

    if v_code = 'added' then
      v_added := v_added + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
    v_results := v_results || jsonb_build_object(
      'index', i,
      'ok', (v_code = 'added'),
      'error', case when v_code = 'added'
                    then null else v_reason end,
      'status', case when v_code = 'added'
                     then 'added' else 'skipped' end,
      'code', v_code,
      'reason', v_reason,
      'student_id', v_student_id,
      'student_code', v_student_code,
      'name', v_name,
      'mobile', case when v_mobile ~ '^01[3-9][0-9]{8}$'
                     then v_mobile else v_mobile_raw end,
      'class_id', v_class_id,
      'class_name', v_class_name,
      'roll', case when v_roll ~ '^[0-9]*$'
                   then v_roll else v_roll_raw end,
      'guardian_is_new',
        (v_code = 'added' and v_is_new),
      'temporary_pin',
        case when v_code = 'added' and v_is_new
             then v_temp_pin else null end);
  end loop;

  insert into ai_scan_batches (
    madrasa_id, actor_admin_id, total_rows,
    added_count, skipped_count)
  values (a.madrasa_id, a.id, v_total, v_added, v_skipped)
  returning id into v_batch;

  foreach v_mob in array v_new_order loop
    v_g := v_new_guardians -> v_mob;
    v_guardians := v_guardians || jsonb_build_object(
      'mobile', v_mob,
      'guardian_name', coalesce(v_g ->> 'guardian_name', ''),
      'temporary_pin', v_g ->> 'pin',
      'must_change_pin', true,
      'student_names', v_g -> 'student_names');
  end loop;

  return jsonb_build_object(
    'ok', true,
    'batch_id', v_batch,
    'added_count', v_added,
    'skipped_count', v_skipped,
    'results', v_results,
    'guardians', v_guardians);
end $$;
revoke execute on function
  public.admin_ai_scan_import(uuid, jsonb) from public;
grant execute on function
  public.admin_ai_scan_import(uuid, jsonb)
  to anon, authenticated;

-- একই কাজের alias (আগের নামে ডাকলেও চলবে)
create or replace function public.admin_ai_scan_bulk_add(
  p_token uuid, p jsonb)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select public.admin_ai_scan_import(p_token, p)
$$;
revoke execute on function
  public.admin_ai_scan_bulk_add(uuid, jsonb) from public;
grant execute on function
  public.admin_ai_scan_bulk_add(uuid, jsonb)
  to anon, authenticated;

-- ---------- ৯) লগইনে must_change_pin ----------
-- সর্বশেষ app_login (step47) হুবহু, শুধু must_change_pin যোগ:
-- অভিভাবক হলে মেলা PIN-এর সারিগুলোর flag, অ্যাডমিন হলে false।
-- 2FA / rate-limit / choice আচরণ আগের মতোই।
create or replace function app_login(
  p_identifier text, p_pin text, p_choice text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_id text := lower(trim(coalesce(p_identifier, '')));
  v_mobile text := payment_normalize_number(p_identifier);
  v_keys text[] := array['id:' || coalesce(v_mobile, v_id)];
  v_acct_keys text[];
  v_retry int;
  v_matches jsonb := '[]'::jsonb;
  v_choice jsonb;
  r record; g record; v_m madrasas;
  v_token uuid; v_expires timestamptz; v_2fa jsonb;
begin
  if v_id = '' or coalesce(p_pin, '') = '' then
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম/মোবাইল বা পিন ভুল হয়েছে।');
  end if;
  -- step47: অ্যাকাউন্ট-ভিত্তিক key। মোবাইল দিয়ে এলে প্রার্থী
  -- নির্দিষ্ট (অ্যাডমিন মোবাইল unique, অভিভাবক একই নম্বর);
  -- username একাধিক প্রতিষ্ঠানে থাকলে শুধু পরিচয় key, যাতে
  -- এক প্রতিষ্ঠানের আক্রমণে অন্যের অ্যাকাউন্ট আটকে না যায়।
  select coalesce(array_agg(k), '{}'::text[]) into v_acct_keys
    from (
      select 'acct:admin:' || a.id::text as k
        from admin_users a
       where a.is_active
         and (a.username = v_id
              or (v_mobile is not null and a.mobile = v_mobile))
      union all
      select 'acct:guardian:' || m.id::text || ':' || v_mobile
        from madrasas m
       where v_mobile is not null
         and exists (select 1 from students st
                      where st.madrasa_id = m.id and st.is_active
                        and right(normalize_mobile(st.guardian_mobile), 11)
                            = v_mobile
                        and st.guardian_pin_hash is not null)
    ) s;
  if v_mobile is not null or coalesce(array_length(v_acct_keys, 1), 0) <= 1 then
    v_keys := v_keys || v_acct_keys;
  end if;
  v_retry := login_lock_retry_after_keys(v_keys);
  if v_retry > 0 then return login_locked_json(v_retry); end if;

  -- অ্যাডমিন প্রার্থী: username (প্রতিষ্ঠানভেদে একই হতে পারে)
  -- অথবা মোবাইল (সারা সিস্টেমে unique)। সুপার অ্যাডমিনসহ।
  for r in
    select a.id, a.madrasa_id, a.display_name, a.role, a.pin_hash,
           m.slug as m_slug, m.name as m_name,
           m.institution_type as m_type, m.public_code as m_code
      from admin_users a
      left join madrasas m on m.id = a.madrasa_id
     where a.is_active
       and (a.username = v_id
            or (v_mobile is not null and a.mobile = v_mobile))
  loop
    if r.pin_hash = crypt(normalize_pin(p_pin), r.pin_hash) then
      v_matches := v_matches || jsonb_build_object(
        'kind', 'admin',
        'admin_user_id', r.id,
        'role', case when r.role = 'super_admin' then 'super' else r.role end,
        'display_name', r.display_name,
        'madrasa_id', r.madrasa_id,
        'choice_id', 'admin:' || coalesce(r.madrasa_id::text, 'super'),
        'institution_name', r.m_name,
        'slug', r.m_slug,
        'institution_type', r.m_type,
        'public_code', r.m_code,
        'must_change_pin', false);
    end if;
  end loop;

  -- অভিভাবক প্রার্থী: শুধু মোবাইল দিয়ে; একই মোবাইল একাধিক
  -- প্রতিষ্ঠানে থাকতে পারে, প্রতিটায় আলাদা PIN।
  if v_mobile is not null then
    for g in
      select m.id as madrasa_id, m.slug, m.name, m.institution_type,
             m.public_code,
             (select coalesce(st.guardian_name, '')
                from students st
               where st.madrasa_id = m.id and st.is_active
                 and right(normalize_mobile(st.guardian_mobile), 11) = v_mobile
                 and st.guardian_pin_hash is not null
                 and st.guardian_pin_hash
                     = crypt(normalize_pin(p_pin), st.guardian_pin_hash)
               order by st.created_at limit 1) as guardian_name,
             (select coalesce(bool_or(st.guardian_must_change_pin),
                              false)
                from students st
               where st.madrasa_id = m.id and st.is_active
                 and right(normalize_mobile(st.guardian_mobile), 11)
                     = v_mobile
                 and st.guardian_pin_hash is not null
                 and st.guardian_pin_hash
                     = crypt(normalize_pin(p_pin),
                             st.guardian_pin_hash))
               as must_change_pin
        from madrasas m
       where exists (select 1 from students st
                      where st.madrasa_id = m.id and st.is_active
                        and right(normalize_mobile(st.guardian_mobile), 11) = v_mobile
                        and st.guardian_pin_hash is not null)
    loop
      if g.guardian_name is not null then
        v_matches := v_matches || jsonb_build_object(
          'kind', 'guardian',
          'admin_user_id', null,
          'role', 'guardian',
          'display_name', g.guardian_name,
          'madrasa_id', g.madrasa_id,
          'choice_id', 'guardian:' || g.madrasa_id::text,
          'institution_name', g.name,
          'slug', g.slug,
          'institution_type', g.institution_type,
          'public_code', g.public_code,
          'must_change_pin',
            coalesce(g.must_change_pin, false));
      end if;
    end loop;
  end if;

  -- একটাও PIN মেলেনি: সাধারণ বার্তা, ভুল চেষ্টা গোনা হবে
  if jsonb_array_length(v_matches) = 0 then
    perform login_record_failure_keys(v_keys);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম/মোবাইল বা পিন ভুল হয়েছে।');
  end if;

  -- কোনটা নেওয়া হবে: choice দেওয়া থাকলে সেটা, একটাই মিললে সেটা
  if nullif(trim(coalesce(p_choice, '')), '') is not null then
    select e into v_choice
      from jsonb_array_elements(v_matches) e
     where e->>'choice_id' = trim(p_choice)
     limit 1;
  elsif jsonb_array_length(v_matches) = 1 then
    v_choice := v_matches -> 0;
  end if;

  if v_choice is null then
    return jsonb_build_object(
      'ok', false, 'code', 'choose_institution',
      'error', 'একাধিক প্রতিষ্ঠানে আপনার অ্যাকাউন্ট আছে। প্রতিষ্ঠান বেছে নিন।',
      'choices', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'choice_id', e->>'choice_id',
                 'institution_name', e->'institution_name',
                 'institution_type', e->'institution_type',
                 'slug', e->'slug',
                 'role', e->'role',
                 'display_name', e->'display_name')
               order by e->>'institution_name', e->>'role')
          from jsonb_array_elements(v_matches) e), '[]'::jsonb));
  end if;

  -- প্রতিষ্ঠান বন্ধ / ট্রায়াল শেষ (PIN মেলার পরেই জানানো হয়)
  if (v_choice->>'madrasa_id') is not null then
    select * into v_m from madrasas
     where id = (v_choice->>'madrasa_id')::uuid;
    if not v_m.is_active then
      return jsonb_build_object('ok', false, 'code', 'institution_inactive',
        'error', 'এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।');
    end if;
    if institution_trial_expired(v_m) then
      return jsonb_build_object(
        'ok', false, 'code', 'trial_expired',
        'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।',
        'payment_url', 'https://pathangon.com/payment',
        'show_payment_button', (v_choice->>'role' = 'muhtamim'));
    end if;
  end if;

  perform login_clear_failures_keys(v_keys || array[
    case when v_choice->>'kind' = 'admin'
         then 'acct:admin:' || (v_choice->>'admin_user_id')
         else 'acct:guardian:' || (v_choice->>'madrasa_id')
              || ':' || coalesce(v_mobile, '') end]);

  -- step44: যেকোনো অ্যাডমিনের ইমেইল কোড (2FA) চালু থাকলে
  -- সেশন এখনই নয়; আগে ইমেইল + কোড মেলাতে হবে।
  -- অভিভাবক (kind='guardian') এই গেটের বাইরে।
  if v_choice->>'kind' = 'admin' then
    v_2fa := super_2fa_begin((v_choice->>'admin_user_id')::uuid);
    if v_2fa is not null then return v_2fa; end if;
  end if;

  if v_choice->>'kind' = 'admin' then
    insert into sessions (kind, admin_user_id, madrasa_id)
    values ('admin', (v_choice->>'admin_user_id')::uuid,
            nullif(v_choice->>'madrasa_id', '')::uuid)
    returning token, expires_at into v_token, v_expires;
  else
    insert into sessions (kind, madrasa_id, guardian_mobile)
    values ('guardian', (v_choice->>'madrasa_id')::uuid, v_mobile)
    returning token, expires_at into v_token, v_expires;
  end if;

  return jsonb_build_object(
    'ok', true,
    'token', v_token,
    'token_expires_at', v_expires,
    'must_change_pin',
      coalesce((v_choice->>'must_change_pin')::boolean, false),
    'role', v_choice->>'role',
    'display_name', v_choice->>'display_name',
    'user', jsonb_build_object(
      'id', v_choice->'admin_user_id',
      'display_name', v_choice->'display_name',
      'role', v_choice->'role'),
    'madrasa_id', v_choice->'madrasa_id',
    'slug', v_choice->'slug',
    'institution_type', v_choice->'institution_type',
    'institution', case when v_m.id is null then null
      else jsonb_build_object(
        'id', v_m.id, 'name', v_m.name, 'slug', v_m.slug,
        'type', v_m.institution_type,
        'institution_type', v_m.institution_type,
        'public_code', v_m.public_code) end,
    'modules', case when v_m.id is null then null
      else institution_modules_json(v_m.id) end,
    'duties', case when v_choice->>'kind' = 'admin'
      then user_duties_json((v_choice->>'admin_user_id')::uuid)
      else '[]'::jsonb end,
    -- মেয়াদের তথ্য শুধু প্রতিষ্ঠান অ্যাডমিনের জন্য
    'subscription', case
      when v_choice->>'role' = 'muhtamim' and v_m.id is not null
      then jsonb_build_object(
        'is_trial', coalesce(v_m.is_trial, false),
        'subscription_until', v_m.subscription_until,
        'days_left', case when v_m.subscription_until is null then null
          else v_m.subscription_until
               - (now() at time zone 'Asia/Dhaka')::date end,
        'status', case
          when v_m.subscription_status = 'expired'
               or (v_m.subscription_until is not null
                   and v_m.subscription_until
                       < (now() at time zone 'Asia/Dhaka')::date)
          then 'expired' else 'active' end)
      else null end);
end $$;

-- সর্বশেষ login_guardian (step47) হুবহু, শুধু must_change_pin যোগ।
create or replace function login_guardian(p_slug text, p_mobile text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; v_mobile text; v_token uuid; v_ok boolean;
  v_must_change boolean := false;
  v_keys text[]; v_retry int; v_exists boolean;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'code', 'not_found',
      'error', 'মাদ্রাসা পাওয়া যায়নি।');
  end if;
  v_mobile := normalize_mobile(p_mobile);
  if right(v_mobile, 11) <> v_mobile then v_mobile := right(v_mobile, 11); end if;
  -- step47: অ্যাপের সঙ্গে একই key (id:মোবাইল + অ্যাকাউন্ট)।
  -- এই প্রতিষ্ঠানে অভিভাবক না থাকলে slug-ঘেরা unknown key।
  select exists (select 1 from students
                  where madrasa_id = m.id and is_active
                    and right(normalize_mobile(guardian_mobile), 11)
                        = v_mobile
                    and guardian_pin_hash is not null)
    into v_exists;
  v_keys := case when v_exists
    then array['id:' || v_mobile,
               'acct:guardian:' || m.id::text || ':' || v_mobile]
    else array['id:unknown:' || m.slug || ':' || v_mobile] end;
  v_retry := login_lock_retry_after_keys(v_keys);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  select exists (
    select 1 from students
     where madrasa_id = m.id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = v_mobile
       and guardian_pin_hash is not null
       and guardian_pin_hash = crypt(normalize_pin(p_pin), guardian_pin_hash)
  ) into v_ok;
  if not v_ok then
    perform login_record_failure_keys(v_keys);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'মোবাইল নম্বর বা পিন ভুল হয়েছে।');
  end if;
  select coalesce(bool_or(guardian_must_change_pin), false)
    into v_must_change
    from students
   where madrasa_id = m.id and is_active
     and right(normalize_mobile(guardian_mobile), 11) = v_mobile
     and guardian_pin_hash is not null
     and guardian_pin_hash = crypt(normalize_pin(p_pin),
                                   guardian_pin_hash);
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures_keys(v_keys);
  insert into sessions (kind, madrasa_id, guardian_mobile)
  values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token,
    'must_change_pin', coalesce(v_must_change, false));
end $$;


-- অভিভাবক নিজে PIN বদলাবেন: আগের নিয়ম হুবহু, শুধু নতুন PIN
-- পুরনোটার সমান হলে আটকাবে আর সফল হলে ওই মোবাইলের সব
-- সারিতে must_change_pin=false হবে।
create or replace function public.guardian_change_pin(
  p_token uuid, p_old_pin text, p_new_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare s sessions; v_hash text;
begin
  s := require_guardian(p_token);
  if length(normalize_pin(coalesce(p_new_pin,''))) < 4 then
    raise exception 'নতুন পিন কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  select guardian_pin_hash into v_hash from students
   where madrasa_id = s.madrasa_id and is_active
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and guardian_pin_hash is not null
   order by created_at limit 1;
  if v_hash is null
     or v_hash <> crypt(normalize_pin(coalesce(p_old_pin,'')), v_hash) then
    raise exception 'আগের পিন ঠিক হয়নি।';
  end if;
  if normalize_pin(coalesce(p_new_pin,''))
     = normalize_pin(coalesce(p_old_pin,'')) then
    raise exception 'নতুন পিন আগের পিনের সমান হতে পারবে না। অন্য পিন দিন।';
  end if;
  update students
     set guardian_pin_hash = crypt(normalize_pin(p_new_pin), gen_salt('bf')),
         guardian_must_change_pin = false
   where madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11);
  -- অন্য জায়গার লগইন বন্ধ, এই লগইনটা থাকবে
  delete from sessions
   where kind = 'guardian' and madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and token <> p_token;
  return jsonb_build_object('ok', true, 'must_change_pin', false);
end $$;

-- লগইন/PIN RPC-র অনুমতি আগের মতোই (ভেতরে যাচাই হয়)
grant execute on function public.app_login(text, text, text)
  to anon, authenticated;
grant execute on function public.login_guardian(text, text, text)
  to anon, authenticated;
grant execute on function
  public.guardian_change_pin(uuid, text, text)
  to anon, authenticated;

-- ---------- ১০) অভিভাবক: নিজের সন্তানের ছবি ----------
-- সরাসরি students.photo_data বদল — সব জায়গায় একই ছবি।
-- শুধু নিজের সক্রিয় সন্তান (প্রতিষ্ঠান + মোবাইল মিলতে হবে)।
-- মূল আকার (app): p_token, p_student_id, p_photo_data, p —
-- p = {student_id, photo_data}। student/photo স্পষ্ট argument-এ
-- থাকলে সেটাই, না থাকলে p থেকে নেওয়া হবে; দুই জায়গাতেই
-- থাকলে স্পষ্ট argument-ই জিতবে। সব overload-এ একই যাচাই।
create or replace function public.guardian_update_student_photo(
  p_token uuid, p_student_id uuid, p_photo_data text,
  p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare s sessions; st students; v_b64 text;
begin
  if p_student_id is null and p is not null then
    p_student_id := nullif(trim(coalesce(p->>'student_id','')),'')::uuid;
  end if;
  if coalesce(p_photo_data,'') = '' and p is not null then
    p_photo_data := p->>'photo_data';
  end if;
  s := require_guardian(p_token);
  select * into st from students
   where id = p_student_id and madrasa_id = s.madrasa_id
     and is_active
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11);
  if st.id is null then
    raise exception 'এই শিক্ষার্থী আপনার সন্তান নয়, বা পাওয়া যায়নি।';
  end if;
  if p_photo_data is null
     or p_photo_data !~
        '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' then
    raise exception 'ছবি ঠিকমতো পাঠান (JPEG/PNG/WebP ছবি)।';
  end if;
  if length(p_photo_data) > 400000 then
    raise exception 'ছবিটি অনেক বড়। ছোট করে আবার পাঠান।';
  end if;
  v_b64 := split_part(p_photo_data, ',', 2);
  if length(v_b64) % 4 = 1
     or v_b64 ~ '={3,}$'
     or (v_b64 ~ '=' and v_b64 !~ '^[A-Za-z0-9+/]+={0,2}$') then
    raise exception 'ছবি ঠিকমতো পাঠান (JPEG/PNG/WebP ছবি)।';
  end if;
  update students set photo_data = p_photo_data
   where id = st.id and madrasa_id = s.madrasa_id;
  return jsonb_build_object(
    'ok', true, 'student_id', st.id,
    'photo_data', p_photo_data);
end $$;
revoke execute on function
  public.guardian_update_student_photo(uuid, uuid, text, jsonb)
  from public;
grant execute on function
  public.guardian_update_student_photo(uuid, uuid, text, jsonb)
  to anon, authenticated;

-- overload: স্পষ্ট student/photo আকারে (p ছাড়া)
create or replace function public.guardian_update_student_photo(
  p_token uuid, p_student_id uuid, p_photo_data text)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select public.guardian_update_student_photo(
    p_token, p_student_id, p_photo_data, null::jsonb)
$$;
revoke execute on function
  public.guardian_update_student_photo(uuid, uuid, text)
  from public;
grant execute on function
  public.guardian_update_student_photo(uuid, uuid, text)
  to anon, authenticated;

-- overload: শুধু p = {student_id, photo_data} আকারে
create or replace function public.guardian_update_student_photo(
  p_token uuid, p jsonb)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select public.guardian_update_student_photo(
    p_token, null::uuid, null::text, p)
$$;
revoke execute on function
  public.guardian_update_student_photo(uuid, jsonb) from public;
grant execute on function
  public.guardian_update_student_photo(uuid, jsonb)
  to anon, authenticated;

-- alias: আগের নামে ডাকলেও চলবে
create or replace function public.guardian_student_photo_save(
  p_token uuid, p_student_id uuid, p_photo_data text)
returns jsonb language sql security definer
set search_path = public, extensions as $$
  select public.guardian_update_student_photo(
    p_token, p_student_id, p_photo_data, null::jsonb)
$$;
revoke execute on function
  public.guardian_student_photo_save(uuid, uuid, text)
  from public;
grant execute on function
  public.guardian_student_photo_save(uuid, uuid, text)
  to anon, authenticated;

-- PostgREST schema cache নতুন function আকার চিনুক
notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select 'step55' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public'
             and table_name = 'students'
             and column_name = 'guardian_must_change_pin'
             and data_type = 'boolean'
             and is_nullable = 'NO'
             and column_default = 'false') as must_change_column,
  to_regclass('public.ai_scan_usage') is not null
    as usage_tbl,
  to_regclass('public.ai_scan_batches') is not null
    as batches_tbl,
  (select relrowsecurity from pg_class
    where oid = 'public.ai_scan_usage'::regclass)
    as usage_rls,
  (select relrowsecurity from pg_class
    where oid = 'public.ai_scan_batches'::regclass)
    as batches_rls,
  not has_table_privilege('anon',
    'public.ai_scan_usage', 'select')
    as usage_anon_blocked,
  not has_table_privilege('anon',
    'public.ai_scan_batches', 'select')
    as batches_anon_blocked,
  has_table_privilege('service_role',
    'public.ai_scan_usage', 'insert')
    as usage_service_ok,
  has_table_privilege('service_role',
    'public.ai_scan_batches', 'insert')
    as batches_service_ok,
  exists (select 1
            from jsonb_array_elements(public.duty_catalog()) d
           where d->>'key' = 'ai_scan'
             and d->>'name' = 'AI স্ক্যান') as duty_ai_scan,
  'ai_scan' = any(public.all_module_keys())
    as module_key_ai_scan,
  'jamaat_group' = any(public.all_module_keys())
    as module_key_jamaat_group,
  to_regprocedure('public.ai_scan_require(uuid)')
    is not null as require_fn,
  not has_function_privilege('anon',
    'public.ai_scan_require(uuid)', 'execute')
    as require_anon_blocked,
  to_regprocedure('public.admin_ai_scan_status(uuid)')
    is not null as status_fn,
  has_function_privilege('anon',
    'public.admin_ai_scan_status(uuid)', 'execute')
    as status_anon_ok,
  to_regprocedure('public.ai_scan_consume(uuid)')
    is not null as consume_fn,
  not has_function_privilege('anon',
    'public.ai_scan_consume(uuid)', 'execute')
    as consume_anon_blocked,
  not has_function_privilege('authenticated',
    'public.ai_scan_consume(uuid)', 'execute')
    as consume_auth_blocked,
  has_function_privilege('service_role',
    'public.ai_scan_consume(uuid)', 'execute')
    as consume_service_ok,
  to_regprocedure('public.admin_ai_scan_import(uuid,jsonb)')
    is not null as import_fn,
  has_function_privilege('anon',
    'public.admin_ai_scan_import(uuid,jsonb)', 'execute')
    as import_anon_ok,
  to_regprocedure('public.admin_ai_scan_bulk_add(uuid,jsonb)')
    is not null as bulk_alias_fn,
  to_regprocedure(
    'public.guardian_update_student_photo(uuid,uuid,text,jsonb)')
    is not null as photo_fn,
  has_function_privilege('anon',
    'public.guardian_update_student_photo(uuid,uuid,text,jsonb)',
    'execute') as photo_anon_ok,
  to_regprocedure(
    'public.guardian_update_student_photo(uuid,uuid,text)')
    is not null as photo_3arg_fn,
  to_regprocedure(
    'public.guardian_update_student_photo(uuid,jsonb)')
    is not null as photo_p_fn,
  to_regprocedure(
    'public.guardian_student_photo_save(uuid,uuid,text)')
    is not null as photo_alias_fn,
  to_regprocedure('public.app_login(text,text,text)')
    is not null as app_login_fn,
  to_regprocedure('public.login_guardian(text,text,text)')
    is not null as login_guardian_fn,
  to_regprocedure('public.guardian_change_pin(uuid,text,text)')
    is not null as change_pin_fn;
