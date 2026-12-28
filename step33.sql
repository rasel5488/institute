-- ============================================================
-- step33: হাজিরা কল (সার্ভার অংশ)
-- Rasel-এর সিদ্ধান্ত 2026-12-28 সন্ধ্যা: শিক্ষক হাজিরা জমা
-- দিলে অভিভাবকের অ্যাপে কল বাজবে, রিসিভ করলে আমাদের
-- রেকর্ড করা ভয়েস: "আসসালামু আলাইকুম। <প্রতিষ্ঠান> থেকে
-- বলছি। আজ আপনার ছেলে/মেয়ে <মাদ্রাসা/স্কুলে> উপস্থিত
-- হয়েছে/হয়নি।" ছুটি থাকলে আলাদা "আজ ছুটিতে আছে"।
-- ছাত্রের নাম নয়। অ্যাপে বাজানো HM-side কাজ; এখানে শুধু
-- সার্ভার: on/off সেটিং, ভয়েস ফাইলের তালিকা (একবার বানিয়ে
-- Supabase storage-এ cache), অভিভাবকের আজকের কলের তথ্য।
-- ভয়েস বানায় shop-এর /api/hajira-voice endpoint (Gemini TTS,
-- একই key); নতুন প্রতিষ্ঠান তৈরি হলেই pending সারি তৈরি হয়।
-- ============================================================

-- ছাত্রের লিঙ্গ (ছেলে/মেয়ে বলার জন্য); না বসালে 'সন্তান'
alter table students
  add column if not exists gender text not null default '';
alter table students drop constraint if exists students_gender_check;
alter table students add constraint students_gender_check
  check (gender in ('', 'male', 'female'));

-- প্রতিষ্ঠানপ্রতি হাজিরা কল চালু/বন্ধ (ডিফল্ট চালু)
create table if not exists hajira_call_settings (
  madrasa_id uuid primary key references madrasas(id) on delete cascade,
  is_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table hajira_call_settings enable row level security;

-- ভয়েস ফাইল: প্রতিষ্ঠানপ্রতি ৯টা variant
-- (male/female/child × present/absent/leave), একবার বানিয়ে cache।
-- status: pending = বানানো বাকি, ready = storage-এ আছে,
-- failed = বানাতে গিয়ে ভুল (আবার চেষ্টা করা যাবে)।
create table if not exists hajira_voice_files (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  variant text not null check (variant in (
    'male_present','male_absent','male_leave',
    'female_present','female_absent','female_leave',
    'child_present','child_absent','child_leave')),
  text_content text not null,
  storage_path text not null,
  status text not null default 'pending'
    check (status in ('pending','ready','failed')),
  error text not null default '',
  generated_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (madrasa_id, variant)
);
create index if not exists hajira_voice_pending_idx
  on hajira_voice_files (status, madrasa_id);
alter table hajira_voice_files enable row level security;

-- ভয়েস ফাইলের storage bucket (public read: ফাইলে শুধু
-- প্রতিষ্ঠানের নাম আর উপস্থিতির কথা, ব্যক্তিগত তথ্য নেই;
-- লেখা শুধু endpoint-এর service key দিয়ে হবে)
do $$
begin
  if exists (select 1 from information_schema.schemata
              where schema_name = 'storage') then
    insert into storage.buckets (id, name, public)
    values ('hajira-voice', 'hajira-voice', true)
    on conflict (id) do nothing;
  end if;
end $$;

-- কলের কথাটা (এক জায়গা থেকেই তৈরি হয়, endpoint এটাই পড়বে)
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select 'আসসালামু আলাইকুম। ' || p_name || ' থেকে বলছি। আজ আপনার '
    || case p_gender when 'male' then 'ছেলে'
                     when 'female' then 'মেয়ে'
                     else 'সন্তান' end
    || case when p_type = 'school' then ' স্কুলে' else ' মাদ্রাসায়' end
    || case p_status when 'present' then ' উপস্থিত হয়েছে।'
                     when 'absent' then ' উপস্থিত হয়নি।'
                     else ' ছুটিতে আছে।' end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- প্রতিষ্ঠানের সেটিং + ৯টা variant-এর সারি নিশ্চিত করা।
-- নাম/ধরন বদলালে কথা বদলায়, তাই ওই variant আবার pending হয়
-- (পুরনো ফাইল একই path-এ নতুন করে লেখা হবে)।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare m madrasas; g text; s text; v_variant text; v_text text;
begin
  select * into m from madrasas where id = p_madrasa_id;
  if m.id is null then return; end if;
  insert into hajira_call_settings (madrasa_id) values (m.id)
  on conflict (madrasa_id) do nothing;
  foreach g in array array['male','female','child'] loop
    foreach s in array array['present','absent','leave'] loop
      v_variant := g || '_' || s;
      v_text := hajira_call_text(m.name,
                  coalesce(m.institution_type, 'madrasa'),
                  case g when 'child' then '' else g end, s);
      insert into hajira_voice_files
        (madrasa_id, variant, text_content, storage_path)
      values (m.id, v_variant, v_text,
              m.id::text || '/' || v_variant || '.wav')
      on conflict (madrasa_id, variant) do update
        set text_content = excluded.text_content,
            status = case
              when hajira_voice_files.text_content
                     <> excluded.text_content then 'pending'
              else hajira_voice_files.status end,
            updated_at = now()
        where hajira_voice_files.text_content
                <> excluded.text_content;
    end loop;
  end loop;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- নতুন প্রতিষ্ঠান তৈরি/নাম বদল হলেই ভয়েসের সারি তৈরি
create or replace function hajira_voice_on_madrasa()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  perform hajira_voice_ensure(new.id);
  return new;
end $$;
drop trigger if exists madrasas_hajira_voice on madrasas;
create trigger madrasas_hajira_voice
  after insert or update of name, institution_type on madrasas
  for each row execute function hajira_voice_on_madrasa();

-- আগের সব প্রতিষ্ঠানের জন্যও সারি বানিয়ে রাখা
do $$
declare r record;
begin
  for r in select id from madrasas loop
    perform hajira_voice_ensure(r.id);
  end loop;
end $$;

-- অ্যাডমিন: হাজিরা কলের অবস্থা (চালু/বন্ধ + ভয়েস তৈরি কিনা)
create or replace function admin_hajira_call_get(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant','teacher']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  perform hajira_voice_ensure(a.madrasa_id);
  return jsonb_build_object(
    'is_enabled', coalesce((select is_enabled
                              from hajira_call_settings
                             where madrasa_id = a.madrasa_id), true),
    'attendance_module_on', not exists (
      select 1 from madrasa_modules
       where madrasa_id = a.madrasa_id
         and module_key = 'attendance' and not is_enabled),
    'voice_ready', (select count(*) from hajira_voice_files
                     where madrasa_id = a.madrasa_id
                       and status = 'ready'),
    'voice_total', (select count(*) from hajira_voice_files
                     where madrasa_id = a.madrasa_id),
    'voices', coalesce((
      select jsonb_agg(jsonb_build_object(
               'variant', variant, 'status', status,
               'text', text_content, 'storage_path', storage_path)
             order by variant)
        from hajira_voice_files
       where madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;
grant execute on function admin_hajira_call_get(uuid)
  to anon, authenticated;

-- অ্যাডমিন: হাজিরা কল চালু/বন্ধ (শুধু মুহতামিম)
create or replace function admin_hajira_call_set(
  p_token uuid, p_enabled boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if a.madrasa_id is null then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  perform hajira_voice_ensure(a.madrasa_id);
  update hajira_call_settings
     set is_enabled = coalesce(p_enabled, is_enabled),
         updated_at = now()
   where madrasa_id = a.madrasa_id;
  return jsonb_build_object('ok', true,
    'is_enabled', (select is_enabled from hajira_call_settings
                    where madrasa_id = a.madrasa_id));
end $$;
grant execute on function admin_hajira_call_set(uuid, boolean)
  to anon, authenticated;

-- অভিভাবক: আজকের হাজিরা কলের তথ্য (অ্যাপ বাজাবে কিনা,
-- কোন ভয়েস ফাইল বাজবে)। হাজিরা না হলে should_call=false।
-- call_key বদলালেই (নতুন দিন/অবস্থা বদল) অ্যাপ আবার বাজাবে;
-- একই call_key-তে একবারই বাজানো অ্যাপের দায়িত্ব।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text;
  vf hajira_voice_files;
begin
  st := guardian_student(p_token, p_student_id);
  select * into m from madrasas where id = st.madrasa_id;
  perform hajira_voice_ensure(st.madrasa_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_enabled := coalesce((select is_enabled
                           from hajira_call_settings
                          where madrasa_id = st.madrasa_id), true);
  if v_att then
    select status into v_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;
  v_variant := case coalesce(st.gender,'')
                 when 'male' then 'male'
                 when 'female' then 'female'
                 else 'child' end
               || '_' || coalesce(v_status, 'present');
  select * into vf from hajira_voice_files
   where madrasa_id = st.madrasa_id and variant = v_variant;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    'should_call', v_enabled and v_att and v_status is not null,
    'is_enabled', v_enabled,
    'call_key', case when v_status is null then null
                     else st.id::text || ':' || v_today::text
                          || ':' || v_status end,
    'institution_name', m.name,
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'gender', coalesce(st.gender, ''),
    'variant', case when v_status is null then null else v_variant end,
    'text', case when v_status is null then null
                 else hajira_call_text(m.name,
                        coalesce(m.institution_type, 'madrasa'),
                        coalesce(st.gender,''), v_status) end,
    'voice', case when v_status is null then null
                  else jsonb_build_object(
                    'status', coalesce(vf.status, 'pending'),
                    'bucket', 'hajira-voice',
                    'storage_path', vf.storage_path) end);
end $$;
grant execute on function guardian_hajira_call(uuid, uuid)
  to anon, authenticated;

-- ছাত্র সেভে লিঙ্গও যাবে (p.gender: male/female/'' )
create or replace function admin_save_student(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_code text;
        v_mobile text; v_pin text; v_hash text;
        v_adm numeric; v_mon numeric;
begin
  a := require_user_module(p_token, 'students', array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  v_mobile := normalize_mobile(p->>'guardian_mobile');
  if length(v_mobile) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  v_pin := coalesce(p->>'guardian_pin','');
  if v_pin <> '' and length(normalize_pin(v_pin)) < 4 then
    raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  if coalesce(p->>'gender','') not in ('','male','female') then
    raise exception 'ছেলে/মেয়ে ঠিক বেছে নিন।';
  end if;
  v_adm := coalesce(nullif(p->>'admission_fee','')::numeric, 0);
  v_mon := coalesce(nullif(p->>'monthly_fee','')::numeric, 0);
  if v_adm < 0 or v_mon < 0 then
    raise exception 'ভর্তি ফি ও মাসিক ফি ঋণাত্মক হতে পারে না।';
  end if;
  select guardian_pin_hash into v_hash from students
   where madrasa_id = a.madrasa_id and guardian_pin_hash is not null
     and right(normalize_mobile(guardian_mobile), 11) = right(v_mobile, 11)
     and id is distinct from nullif(p->>'id','')::uuid
   order by created_at limit 1;
  if v_pin = '' and v_hash is null
     and (nullif(p->>'id','') is null
          or not exists (select 1 from students
                          where id = (p->>'id')::uuid
                            and madrasa_id = a.madrasa_id
                            and guardian_pin_hash is not null)) then
    raise exception 'অভিভাবকের পিন দিন। মোবাইল নম্বরটাই অভিভাবকের username, পিনটা আপনি বসিয়ে দিন।';
  end if;
  v_code := nullif(trim(coalesce(p->>'student_code','')),'');
  if v_code is null then
    select student_code into v_code from students
     where id = nullif(p->>'id','')::uuid and madrasa_id = a.madrasa_id;
  end if;
  if v_code is null then
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
  end if;
  if nullif(p->>'id','') is null then
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, card_expiry, admission_fee, monthly_fee, gender)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date, v_adm, v_mon,
        coalesce(p->>'gender',''))
    returning id into v_id;
  else
    update students set
        student_code = v_code, name = trim(p->>'name'),
        father_name = coalesce(p->>'father_name',''), mother_name = coalesce(p->>'mother_name',''),
        class_id = nullif(p->>'class_id','')::uuid, roll_no = coalesce(p->>'roll_no',''),
        date_of_birth = nullif(p->>'date_of_birth','')::date,
        blood_group = coalesce(p->>'blood_group',''),
        guardian_name = coalesce(p->>'guardian_name',''),
        guardian_mobile = v_mobile,
        guardian_pin_hash = case when v_pin <> ''
                                 then crypt(normalize_pin(v_pin), gen_salt('bf'))
                                 when guardian_pin_hash is null then v_hash
                                 else guardian_pin_hash end,
        address = coalesce(p->>'address',''),
        photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','') else photo_data end,
        card_expiry = nullif(p->>'card_expiry','')::date,
        admission_fee = case when p ? 'admission_fee' then v_adm else admission_fee end,
        monthly_fee = case when p ? 'monthly_fee' then v_mon else monthly_fee end,
        gender = case when p ? 'gender' then coalesce(p->>'gender','') else gender end,
        is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  end if;
  if v_pin <> '' then
    update students
       set guardian_pin_hash = (select guardian_pin_hash from students where id = v_id)
     where madrasa_id = a.madrasa_id
       and right(normalize_mobile(guardian_mobile), 11) = right(v_mobile, 11);
  end if;
  return jsonb_build_object('id', v_id, 'student_code', v_code);
exception when unique_violation then
  raise exception 'এই আইডি নম্বর আগেই আছে। অন্য আইডি নম্বর দিন।';
end $$;
grant execute on function admin_save_student(uuid, jsonb)
  to anon, authenticated;

-- যাচাই
select 'step33' as step,
  to_regclass('public.hajira_call_settings') is not null as settings_tbl,
  to_regclass('public.hajira_voice_files') is not null as voice_tbl,
  to_regprocedure('public.guardian_hajira_call(uuid,uuid)')
    is not null as guardian_fn,
  to_regprocedure('public.admin_hajira_call_set(uuid,boolean)')
    is not null as admin_set_fn,
  exists (select 1 from information_schema.columns
           where table_name = 'students'
             and column_name = 'gender') as gender_col;
