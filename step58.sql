-- step58: registration ধাপ ৩ — super-admin approve/reject,
-- payment_pending প্রতিষ্ঠান, নাম/মোবাইলে login, write আটক
-- (local তৈরি; live চালানো হয়নি)
-- নিয়ম: আবেদন approve হলে প্রতিষ্ঠান তৈরি হবে কিন্তু
-- activation_status='payment_pending' থাকবে — trial নয়,
-- subscription_until null। মোহতামিম login করতে পারবেন
-- (ধূসর panel + শুধু payment), অন্য ভূমিকা আটকাবে, আর
-- operational table-এ লেখা trigger দিয়ে বন্ধ থাকবে।
-- পেমেন্ট মিললে (ধাপ ৪) activation_status='live' হবে।
-- Idempotent: বারবার চালালেও একই ফল, ডাটা মুছবে না।

-- ---------- নতুন column ----------
alter table public.madrasas
  add column if not exists activation_status text
    not null default 'live';
alter table public.madrasas
  add column if not exists student_count int;
alter table public.madrasas
  add column if not exists registration_id uuid
    references public.institution_registrations(id)
    on delete set null;

do $$
begin
  alter table public.madrasas
    drop constraint if exists madrasas_activation_status_check;
  alter table public.madrasas
    add constraint madrasas_activation_status_check
    check (activation_status in ('live', 'payment_pending'));
  alter table public.madrasas
    drop constraint if exists madrasas_student_count_check;
  alter table public.madrasas
    add constraint madrasas_student_count_check
    check (student_count is null
           or student_count between 1 and 100000);
end $$;

create unique index if not exists madrasas_registration_id_key
  on public.madrasas (registration_id)
  where registration_id is not null;

alter table public.institution_registrations
  add column if not exists madrasa_id uuid
    references public.madrasas(id) on delete set null;
alter table public.institution_registrations
  add column if not exists decided_by uuid
    references public.admin_users(id) on delete set null;
alter table public.institution_registrations
  add column if not exists decided_at timestamptz;
alter table public.institution_registrations
  add column if not exists reject_reason text;

create index if not exists institution_registrations_madrasa_idx
  on public.institution_registrations (madrasa_id)
  where madrasa_id is not null;

-- ---------- ছাত্রসংখ্যা অনুযায়ী প্রস্তাবিত প্যাকেজ ----------
create or replace function public.suggested_package(p_count int)
returns text language sql immutable as $$
  select case
    when p_count is null then null
    when p_count <= 200 then 'small'
    when p_count <= 700 then 'medium'
    else 'large' end
$$;
revoke execute on function public.suggested_package(int)
  from public, anon, authenticated;

-- আবেদনের নিরাপদ আকার: PIN/code hash কখনো নয়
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
    'decided_by', r.decided_by,
    'decided_at', r.decided_at,
    'reject_reason', r.reject_reason,
    'created_at', r.created_at,
    'updated_at', r.updated_at)
$$;
revoke execute on function
  public.registration_json(public.institution_registrations)
  from public, anon, authenticated;

-- ---------- super-admin: আবেদনের তালিকা ----------
-- p_status null হলে সব অবস্থা; নইলে ওই অবস্থারগুলোই।
create or replace function public.super_registration_list(
  p_token uuid, p_status text default null)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  if p_status is not null
     and p_status not in ('code_pending', 'pending',
                          'approved', 'rejected') then
    raise exception 'আবেদনের অবস্থা ঠিক বেছে নিন।';
  end if;
  return coalesce((
    select jsonb_agg(registration_json(r)
                     order by r.created_at desc)
      from institution_registrations r
     where p_status is null or r.status = p_status),
    '[]'::jsonb);
end $$;
revoke execute on function
  public.super_registration_list(uuid, text) from public;
grant execute on function
  public.super_registration_list(uuid, text)
  to anon, authenticated;

-- ---------- super-admin: এক আবেদনের বিস্তারিত ----------
create or replace function public.super_registration_detail(
  p_token uuid, p_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; r institution_registrations;
begin
  a := require_admin(p_token, array['super_admin']);
  select * into r from institution_registrations where id = p_id;
  if r.id is null then
    raise exception 'আবেদনটি পাওয়া যায়নি।';
  end if;
  return registration_json(r);
end $$;
revoke execute on function
  public.super_registration_detail(uuid, uuid) from public;
grant execute on function
  public.super_registration_detail(uuid, uuid)
  to anon, authenticated;

-- ---------- super-admin: আবেদন approve ----------
-- শুধু pending। প্রতিষ্ঠান payment_pending অবস্থায় তৈরি,
-- মোহতামিমের username = তাঁর নাম (lower trim), PIN আবেদনের
-- hash-ই, email verified বলে 2FA চালু। একই মোবাইল/email-এ
-- আগের account থাকলে বাংলা error, পুরো কাজ rollback।
create or replace function public.super_registration_approve(
  p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  r institution_registrations;
  v_slug text;
  v_id uuid;
  v_tpl text;
  k text;
  v_tries int := 0;
begin
  a := require_admin(p_token, array['super_admin']);
  select * into r from institution_registrations
   where id = p_id for update;
  if r.id is null then
    raise exception 'আবেদনটি পাওয়া যায়নি।';
  end if;
  if r.status <> 'pending' then
    raise exception 'এই আবেদনের সিদ্ধান্ত আগেই হয়ে গেছে।';
  end if;
  if exists (select 1 from admin_users
              where mobile = r.mobile
                 or username = r.mobile) then
    raise exception 'এই মোবাইল নম্বরে আগেই account আছে। আবেদনটি approve করা যাবে না।';
  end if;
  if exists (select 1 from admin_users
              where lower(coalesce(email, '')) = lower(r.email)) then
    raise exception 'এই Email-এ আগেই account আছে। আবেদনটি approve করা যাবে না।';
  end if;

  v_tpl := r.institution_type || '-' || r.template_choice;
  if not valid_site_template(r.institution_type, v_tpl) then
    raise exception 'আবেদনের Template ঠিক নেই।';
  end if;

  -- slug auto: pa-xxxxxx, unique, reserved নামের ধাঁচ নয়
  loop
    v_tries := v_tries + 1;
    if v_tries > 50 then
      raise exception 'প্রতিষ্ঠানের ঠিকানা তৈরি করা যাচ্ছে না। আবার চেষ্টা করুন।';
    end if;
    v_slug := 'pa-' || substr(md5(gen_random_uuid()::text), 1, 6);
    continue when exists (select 1 from madrasas
                           where slug = v_slug);
    begin
      insert into madrasas (
        slug, name, institution_type, is_active,
        subscription_until, subscription_status, is_trial,
        activation_status, student_count, registration_id)
      values (
        v_slug, r.institution_name, r.institution_type, true,
        null, 'active', false,
        'payment_pending', r.student_count, r.id)
      returning id into v_id;
      exit;
    exception when unique_violation then
      -- slug মিলে গেলে নতুন slug; অন্য unique সমস্যা হলে থামো
      if exists (select 1 from madrasas where slug = v_slug) then
        continue;
      end if;
      raise;
    end;
  end loop;

  insert into institution_settings (
    madrasa_id, name, site_template, address, phone, email,
    principal_name)
  values (
    v_id, r.institution_name, v_tpl,
    r.address || ', ' || r.upazila || ', ' || r.district,
    r.mobile, lower(r.email), r.head_name);
  insert into sms_settings (madrasa_id) values (v_id)
  on conflict (madrasa_id) do nothing;

  foreach k in array all_module_keys() loop
    insert into madrasa_modules values (
      v_id, k,
      k in ('attendance', 'fees', 'notices', 'teachers',
            'diary', 'complaints'));
  end loop;

  insert into admin_users (
    madrasa_id, username, display_name, role, pin_hash,
    mobile, email, two_factor_enabled, is_active)
  values (
    v_id, lower(trim(r.head_name)), trim(r.head_name),
    'muhtamim', r.pin_hash,
    r.mobile, lower(r.email), true, true);

  update institution_registrations set
    status = 'approved', madrasa_id = v_id,
    decided_by = a.id, decided_at = now(),
    reject_reason = null, updated_at = now()
   where id = r.id;

  perform super_audit(a, 'registration_approve',
    jsonb_build_object(
      'registration_id', r.id, 'madrasa_id', v_id,
      'slug', v_slug, 'name', r.institution_name,
      'institution_type', r.institution_type,
      'student_count', r.student_count,
      'suggested_package', suggested_package(r.student_count)));

  return jsonb_build_object(
    'ok', true, 'status', 'approved',
    'registration_id', r.id,
    'institution_id', v_id, 'madrasa_id', v_id,
    'slug', v_slug,
    'activation_status', 'payment_pending',
    'payment_pending', true,
    'student_count', r.student_count,
    'suggested_package', suggested_package(r.student_count));
exception when unique_violation then
  raise exception 'এই মোবাইল নম্বর বা Email-এ আগেই account আছে। আবেদনটি approve করা যাবে না।';
end $$;
revoke execute on function
  public.super_registration_approve(uuid, uuid) from public;
grant execute on function
  public.super_registration_approve(uuid, uuid)
  to anon, authenticated;

-- ---------- super-admin: আবেদন reject ----------
-- কারণ বাধ্যতামূলক। rejected হলে step57-এর unique index
-- (শুধু code_pending/pending/approved) আটকায় না, তাই একই
-- মোবাইল/email-এ আবার আবেদন করা যাবে।
create or replace function public.super_registration_reject(
  p_token uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users;
  r institution_registrations;
  v_reason text := trim(coalesce(p_reason, ''));
begin
  a := require_admin(p_token, array['super_admin']);
  if v_reason = '' then
    raise exception 'বাতিলের কারণ লিখুন।';
  end if;
  if length(v_reason) > 1000 then
    raise exception 'বাতিলের কারণ ছোট করে লিখুন।';
  end if;
  select * into r from institution_registrations
   where id = p_id for update;
  if r.id is null then
    raise exception 'আবেদনটি পাওয়া যায়নি।';
  end if;
  if r.status <> 'pending' then
    raise exception 'এই আবেদনের সিদ্ধান্ত আগেই হয়ে গেছে।';
  end if;
  update institution_registrations set
    status = 'rejected', decided_by = a.id,
    decided_at = now(), reject_reason = v_reason,
    updated_at = now()
   where id = r.id;
  perform super_audit(a, 'registration_reject',
    jsonb_build_object(
      'registration_id', r.id, 'name', r.institution_name,
      'reason', v_reason));
  return jsonb_build_object(
    'ok', true, 'status', 'rejected',
    'registration_id', r.id, 'reject_reason', v_reason);
end $$;
revoke execute on function
  public.super_registration_reject(uuid, uuid, text) from public;
grant execute on function
  public.super_registration_reject(uuid, uuid, text)
  to anon, authenticated;

-- ---------- payment_pending: operational লেখা আটক ----------
-- sessions / payment orders / settings / modules / madrasas /
-- admin_users এই তালিকায় নেই (login ও payment চলবে)।
-- ধাপ ৪ / super কাজে ছাড়: একই transaction-এ
--   select set_config('pathangon.allow_pending_write','1',true);
create or replace function public.block_pending_write()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare v_madrasa uuid;
begin
  if coalesce(current_setting(
       'pathangon.allow_pending_write', true), '') = '1' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  v_madrasa := nullif(case when tg_op = 'DELETE'
                           then to_jsonb(old)->>'madrasa_id'
                           else to_jsonb(new)->>'madrasa_id'
                      end, '')::uuid;
  -- update-এ প্রতিষ্ঠান বদলে pending-তে ঢোকানোও আটকাবে
  if tg_op = 'UPDATE'
     and nullif(to_jsonb(old)->>'madrasa_id', '')::uuid
         is distinct from v_madrasa
     and exists (select 1 from madrasas
                  where id = nullif(
                          to_jsonb(old)->>'madrasa_id', '')::uuid
                    and activation_status = 'payment_pending') then
    raise exception 'পেমেন্ট সম্পন্ন না হলে এই কাজ করা যাবে না। আগে প্যাকেজের পেমেন্ট সম্পন্ন করুন।';
  end if;
  if v_madrasa is not null
     and exists (select 1 from madrasas
                  where id = v_madrasa
                    and activation_status = 'payment_pending') then
    raise exception 'পেমেন্ট সম্পন্ন না হলে এই কাজ করা যাবে না। আগে প্যাকেজের পেমেন্ট সম্পন্ন করুন।';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke execute on function public.block_pending_write()
  from public, anon, authenticated;

-- সবগুলো table-এই madrasa_id আছে (setup.sql যাচাই করা);
-- তবু column/table না থাকলে বাদ যাবে, deploy আটকাবে না।
do $$
declare t text;
begin
  foreach t in array array[
    'students', 'classes', 'attendance',
    'admission_applications', 'notices', 'teachers',
    'teacher_classes', 'class_fees', 'fee_payments',
    'event_fees', 'event_fee_claims', 'bkash_submissions',
    'donors', 'donations', 'ledger_entries', 'exams',
    'routine_entries', 'leave_applications', 'diary_entries',
    'diary_comments', 'complaints', 'files', 'gallery_photos',
    'library_books', 'book_loans', 'salary_payments',
    'categories', 'assistant_notes']
  loop
    if to_regclass('public.' || t) is not null
       and exists (select 1 from information_schema.columns
                    where table_schema = 'public'
                      and table_name = t
                      and column_name = 'madrasa_id') then
      execute format(
        'drop trigger if exists trg_block_pending_write on public.%I', t);
      execute format(
        'create trigger trg_block_pending_write '
        || 'before insert or update or delete on public.%I '
        || 'for each row execute function public.block_pending_write()', t);
    end if;
  end loop;
end $$;

-- ---------- সাবস্ক্রিপশন অবস্থা: activation যোগ ----------
-- সর্বশেষ admin_subscription_status (step22) হুবহু, শুধু
-- activation_status / student_count / suggested_package /
-- payment_pending যোগ; payment_pending হলে status ও
-- message_bn-ও তাই বলবে।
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
    when coalesce(m.activation_status, 'live') = 'payment_pending'
    then 'payment_pending'
    when m.subscription_status = 'expired'
         or (m.subscription_until is not null
             and m.subscription_until < v_today)
    then 'expired' else 'active' end;
  select * into o from pathangon_payment_orders
   where institution_id = m.id and status in ('matched', 'approved')
   order by updated_at desc, created_at desc limit 1;
  return jsonb_build_object(
    'institution_name', m.name,
    'institution_type', m.institution_type,
    'public_code', m.public_code,
    'slug', m.slug,
    'activation_status', coalesce(m.activation_status, 'live'),
    'payment_pending',
      coalesce(m.activation_status, 'live') = 'payment_pending',
    'student_count', m.student_count,
    'suggested_package', suggested_package(m.student_count),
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

-- ---------- login: activation field + payment_pending আটক ----------
-- সর্বশেষ app_login (step55) হুবহু, শুধু: match/choice/final
-- response ও subscription-এ activation_status, student_count,
-- suggested_package, payment_pending; payment_pending
-- প্রতিষ্ঠানে মোহতামিম ছাড়া অন্য ভূমিকা code='payment_pending'
-- দিয়ে আটকাবে। মোহতামিমের username তাঁর নাম হওয়ায় নাম বা
-- মোবাইল দুটো দিয়েই login হবে; একই নাম একাধিক হলে আগের
-- মতোই choice list। 2FA gate আগের মতোই।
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
           m.institution_type as m_type, m.public_code as m_code,
           m.activation_status as m_activation,
           m.student_count as m_students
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
        'activation_status', coalesce(r.m_activation, 'live'),
        'student_count', r.m_students,
        'suggested_package', suggested_package(r.m_students),
        'payment_pending',
          coalesce(r.m_activation, 'live') = 'payment_pending',
        'must_change_pin', false);
    end if;
  end loop;

  -- অভিভাবক প্রার্থী: শুধু মোবাইল দিয়ে; একই মোবাইল একাধিক
  -- প্রতিষ্ঠানে থাকতে পারে, প্রতিটায় আলাদা PIN।
  if v_mobile is not null then
    for g in
      select m.id as madrasa_id, m.slug, m.name, m.institution_type,
             m.public_code, m.activation_status, m.student_count,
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
          'activation_status', coalesce(g.activation_status, 'live'),
          'student_count', g.student_count,
          'suggested_package', suggested_package(g.student_count),
          'payment_pending',
            coalesce(g.activation_status, 'live') = 'payment_pending',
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
                 'display_name', e->'display_name',
                 'activation_status', e->'activation_status',
                 'student_count', e->'student_count',
                 'suggested_package', e->'suggested_package',
                 'payment_pending', e->'payment_pending')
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
    -- step58: payment_pending হলে শুধু মোহতামিম ঢুকবেন
    -- (ধূসর panel + payment); অন্য ভূমিকা এখানেই আটকাবে।
    if coalesce(v_m.activation_status, 'live') = 'payment_pending'
       and v_choice->>'role' <> 'muhtamim' then
      return jsonb_build_object(
        'ok', false, 'code', 'payment_pending',
        'error', 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।',
        'activation_status', 'payment_pending',
        'payment_pending', true,
        'student_count', v_m.student_count,
        'suggested_package', suggested_package(v_m.student_count),
        'show_payment_button', false);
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
    'activation_status', case when v_m.id is null then null
      else coalesce(v_m.activation_status, 'live') end,
    'payment_pending', v_m.id is not null
      and coalesce(v_m.activation_status, 'live')
          = 'payment_pending',
    'student_count', case when v_m.id is null then null
      else v_m.student_count end,
    'suggested_package', case when v_m.id is null then null
      else suggested_package(v_m.student_count) end,
    'institution', case when v_m.id is null then null
      else jsonb_build_object(
        'id', v_m.id, 'name', v_m.name, 'slug', v_m.slug,
        'type', v_m.institution_type,
        'institution_type', v_m.institution_type,
        'public_code', v_m.public_code,
        'activation_status',
          coalesce(v_m.activation_status, 'live'),
        'payment_pending',
          coalesce(v_m.activation_status, 'live')
            = 'payment_pending',
        'student_count', v_m.student_count,
        'suggested_package',
          suggested_package(v_m.student_count)) end,
    'modules', case when v_m.id is null then null
      else institution_modules_json(v_m.id) end,
    'duties', case when v_choice->>'kind' = 'admin'
      then user_duties_json((v_choice->>'admin_user_id')::uuid)
      else '[]'::jsonb end,
    -- মেয়াদের তথ্য শুধু প্রতিষ্ঠান অ্যাডমিনের জন্য
    'subscription', case
      when v_choice->>'role' = 'muhtamim' and v_m.id is not null
      then jsonb_build_object(
        'activation_status',
          coalesce(v_m.activation_status, 'live'),
        'payment_pending',
          coalesce(v_m.activation_status, 'live')
            = 'payment_pending',
        'student_count', v_m.student_count,
        'suggested_package',
          suggested_package(v_m.student_count),
        'is_trial', coalesce(v_m.is_trial, false),
        'subscription_until', v_m.subscription_until,
        'days_left', case when v_m.subscription_until is null then null
          else v_m.subscription_until
               - (now() at time zone 'Asia/Dhaka')::date end,
        'status', case
          when coalesce(v_m.activation_status, 'live')
               = 'payment_pending' then 'payment_pending'
          when v_m.subscription_status = 'expired'
               or (v_m.subscription_until is not null
                   and v_m.subscription_until
                       < (now() at time zone 'Asia/Dhaka')::date)
          then 'expired' else 'active' end)
      else null end);
end $$;
revoke execute on function public.app_login(text, text, text) from public;
grant execute on function public.app_login(text, text, text)
  to anon, authenticated;

-- ---------- 2FA verify: একই activation field ----------
-- সর্বশেষ super_2fa_verify (step46) হুবহু, শুধু app_login-এর
-- মতো activation field যোগ ও payment_pending আটক
-- (মোহতামিম ছাড়া)। approve-এর মোহতামিম 2FA চালু থাকায়
-- তাঁর login এই পথেই শেষ হবে।
create or replace function super_2fa_verify(
  p_challenge_id uuid, p_code text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  c super_2fa_challenges;
  a admin_users;
  m madrasas;
  v_role text;
  v_code text := normalize_pin(trim(coalesce(p_code, '')));
  v_token uuid; v_expires timestamptz;
begin
  select * into c from super_2fa_challenges
   where id = p_challenge_id for update;
  if c.id is null or c.used_at is not null or c.code_hash is null then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'আগে ইমেইলে কোড পাঠান।');
  end if;
  if c.code_expires_at < now() then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'কোডের মেয়াদ শেষ। আবার কোড পাঠান।');
  end if;
  if c.attempts >= 5 then
    update super_2fa_challenges set used_at = now() where id = c.id;
    return jsonb_build_object('ok', false, 'code', 'too_many',
      'error', 'অনেকবার ভুল কোড দেওয়া হয়েছে। আবার লগইন করুন।');
  end if;
  if c.code_hash <> crypt(v_code, c.code_hash) then
    -- step46: ৫ম ভুলেই challenge বাতিল (পরের ডাক পর্যন্ত নয়)
    update super_2fa_challenges
       set attempts = attempts + 1,
           used_at = case when attempts + 1 >= 5 then now() else used_at end,
           code_hash = case when attempts + 1 >= 5 then null else code_hash end
     where id = c.id;
    return jsonb_build_object('ok', false, 'code', 'wrong_code',
      'error', 'কোড ভুল হয়েছে।');
  end if;
  select * into a from admin_users
   where id = c.admin_user_id and is_active;
  if a.id is null then
    return jsonb_build_object('ok', false, 'code', 'expired',
      'error', 'সময় শেষ। আবার লগইন করুন।');
  end if;
  -- প্রতিষ্ঠান বন্ধ/ট্রায়াল শেষ হলে কোড মিললেও সেশন নয়
  -- (কোড খরচ হয় না, app_login-এর একই নিয়ম)
  if c.purpose = 'login' and a.madrasa_id is not null then
    select * into m from madrasas where id = a.madrasa_id;
    if m.id is null or not m.is_active then
      return jsonb_build_object('ok', false,
        'code', 'institution_inactive',
        'error', 'এই প্রতিষ্ঠানের সাইট এখন বন্ধ আছে।');
    end if;
    if institution_trial_expired(m) then
      return jsonb_build_object('ok', false, 'code', 'trial_expired',
        'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।',
        'payment_url', 'https://pathangon.com/payment',
        'show_payment_button', (a.role = 'muhtamim'));
    end if;
    -- step58: payment_pending হলে মোহতামিম ছাড়া সেশন নয়
    -- (কোড খরচ হয় না, app_login-এর একই নিয়ম)
    if coalesce(m.activation_status, 'live') = 'payment_pending'
       and a.role <> 'muhtamim' then
      return jsonb_build_object(
        'ok', false, 'code', 'payment_pending',
        'error', 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।',
        'activation_status', 'payment_pending',
        'payment_pending', true,
        'student_count', m.student_count,
        'suggested_package', suggested_package(m.student_count),
        'show_payment_button', false);
    end if;
  end if;
  update super_2fa_challenges
     set used_at = now(), code_hash = null where id = c.id;
  if c.purpose = 'enroll' then
    update admin_users
       set email = lower(c.email), two_factor_enabled = true
     where id = a.id;
    return jsonb_build_object('ok', true, 'enrolled', true,
      'masked_email', mask_email(c.email));
  end if;
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token, expires_at into v_token, v_expires;
  -- app_login-এর হুবহু আকার, যাতে ওয়েব ও অ্যাপ দুটোই
  -- কোড মেলার পর একইভাবে প্যানেল খুলতে পারে
  v_role := case when a.role = 'super_admin' then 'super' else a.role end;
  return jsonb_build_object(
    'ok', true, 'token', v_token, 'token_expires_at', v_expires,
    'role', v_role, 'display_name', a.display_name,
    'user', jsonb_build_object('id', a.id,
      'display_name', a.display_name, 'role', v_role),
    'madrasa_id', a.madrasa_id,
    'slug', case when m.id is null then null else m.slug end,
    'institution_type',
      case when m.id is null then null else m.institution_type end,
    'activation_status', case when m.id is null then null
      else coalesce(m.activation_status, 'live') end,
    'payment_pending', m.id is not null
      and coalesce(m.activation_status, 'live')
          = 'payment_pending',
    'student_count', case when m.id is null then null
      else m.student_count end,
    'suggested_package', case when m.id is null then null
      else suggested_package(m.student_count) end,
    'must_change_pin', false,
    'institution', case when m.id is null then null
      else jsonb_build_object(
        'id', m.id, 'name', m.name, 'slug', m.slug,
        'type', m.institution_type,
        'institution_type', m.institution_type,
        'public_code', m.public_code,
        'activation_status',
          coalesce(m.activation_status, 'live'),
        'payment_pending',
          coalesce(m.activation_status, 'live')
            = 'payment_pending',
        'student_count', m.student_count,
        'suggested_package',
          suggested_package(m.student_count)) end,
    'modules', case when m.id is null then null
      else institution_modules_json(m.id) end,
    'duties', user_duties_json(a.id),
    'subscription', case
      when a.role = 'muhtamim' and m.id is not null
      then jsonb_build_object(
        'activation_status',
          coalesce(m.activation_status, 'live'),
        'payment_pending',
          coalesce(m.activation_status, 'live')
            = 'payment_pending',
        'student_count', m.student_count,
        'suggested_package', suggested_package(m.student_count),
        'is_trial', coalesce(m.is_trial, false),
        'subscription_until', m.subscription_until,
        'days_left', case when m.subscription_until is null then null
          else m.subscription_until
               - (now() at time zone 'Asia/Dhaka')::date end,
        'status', case
          when coalesce(m.activation_status, 'live')
               = 'payment_pending' then 'payment_pending'
          when m.subscription_status = 'expired'
               or (m.subscription_until is not null
                   and m.subscription_until
                       < (now() at time zone 'Asia/Dhaka')::date)
          then 'expired' else 'active' end)
      else null end);
end $$;
revoke execute on function public.super_2fa_verify(uuid, text) from public;
grant execute on function public.super_2fa_verify(uuid, text)
  to anon, authenticated;

-- ---------- অভিভাবক login (slug): payment_pending আটক ----------
-- সর্বশেষ login_guardian (step55) হুবহু, শুধু উপরের আটক যোগ।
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
  if coalesce(m.activation_status, 'live') = 'payment_pending' then
    return jsonb_build_object('ok', false,
      'code', 'payment_pending',
      'error', 'প্রতিষ্ঠানের পেমেন্ট সম্পন্ন হয়নি। পেমেন্ট সম্পন্ন হলে আবার login করুন।',
      'activation_status', 'payment_pending',
      'payment_pending', true, 'show_payment_button', false);
  end if;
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
revoke execute on function public.login_guardian(text, text, text) from public;
grant execute on function public.login_guardian(text, text, text)
  to anon, authenticated;

notify pgrst, 'reload schema';

-- ---------- যাচাই: সব true হতে হবে ----------
select
  'step58' as step,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'madrasas'
             and column_name = 'activation_status'
             and is_nullable = 'NO'
             and column_default = '''live''::text')
    as activation_column,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'madrasas'
             and column_name = 'student_count')
    as student_count_column,
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'madrasas'
             and column_name = 'registration_id')
    as registration_id_column,
  (select count(*) = 4 from information_schema.columns
    where table_schema = 'public'
      and table_name = 'institution_registrations'
      and column_name in ('madrasa_id', 'decided_by',
                          'decided_at', 'reject_reason'))
    as registration_decision_columns,
  to_regprocedure('public.super_registration_list(uuid,text)')
    is not null as list_fn,
  to_regprocedure('public.super_registration_detail(uuid,uuid)')
    is not null as detail_fn,
  to_regprocedure('public.super_registration_approve(uuid,uuid)')
    is not null as approve_fn,
  to_regprocedure('public.super_registration_reject(uuid,uuid,text)')
    is not null as reject_fn,
  to_regprocedure('public.app_login(text,text,text)')
    is not null as app_login_fn,
  to_regprocedure('public.super_2fa_verify(uuid,text)')
    is not null as twofa_verify_fn,
  to_regprocedure('public.admin_subscription_status(uuid)')
    is not null as subscription_fn,
  to_regprocedure('public.block_pending_write()')
    is not null as block_fn,
  (select count(*) from pg_trigger
    where tgname = 'trg_block_pending_write'
      and not tgisinternal) = 28 as block_triggers_28,
  not has_function_privilege('anon',
    'public.registration_json(public.institution_registrations)',
    'execute') as registration_json_blocked,
  not has_function_privilege('anon',
    'public.suggested_package(int)', 'execute')
    as suggested_package_blocked,
  has_function_privilege('anon',
    'public.super_registration_approve(uuid,uuid)', 'execute')
    as approve_anon_ok,
  -- rejected আবেদন unique index-এ নেই: আবার আবেদন করা যাবে
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'institution_registrations_mobile_live'
             and indexdef like '%code_pending%'
             and indexdef not like '%rejected%')
    as reapply_after_reject_mobile,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'institution_registrations_email_live'
             and indexdef like '%code_pending%'
             and indexdef not like '%rejected%')
    as reapply_after_reject_email;
