-- ============================================================
-- ধাপ ২২: রাসেল ভাইয়ের ৯ বিষয়ের ঘাটতি ঠিক করা (সব প্রতিষ্ঠান)
--
-- ২) ছাত্র যোগ করলেই অভিভাবকের অ্যাকাউন্ট: মোবাইলই username,
--    পিন অ্যাডমিন নিজে দেবেন (বাধ্যতামূলক)। একই মোবাইলের
--    আরেক সন্তান থাকলে আগের পিনই চলবে। অভিভাবক লগইন করে
--    নিজে পিন বদলাতে পারবেন (guardian_change_pin)।
--    ভর্তি আবেদন অনুমোদনের সময়ও পিন দিতে হবে।
-- ৩) ছাত্রের ছবি: বকেয়া তালিকা, মাসিক হাজিরা, রসিদ ও
--    ছাত্রের ফি হিসাবে photo_data যোগ।
-- ৪) fetch শুধু যা চাওয়া হবে: public_site থেকে ভেতরের
--    ব্যালান্স বাদ; site_core (শুধু সেটিংস+মডিউল, গ্যালারি/
--    নোটিশ/শিক্ষকের ছবি নয়) অ্যাডমিন/লগইন পেজের জন্য;
--    admin_list_students-এর হালকা রূপ (p_light) ফি পেজের
--    ড্রপডাউনের জন্য — ছবি/ঠিকানা আসবে না।
-- ৭) টেমপ্লেট বদলানো যাবে না: admin_save_settings-এ
--    site_template বদলাতে গেলে error (সুপার অ্যাডমিনের
--    বাছাইই শেষ)। নাম/স্লোগান/লোগো আগের মতোই বদলানো যাবে।
-- ৯) সাবস্ক্রিপশন: কোন প্যাকেজ, কত টাকায়, ট্রায়াল কিনা —
--    admin_subscription_status-এ যোগ। নোটিশ শিক্ষকও
--    মুছতে পারবেন (আগে শুধু মুহতামিম পারতেন)।
--
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই
-- অংশ আছে। pgcrypto ব্যবহার করা ফাংশনে search_path
-- public, extensions রাখা হয়েছে (step18-এর শিক্ষা)।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর js/app.js
-- (নতুন app.js guardian_change_pin/site_core ডাকে)।
-- ============================================================

-- ---------- ৪) হালকা সাইট তথ্য: অ্যাডমিন/লগইন পেজের জন্য ----------
-- শুধু সেটিংস (ব্যালান্স ছাড়া) + মডিউল; গ্যালারি/নোটিশ/
-- শিক্ষকের ছবি আসবে না — যা চাওয়া হবে শুধু তাই fetch।
create or replace function site_core(p_slug text) returns jsonb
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
    'found', true, 'active', true, 'core', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'settings', to_jsonb(s) - 'madrasa_id'
                - 'opening_balance' - 'opening_zakat_balance',
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
    'notices', '[]'::jsonb, 'files', '[]'::jsonb, 'gallery', '[]'::jsonb);
end $$;

-- ---------- ৪) পাবলিক সাইট: ভেতরের ব্যালান্স বাইরে যাবে না ----------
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

-- ---------- ৭) সেটিংস সেভ: টেমপ্লেট বদলানো যাবে না ----------
-- step20-এর ফাংশন হুবহু, শুধু site_template বদলের চেষ্টায়
-- error, আর ID কার্ডের টেমপ্লেট বাছতে মডিউল লাগবে না
-- (আইডি কার্ড সবসময় দেখা যাবে)।
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_current text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if coalesce(nullif(p->>'opening_balance','')::numeric, 0) < 0
     or coalesce(nullif(p->>'opening_zakat_balance','')::numeric, 0) < 0 then
    raise exception 'শুরুর ব্যালান্স ঋণাত্মক হতে পারে না।';
  end if;
  if nullif(p->>'site_template','') is not null then
    select site_template into v_current
      from institution_settings where madrasa_id = a.madrasa_id;
    if p->>'site_template' is distinct from v_current then
      raise exception 'টেমপ্লেট বদলানো যাবে না। প্রথমে যেটা বেছে নেওয়া হয়েছে সেটাই থাকবে।';
    end if;
  end if;
  if (p ? 'site_sections') and jsonb_typeof(p->'site_sections') <> 'object' then
    raise exception 'অংশের সেটিং ঠিকমতো আসেনি। আবার চেষ্টা করুন।';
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
    hero_title = coalesce(p->>'hero_title', hero_title),
    hero_text = coalesce(p->>'hero_text', hero_text),
    hero_photo_data = case when p ? 'hero_photo_data'
                           then nullif(p->>'hero_photo_data','') else hero_photo_data end,
    principal_name = coalesce(p->>'principal_name', principal_name),
    principal_designation = coalesce(p->>'principal_designation', principal_designation),
    principal_message = coalesce(p->>'principal_message', principal_message),
    principal_photo_data = case when p ? 'principal_photo_data'
                                then nullif(p->>'principal_photo_data','')
                                else principal_photo_data end,
    office_hours = coalesce(p->>'office_hours', office_hours),
    map_url = coalesce(p->>'map_url', map_url),
    facebook_url = coalesce(p->>'facebook_url', facebook_url),
    youtube_url = coalesce(p->>'youtube_url', youtube_url),
    site_sections = case when p ? 'site_sections' then p->'site_sections'
                         else site_sections end,
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- ২) ছাত্র সেভ: অভিভাবকের পিন বাধ্যতামূলক ----------
-- নতুন ছাত্রে পিন না দিলে একই মোবাইলের আগের সন্তানের পিন
-- চলবে; তাও না থাকলে error — অ্যাকাউন্ট ছাড়া ছাত্র হবে না।
-- পিন দিলে একই মোবাইলের সব সন্তানে একই পিন বসবে
-- (অভিভাবকের একটাই অ্যাকাউন্ট)।
create or replace function admin_save_student(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_code text;
        v_mobile text; v_pin text; v_hash text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ছাত্রের নাম দিন।'; end if;
  v_mobile := normalize_mobile(p->>'guardian_mobile');
  if length(v_mobile) < 11 then
    raise exception 'অভিভাবকের সঠিক মোবাইল নম্বর দিন।';
  end if;
  v_pin := coalesce(p->>'guardian_pin','');
  if v_pin <> '' and length(normalize_pin(v_pin)) < 4 then
    raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
  end if;
  -- একই মোবাইলের আগের সন্তানের পিন (থাকলে)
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
    -- সম্পাদনায় আইডি খালি রাখলে আগেরটাই থাকবে
    select student_code into v_code from students
     where id = nullif(p->>'id','')::uuid and madrasa_id = a.madrasa_id;
  end if;
  if v_code is null then
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
  end if;
  if nullif(p->>'id','') is null then
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data, card_expiry)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date)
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
        is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  end if;
  -- পিন বসালে একই মোবাইলের সব সন্তানে একই পিন (এক অ্যাকাউন্ট)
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

-- ---------- ২) ভর্তি আবেদন অনুমোদন: পিনসহ ----------
-- পুরনো ৩-আর্গুমেন্ট রূপ বাদ; নতুনটায় p_guardian_pin
-- ঐচ্ছিক (না দিলে একই মোবাইলের আগের পিন, তাও না থাকলে
-- error — অনুমোদন হবে না, আগে পিন দিতে হবে)।
drop function if exists admin_decide_application(uuid, uuid, boolean);
create or replace function admin_decide_application(
  p_token uuid, p_id uuid, p_approve boolean, p_guardian_pin text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; ap admission_applications; v_student uuid; v_code text;
        v_hash text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  select * into ap from admission_applications
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending';
  if ap.id is null then raise exception 'আবেদন পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।'; end if;
  if p_approve then
    if coalesce(p_guardian_pin,'') <> '' then
      if length(normalize_pin(p_guardian_pin)) < 4 then
        raise exception 'অভিভাবকের পিন কমপক্ষে ৪ সংখ্যার দিন।';
      end if;
      v_hash := crypt(normalize_pin(p_guardian_pin), gen_salt('bf'));
    else
      select guardian_pin_hash into v_hash from students
       where madrasa_id = a.madrasa_id and guardian_pin_hash is not null
         and right(normalize_mobile(guardian_mobile), 11)
             = right(normalize_mobile(ap.guardian_mobile), 11)
       order by created_at limit 1;
      if v_hash is null then
        raise exception 'অভিভাবকের পিন দিন। মোবাইল নম্বরটাই অভিভাবকের username, পিনটা আপনি বসিয়ে দিন।';
      end if;
    end if;
    v_code := 'S' || lpad((coalesce((select count(*) from students where madrasa_id = a.madrasa_id),0)+1)::text, 4, '0');
    insert into students (madrasa_id, student_code, name, father_name, mother_name, class_id,
        date_of_birth, blood_group, guardian_name, guardian_mobile, guardian_pin_hash,
        address, photo_data)
    values (a.madrasa_id, v_code, ap.student_name, ap.father_name, ap.mother_name, ap.class_id,
        ap.date_of_birth, ap.blood_group, ap.guardian_name, ap.guardian_mobile, v_hash,
        ap.address, ap.photo_data)
    returning id into v_student;
    if coalesce(p_guardian_pin,'') <> '' then
      update students set guardian_pin_hash = v_hash
       where madrasa_id = a.madrasa_id
         and right(normalize_mobile(guardian_mobile), 11)
             = right(normalize_mobile(ap.guardian_mobile), 11);
    end if;
    update admission_applications set status = 'approved', decided_by = a.id,
           decided_at = now(), created_student_id = v_student where id = p_id;
    return jsonb_build_object('status','approved','student_id',v_student,'student_code',v_code);
  else
    update admission_applications set status = 'rejected', decided_by = a.id,
           decided_at = now() where id = p_id;
    return jsonb_build_object('status','rejected');
  end if;
end $$;

-- ---------- ২) অভিভাবক নিজে পিন বদলাবেন (লগইন অবস্থায়) ----------
create or replace function guardian_change_pin(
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
  update students
     set guardian_pin_hash = crypt(normalize_pin(p_new_pin), gen_salt('bf'))
   where madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11);
  -- অন্য জায়গার লগইন বন্ধ, এই লগইনটা থাকবে
  delete from sessions
   where kind = 'guardian' and madrasa_id = s.madrasa_id
     and right(normalize_mobile(guardian_mobile), 11)
         = right(normalize_mobile(s.guardian_mobile), 11)
     and token <> p_token;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- ৪) ছাত্র তালিকা: হালকা রূপ (ড্রপডাউনের জন্য) ----------
drop function if exists admin_list_students(uuid, text);
create or replace function admin_list_students(
  p_token uuid, p_search text default '', p_light boolean default false)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token);
  return coalesce((
    select jsonb_agg(
      case when coalesce(p_light, false) then jsonb_build_object(
        'id', st.id, 'student_code', st.student_code, 'name', st.name,
        'class_id', st.class_id, 'is_active', st.is_active,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      else jsonb_build_object(
        'id', st.id, 'student_code', st.student_code, 'name', st.name,
        'father_name', st.father_name, 'mother_name', st.mother_name,
        'class_id', st.class_id, 'roll_no', st.roll_no,
        'date_of_birth', st.date_of_birth, 'blood_group', st.blood_group,
        'guardian_name', st.guardian_name, 'guardian_mobile', st.guardian_mobile,
        'address', st.address, 'photo_data', st.photo_data,
        'card_expiry', st.card_expiry, 'is_active', st.is_active,
        'has_pin', st.guardian_pin_hash is not null,
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end)
      end
      order by c.sort_order, st.roll_no, st.name)
    from students st left join classes c on c.id = st.class_id
    where st.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = st.class_id))
      and (coalesce(p_search,'') = '' or st.name ilike '%'||p_search||'%'
           or st.student_code ilike '%'||p_search||'%'
           or st.guardian_mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

-- ---------- ৩) বকেয়া তালিকায় ছাত্রের ছবি ----------
create or replace function admin_fee_dues(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  return coalesce((
    select jsonb_agg(t.x order by t.class_sort, t.roll_sort nulls last, t.name)
    from (
      select jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'guardian_mobile', st.guardian_mobile,
        'photo_data', st.photo_data,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'total_due', student_fee_total(st),
        'total_paid', student_fee_paid(st.id),
        'balance', greatest(student_fee_total(st) - student_fee_paid(st.id), 0)) as x,
        coalesce(c.sort_order, 9999) as class_sort,
        (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) as roll_sort, st.name as name
      from students st left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
    ) t
  ), '[]'::jsonb);
end $$;

-- ---------- ৩) মাসিক হাজিরায় ছাত্রের ছবি ----------
create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token);
  perform require_module(a.madrasa_id, 'attendance');
  perform require_teacher_class(a, p_class_id);
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'days_marked', (select count(distinct att_date) from attendance
                     where madrasa_id = a.madrasa_id
                       and att_date >= v_from and att_date < v_to
                       and student_id in (select id from students
                                           where madrasa_id = a.madrasa_id
                                             and class_id = p_class_id)),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code, 'roll_no', x.roll_no,
        'photo_data', x.photo_data,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no, st.photo_data,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active and st.class_id = p_class_id
        group by st.id, st.name, st.student_code, st.roll_no, st.photo_data
      ) x
    ), '[]'::jsonb));
end $$;

-- ---------- ৩+৮) রসিদে ছাত্রের ছবি ----------
create or replace function admin_record_fee_payment(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text; v_amount numeric;
        v_total numeric; v_paid numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'কোন খাতে টাকা নিচ্ছেন লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
  insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method,
                            receipt_no, received_by)
  values (a.madrasa_id, st.id, trim(p->>'title'), v_amount,
          coalesce(nullif(p->>'paid_on','')::date, current_date),
          coalesce(p->>'method','cash'), v_receipt, a.id)
  returning id into v_id;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt,
    'student_name', st.name, 'student_code', st.student_code,
    'photo_data', st.photo_data,
    'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                  then ' ('||section||')' else '' end
                              from classes where id = st.class_id), ''),
    'title', trim(p->>'title'), 'amount', v_amount,
    'paid_on', coalesce(nullif(p->>'paid_on','')::date, current_date),
    'method', coalesce(p->>'method','cash'),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0));
end $$;

-- ---------- ৩+৮) ছাত্রের ফি হিসাবে ছবি ----------
create or replace function admin_student_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; st students; v_total numeric; v_paid numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'fees');
  select * into st from students where id = p_student_id and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  v_total := student_fee_total(st);
  v_paid := student_fee_paid(st.id);
  return jsonb_build_object(
    'student', jsonb_build_object(
      'id', st.id, 'name', st.name, 'student_code', st.student_code,
      'photo_data', st.photo_data,
      'class_name', coalesce((select name || case when coalesce(section,'')<>''
                                                    then ' ('||section||')' else '' end
                                from classes where id = st.class_id), '')),
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by sort_order, title)
      from class_fees where madrasa_id = a.madrasa_id
        and (class_id is null or class_id = st.class_id)), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

-- ---------- ৯) নোটিশ শিক্ষকও মুছতে পারবেন ----------
create or replace function admin_delete_notice(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','teacher']);
  perform require_module(a.madrasa_id, 'notices');
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- ৯) সাবস্ক্রিপশন: প্যাকেজ ও টাকা ----------
create or replace function admin_subscription_status(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  m madrasas;
  o pathangon_payment_orders;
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
  -- সর্বশেষ মিলে-যাওয়া/অনুমোদিত অর্ডার = নেওয়া প্যাকেজ
  select * into o from pathangon_payment_orders
   where institution_id = m.id and status in ('matched', 'approved')
   order by updated_at desc, created_at desc limit 1;
  return jsonb_build_object(
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code,
    'subscription_expires_at', m.subscription_until,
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
      when coalesce(m.is_trial, false) and o.id is null
        then 'ফ্রি ট্রায়াল চলছে। এখনো কোনো প্যাকেজ নেওয়া হয়নি।'
      when o.id is null
        then 'এখনো কোনো প্যাকেজ নেওয়া হয়নি।'
      when v_status = 'expired'
        then 'সাবস্ক্রিপশনের মেয়াদ শেষ। নবায়ন করুন।'
      else 'সাবস্ক্রিপশন চালু আছে।' end);
end $$;

grant execute on function site_core(text) to anon, authenticated;
grant execute on function guardian_change_pin(uuid, text, text) to anon, authenticated;
grant execute on function admin_decide_application(uuid, uuid, boolean, text)
  to anon, authenticated;
grant execute on function admin_list_students(uuid, text, boolean)
  to anon, authenticated;

-- যাচাই
select 'step22' as step,
       to_regprocedure('public.site_core(text)') is not null as site_core,
       to_regprocedure('public.guardian_change_pin(uuid,text,text)') is not null
         as guardian_change_pin,
       to_regprocedure('public.admin_decide_application(uuid,uuid,boolean,text)')
         is not null as decide_with_pin,
       to_regprocedure('public.admin_list_students(uuid,text,boolean)')
         is not null as students_light;
