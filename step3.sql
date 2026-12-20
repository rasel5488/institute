-- ============================================================
-- মাদ্রাসা ম্যানেজমেন্ট সিস্টেম — ধাপ ৩: দাতা/শুভাকাঙ্ক্ষী + আয়-ব্যয়
-- লাইভ ডাটাবেসে শুধু এই ফাইলটা SQL Editor-এ বসিয়ে Run চাপলেই হবে।
-- আবার চালালেও ক্ষতি নেই (idempotent)। setup.sql-এও এই অংশ আছে,
-- তাই নতুন প্রজেক্টে আলাদা করে চালাতে হবে না।
--
-- হিসাবের নিয়ম (গুরুত্বপূর্ণ):
--  * যাকাতের টাকা কখনো সাধারণ হিসাবের সঙ্গে মেশানো হয় না।
--    প্রতিটা রিপোর্টে যাকাত আলাদা লাইনে/আলাদা ব্যালান্সে দেখায়।
--  * ফি পরিশোধ ও অনুদান আয়-ব্যয়ের খাতায় আবার লেখা হয় না —
--    রিপোর্টে আলাদা লাইনে নিজে থেকে যোগ হয়, তাই দ্বিগুণ গণনা নেই।
--    আয়-ব্যয়ের খাতায় শুধু হাতে লেখা (ম্যানুয়াল) আয়/ব্যয় থাকে।
--  * সাধারণ নগদ ব্যালান্স = শুরুর ব্যালান্স + ফি + যাকাত ছাড়া অনুদান
--    + ম্যানুয়াল আয় − সাধারণ ব্যয়।
--  * যাকাত ব্যালান্স = যাকাতের শুরুর ব্যালান্স + যাকাত অনুদান
--    − যাকাত তহবিল থেকে ব্যয়।
-- ============================================================

-- অনুদান রসিদ নম্বরের ক্রম (সব মাদ্রাসায় অনন্য, ফি রসিদের মতোই)
create sequence if not exists donation_receipt_seq;

-- শুরুর ব্যালান্স: সেটিংস থেকে মুহতামিম বসাতে পারবেন।
-- সাধারণ ও যাকাতের শুরুর ব্যালান্স আলাদা আলাদা।
alter table institution_settings
  add column if not exists opening_balance numeric(14,2) not null default 0;
alter table institution_settings
  add column if not exists opening_zakat_balance numeric(14,2) not null default 0;

-- অনুদানে মাধ্যম/নোট/গ্রহণকারী
alter table donations
  add column if not exists method text not null default 'cash'
  check (method in ('cash','bkash','bank'));
alter table donations add column if not exists note text not null default '';
alter table donations
  add column if not exists received_by uuid references admin_users(id);

-- আয়-ব্যয়ের এন্ট্রিতে তহবিল: ব্যয় যাকাত তহবিল থেকে হলে 'zakat',
-- নইলে 'general'। ম্যানুয়াল আয় সবসময় সাধারণ হিসাবে যায়।
alter table ledger_entries
  add column if not exists fund text not null default 'general'
  check (fund in ('general','zakat'));
alter table ledger_entries
  add column if not exists created_by uuid references admin_users(id);

create index if not exists donations_madrasa_date_idx
  on donations (madrasa_id, donated_on);
create index if not exists ledger_madrasa_date_idx
  on ledger_entries (madrasa_id, entry_date);
create index if not exists fee_payments_madrasa_paid_idx
  on fee_payments (madrasa_id, paid_on);

-- আয়-ব্যয়ের জন্য নতুন মডিউল key 'accounts' — সব মাদ্রাসায় চালু করে দেওয়া,
-- সুপার অ্যাডমিন চাইলে বন্ধ করতে পারবেন।
insert into madrasa_modules (madrasa_id, module_key, is_enabled)
select id, 'accounts', true from madrasas
on conflict (madrasa_id, module_key) do nothing;

-- নতুন মাদ্রাসা বানালে 'accounts' মডিউলও যেন থাকে (আগের ফাংশনের হালনাগাদ)
create or replace function super_save_madrasa(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; k text;
begin
  a := require_admin(p_token, array['super_admin']);
  if nullif(p->>'id','') is null then
    insert into madrasas (slug, name) values (lower(trim(p->>'slug')), trim(p->>'name'))
    returning id into v_id;
    insert into institution_settings (madrasa_id, name) values (v_id, trim(p->>'name'));
    insert into sms_settings (madrasa_id) values (v_id);
    foreach k in array array['attendance','fees','donors','accounts','files','notices','gallery',
                             'exams','routine','leave','library','bkash','sms','reports','id_card']
    loop insert into madrasa_modules values (v_id, k, true); end loop;
  else
    v_id := (p->>'id')::uuid;
    update madrasas set name = coalesce(nullif(trim(p->>'name'),''), name),
           is_active = coalesce((p->>'is_active')::boolean, is_active)
     where id = v_id;
  end if;
  return jsonb_build_object('id', v_id);
exception when unique_violation then
  raise exception 'এই slug আগেই আছে। অন্য slug দিন।';
end $$;

-- সেটিংস সংরক্ষণে শুরুর ব্যালান্স দুটো যোগ (আগের ফাংশনের হালনাগাদ)
create or replace function admin_save_settings(p_token uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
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

-- ---------- অ্যাডমিন: দাতা/শুভাকাঙ্ক্ষী ----------
-- দাতা তালিকা: মোট অনুদান, যাকাত আলাদা করে, শেষ অনুদানের তারিখসহ
create or replace function admin_list_donors(p_token uuid, p_search text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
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

create or replace function admin_save_donor(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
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

-- দাতা মোছা: শুধু মুহতামিম। আগের অনুদান মুছবে না, নামটা রেকর্ডে থেকে যাবে।
create or replace function admin_delete_donor(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'donors');
  delete from donors where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: অনুদান গ্রহণ ও রসিদ ----------
-- দাতা তালিকা থেকে বেছে নেওয়া যায়, আবার সরাসরি নাম লিখেও নেওয়া যায়।
-- নাম না দিলে "নাম প্রকাশে অনিচ্ছুক" হিসেবে থাকবে।
create or replace function admin_record_donation(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; d donors; v_id uuid; v_receipt text;
        v_amount numeric; v_name text; v_date date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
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

-- অনুদান তালিকা: মাস (YYYY-MM) ও খাত দিয়ে ছাঁকা যায়; মাস খালি হলে সাম্প্রতিকগুলো
create or replace function admin_list_donations(p_token uuid, p_month text default '',
                                               p_fund text default '')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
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

-- ভুল অনুদান মোছা: শুধু মুহতামিম
create or replace function admin_delete_donation(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'donors');
  delete from donations where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- বার্ষিক অনুদান রিপোর্ট: প্রতি মাসে খাত অনুযায়ী আলাদা আলাদা + বছরের মোট।
-- যাকাত সবসময় আলাদা কলামে, অন্য খাতের সঙ্গে যোগ হয় না।
create or replace function admin_donation_report(p_token uuid, p_year int)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'donors');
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

-- ---------- অ্যাডমিন: আয়-ব্যয়ের ক্যাটাগরি ----------
-- ক্যাটাগরি ক্লায়েন্ট নিজে বানায়; ক্রম যেমন বানানো তেমনই থাকে (sort_order)
create or replace function admin_list_categories(p_token uuid, p_kind text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  if coalesce(p_kind,'') not in ('income','expense') then
    raise exception 'ক্যাটাগরির ধরন ঠিক বেছে নিন।';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'name', name)
                     order by sort_order, created_at)
    from categories where madrasa_id = a.madrasa_id and kind = p_kind
  ), '[]'::jsonb);
end $$;

create or replace function admin_save_category(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  if coalesce(p->>'kind','') not in ('income','expense') then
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
    -- পুরনো এন্ট্রিতে নামের ছাপটাও হালনাগাদ
    update ledger_entries set category_name = trim(p->>'name')
     where category_id = v_id and madrasa_id = a.madrasa_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- ক্যাটাগরি মোছা: আগের এন্ট্রি মুছবে না, নামটা এন্ট্রিতে থেকে যাবে
create or replace function admin_delete_category(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  delete from categories where id = p_id and madrasa_id = a.madrasa_id
    and kind in ('income','expense');
end $$;

-- ---------- অ্যাডমিন: আয়-ব্যয় এন্ট্রি (ম্যানুয়াল) ----------
-- এখানে শুধু হাতে লেখা আয়/ব্যয়। ফি ও অনুদান এখানে লিখতে হয় না —
-- রিপোর্টে আলাদা লাইনে নিজে থেকে যোগ হয়।
create or replace function admin_save_ledger(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a admin_users; v_id uuid; v_amount numeric;
        v_cat categories; v_fund text;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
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

-- মাসের ম্যানুয়াল এন্ট্রির তালিকা
create or replace function admin_list_ledger(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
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

-- ভুল এন্ট্রি মোছা: শুধু মুহতামিম
create or replace function admin_delete_ledger(p_token uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'accounts');
  delete from ledger_entries where id = p_id and madrasa_id = a.madrasa_id;
end $$;

-- ---------- অ্যাডমিন: ব্যালান্স ও মাসের সারাংশ ----------
-- সাধারণ ব্যালান্স আর যাকাত ব্যালান্স সবসময় আলাদা।
create or replace function admin_accounts_summary(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; s institution_settings; v_from date; v_to date;
        v_fee numeric; v_don_zakat numeric; v_don_other numeric;
        v_inc numeric; v_exp numeric; v_exp_zakat numeric;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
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

  return jsonb_build_object(
    'month', p_month,
    'opening_balance', coalesce(s.opening_balance, 0),
    'opening_zakat_balance', coalesce(s.opening_zakat_balance, 0),
    -- সার্বিক (শুরু থেকে আজ পর্যন্ত) ব্যালান্স
    'cash_balance',
      coalesce(s.opening_balance, 0)
      + (select coalesce(sum(amount),0) from fee_payments where madrasa_id = a.madrasa_id)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund <> 'zakat')
      + (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'income')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'),
    'zakat_balance',
      coalesce(s.opening_zakat_balance, 0)
      + (select coalesce(sum(amount),0) from donations
          where madrasa_id = a.madrasa_id and fund = 'zakat')
      - (select coalesce(sum(amount),0) from ledger_entries
          where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'),
    -- এই মাসের হিসাব
    'month_fee_income', v_fee,
    'month_donation_other', v_don_other,
    'month_manual_income', v_inc,
    'month_general_income', v_fee + v_don_other + v_inc,
    'month_expense', v_exp,
    'month_general_net', v_fee + v_don_other + v_inc - v_exp,
    'month_zakat_donation', v_don_zakat,
    'month_zakat_expense', v_exp_zakat,
    'month_zakat_net', v_don_zakat - v_exp_zakat);
end $$;

-- মাসিক আয়-ব্যয় রিপোর্ট: ফি/অনুদান আলাদা লাইনে, ম্যানুয়াল ক্যাটাগরি অনুযায়ী,
-- যাকাত পুরোপুরি আলাদা অংশে। দ্বিগুণ গণনা নেই।
create or replace function admin_accounts_report(p_token uuid, p_month text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a admin_users; v_from date; v_to date;
begin
  a := require_admin(p_token, array['muhtamim','accountant']);
  perform require_module(a.madrasa_id, 'accounts');
  perform require_module(a.madrasa_id, 'reports');
  begin
    v_from := (p_month || '-01')::date;
  exception when others then
    raise exception 'মাস ঠিকমতো দিন।';
  end;
  v_to := (v_from + interval '1 month')::date;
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
    'expense', (select coalesce(sum(amount),0) from ledger_entries
                 where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'general'
                   and entry_date >= v_from and entry_date < v_to),
    'zakat_expense', (select coalesce(sum(amount),0) from ledger_entries
                       where madrasa_id = a.madrasa_id and kind = 'expense' and fund = 'zakat'
                         and entry_date >= v_from and entry_date < v_to));
end $$;

-- ফাংশনগুলো anon কী দিয়ে ডাকা যাবে (ভিতরে সেশন যাচাই হয়)
grant execute on all functions in schema public to anon, authenticated;
