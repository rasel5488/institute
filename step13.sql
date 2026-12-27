-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৩: ৭ দিনের ফ্রি ট্রায়াল শেষের লগইন বার্তা
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step12.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * প্রতিষ্ঠানে is_trial চিহ্ন থাকে। সুপার অ্যাডমিন ট্রায়াল চালু
--    করলে (নতুন প্রতিষ্ঠান তৈরির সময় বা পরে "৭ দিনের ফ্রি
--    ট্রায়াল চালু করুন" বোতামে) মেয়াদ আজ থেকে ৭ দিন বসে।
--  * ট্রায়ালের মেয়াদ শেষ হলে সঠিক PIN দিলেও লগইন হবে না;
--    "পাসওয়ার্ড ভুল" না দেখিয়ে দেখাবে ফ্রি ট্রায়ালের মেয়াদ
--    পূর্ণ হয়েছে, প্যাকেজ কিনে আবার চালু করুন।
--  * ভুল PIN-এ আগের মতোই ভুল বার্তা (আগে PIN যাচাই, তারপর
--    ট্রায়াল যাচাই — তথ্য ফাঁস নয়)।
--  * "পাসওয়ার্ড ভুলে গেছেন" পথেও (login_password_help) ট্রায়াল
--    শেষ হলে একই বার্তা; পাসওয়ার্ড বদলে বাধা এড়ানো যাবে না।
--  * প্যাকেজ কিনলে (পেমেন্ট মিললে) বা সুপার অ্যাডমিন হাতে মেয়াদ
--    বাড়ালে is_trial উঠে যায়, স্বাভাবিক লগইন ফিরে আসে।
--  * ট্রায়াল নয় এমন প্রতিষ্ঠানের মেয়াদ শেষ হলে আগের মতোই
--    লগইন করে রিনিউ করা যাবে (বদল হয়নি)।
-- ============================================================

alter table madrasas
  add column if not exists is_trial boolean not null default false;

-- ---------- লগইন: ট্রায়াল শেষ হলে স্পষ্ট বার্তা ----------
create or replace function login_admin(p_slug text, p_username text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m madrasas; a admin_users; v_token uuid;
begin
  if p_slug is null or p_slug = '' then
    select * into a from admin_users
     where madrasa_id is null and username = lower(trim(p_username)) and is_active;
  else
    m := madrasa_by_slug(p_slug);
    if m.id is null then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
    if not m.is_active then raise exception 'এই মাদ্রাসার সাইট এখন বন্ধ আছে।'; end if;
    select * into a from admin_users
     where madrasa_id = m.id and username = lower(trim(p_username)) and is_active;
  end if;
  if a.id is null or a.pin_hash <> crypt(normalize_pin(p_pin), a.pin_hash) then
    raise exception 'নাম বা পিন ভুল হয়েছে।';
  end if;
  if m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।';
  end if;
  insert into sessions (kind, admin_user_id, madrasa_id) values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('token', v_token, 'role', a.role,
                            'display_name', a.display_name, 'madrasa_id', a.madrasa_id);
end $$;

create or replace function login_guardian(p_slug text, p_mobile text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m madrasas; v_mobile text; v_token uuid; v_ok boolean;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is null or not m.is_active then raise exception 'মাদ্রাসা পাওয়া যায়নি।'; end if;
  v_mobile := normalize_mobile(p_mobile);
  if right(v_mobile, 11) <> v_mobile then v_mobile := right(v_mobile, 11); end if;
  select exists (
    select 1 from students
     where madrasa_id = m.id and is_active
       and right(normalize_mobile(guardian_mobile), 11) = v_mobile
       and guardian_pin_hash is not null
       and guardian_pin_hash = crypt(normalize_pin(p_pin), guardian_pin_hash)
  ) into v_ok;
  if not v_ok then raise exception 'মোবাইল নম্বর বা পিন ভুল হয়েছে।'; end if;
  if m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    raise exception 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।';
  end if;
  insert into sessions (kind, madrasa_id, guardian_mobile) values ('guardian', m.id, v_mobile)
  returning token into v_token;
  return jsonb_build_object('token', v_token);
end $$;

-- ---------- সুপার অ্যাডমিন: ট্রায়ালসহ প্রতিষ্ঠান তৈরি ----------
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
               then (now() at time zone 'Asia/Dhaka')::date + 7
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

-- ---------- সুপার অ্যাডমিন: মেয়াদ হাতে বাড়ালে ট্রায়াল চিহ্ন ওঠে ----------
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
      subscription_until = case
                                when coalesce((p->>'is_trial')::boolean, false)
                                then (now() at time zone 'Asia/Dhaka')::date + 7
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

-- ---------- সুপার অ্যাডমিন: তালিকায় ট্রায়াল চিহ্ন ----------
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
      'is_trial', coalesce(m.is_trial, false),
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

-- ---------- প্যাকেজ কিনলে ট্রায়াল চিহ্ন ওঠে ----------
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
         is_trial = false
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

-- ---------- "পাসওয়ার্ড ভুলে গেছেন" ----------
-- ট্রায়াল শেষ হলে এখানেও একই বার্তা, পাসওয়ার্ড বদলের পথ নেই।
-- প্রতিষ্ঠান-স্তরের তথ্য মাত্র, কোনো অ্যাকাউন্টের তথ্য ফাঁস হয় না।
create or replace function login_password_help(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas;
begin
  m := madrasa_by_slug(p_slug);
  if m.id is not null and coalesce(m.is_trial, false)
     and (m.subscription_status = 'expired'
          or (m.subscription_until is not null
              and m.subscription_until < (now() at time zone 'Asia/Dhaka')::date)) then
    return jsonb_build_object('trial_expired', true,
      'message_bn', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  return jsonb_build_object('trial_expired', false,
    'message_bn', 'পাসওয়ার্ড ভুলে গেলে আপনার প্রতিষ্ঠানের অ্যাডমিনের সঙ্গে যোগাযোগ করুন। তিনি নতুন PIN বসিয়ে দিতে পারবেন।');
end $$;

-- ---------- সুপার অ্যাডমিন: এক বোতামে ৭ দিনের ট্রায়াল ----------
create or replace function super_start_trial(p_token uuid, p_madrasa uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set is_trial = true,
         subscription_status = 'active',
         subscription_until = (now() at time zone 'Asia/Dhaka')::date + 7
   where id = p_madrasa
   returning * into m;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'trial_start', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'name', m.name,
    'subscription_until', m.subscription_until));
  return jsonb_build_object('id', m.id,
    'subscription_until', m.subscription_until, 'is_trial', true);
end $$;

-- ---------- অনুমতি ----------
revoke execute on function login_password_help(text) from public;
revoke execute on function super_start_trial(uuid, uuid) from public;
grant execute on function login_password_help(text) to anon, authenticated;
grant execute on function super_start_trial(uuid, uuid) to anon, authenticated;
