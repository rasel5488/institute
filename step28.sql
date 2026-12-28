-- ============================================================
-- step28: প্রতিষ্ঠানভিত্তিক সহকারী (Rasel ভাইয়ের নির্দেশ 2026-12-28)
-- একটাই সহকারী সব জায়গায়, ভূমিকা জায়গা অনুযায়ী: দোকানে
-- পাঠাঙ্গনের সার্ভিসের কথা, প্রতিষ্ঠানের ওয়েবসাইটে ওই
-- প্রতিষ্ঠানের সহকারী — ওই প্রতিষ্ঠানের নিয়ম-শৃঙ্খলা-সুবিধা-
-- ভর্তির কথা বলবে। অ্যাডমিন প্যানেল থেকে শেখানো যাবে (লিখে
-- দিয়েও, চ্যাট করে করেও); শেখানো কথা এখানে সংরক্ষিত হয়ে
-- ভিজিটর-সহকারীর তথ্যে যোগ হবে।
-- তথ্য শুধু ওই প্রতিষ্ঠানের: assistant_context slug দিয়ে এক
-- প্রতিষ্ঠানেরই তথ্য দেয়, অন্য প্রতিষ্ঠানের কিছু আসে না।
-- ডিপ্লয়ের ক্রম: আগে এই SQL, তারপর institute js/css, তারপর
-- দোকানের api (institute-chat / institute-voice-token /
-- institute-teach)।
-- ============================================================

-- ---------- শেখানো কথা ----------
create table if not exists assistant_notes (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  source text not null default 'written'
    check (source in ('written', 'chat')),
  created_by uuid references admin_users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists assistant_notes_madrasa_idx
  on assistant_notes (madrasa_id, created_at);

-- ---------- ব্যবহারের হিসাব (খরচের সীমা) ----------
-- সহকারীর কলের খরচ ব্যবহার অনুযায়ী; প্রতিষ্ঠানপ্রতি দৈনিক
-- সীমা ছাড়ালে সেদিন আর উত্তর নয় (API স্তরে IP সীমাও আছে)।
create table if not exists assistant_usage (
  madrasa_id uuid not null references madrasas(id) on delete cascade,
  usage_date date not null default current_date,
  kind text not null check (kind in ('chat', 'voice', 'teach')),
  used int not null default 0,
  primary key (madrasa_id, usage_date, kind)
);

-- ---------- সহকারীর তথ্যভাণ্ডার: শুধু ওই প্রতিষ্ঠানের ----------
-- পাবলিক তথ্যই: সাজান-এর তথ্য, ক্লাস/জামাত, সবার নোটিশ,
-- ফি-র হার, আর অ্যাডমিনের শেখানো কথা। ছাত্র/অভিভাবক/হিসাবের
-- কোনো ব্যক্তিগত তথ্য নয়, ব্যালান্স নয়।
create or replace function assistant_context(p_slug text) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false,
                              'name', m.name, 'slug', m.slug,
                              'institution_type', m.institution_type);
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true,
    'slug', m.slug, 'institution_type', m.institution_type,
    'name', coalesce(nullif(trim(s.name), ''), m.name),
    'slogan', coalesce(s.slogan, ''),
    'address', coalesce(s.address, ''),
    'phone', coalesce(s.phone, ''),
    'email', coalesce(s.email, ''),
    'about', coalesce(s.about, ''),
    'departments', coalesce(s.departments, ''),
    'admission_info', coalesce(s.admission_info, ''),
    'principal_name', coalesce(s.principal_name, ''),
    'principal_designation', coalesce(s.principal_designation, ''),
    'principal_message', coalesce(s.principal_message, ''),
    'office_hours', coalesce(s.office_hours, ''),
    'classes', coalesce((select jsonb_agg(
        c.name || case when coalesce(c.section, '') <> ''
          then ' (' || c.section || ')' else '' end
        order by c.sort_order, c.created_at)
      from classes c where c.madrasa_id = m.id), '[]'::jsonb),
    'teachers', case when module_enabled(m.id, 'teachers') then coalesce((
      select jsonb_agg(jsonb_build_object(
          'name', t.name, 'designation', t.designation)
        order by t.sort_order, t.created_at)
      from teachers t where t.madrasa_id = m.id and t.is_active),
      '[]'::jsonb) else '[]'::jsonb end,
    'notices', case when module_enabled(m.id, 'notices') then coalesce((
      select jsonb_agg(jsonb_build_object(
          'title', n.title, 'body', n.body, 'date', n.notice_date)
        order by n.notice_date desc, n.created_at desc)
      from (select * from notices
             where madrasa_id = m.id and audience = 'public'
             order by notice_date desc, created_at desc limit 10) n),
      '[]'::jsonb) else '[]'::jsonb end,
    'fees', coalesce((select jsonb_agg(jsonb_build_object(
          'class', coalesce(c.name, ''), 'title', f.title,
          'amount', f.amount)
        order by c.sort_order, f.sort_order, f.title)
      from class_fees f
      left join classes c on c.id = f.class_id
      where f.madrasa_id = m.id), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(n.body order by n.created_at)
      from assistant_notes n where n.madrasa_id = m.id), '[]'::jsonb)
  );
end $$;

-- ---------- ব্যবহার গোনা: সীমা ছাড়ালে false ----------
-- API সার্ভার প্রতিটি চ্যাট/ভয়েস/শেখানো-চ্যাটের আগে ডাকে।
create or replace function assistant_use(p_slug text, p_kind text)
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare m madrasas; v_used int; v_limit int;
begin
  if p_kind not in ('chat', 'voice', 'teach') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null or not m.is_active then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  v_limit := case p_kind when 'chat' then 500
                         when 'voice' then 60
                         else 200 end;
  insert into assistant_usage (madrasa_id, usage_date, kind, used)
  values (m.id, current_date, p_kind, 1)
  on conflict (madrasa_id, usage_date, kind)
  do update set used = assistant_usage.used + 1
  returning used into v_used;
  if v_used > v_limit then
    return jsonb_build_object('ok', false, 'error', 'daily_limit',
                              'used', v_used, 'limit', v_limit);
  end if;
  return jsonb_build_object('ok', true, 'used', v_used,
                            'limit', v_limit);
end $$;

-- ---------- শেখানো কথা: শুধু প্রতিষ্ঠান অ্যাডমিন (muhtamim) ----------
create or replace function admin_assistant_notes(p_token uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['muhtamim']);
  return coalesce((select jsonb_agg(jsonb_build_object(
        'id', n.id, 'body', n.body, 'source', n.source,
        'created_at', n.created_at)
      order by n.created_at)
    from assistant_notes n where n.madrasa_id = a.madrasa_id),
    '[]'::jsonb);
end $$;

create or replace function admin_assistant_add_note(
  p_token uuid, p_body text, p_source text default 'written')
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_body text; v_count int; v_chars int; v_id uuid;
begin
  a := require_admin(p_token, array['muhtamim']);
  v_body := trim(coalesce(p_body, ''));
  if v_body = '' then
    raise exception 'শেখানোর কথা খালি রাখা যাবে না।';
  end if;
  if char_length(v_body) > 2000 then
    raise exception 'একবারে সর্বোচ্চ ২০০০ অক্ষর শেখানো যাবে। ভাগ করে লিখুন।';
  end if;
  if coalesce(p_source, 'written') not in ('written', 'chat') then
    raise exception 'শেখানোর ধরন ঠিক আসেনি।';
  end if;
  select count(*), coalesce(sum(char_length(body)), 0)
    into v_count, v_chars
    from assistant_notes where madrasa_id = a.madrasa_id;
  if v_count >= 100 or v_chars + char_length(v_body) > 30000 then
    raise exception 'শেখানো কথার সীমা শেষ। পুরনো কিছু মুছে তারপর যোগ করুন।';
  end if;
  insert into assistant_notes (madrasa_id, body, source, created_by)
  values (a.madrasa_id, v_body, coalesce(p_source, 'written'), a.id)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function admin_assistant_delete_note(
  p_token uuid, p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public, extensions as $$
declare a admin_users; v_deleted int;
begin
  a := require_admin(p_token, array['muhtamim']);
  delete from assistant_notes
   where id = p_id and madrasa_id = a.madrasa_id;
  get diagnostics v_deleted = row_count;
  return jsonb_build_object('ok', v_deleted > 0);
end $$;

-- ---------- অনুমতি ----------
revoke execute on function assistant_context(text) from public;
revoke execute on function assistant_use(text, text) from public;
revoke execute on function admin_assistant_notes(uuid) from public;
revoke execute on function
  admin_assistant_add_note(uuid, text, text) from public;
revoke execute on function
  admin_assistant_delete_note(uuid, uuid) from public;
grant execute on function assistant_context(text)
  to anon, authenticated;
grant execute on function assistant_use(text, text)
  to anon, authenticated;
grant execute on function admin_assistant_notes(uuid)
  to anon, authenticated;
grant execute on function admin_assistant_add_note(uuid, text, text)
  to anon, authenticated;
grant execute on function admin_assistant_delete_note(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step28' as step,
  to_regprocedure('public.assistant_context(text)')
    is not null as context,
  to_regprocedure('public.assistant_use(text,text)')
    is not null as usage,
  to_regprocedure('public.admin_assistant_notes(uuid)')
    is not null as notes,
  to_regprocedure('public.admin_assistant_add_note(uuid,text,text)')
    is not null as add_note,
  exists (select 1 from information_schema.tables
           where table_schema = 'public'
             and table_name = 'assistant_notes') as table_ok;
