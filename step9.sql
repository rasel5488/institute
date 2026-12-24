-- ============================================================
-- পাঠাঙ্গন — ধাপ ৯: সুপার অ্যাডমিনের কাজ ও পারমিশন
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না। step6–8 আগে চালানো
-- থাকতে হবে (site_template কলাম সেখান থেকে আসে)।
--
-- যা যা যোগ হলো:
--  * প্রতিষ্ঠানের ধরন (school/madrasa) ও সাবস্ক্রিপশনের মেয়াদ/অবস্থা
--  * স্কুল টেমপ্লেট school-1 … school-5 টেমপ্লেট চেকে
--  * এক ফর্মে প্রতিষ্ঠান + অ্যাডমিন অ্যাকাউন্ট + মডিউল বাছাই তৈরি
--    (super_create_institution)
--  * অ্যাডমিন অ্যাকাউন্টের তালিকা, PIN রিসেট, বন্ধ/চালু;
--    আলাদা সুপার অ্যাডমিন অ্যাকাউন্ট তৈরির ফাংশন
--  * লিডের তালিকা, নতুন লিডের সংখ্যা, দেখা হয়েছে চিহ্ন
--  * সাইট বন্ধ করলে ওই প্রতিষ্ঠানের চলতি সেশনও বন্ধ
--  * সুপার অ্যাডমিনের গুরুত্বপূর্ণ কাজের রেকর্ড (super_audit_log)
--  * আইডি কার্ড মডিউলের সার্ভার-পাশের বন্ধ-যাচাই
-- সব নতুন ফাংশনে সার্ভার পাশে super_admin যাচাই আছে।
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- প্রতিষ্ঠানের ধরন ও সাবস্ক্রিপশন ----------
alter table madrasas
  add column if not exists institution_type text not null default 'madrasa';
alter table madrasas
  add column if not exists subscription_until date;
alter table madrasas
  add column if not exists subscription_status text not null default 'active';

do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'madrasas'::regclass and contype = 'c'
       and (pg_get_constraintdef(oid) like '%institution_type%'
            or pg_get_constraintdef(oid) like '%subscription_status%')
  loop
    execute format('alter table madrasas drop constraint %I', c.conname);
  end loop;
end $$;
alter table madrasas
  add constraint madrasas_institution_type_check
  check (institution_type in ('school', 'madrasa'));
alter table madrasas
  add constraint madrasas_subscription_status_check
  check (subscription_status in ('active', 'expired'));

-- ---------- টেমপ্লেট চেকে স্কুল টেমপ্লেট ১–৫ ----------
alter table institution_settings
  add column if not exists site_template text not null default 'madrasa-1';
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
     where conrelid = 'institution_settings'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) like '%site_template%'
  loop
    execute format('alter table institution_settings drop constraint %I', c.conname);
  end loop;
end $$;
alter table institution_settings
  add constraint institution_settings_site_template_check
  check (site_template in ('madrasa-1', 'madrasa-2', 'madrasa-3', 'madrasa-4', 'madrasa-5',
                           'school-1', 'school-2', 'school-3', 'school-4', 'school-5'));

-- ---------- লিড (দোকানের যোগাযোগ ফর্ম থেকে আসে; লাইভে টেবিল আগেই আছে) ----------
create table if not exists pathangon_leads (
  id uuid primary key default gen_random_uuid(),
  name text not null default '',
  institution text not null default '',
  phone text not null check (phone ~ '^01[0-9]{9}$'),
  type text not null default '',
  template text not null default '',
  created_at timestamptz not null default now()
);
alter table pathangon_leads add column if not exists seen_at timestamptz;
alter table pathangon_leads
  add column if not exists seen_by uuid references admin_users(id) on delete set null;
alter table pathangon_leads enable row level security;
-- ওয়েবসাইট শুধু লিড জমা দিতে পারবে, পড়তে/বদলাতে পারবে না
grant insert on public.pathangon_leads to anon;
do $$
begin
  if not exists (select 1 from pg_policies
                  where schemaname = 'public' and tablename = 'pathangon_leads'
                    and policyname = 'website can insert lead') then
    create policy "website can insert lead" on public.pathangon_leads
      for insert to anon with check (true);
  end if;
end $$;

-- ---------- সুপার অ্যাডমিনের কাজের রেকর্ড ----------
create table if not exists super_audit_log (
  id uuid primary key default gen_random_uuid(),
  admin_user_id uuid references admin_users(id) on delete set null,
  admin_username text not null default '',
  action text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table super_audit_log enable row level security;
revoke all on super_audit_log from anon, authenticated;

-- ---------- সাহায্যকারী ----------
create or replace function super_audit(p_admin admin_users, p_action text,
                                       p_details jsonb default '{}'::jsonb)
returns void language sql security definer set search_path = public as $$
  insert into super_audit_log (admin_user_id, admin_username, action, details)
  values (p_admin.id, p_admin.username, p_action, coalesce(p_details, '{}'::jsonb))
$$;

create or replace function valid_site_template(p_type text, p_template text)
returns boolean language sql immutable as $$
  select case
    when p_type = 'school' then
      coalesce(p_template, '') in ('school-1','school-2','school-3','school-4','school-5')
    when p_type = 'madrasa' then
      coalesce(p_template, '') in ('madrasa-1','madrasa-2','madrasa-3','madrasa-4','madrasa-5')
    else false end
$$;

create or replace function all_module_keys() returns text[]
language sql immutable as $$
  select array['attendance','fees','donors','accounts','files','notices','gallery',
               'exams','routine','leave','library','bkash','sms','reports','id_card',
               'teachers']
$$;

-- সাইট বন্ধ থাকলে প্রতিষ্ঠানের অ্যাডমিনের চলতি সেশনও কাজ করবে না
-- (সুপার অ্যাডমিনের madrasa_id null, তাদের সেশন আগের মতোই)
create or replace function session_admin(p_token uuid)
returns admin_users language sql stable security definer set search_path = public as $$
  select a.* from sessions s
    join admin_users a on a.id = s.admin_user_id
    left join madrasas m on m.id = a.madrasa_id
   where s.token = p_token and s.kind = 'admin' and s.expires_at > now() and a.is_active
     and (a.madrasa_id is null or m.is_active)
$$;

-- অভিভাবকের সেশনও সাইট বন্ধ হলে কাজ করবে না
create or replace function require_guardian(p_token uuid) returns sessions
language plpgsql stable security definer set search_path = public as $$
declare v_s sessions;
begin
  select s.* into v_s from sessions s
    join madrasas m on m.id = s.madrasa_id
   where s.token = p_token and s.kind = 'guardian' and s.expires_at > now() and m.is_active;
  if v_s.token is null then raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।'; end if;
  return v_s;
end $$;

create or replace function guardian_children(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s sessions;
begin
  s := require_guardian(p_token);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'father_name', st.father_name, 'blood_group', st.blood_group,
      'photo_data', st.photo_data,
      'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      order by st.created_at)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = s.madrasa_id and st.is_active
      and right(normalize_mobile(st.guardian_mobile), 11) = s.guardian_mobile
  ), '[]'::jsonb);
end $$;

-- ---------- পাবলিক ওয়েবসাইট: ধরন ও slug-ও যাবে ----------
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'section', section)
                                           order by sort_order, created_at)
                          from classes where madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object('name', name, 'designation', designation)
                       order by created_at)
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

-- ---------- আইডি কার্ড মডিউলের সার্ভার-পাশের যাচাই ----------
-- আইডি কার্ড ব্রাউজারেই বানানো হয়; খোলার আগে এই ফাংশন দিয়ে
-- সার্ভার থেকে যাচাই হবে মডিউল চালু আছে কিনা।
create or replace function admin_check_module(p_token uuid, p_key text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant','teacher']);
  if coalesce(p_key, '') <> all(all_module_keys()) then
    raise exception 'মডিউল ঠিক বেছে নিন।';
  end if;
  perform require_module(a.madrasa_id, p_key);
  return true;
end $$;

-- সেটিংসে আইডি কার্ডের টেমপ্লেট বদলাতে গেলেও মডিউল চালু থাকতে হবে
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if nullif(p->>'id_card_template','') is not null then
    perform require_module(a.madrasa_id, 'id_card');
  end if;
  if coalesce(nullif(p->>'opening_balance','')::numeric, 0) < 0
     or coalesce(nullif(p->>'opening_zakat_balance','')::numeric, 0) < 0 then
    raise exception 'শুরুর ব্যালান্স ঋণাত্মক হতে পারে না।';
  end if;
  update institution_settings set
    name = coalesce(nullif(trim(p->>'name'),''), name),
    slogan = coalesce(p->>'slogan', slogan),
    logo_data = case when p ? 'logo_data' then nullif(p->>'logo_data','') else logo_data end,
    address = coalesce(p->>'address', address), phone = coalesce(p->>'phone', phone),
    email = coalesce(p->>'email', email), website = coalesce(p->>'website', website),
    about = coalesce(p->>'about', about), departments = coalesce(p->>'departments', departments),
    admission_info = coalesce(p->>'admission_info', admission_info),
    bkash_number = coalesce(p->>'bkash_number', bkash_number),
    id_card_template = coalesce(nullif(p->>'id_card_template',''), id_card_template),
    opening_balance = coalesce(nullif(p->>'opening_balance','')::numeric, opening_balance),
    opening_zakat_balance = coalesce(nullif(p->>'opening_zakat_balance','')::numeric,
                                     opening_zakat_balance),
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের তালিকা ----------
create or replace function super_list_madrasas(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'slug', m.slug, 'name', m.name, 'is_active', m.is_active,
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

-- ---------- সুপার অ্যাডমিন: এক ফর্মে প্রতিষ্ঠান তৈরি ----------
-- p: {institution_type, name, slug, site_template,
--     admin_username, admin_display_name, admin_pin,
--     modules: {attendance: true, fees: true, ...}}
-- modules-এ না থাকলে মূল অংশ (হাজিরা/ফি/নোটিশ/শিক্ষক) চালু, বাকি বন্ধ।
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
                        subscription_until, subscription_status)
  values (v_slug, v_name, v_type,
          nullif(p->>'subscription_until','')::date,
          case when p->>'subscription_status' in ('active','expired')
               then p->>'subscription_status' else 'active' end)
  returning id into v_id;
  insert into institution_settings (madrasa_id, name, site_template)
  values (v_id, v_name, v_tpl);
  insert into sms_settings (madrasa_id) values (v_id)
  on conflict (madrasa_id) do nothing;
  foreach k in array all_module_keys() loop
    insert into madrasa_modules values (
      v_id, k,
      case when (p->'modules') ? k then coalesce((p->'modules'->>k)::boolean, false)
           else k in ('attendance','fees','notices','teachers') end);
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

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের তথ্য বদল / সাইট চালু-বন্ধ ----------
-- পুরনো কলও চলবে: {id, is_active} বা {id, name}।
-- নতুন: institution_type, subscription_until, subscription_status।
-- সাইট বন্ধ করলে ওই প্রতিষ্ঠানের সব চলতি সেশন মুছে যাবে।
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; k text; v_type text; v_tpl text; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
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
      insert into madrasa_modules values (v_id, k, k in ('attendance','fees','notices','teachers'));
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
      subscription_until = case when p ? 'subscription_until'
                                then nullif(p->>'subscription_until','')::date
                                else subscription_until end,
      subscription_status = coalesce(nullif(p->>'subscription_status',''), subscription_status)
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

-- ---------- সুপার অ্যাডমিন: টেমপ্লেট বাছাই ----------
create or replace function super_set_template(p_token uuid, p_madrasa uuid, p_template text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  select * into m from madrasas where id = p_madrasa;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  if not valid_site_template(m.institution_type, p_template) then
    raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
  end if;
  insert into institution_settings (madrasa_id, site_template)
  values (p_madrasa, p_template)
  on conflict (madrasa_id) do update
    set site_template = excluded.site_template, updated_at = now();
  perform super_audit(a, 'template_set', jsonb_build_object(
    'madrasa_id', p_madrasa, 'slug', m.slug, 'site_template', p_template));
end $$;

-- ---------- সুপার অ্যাডমিন: মডিউল চালু/বন্ধ ----------
create or replace function super_set_module(p_token uuid, p_madrasa uuid, p_key text, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  if coalesce(p_key, '') <> all(all_module_keys()) then
    raise exception 'মডিউল ঠিক বেছে নিন।';
  end if;
  select * into m from madrasas where id = p_madrasa;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  insert into madrasa_modules values (p_madrasa, p_key, p_on)
  on conflict (madrasa_id, module_key) do update set is_enabled = excluded.is_enabled;
  perform super_audit(a, 'module_set', jsonb_build_object(
    'madrasa_id', p_madrasa, 'slug', m.slug, 'module', p_key, 'is_enabled', p_on));
end $$;

-- ---------- সুপার অ্যাডমিন: প্রতিষ্ঠানের অ্যাডমিন অ্যাকাউন্ট ----------
-- এখান থেকে সুপার অ্যাডমিন ভূমিকা দেওয়া যাবে না; তার জন্য আলাদা ফাংশন।
create or replace function super_create_admin(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid; m madrasas;
  v_role text := coalesce(nullif(p->>'role',''), 'muhtamim');
  v_user text := lower(trim(coalesce(p->>'username','')));
  v_pin text := normalize_pin(coalesce(p->>'pin',''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_role not in ('muhtamim','accountant','teacher') then
    raise exception 'ভূমিকা ঠিক বেছে নিন। সুপার অ্যাডমিন অ্যাকাউন্ট আলাদা অংশ থেকে বানাতে হবে।';
  end if;
  select * into m from madrasas where id = nullif(p->>'madrasa_id','')::uuid;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  if v_user !~ '^[a-z0-9._-]{3,}$' then
    raise exception 'ব্যবহারকারীর নাম ইংরেজিতে কমপক্ষে ৩ অক্ষরের দিন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then raise exception 'PIN কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (m.id, v_user, coalesce(p->>'display_name',''), v_role,
          crypt(v_pin, gen_salt('bf')))
  returning id into v_id;
  perform super_audit(a, 'admin_create', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'admin_id', v_id,
    'username', v_user, 'role', v_role));
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই ব্যবহারকারীর নাম আগেই আছে।';
end $$;

-- ---------- সুপার অ্যাডমিন: আলাদা সুপার অ্যাডমিন অ্যাকাউন্ট ----------
create or replace function super_create_super_admin(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; v_id uuid;
  v_user text := lower(trim(coalesce(p->>'username','')));
  v_pin text := normalize_pin(coalesce(p->>'pin',''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_user !~ '^[a-z0-9._-]{3,}$' then
    raise exception 'ব্যবহারকারীর নাম ইংরেজিতে কমপক্ষে ৩ অক্ষরের দিন।';
  end if;
  if v_pin !~ '^[0-9]{4,}$' then raise exception 'PIN কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (null, v_user, coalesce(p->>'display_name',''), 'super_admin',
          crypt(v_pin, gen_salt('bf')))
  returning id into v_id;
  perform super_audit(a, 'super_admin_create', jsonb_build_object(
    'admin_id', v_id, 'username', v_user));
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই ব্যবহারকারীর নাম আগেই আছে।';
end $$;

-- অ্যাকাউন্টের তালিকা: p_madrasa দিলে ওই প্রতিষ্ঠানের, না দিলে সুপার অ্যাডমিনদের।
-- PIN বা তার হ্যাশ কখনো ফেরত যাবে না।
create or replace function super_list_admins(p_token uuid, p_madrasa uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', au.id, 'madrasa_id', au.madrasa_id, 'username', au.username,
      'display_name', au.display_name, 'role', au.role,
      'is_active', au.is_active, 'created_at', au.created_at)
      order by au.created_at)
    from admin_users au
    where (p_madrasa is null and au.madrasa_id is null)
       or au.madrasa_id = p_madrasa), '[]'::jsonb);
end $$;

create or replace function super_reset_admin_pin(p_token uuid, p_admin uuid, p_pin text)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; t admin_users; v_pin text := normalize_pin(coalesce(p_pin,''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_pin !~ '^[0-9]{4,}$' then raise exception 'PIN কমপক্ষে ৪ সংখ্যার দিন।'; end if;
  select * into t from admin_users where id = p_admin;
  if t.id is null then raise exception 'অ্যাকাউন্ট পাওয়া যায়নি।'; end if;
  update admin_users set pin_hash = crypt(v_pin, gen_salt('bf')) where id = p_admin;
  delete from sessions where admin_user_id = p_admin;
  perform super_audit(a, 'admin_pin_reset', jsonb_build_object(
    'admin_id', p_admin, 'username', t.username, 'role', t.role,
    'madrasa_id', t.madrasa_id));
end $$;

create or replace function super_set_admin_active(p_token uuid, p_admin uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; t admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  if p_admin = a.id and not p_on then
    raise exception 'নিজের অ্যাকাউন্ট বন্ধ করা যাবে না।';
  end if;
  select * into t from admin_users where id = p_admin;
  if t.id is null then raise exception 'অ্যাকাউন্ট পাওয়া যায়নি।'; end if;
  if t.role = 'super_admin' and not p_on
     and (select count(*) from admin_users
           where role = 'super_admin' and is_active and id <> p_admin) = 0 then
    raise exception 'শেষ সুপার অ্যাডমিন অ্যাকাউন্ট বন্ধ করা যাবে না।';
  end if;
  update admin_users set is_active = p_on where id = p_admin;
  if not p_on then delete from sessions where admin_user_id = p_admin; end if;
  perform super_audit(a, 'admin_set_active', jsonb_build_object(
    'admin_id', p_admin, 'username', t.username, 'role', t.role,
    'madrasa_id', t.madrasa_id, 'is_active', p_on));
end $$;

-- ---------- সুপার অ্যাডমিন: লিড ----------
create or replace function super_list_leads(p_token uuid, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return jsonb_build_object(
    'new_count', (select count(*) from pathangon_leads where seen_at is null),
    'leads', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'name', l.name, 'institution', l.institution,
        'phone', l.phone, 'type', l.type, 'template', l.template,
        'created_at', l.created_at, 'seen_at', l.seen_at,
        'seen', l.seen_at is not null)
        order by l.created_at desc)
      from (select * from pathangon_leads
             order by created_at desc
             limit greatest(1, least(coalesce(p_limit, 100), 500))) l),
      '[]'::jsonb));
end $$;

create or replace function super_mark_lead_seen(p_token uuid, p_lead uuid,
                                                p_seen boolean default true)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users; l pathangon_leads;
begin
  a := require_admin(p_token, array['super_admin']);
  update pathangon_leads
     set seen_at = case when p_seen then now() else null end,
         seen_by = case when p_seen then a.id else null end
   where id = p_lead
   returning * into l;
  if l.id is null then raise exception 'লিড পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'lead_mark_seen', jsonb_build_object(
    'lead_id', p_lead, 'phone', l.phone, 'seen', p_seen));
end $$;

-- ---------- সুপার অ্যাডমিন: কাজের রেকর্ডের তালিকা ----------
create or replace function super_list_audit(p_token uuid, p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', x.id, 'admin_username', x.admin_username, 'action', x.action,
      'details', x.details, 'created_at', x.created_at)
      order by x.created_at desc)
    from (select * from super_audit_log
           order by created_at desc
           limit greatest(1, least(coalesce(p_limit, 100), 500))) x),
    '[]'::jsonb);
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;
-- সাহায্যকারী ফাংশন বাইরে থেকে ডাকা যাবে না
revoke execute on function super_audit(admin_users, text, jsonb) from anon, authenticated;
revoke execute on function valid_site_template(text, text) from anon, authenticated;
revoke execute on function all_module_keys() from anon, authenticated;
