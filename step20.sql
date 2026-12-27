-- ============================================================
-- ধাপ ২০: "ওয়েবসাইট সাজান" পেজের ডেটা
-- প্রতিষ্ঠান অ্যাডমিন (muhtamim) নিজে manually ওয়েবসাইট সাজাবেন:
-- হিরোর শিরোনাম/লেখা/ছবি, মুহতামিম/প্রধান শিক্ষকের বার্তা ও ছবি,
-- অফিস সময়/ম্যাপ/সোশ্যাল লিংক, হোমপেজের অংশ দেখানো/লুকানো,
-- নিজের ধরনের টেমপ্লেট বাছাই, শিক্ষকের ছবি ও ক্রম।
-- idempotent: আবার চালালেও ক্ষতি নেই। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
-- ============================================================

-- ---------- institution_settings: সাজানোর নতুন ঘর ----------
alter table institution_settings
  add column if not exists hero_title text not null default '';
alter table institution_settings
  add column if not exists hero_text text not null default '';
alter table institution_settings
  add column if not exists hero_photo_data text;
alter table institution_settings
  add column if not exists principal_name text not null default '';
alter table institution_settings
  add column if not exists principal_designation text not null default '';
alter table institution_settings
  add column if not exists principal_message text not null default '';
alter table institution_settings
  add column if not exists principal_photo_data text;
alter table institution_settings
  add column if not exists office_hours text not null default '';
alter table institution_settings
  add column if not exists map_url text not null default '';
alter table institution_settings
  add column if not exists facebook_url text not null default '';
alter table institution_settings
  add column if not exists youtube_url text not null default '';
-- হোমপেজের অংশ দেখানো/লুকানো: {"notices": false, ...} — ঘর না থাকলে দেখাবে
alter table institution_settings
  add column if not exists site_sections jsonb not null default '{}'::jsonb;

-- ---------- teachers: ছবি ও সাজানোর ক্রম ----------
alter table teachers add column if not exists photo_data text;
alter table teachers
  add column if not exists sort_order int not null default 0;

-- ---------- অ্যাডমিন: সেটিংস সেভ (সাজানোর ঘরসহ) ----------
-- আগের সব ঘর আগের মতোই; নতুন ঘরগুলো p-তে থাকলেই বদলাবে
-- (আংশিক সেভে বাকি ঘর ছোঁয়া হয় না)। টেমপ্লেট বাছাই এখন
-- প্রতিষ্ঠান অ্যাডমিনও পারবেন, তবে শুধু নিজের ধরনের (স্কুল/মাদ্রাসা)।
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_type text;
begin
  a := require_admin(p_token, array['muhtamim']);
  if nullif(p->>'id_card_template','') is not null then
    perform require_module(a.madrasa_id, 'id_card');
  end if;
  if coalesce(nullif(p->>'opening_balance','')::numeric, 0) < 0
     or coalesce(nullif(p->>'opening_zakat_balance','')::numeric, 0) < 0 then
    raise exception 'শুরুর ব্যালান্স ঋণাত্মক হতে পারে না।';
  end if;
  if nullif(p->>'site_template','') is not null then
    select institution_type into v_type from madrasas where id = a.madrasa_id;
    if not valid_site_template(coalesce(v_type, 'madrasa'), p->>'site_template') then
      raise exception 'এই ধরনের প্রতিষ্ঠানের জন্য টেমপ্লেট ঠিক বেছে নিন।';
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
    site_template = coalesce(nullif(p->>'site_template',''), site_template),
    updated_at = now()
  where madrasa_id = a.madrasa_id;
  update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name) where id = a.madrasa_id;
end $$;

-- ---------- পাবলিক ওয়েবসাইট: শিক্ষকের ছবি ও ক্রম ----------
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

-- ---------- অ্যাডমিন: শিক্ষক তালিকা (ছবি ও ক্রমসহ) ----------
create or replace function admin_list_teachers(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'teachers');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'name', t.name, 'designation', t.designation,
      'mobile', t.mobile, 'joining_date', t.joining_date,
      'monthly_salary', t.monthly_salary, 'is_active', t.is_active,
      'photo_data', t.photo_data, 'sort_order', t.sort_order,
      'last_paid_month', x.last_month, 'last_paid_on', x.last_on)
      order by t.is_active desc, t.sort_order, t.created_at)
    from teachers t
    left join (select teacher_id, max(month) as last_month,
                      max(paid_on) as last_on
                 from salary_payments where madrasa_id = a.madrasa_id
                group by teacher_id) x on x.teacher_id = t.id
    where t.madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

-- ---------- অ্যাডমিন: শিক্ষক সেভ (ছবি ও ক্রমসহ) ----------
-- photo_data/sort_order p-তে না থাকলে আগেরটাই থাকবে, তাই
-- বেতন-পেজের পুরনো ফর্ম থেকে সেভেও ছবি/ক্রম মুছবে না।
create or replace function admin_save_teacher(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_salary numeric;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'teachers');
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'শিক্ষকের নাম দিন।'; end if;
  v_salary := coalesce(nullif(p->>'monthly_salary','')::numeric, 0);
  if v_salary < 0 then raise exception 'বেতনের পরিমাণ ঠিক দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into teachers (madrasa_id, name, designation, mobile,
                          joining_date, monthly_salary, is_active,
                          photo_data, sort_order)
    values (a.madrasa_id, trim(p->>'name'), coalesce(p->>'designation',''),
            normalize_mobile(p->>'mobile'),
            nullif(p->>'joining_date','')::date, v_salary,
            coalesce((p->>'is_active')::boolean, true),
            case when p ? 'photo_data' then nullif(p->>'photo_data','') end,
            coalesce(nullif(p->>'sort_order','')::int, 0))
    returning id into v_id;
  else
    update teachers set name = trim(p->>'name'),
      designation = coalesce(p->>'designation',''),
      mobile = normalize_mobile(p->>'mobile'),
      joining_date = nullif(p->>'joining_date','')::date,
      monthly_salary = v_salary,
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      photo_data = case when p ? 'photo_data' then nullif(p->>'photo_data','')
                        else photo_data end,
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'শিক্ষক পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- যাচাই: নতুন ঘরগুলো আছে কিনা
select table_name, column_name from information_schema.columns
where table_schema = 'public'
  and ((table_name = 'institution_settings' and column_name in
        ('hero_title','hero_text','hero_photo_data','principal_name',
         'principal_designation','principal_message','principal_photo_data',
         'office_hours','map_url','facebook_url','youtube_url','site_sections'))
       or (table_name = 'teachers' and column_name in ('photo_data','sort_order')))
order by table_name, column_name;
