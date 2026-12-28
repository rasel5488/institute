-- ============================================================
-- step29: 'দায়িত্ব দিন' — ব্যক্তি-ভিত্তিক দায়িত্ব ভাগ
-- (Rasel ভাইয়ের নির্দেশ 2026-12-28)
-- অ্যাডমিন প্যানেলে 'দায়িত্ব দিন': ড্রপডাউন থেকে দায়িত্ব,
-- তারপর শিক্ষকের নাম বেছে দিলে ওই শিক্ষক ওই অনুমতি পাবেন।
-- এক স্তর অনুমতি (দেখা+কাজ একসাথে)। অনুমতি বসানো না
-- থাকলে আগের ভূমিকা-ভিত্তিক আচরণই চলবে — দায়িত্ব দেওয়া
-- মানে বাড়তি অনুমতি, কারো আগের অধিকার কেড়ে নেওয়া নয়।
-- ওয়েবসাইট সাজান, সহকারী শেখান, সাবস্ক্রিপশন, সেটিংস/
-- ব্যাকআপ শুধু মোহতামিমের — দায়িত্ব তালিকায় নেই।
-- এই ধাপে যাচাই বসেছে: শিক্ষার্থী/ভর্তি, হাজিরা, ফি, দাতা,
-- আয়-ব্যয়, বিকাশ, পরীক্ষা, রুটিন, ছুটি, লাইব্রেরি, গ্যালারি,
-- ফাইল, নোটিশ। বাকি (শিক্ষক ও বেতন, রিপোর্ট, গেট SMS,
-- আইডি কার্ড) পরের ধাপে — তালিকাতেও এখন নেই।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর institute js।
-- ============================================================

create table if not exists user_module_permissions (
  admin_user_id uuid not null references admin_users(id) on delete cascade,
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  module_key text not null check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices')),
  granted_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (admin_user_id, module_key)
);
create index if not exists user_module_permissions_madrasa_idx
  on user_module_permissions (madrasa_id, module_key);

-- দায়িত্বের তালিকা (কী + বাংলা নাম) — পর্দা এখান থেকেই সাজে
create or replace function duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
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

create or replace function has_duty(a admin_users, p_key text)
returns boolean language sql stable security definer
set search_path = public as $$
  select a.role = 'muhtamim' or exists (
    select 1 from user_module_permissions
     where admin_user_id = a.id and module_key = p_key)
$$;

create or replace function user_duties_json(p_user uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(module_key order by module_key), '[]'::jsonb)
    from user_module_permissions where admin_user_id = p_user
$$;

-- মূল যাচাই: ভূমিকায় অনুমতি থাকলে আগের মতোই; না থাকলে
-- মোহতামিমের দেওয়া দায়িত্ব থাকলে চলবে; দুটোই না থাকলে আটকাবে।
-- প্রতিষ্ঠানের মডিউল বন্ধ থাকলে দায়িত্ব থাকলেও চলবে না
-- ('students' মডিউল নয়, তাই ওখানে মডিউল যাচাই নেই)।
create or replace function require_user_module(
  p_token uuid, p_key text, p_roles text[] default null)
returns admin_users language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
begin
  a := session_admin(p_token);
  if a.id is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if a.role <> 'muhtamim'
     and p_roles is not null
     and not (a.role = any(p_roles))
     and not has_duty(a, p_key) then
    raise exception 'এই দায়িত্ব আপনার দেওয়া হয়নি।';
  end if;
  if p_key <> 'students' then
    perform require_module(a.madrasa_id, p_key);
  end if;
  return a;
end $$;

-- ---------- মোহতামিমের পর্দার RPC ----------
create or replace function admin_duty_list(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  return jsonb_build_object(
    'duties', duty_catalog(),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', u.id, 'display_name', u.display_name,
               'role', u.role)
             order by u.role, u.display_name)
        from admin_users u
       where u.madrasa_id = a.madrasa_id and u.is_active
         and u.role in ('teacher','accountant')), '[]'::jsonb),
    'assigned', coalesce((
      select jsonb_agg(jsonb_build_object(
               'admin_user_id', p.admin_user_id,
               'module_key', p.module_key,
               'display_name', u.display_name, 'role', u.role)
             order by u.display_name, p.module_key)
        from user_module_permissions p
        join admin_users u on u.id = p.admin_user_id
       where p.madrasa_id = a.madrasa_id), '[]'::jsonb));
end $$;

create or replace function admin_duty_grant(
  p_token uuid, p_user_id uuid, p_module_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; u admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  if not exists (select 1 from jsonb_array_elements(duty_catalog()) d
                  where d->>'key' = p_module_key) then
    raise exception 'এই দায়িত্ব দেওয়া যায় না।';
  end if;
  select * into u from admin_users
   where id = p_user_id and madrasa_id = a.madrasa_id and is_active
     and role in ('teacher','accountant');
  if u.id is null then
    raise exception 'শিক্ষক পাওয়া যায়নি।';
  end if;
  insert into user_module_permissions
    (admin_user_id, madrasa_id, module_key, granted_by)
  values (u.id, a.madrasa_id, p_module_key, a.id)
  on conflict (admin_user_id, module_key) do nothing;
  return jsonb_build_object('ok', true);
end $$;

create or replace function admin_duty_revoke(
  p_token uuid, p_user_id uuid, p_module_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_deleted int;
begin
  a := require_admin(p_token, array['muhtamim']);
  delete from user_module_permissions
   where admin_user_id = p_user_id and module_key = p_module_key
     and madrasa_id = a.madrasa_id;
  get diagnostics v_deleted = row_count;
  return jsonb_build_object('ok', v_deleted > 0);
end $$;

revoke execute on function duty_catalog() from public, anon, authenticated;
revoke execute on function has_duty(admin_users, text)
  from public, anon, authenticated;
revoke execute on function user_duties_json(uuid)
  from public, anon, authenticated;
revoke execute on function require_user_module(uuid, text, text[])
  from public, anon, authenticated;
revoke execute on function admin_duty_list(uuid) from public;
revoke execute on function admin_duty_grant(uuid, uuid, text) from public;
revoke execute on function admin_duty_revoke(uuid, uuid, text) from public;
grant execute on function admin_duty_list(uuid) to anon, authenticated;
grant execute on function admin_duty_grant(uuid, uuid, text)
  to anon, authenticated;
grant execute on function admin_duty_revoke(uuid, uuid, text)
  to anon, authenticated;

-- ---------- যাচাই বসানো RPC-গুলো (আগের সংজ্ঞা হুবহু,
-- শুধু require_admin+require_module-এর জায়গায়
-- require_user_module) ----------
create or replace function admin_accounts_report(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
        v_manual_exp numeric; v_salary numeric;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'reports');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  select coalesce(sum(amount),0) into v_manual_exp from ledger_entries
   where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
     and entry_date >= v_from and entry_date < v_to;
  select coalesce(sum(amount),0) into v_salary from salary_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;
  return jsonb_build_object(
    'month', p_month,
    'fee_income', (select coalesce(sum(amount),0) from fee_payments
                    where madrasa_id = a.madrasa_id
                      and paid_on >= v_from and paid_on < v_to),
    'donations', (
      select jsonb_build_object(
        'sadaqah', coalesce(sum(amount) filter (where fund = 'sadaqah'),0),
        'lillah',  coalesce(sum(amount) filter (where fund = 'lillah'),0),
        'general', coalesce(sum(amount) filter (where fund = 'general'),0),
        'zakat',   coalesce(sum(amount) filter (where fund = 'zakat'),0))
      from donations
      where madrasa_id = a.madrasa_id and donated_on >= v_from and donated_on < v_to),
    'income_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'income'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'expense_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'zakat_expense_categories', coalesce((
      select jsonb_agg(jsonb_build_object(
        'category_name', x.category_name, 'total', x.total, 'count', x.cnt)
        order by x.first_at)
      from (
        select coalesce(nullif(category_name,''), 'ক্যাটাগরি ছাড়া') as category_name,
               sum(amount) as total, count(*) as cnt, min(created_at) as first_at
          from ledger_entries
         where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
           and entry_date >= v_from and entry_date < v_to
         group by 1
      ) x
    ), '[]'::jsonb),
    'manual_income', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'income'
                         and entry_date >= v_from and entry_date < v_to),
    'manual_expense', v_manual_exp,
    'salary_expense', v_salary,
    'expense', v_manual_exp + v_salary,
    'zakat_expense', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
                         and entry_date >= v_from and entry_date < v_to));
end $$;

create or replace function admin_accounts_summary(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; s institution_settings; v_from date; v_to date;
        v_fee numeric; v_don_zakat numeric; v_don_other numeric;
        v_inc numeric; v_exp numeric; v_exp_zakat numeric; v_salary numeric;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  select * into s from institution_settings where madrasa_id = a.madrasa_id;

  select coalesce(sum(amount),0) into v_fee from fee_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;
  select coalesce(sum(amount) filter (where fund = 'zakat'),0),
         coalesce(sum(amount) filter (where fund <> 'zakat'),0)
    into v_don_zakat, v_don_other
    from donations
   where madrasa_id = a.madrasa_id and donated_on >= v_from and donated_on < v_to;
  select coalesce(sum(amount) filter (where kind = 'income'),0),
         coalesce(sum(amount) filter (where kind = 'expense' and fund = 'general'),0),
         coalesce(sum(amount) filter (where kind = 'expense' and fund = 'zakat'),0)
    into v_inc, v_exp, v_exp_zakat
    from ledger_entries
   where madrasa_id = a.madrasa_id and entry_date >= v_from and entry_date < v_to;
  select coalesce(sum(amount),0) into v_salary from salary_payments
   where madrasa_id = a.madrasa_id and paid_on >= v_from and paid_on < v_to;

  return jsonb_build_object(
    'month', p_month,
    'opening_balance', coalesce(s.opening_balance, 0),
    'opening_zakat_balance', coalesce(s.opening_zakat_balance, 0),
    'cash_balance',
      coalesce(s.opening_balance, 0)
      + (select coalesce(sum(amount),0) from fee_payments where madrasa_id = a.madrasa_id)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund <> 'zakat')
      + (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'income')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general')
      - (select coalesce(sum(amount),0) from salary_payments
          where madrasa_id = a.madrasa_id),
    'zakat_balance',
      coalesce(s.opening_zakat_balance, 0)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund = 'zakat')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'),
    'month_fee_income', v_fee,
    'month_donation_other', v_don_other,
    'month_manual_income', v_inc,
    'month_general_income', v_fee + v_don_other + v_inc,
    'month_manual_expense', v_exp,
    'month_salary_expense', v_salary,
    'month_expense', v_exp + v_salary,
    'month_general_net', v_fee + v_don_other + v_inc - v_exp - v_salary,
    'month_zakat_donation', v_don_zakat,
    'month_zakat_expense', v_exp_zakat,
    'month_zakat_net', v_don_zakat - v_exp_zakat);
end $$;

create or replace function admin_attendance_day(p_token uuid, p_class_id uuid, p_date date)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  return jsonb_build_object(
    'date', p_date,
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'student_code', st.student_code,
        'roll_no', st.roll_no, 'photo_data', st.photo_data,
        'class_id', st.class_id,
        'class_name', coalesce(c.name,'') ||
                      case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end,
        'status', at.status)
        order by coalesce(c.sort_order, 9999),
                 (case when st.roll_no ~ '^[0-9]+$' then st.roll_no::int end) nulls last,
                 st.name)
      from students st
      left join classes c on c.id = st.class_id
      left join attendance at on at.student_id = st.id and at.att_date = p_date
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (p_class_id is null or st.class_id = p_class_id)
        and (a.role <> 'teacher' or exists (
          select 1 from teacher_classes tc
           where tc.admin_user_id = a.id and tc.class_id = st.class_id))
    ), '[]'::jsonb));
end $$;

create or replace function admin_attendance_month(p_token uuid, p_class_id uuid, p_month text)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_user_module(p_token, 'attendance');
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return jsonb_build_object(
    'month', p_month,
    'days_marked', (select count(distinct at.att_date) from attendance at
                     join students st on st.id = at.student_id
                     where at.madrasa_id = a.madrasa_id
                       and at.att_date >= v_from and at.att_date < v_to
                       and (p_class_id is null or st.class_id = p_class_id)
                       and (a.role <> 'teacher' or exists (
                         select 1 from teacher_classes tc
                          where tc.admin_user_id = a.id
                            and tc.class_id = st.class_id))),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id, 'name', x.name, 'student_code', x.student_code, 'roll_no', x.roll_no,
        'photo_data', x.photo_data, 'class_name', x.class_name,
        'present', x.present, 'absent', x.absent, 'leave', x.leave)
        order by x.class_sort,
                 (case when x.roll_no ~ '^[0-9]+$' then x.roll_no::int end) nulls last, x.name)
      from (
        select st.id, st.name, st.student_code, st.roll_no, st.photo_data,
          coalesce(c.name,'') ||
            case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end
            as class_name,
          coalesce(c.sort_order, 9999) as class_sort,
          count(at.id) filter (where at.status = 'present') as present,
          count(at.id) filter (where at.status = 'absent') as absent,
          count(at.id) filter (where at.status = 'leave') as leave
        from students st
        left join classes c on c.id = st.class_id
        left join attendance at on at.student_id = st.id
          and at.att_date >= v_from and at.att_date < v_to
        where st.madrasa_id = a.madrasa_id and st.is_active
          and (p_class_id is null or st.class_id = p_class_id)
          and (a.role <> 'teacher' or exists (
            select 1 from teacher_classes tc
             where tc.admin_user_id = a.id and tc.class_id = st.class_id))
        group by st.id, st.name, st.student_code, st.roll_no, st.photo_data,
                 c.name, c.section, c.sort_order
      ) x
    ), '[]'::jsonb));
end $$;

create or replace function admin_decide_bkash(p_token uuid, p_id uuid,
                                              p_approve boolean,
                                              p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; b bkash_submissions; v_receipt text;
begin
  a := require_user_module(p_token, 'bkash', array['muhtamim','accountant']);
  select * into b from bkash_submissions
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending'
   for update;
  if b.id is null then
    raise exception 'জমাটা পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।';
  end if;
  if p_approve then
    v_receipt := 'R-' || lpad(nextval('fee_receipt_seq')::text, 6, '0');
    insert into fee_payments (madrasa_id, student_id, title, amount, paid_on,
                              method, receipt_no, received_by)
    values (a.madrasa_id, b.student_id,
            coalesce(nullif(b.fee_title,''), 'বিকাশ ফি'), b.amount,
            current_date, 'bkash', v_receipt, a.id);
    update bkash_submissions set status = 'approved', decided_by = a.id,
           decided_at = now(), receipt_no = v_receipt,
           decision_note = coalesce(p_note,''), screenshot_data = null
     where id = b.id;
    return jsonb_build_object('status','approved','receipt_no',v_receipt);
  else
    update bkash_submissions set status = 'rejected', decided_by = a.id,
           decided_at = now(), decision_note = coalesce(p_note,''),
           screenshot_data = null
     where id = b.id;
    return jsonb_build_object('status','rejected');
  end if;
end $$;

create or replace function admin_decide_leave(p_token uuid, p_id uuid,
                                             p_approve boolean, p_note text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; l leave_applications; v_days int := 0; d date;
begin
  a := require_user_module(p_token, 'leave', array['muhtamim']);
  select * into l from leave_applications
   where id = p_id and madrasa_id = a.madrasa_id and status = 'pending';
  if l.id is null then raise exception 'আবেদন পাওয়া যায়নি বা আগেই সিদ্ধান্ত হয়ে গেছে।'; end if;
  update leave_applications set
         status = case when p_approve then 'approved' else 'rejected' end,
         decision_note = coalesce(trim(p_note), ''),
         decided_by = a.id, decided_at = now()
   where id = p_id;
  if p_approve then
    for d in select generate_series(l.from_date, l.to_date, interval '1 day')::date loop
      insert into attendance (madrasa_id, student_id, att_date, status, marked_by)
      values (a.madrasa_id, l.student_id, d, 'leave', a.id)
      on conflict (student_id, att_date)
      do update set status = 'leave', marked_by = excluded.marked_by;
      v_days := v_days + 1;
    end loop;
  end if;
  return jsonb_build_object(
    'status', case when p_approve then 'approved' else 'rejected' end,
    'leave_days', v_days);
end $$;

create or replace function admin_delete_book(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'library', array['muhtamim']);
  if exists (select 1 from book_loans
              where book_id = p_id and madrasa_id = a.madrasa_id
                and returned_on is null) then
    raise exception 'এই বই এখন কারো কাছে আছে; ফেরত এলে তারপর মোছা যাবে।';
  end if;
  delete from library_books where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_category(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_kind text;
begin
  a := require_admin(p_token);
  select kind into v_kind from categories
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_kind is null then return; end if;
  if v_kind = 'file' then
    if a.role not in ('muhtamim','teacher') and not has_duty(a, 'files') then
      raise exception 'এই কাজের অনুমতি আপনার নেই।';
    end if;
    perform require_module(a.madrasa_id, 'files');
  else
    if a.role not in ('muhtamim','accountant') and not has_duty(a, 'accounts') then
      raise exception 'এই কাজের অনুমতি আপনার নেই।';
    end if;
    perform require_module(a.madrasa_id, 'accounts');
  end if;
  delete from categories where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_class_fee(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  delete from class_fees where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_donation(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim']);
  delete from donations where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_donor(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim']);
  delete from donors where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_exam(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim']);
  delete from exams where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_exam_subject(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim']);
  delete from exam_subjects where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_fee_payment(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim']);
  delete from fee_payments where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_file(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'files', array['muhtamim']);
  delete from files where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_gallery_photo(p_token uuid, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'gallery', array['muhtamim']);
  delete from gallery_photos where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_ledger(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim']);
  delete from ledger_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_notice(p_token uuid, p_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_old notices;
begin
  a := require_user_module(p_token, 'notices', array['muhtamim','teacher']);
  select * into v_old from notices
   where id = p_id and madrasa_id = a.madrasa_id;
  if v_old.id is null then return; end if;
  if a.role = 'teacher' and not (
       v_old.created_by = a.id
       or v_old.audience in ('public','teachers')
       or (v_old.audience = 'teacher' and exists (
             select 1 from teachers tt
              where tt.id = v_old.audience_teacher_id
                and tt.admin_user_id = a.id))) then
    raise exception 'নোটিশ পাওয়া যায়নি।';
  end if;
  delete from notices where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_delete_routine_entry(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'routine', array['muhtamim','teacher']);
  delete from routine_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_donation_report(p_token uuid, p_year int)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'reports');
  if p_year is null or p_year < 2000 or p_year > 2100 then
    raise exception 'বছর ঠিকমতো দিন।';
  end if;
  return jsonb_build_object(
    'year', p_year,
    'months', coalesce((
      select jsonb_agg(jsonb_build_object(
        'month', m,
        'zakat', coalesce(x.zakat, 0), 'sadaqah', coalesce(x.sadaqah, 0),
        'lillah', coalesce(x.lillah, 0), 'general', coalesce(x.general, 0),
        'count', coalesce(x.cnt, 0)) order by m)
      from generate_series(1, 12) as m
      left join (
        select extract(month from donated_on)::int as mm,
               sum(amount) filter (where fund = 'zakat') as zakat,
               sum(amount) filter (where fund = 'sadaqah') as sadaqah,
               sum(amount) filter (where fund = 'lillah') as lillah,
               sum(amount) filter (where fund = 'general') as general,
               count(*) as cnt
          from donations
         where madrasa_id = a.madrasa_id
           and donated_on >= make_date(p_year, 1, 1)
           and donated_on < make_date(p_year + 1, 1, 1)
         group by 1
      ) x on x.mm = m
    ), '[]'::jsonb),
    'totals', (
      select jsonb_build_object(
        'zakat', coalesce(sum(amount) filter (where fund = 'zakat'), 0),
        'sadaqah', coalesce(sum(amount) filter (where fund = 'sadaqah'), 0),
        'lillah', coalesce(sum(amount) filter (where fund = 'lillah'), 0),
        'general', coalesce(sum(amount) filter (where fund = 'general'), 0),
        'count', count(*))
      from donations
      where madrasa_id = a.madrasa_id
        and donated_on >= make_date(p_year, 1, 1)
        and donated_on < make_date(p_year + 1, 1, 1)));
end $$;

create or replace function admin_exam_results(p_token uuid, p_exam_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_user_module(p_token, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  if e.class_id is null then raise exception 'এই পরীক্ষায় জামাত বসানো হয়নি। সম্পাদনা করে জামাত বসান।'; end if;
  perform require_teacher_class(a, e.class_id);
  return jsonb_build_object('exam', exam_json(e)) || exam_result_rows(e);
end $$;

create or replace function admin_fee_dues(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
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

create or replace function admin_fee_summary(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_month date := date_trunc('month',
                          (now() at time zone 'Asia/Dhaka')::date)::date;
        v_students int; v_due numeric; v_paid numeric;
        v_today_paid numeric; v_month_paid numeric; v_month_fee numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  select count(*), coalesce(sum(student_fee_total(st)),0),
         coalesce(sum(st.monthly_fee),0)
    into v_students, v_due, v_month_fee
    from students st
   where st.madrasa_id = a.madrasa_id and st.is_active;
  select coalesce(sum(amount),0),
         coalesce(sum(amount) filter (where paid_on = v_today),0),
         coalesce(sum(amount) filter (where paid_on >= v_month
                                        and paid_on < v_month + interval '1 month'),0)
    into v_paid, v_today_paid, v_month_paid
    from fee_payments where madrasa_id = a.madrasa_id;
  return jsonb_build_object(
    'total_students', v_students,
    'total_due', v_due, 'total_paid', v_paid,
    'balance', greatest(v_due - v_paid, 0),
    'today_collected', v_today_paid,
    'month_collected', v_month_paid,
    'month_expected', v_month_fee,
    'month_remaining', greatest(v_month_fee - v_month_paid, 0));
end $$;

create or replace function admin_issue_book(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; bk library_books; st students; v_id uuid; v_out int;
begin
  a := require_user_module(p_token, 'library', array['muhtamim','teacher']);
  select * into bk from library_books
   where id = nullif(p->>'book_id','')::uuid and madrasa_id = a.madrasa_id
   for update;
  if bk.id is null then raise exception 'বই পাওয়া যায়নি।'; end if;
  select * into st from students
   where id = nullif(p->>'student_id','')::uuid and madrasa_id = a.madrasa_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  select count(*) into v_out from book_loans
   where book_id = bk.id and returned_on is null;
  if v_out >= bk.total_copies then
    raise exception 'এই বইয়ের সব কপি এখন বাইরে আছে।';
  end if;
  insert into book_loans (madrasa_id, book_id, student_id, borrower_name,
                          issued_on, due_on)
  values (a.madrasa_id, bk.id, st.id, st.name,
          coalesce(nullif(p->>'issued_on','')::date, current_date),
          coalesce(nullif(p->>'due_on','')::date,
                   coalesce(nullif(p->>'issued_on','')::date, current_date) + 14))
  returning id into v_id;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_list_bkash(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'bkash', array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', b.id, 'student_id', b.student_id, 'student_name', st.name,
      'student_code', st.student_code,
      'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                        then ' ('||c.section||')' else '' end,
      'fee_title', b.fee_title, 'amount', b.amount, 'trx_id', b.trx_id,
      'screenshot_data', b.screenshot_data, 'status', b.status,
      'receipt_no', b.receipt_no, 'decision_note', b.decision_note,
      'created_at', b.created_at, 'decided_at', b.decided_at)
      order by b.created_at desc)
    from bkash_submissions b
    join students st on st.id = b.student_id
    left join classes c on c.id = st.class_id
    where b.madrasa_id = a.madrasa_id
      and (coalesce(p_status,'') = '' or b.status = p_status)
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_books(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'library');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', bk.id, 'title', bk.title, 'author', bk.author,
      'total_copies', bk.total_copies,
      'copies_out', coalesce(x.out_count, 0),
      'copies_available', greatest(bk.total_copies - coalesce(x.out_count,0), 0))
      order by bk.title)
    from library_books bk
    left join (select book_id, count(*) as out_count from book_loans
                where madrasa_id = a.madrasa_id and returned_on is null
                group by book_id) x on x.book_id = bk.id
    where bk.madrasa_id = a.madrasa_id
      and (coalesce(p_search,'') = '' or bk.title ilike '%'||p_search||'%'
           or bk.author ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_categories(p_token uuid, p_kind text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  if coalesce(p_kind,'') = 'file' then
    a := require_user_module(p_token, 'files');
  elsif coalesce(p_kind,'') in ('income','expense') then
    a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  else
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'name', name)
                     order by sort_order, created_at)
    from categories where madrasa_id = a.madrasa_id and kind = p_kind
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_class_fees(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id, 'class_id', f.class_id, 'title', f.title, 'amount', f.amount,
      'class_name', case when f.class_id is null then 'সব জামাত'
                         else coalesce(c.name,'') ||
                              case when coalesce(c.section,'')<>'' then ' ('||c.section||')' else '' end end)
      order by c.sort_order nulls first, f.sort_order, f.title)
    from class_fees f left join classes c on c.id = f.class_id
    where f.madrasa_id = a.madrasa_id
      and (p_class_id is null or f.class_id = p_class_id or f.class_id is null)
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_donations(p_token uuid, p_month text default '',
                                               p_fund text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  if coalesce(p_month,'') <> '' then
    begin
      v_from := (p_month || '-01')::date;
    exception when others then
      raise exception 'মাস ঠিকমতো দিন।';
    end;
    v_to := (v_from + interval '1 month')::date;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', dn.id, 'donor_id', dn.donor_id, 'donor_name', dn.donor_name,
      'fund', dn.fund, 'amount', dn.amount, 'donated_on', dn.donated_on,
      'receipt_no', dn.receipt_no, 'method', dn.method, 'note', dn.note)
      order by dn.donated_on desc, dn.created_at desc)
    from (select * from donations
           where madrasa_id = a.madrasa_id
             and (v_from is null or (donated_on >= v_from and donated_on < v_to))
             and (coalesce(p_fund,'') = '' or fund = p_fund)
           order by donated_on desc, created_at desc limit 300) dn
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_donors(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', d.id, 'name', d.name, 'mobile', d.mobile, 'address', d.address,
      'donation_count', coalesce(x.cnt, 0),
      'total', coalesce(x.total, 0),
      'zakat_total', coalesce(x.zakat_total, 0),
      'last_on', x.last_on)
      order by d.name)
    from donors d
    left join (
      select donor_id, count(*) as cnt, sum(amount) as total,
             sum(amount) filter (where fund = 'zakat') as zakat_total,
             max(donated_on) as last_on
        from donations where madrasa_id = a.madrasa_id and donor_id is not null
       group by donor_id
    ) x on x.donor_id = d.id
    where d.madrasa_id = a.madrasa_id
      and (coalesce(p_search,'') = '' or d.name ilike '%'||p_search||'%'
           or d.mobile ilike '%'||p_search||'%')
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_exams(p_token uuid, p_class_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'exams');
  return coalesce((
    select jsonb_agg(exam_json(e) || jsonb_build_object(
      'subject_count', (select count(*) from exam_subjects es where es.exam_id = e.id),
      'full_total', coalesce((select sum(full_marks) from exam_subjects es
                               where es.exam_id = e.id), 0))
      order by e.exam_date desc nulls last, e.created_at desc)
    from exams e
    where e.madrasa_id = a.madrasa_id
      and (a.role <> 'teacher' or exists (
        select 1 from teacher_classes tc
         where tc.admin_user_id = a.id and tc.class_id = e.class_id))
      and (p_class_id is null or e.class_id = p_class_id)
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_files(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'files');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id, 'title', f.title, 'file_url', f.file_url,
      'file_name', f.file_name, 'size_bytes', f.size_bytes,
      'category_id', f.category_id, 'category_name', coalesce(c.name,''),
      'is_public', f.is_public, 'sort_order', f.sort_order,
      'created_at', f.created_at) order by f.sort_order, f.created_at)
    from files f left join categories c on c.id = f.category_id
    where f.madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_gallery(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'gallery');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'photo_data', photo_data, 'caption', caption,
      'sort_order', sort_order) order by sort_order, created_at)
    from gallery_photos where madrasa_id = a.madrasa_id
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_leave(p_token uuid, p_status text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'leave', array['muhtamim','teacher']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', l.id, 'student_id', l.student_id, 'student_name', st.name,
      'student_code', st.student_code, 'roll_no', st.roll_no,
      'class_name', coalesce(c.name,'') ||
        case when coalesce(c.section,'') <> '' then ' (' || c.section || ')' else '' end,
      'guardian_name', st.guardian_name, 'guardian_mobile', st.guardian_mobile,
      'from_date', l.from_date, 'to_date', l.to_date, 'reason', l.reason,
      'status', l.status, 'decision_note', l.decision_note,
      'created_at', l.created_at, 'decided_at', l.decided_at)
      order by (l.status = 'pending') desc, l.created_at desc)
    from leave_applications l
    join students st on st.id = l.student_id
    left join classes c on c.id = st.class_id
    where l.madrasa_id = a.madrasa_id
      and (coalesce(p_status,'') = '' or l.status = p_status)
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_ledger(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'kind', kind, 'category_id', category_id,
      'category_name', category_name, 'title', title, 'amount', amount,
      'entry_date', entry_date, 'note', note, 'fund', fund)
      order by entry_date desc, created_at desc)
    from ledger_entries
    where madrasa_id = a.madrasa_id and entry_date >= v_from and entry_date < v_to
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_loans(p_token uuid, p_only_out boolean default true)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'library');
  return coalesce((
    select jsonb_agg(x order by x_out desc, x_due)
    from (
      select jsonb_build_object(
        'id', l.id, 'book_id', l.book_id, 'book_title', bk.title,
        'student_id', l.student_id,
        'student_name', coalesce(st.name, l.borrower_name),
        'student_code', coalesce(st.student_code,''),
        'class_name', coalesce(c.name,'') || case when coalesce(c.section,'')<>''
                          then ' ('||c.section||')' else '' end,
        'issued_on', l.issued_on, 'due_on', l.due_on,
        'returned_on', l.returned_on,
        'is_overdue', l.returned_on is null and l.due_on is not null
                      and l.due_on < current_date) as x,
        (l.returned_on is null) as x_out,
        coalesce(l.due_on, l.issued_on) as x_due
      from book_loans l
      join library_books bk on bk.id = l.book_id
      left join students st on st.id = l.student_id
      left join classes c on c.id = st.class_id
      where l.madrasa_id = a.madrasa_id
        and (not coalesce(p_only_out,true) or l.returned_on is null)
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_notices(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'notices');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', n.id, 'title', n.title, 'body', n.body,
      'notice_date', n.notice_date,
      'is_public', n.is_public, 'created_at', n.created_at,
      'audience', n.audience,
      'audience_teacher_id', n.audience_teacher_id,
      'audience_class_id', n.audience_class_id,
      'audience_student_id', n.audience_student_id,
      'teacher_name', t.name,
      'class_name', case when c.id is null then null
        else c.name || case when coalesce(c.section,'') <> ''
          then ' (' || c.section || ')' else '' end end,
      'student_name', st.name)
      order by n.notice_date desc, n.created_at desc)
    from notices n
    left join teachers t on t.id = n.audience_teacher_id
    left join classes c on c.id = n.audience_class_id
    left join students st on st.id = n.audience_student_id
    where n.madrasa_id = a.madrasa_id
      and (
        a.role = 'muhtamim'
        or n.created_by = a.id
        or n.audience = 'public'
        or (a.role = 'teacher' and (
              n.audience = 'teachers'
              or (n.audience = 'teacher' and exists (
                    select 1 from teachers tt
                     where tt.id = n.audience_teacher_id
                       and tt.admin_user_id = a.id))
            ))
      )
  ), '[]'::jsonb);
end $$;

create or replace function admin_list_routine(p_token uuid, p_class_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; c classes;
begin
  a := require_user_module(p_token, 'routine');
  select * into c from classes where id = p_class_id and madrasa_id = a.madrasa_id;
  if c.id is null then raise exception 'জামাত পাওয়া যায়নি।'; end if;
  return jsonb_build_object(
    'class_id', c.id,
    'class_name', c.name || case when coalesce(c.section,'') <> ''
                                 then ' (' || c.section || ')' else '' end,
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id, 'day_of_week', r.day_of_week, 'period_no', r.period_no,
        'subject', r.subject, 'teacher_name', r.teacher_name,
        'time_text', r.time_text)
        order by r.day_of_week, r.period_no, r.sort_order)
      from routine_entries r
      where r.madrasa_id = a.madrasa_id and r.class_id = c.id
    ), '[]'::jsonb));
end $$;

create or replace function admin_marksheet(p_token uuid, p_exam_id uuid, p_student_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users; e exams; st students;
begin
  a := require_user_module(p_token, 'exams');
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  select * into st from students
   where id = p_student_id and madrasa_id = a.madrasa_id and class_id = e.class_id;
  if st.id is null then raise exception 'ছাত্র পাওয়া যায়নি।'; end if;
  return marksheet_json(e, st);
end $$;

create or replace function admin_notice_targets(p_token uuid) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'notices', array['muhtamim','teacher']);
  return jsonb_build_object(
    'teachers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name, 'designation', t.designation,
        'has_login', t.admin_user_id is not null)
        order by t.sort_order, t.created_at)
      from teachers t
      where t.madrasa_id = a.madrasa_id and t.is_active
    ), '[]'::jsonb),
    'classes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'section', c.section)
        order by c.sort_order, c.created_at)
      from classes c
      where c.madrasa_id = a.madrasa_id
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id and tc.class_id = c.id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', st.id, 'name', st.name, 'roll_no', st.roll_no,
        'class_id', st.class_id,
        'class_name', case when c.id is null then ''
          else c.name || case when coalesce(c.section,'') <> ''
            then ' (' || c.section || ')' else '' end end)
        order by c.sort_order, c.created_at, st.roll_no, st.name)
      from students st
      left join classes c on c.id = st.class_id
      where st.madrasa_id = a.madrasa_id and st.is_active
        and (a.role = 'muhtamim' or exists (
              select 1 from teacher_classes tc
               where tc.admin_user_id = a.id
                 and tc.class_id = st.class_id
                 and tc.madrasa_id = a.madrasa_id))
    ), '[]'::jsonb));
end $$;

create or replace function admin_publish_exam(
  p_token uuid, p_exam_id uuid, p_published boolean)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; e exams;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams
   where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  update exams set is_published = coalesce(p_published, true)
   where id = e.id;
  return jsonb_build_object('id', e.id,
                            'is_published', coalesce(p_published, true));
end $$;

create or replace function admin_record_donation(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; d donors; v_id uuid; v_receipt text;
        v_amount numeric; v_name text; v_date date;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  if coalesce(p->>'fund','') not in ('zakat','sadaqah','lillah','general') then
    raise exception 'অনুদানের খাত বেছে নিন (যাকাত/সদকা/লিল্লাহ/সাধারণ)।';
  end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if coalesce(p->>'method','cash') not in ('cash','bkash','bank') then
    raise exception 'পরিশোধের মাধ্যম ঠিক বেছে নিন।';
  end if;
  if nullif(p->>'donor_id','') is not null then
    select * into d from donors
     where id = (p->>'donor_id')::uuid and madrasa_id = a.madrasa_id;
    if d.id is null then raise exception 'দাতা পাওয়া যায়নি।'; end if;
    v_name := d.name;
  else
    v_name := coalesce(nullif(trim(p->>'donor_name'),''), 'নাম প্রকাশে অনিচ্ছুক');
  end if;
  v_date := coalesce(nullif(p->>'donated_on','')::date, current_date);
  v_receipt := 'D-' || lpad(nextval('donation_receipt_seq')::text, 6, '0');
  insert into donations (madrasa_id, donor_id, donor_name, fund, amount, donated_on,
                         receipt_no, method, note, received_by)
  values (a.madrasa_id, d.id, v_name, p->>'fund', v_amount, v_date,
          v_receipt, coalesce(p->>'method','cash'), coalesce(p->>'note',''), a.id)
  returning id into v_id;
  return jsonb_build_object(
    'id', v_id, 'receipt_no', v_receipt, 'donor_name', v_name,
    'donor_mobile', coalesce(d.mobile,''),
    'fund', p->>'fund', 'amount', v_amount, 'donated_on', v_date,
    'method', coalesce(p->>'method','cash'), 'note', coalesce(p->>'note',''));
end $$;

create or replace function admin_record_fee_payment(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; st students; v_id uuid; v_receipt text; v_amount numeric;
        v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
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

create or replace function admin_return_book(p_token uuid, p_loan_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'library', array['muhtamim','teacher']);
  update book_loans set returned_on = current_date
   where id = p_loan_id and madrasa_id = a.madrasa_id and returned_on is null
  returning id into v_id;
  if v_id is null then raise exception 'এই বইটা আগেই ফেরত এসেছে বা পাওয়া যায়নি।'; end if;
  return jsonb_build_object('id', v_id, 'returned_on', current_date);
end $$;

create or replace function admin_save_attendance(p_token uuid, p_class_id uuid, p_date date, p_marks jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; m jsonb; v_saved int := 0;
begin
  a := require_user_module(p_token, 'attendance', array['muhtamim','teacher']);
  if p_class_id is not null then
    perform require_teacher_class(a, p_class_id);
  end if;
  if p_date is null then raise exception 'তারিখ দিন।'; end if;
  if p_date > (now() at time zone 'Asia/Dhaka')::date then raise exception 'ভবিষ্যতের তারিখে হাজিরা দেওয়া যাবে না।'; end if;
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    if not exists (select 1 from students st
                    where st.id = (m->>'student_id')::uuid
                      and st.madrasa_id = a.madrasa_id
                      and (p_class_id is null or st.class_id = p_class_id)
                      and (a.role <> 'teacher' or exists (
                        select 1 from teacher_classes tc
                         where tc.admin_user_id = a.id
                           and tc.class_id = st.class_id))) then
      continue;
    end if;
    if coalesce(m->>'status','') in ('present','absent','leave') then
      insert into attendance (madrasa_id, student_id, att_date, status, marked_by)
      values (a.madrasa_id, (m->>'student_id')::uuid, p_date, m->>'status', a.id)
      on conflict (student_id, att_date)
      do update set status = excluded.status, marked_by = excluded.marked_by;
      v_saved := v_saved + 1;
    elsif coalesce(m->>'status','') = 'none' then
      delete from attendance
       where student_id = (m->>'student_id')::uuid and att_date = p_date
         and madrasa_id = a.madrasa_id;
    end if;
  end loop;
  return jsonb_build_object('saved', v_saved);
end $$;

create or replace function admin_save_book(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_copies int;
begin
  a := require_user_module(p_token, 'library', array['muhtamim','teacher']);
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'বইয়ের নাম দিন।'; end if;
  v_copies := coalesce(nullif(p->>'total_copies','')::int, 1);
  if v_copies < 0 then raise exception 'কপির সংখ্যা ঠিক দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into library_books (madrasa_id, title, author, total_copies)
    values (a.madrasa_id, trim(p->>'title'), coalesce(p->>'author',''), v_copies)
    returning id into v_id;
  else
    if v_copies < (select count(*) from book_loans
                    where book_id = (p->>'id')::uuid and returned_on is null) then
      raise exception 'এতগুলো কপি এখন বাইরে আছে; কপির সংখ্যা তার কম করা যাবে না।';
    end if;
    update library_books set title = trim(p->>'title'),
           author = coalesce(p->>'author',''), total_copies = v_copies
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'বই পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_category(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  if coalesce(p->>'kind','') = 'file' then
    a := require_user_module(p_token, 'files', array['muhtamim','teacher']);
  elsif coalesce(p->>'kind','') in ('income','expense') then
    a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  else
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'ক্যাটাগরির নাম দিন।'; end if;
  if exists (select 1 from categories
              where madrasa_id = a.madrasa_id and kind = p->>'kind'
                and lower(name) = lower(trim(p->>'name'))
                and id is distinct from nullif(p->>'id','')::uuid) then
    raise exception 'এই নামের ক্যাটাগরি আগেই আছে।';
  end if;
  if nullif(p->>'id','') is null then
    insert into categories (madrasa_id, kind, name, sort_order)
    values (a.madrasa_id, p->>'kind', trim(p->>'name'),
            coalesce((select max(sort_order)+1 from categories
                       where madrasa_id = a.madrasa_id and kind = p->>'kind'), 0))
    returning id into v_id;
  else
    update categories set name = trim(p->>'name')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id and kind = p->>'kind'
    returning id into v_id;
    if v_id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
    update ledger_entries set category_name = trim(p->>'name')
     where category_id = v_id and madrasa_id = a.madrasa_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_class_fee(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'ফি খাতের নাম দিন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount < 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  if nullif(p->>'class_id','') is not null and not exists (
       select 1 from classes where id = (p->>'class_id')::uuid and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if nullif(p->>'id','') is null then
    insert into class_fees (madrasa_id, class_id, title, amount, sort_order)
    values (a.madrasa_id, nullif(p->>'class_id','')::uuid, trim(p->>'title'), v_amount,
            coalesce((select max(sort_order)+1 from class_fees where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update class_fees set class_id = nullif(p->>'class_id','')::uuid,
           title = trim(p->>'title'), amount = v_amount
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id returning id into v_id;
    if v_id is null then raise exception 'ফি খাত পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_donor(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'donors', array['muhtamim','accountant']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'দাতার নাম দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into donors (madrasa_id, name, mobile, address)
    values (a.madrasa_id, trim(p->>'name'),
            case when coalesce(trim(p->>'mobile'),'') = '' then ''
                 else normalize_mobile(p->>'mobile') end,
            coalesce(p->>'address',''))
    returning id into v_id;
  else
    update donors set name = trim(p->>'name'),
           mobile = case when coalesce(trim(p->>'mobile'),'') = '' then ''
                         else normalize_mobile(p->>'mobile') end,
           address = coalesce(p->>'address','')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'দাতা পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_exam(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; v_id uuid; v_date date;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'পরীক্ষার নাম দিন।'; end if;
  if nullif(p->>'class_id','') is null then raise exception 'জামাত বেছে নিন।'; end if;
  if not exists (select 1 from classes
                  where id = (p->>'class_id')::uuid and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  perform require_teacher_class(a, (p->>'class_id')::uuid);
  if nullif(p->>'id','') is not null and a.role = 'teacher' then
    perform require_teacher_class(a,
      (select class_id from exams
        where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id));
  end if;
  v_date := nullif(p->>'exam_date','')::date;
  if nullif(p->>'id','') is null then
    insert into exams (madrasa_id, name, class_id, exam_date, exam_year, is_published)
    values (a.madrasa_id, trim(p->>'name'), (p->>'class_id')::uuid, v_date,
            coalesce(extract(year from v_date)::int, extract(year from current_date)::int),
            false)
    returning id into v_id;
  else
    update exams set name = trim(p->>'name'), class_id = (p->>'class_id')::uuid,
           exam_date = v_date,
           exam_year = coalesce(extract(year from v_date)::int, exam_year)
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
    update exam_subjects set class_id = (p->>'class_id')::uuid where exam_id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_exam_subject(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; v_id uuid; v_full numeric;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams
   where id = nullif(p->>'exam_id','')::uuid and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  if coalesce(trim(p->>'subject'),'') = '' then raise exception 'বিষয়ের নাম দিন।'; end if;
  v_full := coalesce(nullif(p->>'full_marks','')::numeric, 0);
  if v_full <= 0 then raise exception 'পূর্ণমান ঠিক দিন।'; end if;
  if exists (select 1 from exam_subjects
              where exam_id = e.id and lower(subject) = lower(trim(p->>'subject'))
                and id is distinct from nullif(p->>'id','')::uuid) then
    raise exception 'এই বিষয় আগেই আছে।';
  end if;
  if nullif(p->>'id','') is null then
    insert into exam_subjects (madrasa_id, exam_id, class_id, subject, full_marks, sort_order)
    values (a.madrasa_id, e.id, e.class_id, trim(p->>'subject'), v_full,
            coalesce((select max(sort_order)+1 from exam_subjects where exam_id = e.id), 0))
    returning id into v_id;
  else
    if exists (select 1 from marks
                where exam_subject_id = (p->>'id')::uuid and obtained > v_full) then
      raise exception 'কোনো ছাত্রের নম্বর নতুন পূর্ণমানের চেয়ে বেশি আছে। আগে নম্বর ঠিক করুন।';
    end if;
    update exam_subjects set subject = trim(p->>'subject'), full_marks = v_full
     where id = (p->>'id')::uuid and exam_id = e.id and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'বিষয় পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_file(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_cat categories; v_data text;
begin
  a := require_user_module(p_token, 'files', array['muhtamim','teacher']);
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'ফাইলের শিরোনাম দিন।'; end if;
  if nullif(p->>'category_id','') is not null then
    select * into v_cat from categories
     where id = (p->>'category_id')::uuid and madrasa_id = a.madrasa_id
       and kind = 'file';
    if v_cat.id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
  end if;
  v_data := nullif(p->>'file_url','');
  if v_data is not null then
    if v_data not like 'data:%' then raise exception 'ফাইলটা ঠিকমতো আসেনি। আবার দিন।'; end if;
    -- ২ MB ফাইল base64-এ প্রায় ২.৮ MB অক্ষর হয়
    if length(v_data) > 2800000 then
      raise exception 'ফাইলটা ২ MB-এর বড়। ছোট ফাইল দিন।';
    end if;
  end if;
  if nullif(p->>'id','') is null then
    if v_data is null then raise exception 'ফাইল বেছে দিন।'; end if;
    insert into files (madrasa_id, category_id, title, file_url, file_name,
                       size_bytes, is_public, sort_order)
    values (a.madrasa_id, v_cat.id, trim(p->>'title'), v_data,
            coalesce(p->>'file_name',''),
            coalesce(nullif(p->>'size_bytes','')::int, (length(v_data)*3/4)),
            coalesce((p->>'is_public')::boolean, true),
            coalesce((select max(sort_order)+1 from files
                       where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update files set title = trim(p->>'title'), category_id = v_cat.id,
      is_public = coalesce((p->>'is_public')::boolean, is_public),
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order),
      file_url = coalesce(v_data, file_url),
      file_name = case when v_data is not null
                       then coalesce(p->>'file_name','') else file_name end,
      size_bytes = case when v_data is not null
                        then coalesce(nullif(p->>'size_bytes','')::int,
                                      (length(v_data)*3/4))
                        else size_bytes end
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ফাইল পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_gallery_photo(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'gallery', array['muhtamim','teacher']);
  if nullif(p->>'id','') is null then
    if coalesce(p->>'photo_data','') not like 'data:image/%' then
      raise exception 'ছবি বেছে দিন।';
    end if;
    if length(p->>'photo_data') > 400000 then
      raise exception 'ছবিটা অনেক বড়। আরেকবার ছোট করে দিন।';
    end if;
    insert into gallery_photos (madrasa_id, photo_data, caption, sort_order)
    values (a.madrasa_id, p->>'photo_data', coalesce(p->>'caption',''),
            coalesce(nullif(p->>'sort_order','')::int,
                     (select coalesce(max(sort_order)+1,0) from gallery_photos
                       where madrasa_id = a.madrasa_id)))
    returning id into v_id;
  else
    update gallery_photos set
      caption = coalesce(p->>'caption', caption),
      sort_order = coalesce(nullif(p->>'sort_order','')::int, sort_order),
      photo_data = case when coalesce(p->>'photo_data','') like 'data:image/%'
                        then p->>'photo_data' else photo_data end
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'ছবি পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_ledger(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
        v_cat categories; v_fund text;
begin
  a := require_user_module(p_token, 'accounts', array['muhtamim','accountant']);
  if coalesce(p->>'kind','') not in ('income','expense') then
    raise exception 'আয় না ব্যয়, বেছে নিন।';
  end if;
  if coalesce(trim(p->>'title'),'') = '' then raise exception 'বিবরণ লিখুন।'; end if;
  v_amount := coalesce(nullif(p->>'amount','')::numeric, 0);
  if v_amount <= 0 then raise exception 'টাকার পরিমাণ ঠিক দিন।'; end if;
  -- তহবিল: শুধু ব্যয় যাকাত তহবিল থেকে হতে পারে; আয় সবসময় সাধারণ
  v_fund := case when p->>'kind' = 'expense'
                  and coalesce(p->>'fund','general') = 'zakat'
                 then 'zakat' else 'general' end;
  if p->>'kind' = 'expense'
     and coalesce(p->>'fund','general') not in ('general','zakat') then
    raise exception 'তহবিল ঠিক বেছে নিন।';
  end if;
  if nullif(p->>'category_id','') is not null then
    select * into v_cat from categories
     where id = (p->>'category_id')::uuid and madrasa_id = a.madrasa_id;
    if v_cat.id is null then raise exception 'ক্যাটাগরি পাওয়া যায়নি।'; end if;
    if v_cat.kind <> p->>'kind' then
      raise exception 'এই ক্যাটাগরি এই ধরনের এন্ট্রির জন্য নয়।';
    end if;
  end if;
  if nullif(p->>'id','') is null then
    insert into ledger_entries (madrasa_id, kind, category_id, category_name, title,
                                amount, entry_date, note, fund, created_by)
    values (a.madrasa_id, p->>'kind', v_cat.id, coalesce(v_cat.name,''),
            trim(p->>'title'), v_amount,
            coalesce(nullif(p->>'entry_date','')::date, current_date),
            coalesce(p->>'note',''), v_fund, a.id)
    returning id into v_id;
  else
    update ledger_entries set kind = p->>'kind', category_id = v_cat.id,
           category_name = coalesce(v_cat.name,''), title = trim(p->>'title'),
           amount = v_amount,
           entry_date = coalesce(nullif(p->>'entry_date','')::date, entry_date),
           note = coalesce(p->>'note',''), fund = v_fund
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'এন্ট্রি পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_save_marks(p_token uuid, p_exam_id uuid, p_marks jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a admin_users; e exams; m jsonb; es exam_subjects; v_obt numeric; v_saved int := 0;
begin
  a := require_user_module(p_token, 'exams', array['muhtamim','teacher']);
  select * into e from exams where id = p_exam_id and madrasa_id = a.madrasa_id;
  if e.id is null then raise exception 'পরীক্ষা পাওয়া যায়নি।'; end if;
  perform require_teacher_class(a, e.class_id);
  for m in select * from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) loop
    select * into es from exam_subjects
     where id = nullif(m->>'exam_subject_id','')::uuid
       and exam_id = e.id and madrasa_id = a.madrasa_id;
    if es.id is null then raise exception 'বিষয় পাওয়া যায়নি।'; end if;
    if not exists (select 1 from students
                    where id = nullif(m->>'student_id','')::uuid
                      and madrasa_id = a.madrasa_id and class_id = e.class_id) then
      raise exception 'ছাত্র এই জামাতের নয়।';
    end if;
    if m->'obtained' is null or m->>'obtained' is null or m->>'obtained' = '' then
      delete from marks
       where exam_subject_id = es.id and student_id = (m->>'student_id')::uuid;
    else
      v_obt := (m->>'obtained')::numeric;
      if v_obt < 0 or v_obt > es.full_marks then
        raise exception 'নম্বর পূর্ণমানের মধ্যে দিন (% বিষয়ে পূর্ণমান % )।', es.subject, es.full_marks;
      end if;
      insert into marks (madrasa_id, exam_subject_id, student_id, obtained, entered_by)
      values (a.madrasa_id, es.id, (m->>'student_id')::uuid, v_obt, a.id)
      on conflict (exam_subject_id, student_id)
      do update set obtained = excluded.obtained, entered_by = excluded.entered_by;
      v_saved := v_saved + 1;
    end if;
  end loop;
  return jsonb_build_object('saved', v_saved);
end $$;

create or replace function admin_save_notice(p_token uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  a admin_users; v_id uuid; v_audience text;
  v_teacher uuid; v_class uuid; v_student uuid;
  v_old notices;
begin
  a := require_user_module(p_token, 'notices', array['muhtamim','teacher']);
  if coalesce(trim(p->>'title'),'') = '' then
    raise exception 'নোটিশের শিরোনাম দিন।';
  end if;

  -- audience না এলে পুরনো is_public হিসাব (আগের ফর্মের সঙ্গে মিল)
  v_audience := nullif(trim(coalesce(p->>'audience','')), '');
  if v_audience is null then
    v_audience := case when coalesce((p->>'is_public')::boolean, true)
      then 'public' else 'guardians' end;
  end if;
  if v_audience not in
      ('public','teachers','teacher','guardians','class','student') then
    raise exception 'নোটিশ কারা পাবে ঠিক করে বেছে দিন।';
  end if;

  v_teacher := case when v_audience = 'teacher'
    then nullif(p->>'audience_teacher_id','')::uuid end;
  v_class := case when v_audience = 'class'
    then nullif(p->>'audience_class_id','')::uuid end;
  v_student := case when v_audience = 'student'
    then nullif(p->>'audience_student_id','')::uuid end;

  if v_audience = 'teacher' then
    if v_teacher is null or not exists (
      select 1 from teachers
       where id = v_teacher and madrasa_id = a.madrasa_id) then
      raise exception 'কোন শিক্ষক পাবেন বেছে দিন।';
    end if;
  elsif v_audience = 'class' then
    if v_class is null or not exists (
      select 1 from classes
       where id = v_class and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ক্লাস/জামাতের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' then
      perform require_teacher_class(a, v_class);
    end if;
  elsif v_audience = 'student' then
    if v_student is null or not exists (
      select 1 from students
       where id = v_student and madrasa_id = a.madrasa_id) then
      raise exception 'কোন ছাত্রের অভিভাবক পাবেন বেছে দিন।';
    end if;
    if a.role = 'teacher' then
      perform require_teacher_class(a,
        (select class_id from students where id = v_student));
    end if;
  end if;

  if nullif(p->>'id','') is null then
    insert into notices (madrasa_id, title, body, notice_date,
                         is_public, audience, audience_teacher_id,
                         audience_class_id, audience_student_id,
                         created_by)
    values (a.madrasa_id, trim(p->>'title'), coalesce(p->>'body',''),
            coalesce(nullif(p->>'notice_date','')::date, current_date),
            v_audience = 'public', v_audience,
            v_teacher, v_class, v_student, a.id)
    returning id into v_id;
  else
    select * into v_old from notices
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id;
    if v_old.id is null then raise exception 'নোটিশ পাওয়া যায়নি।'; end if;
    -- শিক্ষক শুধু নিজের দেওয়া বা নিজের দেখার নোটিশ বদলাতে পারবেন
    if a.role = 'teacher' and not (
         v_old.created_by = a.id
         or v_old.audience in ('public','teachers')
         or (v_old.audience = 'teacher' and exists (
               select 1 from teachers tt
                where tt.id = v_old.audience_teacher_id
                  and tt.admin_user_id = a.id))) then
      raise exception 'নোটিশ পাওয়া যায়নি।';
    end if;
    update notices
       set title = trim(p->>'title'),
           body = coalesce(p->>'body',''),
           notice_date = coalesce(nullif(p->>'notice_date','')::date,
                                  notice_date),
           is_public = v_audience = 'public',
           audience = v_audience,
           audience_teacher_id = v_teacher,
           audience_class_id = v_class,
           audience_student_id = v_student
     where id = v_old.id
    returning id into v_id;
  end if;
  return jsonb_build_object('id', v_id, 'audience', v_audience);
end $$;

create or replace function admin_save_routine_entry(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_day int; v_period int;
begin
  a := require_user_module(p_token, 'routine', array['muhtamim','teacher']);
  if not exists (select 1 from classes
                  where id = nullif(p->>'class_id','')::uuid
                    and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  v_day := nullif(p->>'day_of_week','')::int;
  if v_day is null or v_day < 0 or v_day > 6 then raise exception 'দিন বেছে নিন।'; end if;
  if coalesce(trim(p->>'subject'),'') = '' then raise exception 'বিষয়ের নাম দিন।'; end if;
  v_period := nullif(p->>'period_no','')::int;
  if v_period is not null and v_period < 1 then raise exception 'ক্লাসের ক্রম ঠিক দিন।'; end if;
  if nullif(p->>'id','') is null then
    if v_period is null then
      v_period := coalesce((select max(period_no)+1 from routine_entries
                             where madrasa_id = a.madrasa_id
                               and class_id = (p->>'class_id')::uuid
                               and day_of_week = v_day), 1);
    end if;
    insert into routine_entries (madrasa_id, class_id, day_of_week, period_no,
                                 subject, teacher_name, time_text, sort_order)
    values (a.madrasa_id, (p->>'class_id')::uuid, v_day, v_period,
            trim(p->>'subject'), coalesce(trim(p->>'teacher_name'),''),
            coalesce(trim(p->>'time_text'),''), v_period)
    returning id into v_id;
  else
    update routine_entries set
           class_id = (p->>'class_id')::uuid, day_of_week = v_day,
           period_no = coalesce(v_period, period_no),
           sort_order = coalesce(v_period, sort_order),
           subject = trim(p->>'subject'),
           teacher_name = coalesce(trim(p->>'teacher_name'),''),
           time_text = coalesce(trim(p->>'time_text'),'')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id
    returning id into v_id;
    if v_id is null then raise exception 'রুটিনের ক্লাস পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_student_fees(p_token uuid, p_student_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; st students; v_total numeric; v_paid numeric;
begin
  a := require_user_module(p_token, 'fees', array['muhtamim','accountant']);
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
    'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
    'fee_items', coalesce((
      select jsonb_agg(jsonb_build_object('title', title, 'amount', amount)
                       order by ord, title)
      from (
        select 1 as ord, 'ভর্তি ফি' as title, st.admission_fee as amount
         where st.admission_fee > 0
        union all
        select 2, 'মাসিক ফি', st.monthly_fee where st.monthly_fee > 0
        union all
        select 3, title, amount from class_fees
         where madrasa_id = a.madrasa_id
           and (class_id is null or class_id = st.class_id)
      ) items), '[]'::jsonb),
    'total_due', v_total, 'total_paid', v_paid,
    'balance', greatest(v_total - v_paid, 0),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', fp.id, 'title', fp.title, 'amount', fp.amount, 'paid_on', fp.paid_on,
        'method', fp.method, 'receipt_no', fp.receipt_no)
        order by fp.paid_on desc, fp.created_at desc)
      from fee_payments fp where fp.student_id = st.id), '[]'::jsonb));
end $$;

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
        address, photo_data, card_expiry, admission_fee, monthly_fee)
    values (a.madrasa_id, v_code, trim(p->>'name'), coalesce(p->>'father_name',''),
        coalesce(p->>'mother_name',''), nullif(p->>'class_id','')::uuid,
        coalesce(p->>'roll_no',''), nullif(p->>'date_of_birth','')::date,
        coalesce(p->>'blood_group',''), coalesce(p->>'guardian_name',''),
        v_mobile,
        case when v_pin <> '' then crypt(normalize_pin(v_pin), gen_salt('bf'))
             else v_hash end,
        coalesce(p->>'address',''), nullif(p->>'photo_data',''),
        nullif(p->>'card_expiry','')::date, v_adm, v_mon)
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

create or replace function admin_delete_student(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'students', array['muhtamim']);
  delete from students where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function admin_list_applications(p_token uuid, p_status text default 'pending')
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'students', array['muhtamim','accountant']);
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.created_at desc)
    from (select ap.*, coalesce(c.name,'') as class_label
            from admission_applications ap left join classes c on c.id = ap.class_id
           where ap.madrasa_id = a.madrasa_id
             and (coalesce(p_status,'') = '' or ap.status = p_status)) x
  ), '[]'::jsonb);
end $$;

create or replace function admin_decide_application(
  p_token uuid, p_id uuid, p_approve boolean, p_guardian_pin text default null,
  p_admission_fee numeric default 0, p_monthly_fee numeric default 0)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; ap admission_applications; v_student uuid; v_code text;
        v_hash text;
begin
  a := require_user_module(p_token, 'students', array['muhtamim','accountant']);
  if coalesce(p_admission_fee,0) < 0 or coalesce(p_monthly_fee,0) < 0 then
    raise exception 'ভর্তি ফি ও মাসিক ফি ঋণাত্মক হতে পারে না।';
  end if;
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
        address, photo_data, admission_fee, monthly_fee)
    values (a.madrasa_id, v_code, ap.student_name, ap.father_name, ap.mother_name, ap.class_id,
        ap.date_of_birth, ap.blood_group, ap.guardian_name, ap.guardian_mobile, v_hash,
        ap.address, ap.photo_data,
        coalesce(p_admission_fee,0), coalesce(p_monthly_fee,0))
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

create or replace function admin_save_class(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_user_module(p_token, 'students', array['muhtamim']);
  if coalesce(trim(p->>'name'),'') = '' then raise exception 'জামাতের নাম দিন।'; end if;
  if nullif(p->>'id','') is null then
    insert into classes (madrasa_id, name, section, sort_order)
    values (a.madrasa_id, trim(p->>'name'), coalesce(p->>'section',''),
            coalesce((select max(sort_order)+1 from classes where madrasa_id = a.madrasa_id), 0))
    returning id into v_id;
  else
    update classes set name = trim(p->>'name'), section = coalesce(p->>'section','')
     where id = (p->>'id')::uuid and madrasa_id = a.madrasa_id returning id into v_id;
    if v_id is null then raise exception 'জামাত পাওয়া যায়নি।'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function admin_delete_class(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_user_module(p_token, 'students', array['muhtamim']);
  delete from classes where id = p_id and madrasa_id = a.madrasa_id;
end $$;

create or replace function app_login(
  p_identifier text, p_pin text, p_choice text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  v_id text := lower(trim(coalesce(p_identifier, '')));
  v_mobile text := payment_normalize_number(p_identifier);
  v_key text := 'app:' || coalesce(v_mobile, v_id);
  v_retry int;
  v_matches jsonb := '[]'::jsonb;
  v_choice jsonb;
  r record; g record; v_m madrasas;
  v_token uuid; v_expires timestamptz;
begin
  if v_id = '' or coalesce(p_pin, '') = '' then
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম/মোবাইল বা পিন ভুল হয়েছে।');
  end if;
  v_retry := login_lock_retry_after(v_key);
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
        'public_code', r.m_code);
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
               order by st.created_at limit 1) as guardian_name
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
          'public_code', g.public_code);
      end if;
    end loop;
  end if;

  -- একটাও PIN মেলেনি: সাধারণ বার্তা, ভুল চেষ্টা গোনা হবে
  if jsonb_array_length(v_matches) = 0 then
    perform login_record_failure(v_key);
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

  perform login_clear_failures(v_key);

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

create or replace function login_admin(p_slug text, p_username text, p_pin text)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  m madrasas; a admin_users; v_token uuid;
  v_id text := lower(trim(coalesce(p_username, '')));
  v_mobile text := payment_normalize_number(p_username);
  v_key text := 'admin:' || coalesce(nullif(trim(coalesce(p_slug, '')), ''), 'super')
                || ':' || coalesce(v_mobile, v_id);
  v_retry int;
begin
  v_retry := login_lock_retry_after(v_key);
  if v_retry > 0 then return login_locked_json(v_retry); end if;
  if p_slug is null or p_slug = '' then
    select * into a from admin_users
     where madrasa_id is null and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
  else
    m := madrasa_by_slug(p_slug);
    if m.id is null then
      return jsonb_build_object('ok', false, 'code', 'not_found',
        'error', 'মাদ্রাসা পাওয়া যায়নি।');
    end if;
    if not m.is_active then
      return jsonb_build_object('ok', false, 'code', 'institution_inactive',
        'error', 'এই মাদ্রাসার সাইট এখন বন্ধ আছে।');
    end if;
    select * into a from admin_users
     where madrasa_id = m.id and is_active
       and (username = v_id or (v_mobile is not null and mobile = v_mobile));
  end if;
  if a.id is null or a.pin_hash <> crypt(normalize_pin(p_pin), a.pin_hash) then
    perform login_record_failure(v_key);
    return jsonb_build_object('ok', false, 'code', 'invalid_credentials',
      'error', 'নাম বা পিন ভুল হয়েছে।');
  end if;
  if institution_trial_expired(m) then
    return jsonb_build_object('ok', false, 'code', 'trial_expired',
      'error', 'আপনার ফ্রি ট্রায়ালের মেয়াদ পূর্ণ হয়েছে। আপনি এখনো কোনো প্যাকেজ কেনেননি। প্যাকেজ কিনে আবার চালু করুন।');
  end if;
  perform login_clear_failures(v_key);
  insert into sessions (kind, admin_user_id, madrasa_id)
  values ('admin', a.id, a.madrasa_id)
  returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token, 'role', a.role,
                            'display_name', a.display_name,
                            'madrasa_id', a.madrasa_id,
                            'duties', user_duties_json(a.id));
end $$;

-- যাচাই
select 'step29' as step,
  to_regprocedure('public.admin_duty_list(uuid)') is not null as duty_list,
  to_regprocedure('public.admin_duty_grant(uuid,uuid,text)')
    is not null as duty_grant,
  to_regprocedure('public.admin_duty_revoke(uuid,uuid,text)')
    is not null as duty_revoke,
  to_regprocedure('public.require_user_module(uuid,text,text[])')
    is not null as require_user_module,
  exists (select 1 from information_schema.tables
           where table_schema = 'public'
             and table_name = 'user_module_permissions') as table_ok;
