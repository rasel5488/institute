-- ============================================================
-- step51: জামাত গ্রুপ (প্রতি ক্লাস/জামাতের গ্রুপ বার্তা)
-- তারিখ: ২০২৬-১২-২৯। অবস্থা: লোকাল, live নয়।
-- নির্ভরতা: step50 (push) আগে চালানো থাকতে হবে।
--
-- নিয়ম (HM-এর পরিচিত নিয়ম + নিরাপদ ডিফল্ট):
--  * প্রতি জামাতের একটাই গ্রুপ; সদস্য নিজে থেকে হয় —
--    ওই জামাতের ছাত্রদের অভিভাবক, ওই জামাতের দায়িত্বপ্রাপ্ত
--    শিক্ষক (teacher_classes), আর মুহতামিম।
--  * শিক্ষক শুধু নিজের জামাত; অভিভাবক শুধু সন্তানের জামাত;
--    হিসাবরক্ষক নয় (মুহতামিম 'jamaat_group' দায়িত্ব দিলে
--    তবেই, তখন সব জামাত — মডারেশনের জন্য)।
--  * কারো মোবাইল নম্বর কখনো ফেরত যায় না (নারী শিক্ষকের
--    নম্বর প্রকাশ নয় — HM নিয়ম; সবার ক্ষেত্রেই বন্ধ)।
--  * মুহতামিম প্রতি জামাতে গ্রুপ বন্ধ/চালু ও "শুধু
--    শিক্ষক-মুহতামিম লিখবেন" (অভিভাবক শুধু পড়বেন) করতে
--    পারবেন। ডিফল্ট: চালু, অভিভাবকও লিখতে পারবেন।
--  * প্রতিষ্ঠানের 'jamaat_group' মডিউল বন্ধ থাকলে পুরোটা বন্ধ
--    (মডিউল সারি না থাকলে চালু — require_module-এর নিয়ম)।
--  * বার্তা মুছতে পারবেন: নিজেরটা নিজে, যেকোনোটা মুহতামিম
--    (বা দায়িত্বপ্রাপ্ত)। মোছা বার্তা "বার্তাটি মুছে ফেলা
--    হয়েছে" হয়ে থাকে, লেখা আর ফেরত যায় না।
--  * Push: নতুন বার্তা step50 outbox-এ যায়, প্রেরক বাদে
--    গ্রুপের সবার ফোনে। Topic নয় — সরাসরি token-এ।
-- আবার চালালেও ক্ষতি নেই (idempotent)।
-- ============================================================

-- ---------- টেবিল ----------
create table if not exists public.jamaat_group_settings (
  madrasa_id uuid not null references public.madrasas(id)
    on delete cascade,
  class_id uuid not null references public.classes(id)
    on delete cascade,
  is_enabled boolean not null default true,
  guardians_can_post boolean not null default true,
  updated_by uuid references public.admin_users(id)
    on delete set null,
  updated_at timestamptz not null default now(),
  primary key (madrasa_id, class_id)
);

create table if not exists public.jamaat_group_messages (
  id uuid primary key default gen_random_uuid(),
  madrasa_id uuid not null references public.madrasas(id)
    on delete cascade,
  class_id uuid not null references public.classes(id)
    on delete cascade,
  sender_kind text not null check (sender_kind in
    ('muhtamim','teacher','accountant','guardian')),
  sender_admin_user_id uuid references public.admin_users(id)
    on delete set null,
  sender_guardian_mobile text,  -- ১১ অঙ্ক; কখনো ফেরত যায় না
  sender_name text not null default '',
  body text not null check (char_length(body) between 1 and 2000),
  reply_to_id uuid references public.jamaat_group_messages(id)
    on delete set null,
  client_id text,  -- অ্যাপের idempotency চাবি (দুইবার পাঠালে একবার)
  deleted_at timestamptz,
  deleted_by uuid references public.admin_users(id)
    on delete set null,
  created_at timestamptz not null default now(),
  check ((sender_kind = 'guardian'
            and sender_guardian_mobile is not null)
         or (sender_kind <> 'guardian'
            and sender_admin_user_id is not null))
);
create index if not exists jamaat_group_messages_class_idx
  on public.jamaat_group_messages (class_id, created_at desc, id desc);
create unique index if not exists jamaat_group_messages_client_idx
  on public.jamaat_group_messages
     (madrasa_id, class_id,
      coalesce(sender_admin_user_id::text, sender_guardian_mobile),
      client_id)
  where client_id is not null;

create table if not exists public.jamaat_group_reads (
  madrasa_id uuid not null references public.madrasas(id)
    on delete cascade,
  class_id uuid not null references public.classes(id)
    on delete cascade,
  reader_key text not null,  -- 'admin:<uuid>' / 'guardian:<mobile11>'
  last_read_at timestamptz not null default now(),
  primary key (madrasa_id, class_id, reader_key)
);

alter table public.jamaat_group_settings enable row level security;
alter table public.jamaat_group_messages enable row level security;
alter table public.jamaat_group_reads enable row level security;
revoke all on table public.jamaat_group_settings,
  public.jamaat_group_messages, public.jamaat_group_reads
  from public, anon, authenticated;
grant select, insert, update, delete
  on table public.jamaat_group_settings,
           public.jamaat_group_messages,
           public.jamaat_group_reads to service_role;

-- ---------- 'jamaat_group' দায়িত্ব ----------
alter table public.user_module_permissions
  drop constraint if exists user_module_permissions_module_key_check;
alter table public.user_module_permissions
  add constraint user_module_permissions_module_key_check
  check (module_key in
    ('students','attendance','fees','donors','accounts','bkash',
     'exams','routine','leave','library','gallery','files','notices',
     'diary','complaints','jamaat_group'));

create or replace function public.duty_catalog() returns jsonb
language sql immutable as $$
  select jsonb_build_array(
    jsonb_build_object('key','students','name','শিক্ষার্থী ও ভর্তি'),
    jsonb_build_object('key','attendance','name','হাজিরা'),
    jsonb_build_object('key','diary','name','ডায়েরি ও হোমওয়ার্ক'),
    jsonb_build_object('key','complaints','name','অভিযোগ বাক্স'),
    jsonb_build_object('key','jamaat_group','name','জামাত গ্রুপ'),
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

-- ---------- ভেতরের সাহায্যকারী: আমি কে ----------
-- ফেরত: {kind, madrasa_id, admin_user_id?, guardian_mobile?,
--         name, reader_key} — নম্বর শুধু ভেতরে, উত্তরে নয়।
create or replace function public.jamaat_group_identity(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare s public.sessions; a public.admin_users; v_name text;
begin
  select * into s from public.sessions
   where token = p_token and expires_at > now();
  if s.token is null then
    raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
  end if;
  if s.kind = 'guardian' then
    select coalesce(nullif(trim(st.guardian_name),''), 'অভিভাবক')
      into v_name
      from public.students st
     where st.madrasa_id = s.madrasa_id and st.is_active
       and right(public.normalize_mobile(st.guardian_mobile), 11)
           = right(public.normalize_mobile(s.guardian_mobile), 11)
     order by st.created_at limit 1;
    if v_name is null then
      raise exception 'লগইন মেয়াদ শেষ। আবার লগইন করুন।';
    end if;
    return jsonb_build_object(
      'kind', 'guardian', 'madrasa_id', s.madrasa_id,
      'guardian_mobile',
        right(public.normalize_mobile(s.guardian_mobile), 11),
      'name', v_name,
      'reader_key', 'guardian:'
        || right(public.normalize_mobile(s.guardian_mobile), 11));
  end if;
  a := public.session_admin(p_token);
  if a.id is null or a.madrasa_id is null
     or a.role not in ('muhtamim','teacher','accountant') then
    raise exception 'এই কাজের অনুমতি আপনার নেই।';
  end if;
  return jsonb_build_object(
    'kind', a.role, 'madrasa_id', a.madrasa_id,
    'admin_user_id', a.id,
    'name', coalesce(nullif(trim(a.display_name),''), a.username),
    'reader_key', 'admin:' || a.id::text);
end $$;
revoke execute on function public.jamaat_group_identity(uuid)
  from public, anon, authenticated;

-- এই জামাতের গ্রুপে ঢুকতে পারবেন কিনা (পরিচয় ফেরত দেয়)
create or replace function public.jamaat_group_require(
  p_token uuid, p_class_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v jsonb; v_madrasa uuid; v_kind text; v_ok boolean;
begin
  v := public.jamaat_group_identity(p_token);
  v_madrasa := (v->>'madrasa_id')::uuid;
  v_kind := v->>'kind';
  perform public.require_module(v_madrasa, 'jamaat_group');
  if not exists (select 1 from public.classes
                  where id = p_class_id and madrasa_id = v_madrasa) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  if exists (select 1 from public.jamaat_group_settings
              where madrasa_id = v_madrasa and class_id = p_class_id
                and not is_enabled)
     and v_kind <> 'muhtamim' then
    raise exception 'এই জামাতের গ্রুপ এখন বন্ধ আছে।';
  end if;
  v_ok := case
    when v_kind = 'muhtamim' then true
    when v_kind = 'guardian' then exists (
      select 1 from public.students st
       where st.madrasa_id = v_madrasa and st.is_active
         and st.class_id = p_class_id
         and right(public.normalize_mobile(st.guardian_mobile), 11)
             = v->>'guardian_mobile')
    when v_kind = 'teacher' then exists (
      select 1 from public.teacher_classes tc
       where tc.admin_user_id = (v->>'admin_user_id')::uuid
         and tc.class_id = p_class_id
         and tc.madrasa_id = v_madrasa)
      or exists (select 1 from public.user_module_permissions
                  where admin_user_id = (v->>'admin_user_id')::uuid
                    and module_key = 'jamaat_group')
    else exists (select 1 from public.user_module_permissions
                  where admin_user_id = (v->>'admin_user_id')::uuid
                    and module_key = 'jamaat_group')
  end;
  if not v_ok then
    raise exception 'এই জামাতের গ্রুপের অনুমতি আপনার নেই।';
  end if;
  return v;
end $$;
revoke execute on function public.jamaat_group_require(uuid, uuid)
  from public, anon, authenticated;

-- বার্তার নিরাপদ রূপ (নম্বর নেই, মোছা হলে লেখা নেই)
create or replace function public.jamaat_group_message_json(
  m public.jamaat_group_messages, p_reader_key text)
returns jsonb language sql stable security definer
set search_path = public as $$
  select jsonb_build_object(
    'id', m.id, 'class_id', m.class_id,
    'sender_kind', m.sender_kind, 'sender_name', m.sender_name,
    'body', case when m.deleted_at is null then m.body
                 else 'বার্তাটি মুছে ফেলা হয়েছে' end,
    'is_deleted', m.deleted_at is not null,
    'reply_to_id', m.reply_to_id,
    'is_mine', p_reader_key = case
      when m.sender_kind = 'guardian'
        then 'guardian:' || m.sender_guardian_mobile
      else 'admin:' || m.sender_admin_user_id::text end,
    'created_at', m.created_at)
$$;
revoke execute on function
  public.jamaat_group_message_json(public.jamaat_group_messages, text)
  from public, anon, authenticated;

-- ---------- অ্যাপ/ওয়েব: আমার গ্রুপের তালিকা ----------
create or replace function public.app_jamaat_groups(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v jsonb; v_madrasa uuid; v_kind text;
begin
  v := public.jamaat_group_identity(p_token);
  v_madrasa := (v->>'madrasa_id')::uuid;
  v_kind := v->>'kind';
  perform public.require_module(v_madrasa, 'jamaat_group');
  return coalesce((
    select jsonb_agg(g order by g->>'sort_order', g->>'name')
    from (
      select jsonb_build_object(
        'class_id', c.id, 'name', c.name,
        'section', coalesce(c.section,''),
        'sort_order', c.sort_order,
        'is_enabled', coalesce(gs.is_enabled, true),
        'guardians_can_post', coalesce(gs.guardians_can_post, true),
        'can_post', coalesce(gs.is_enabled, true)
          and (v_kind <> 'guardian'
               or coalesce(gs.guardians_can_post, true)),
        'member_count',
          (select count(distinct
                    right(public.normalize_mobile(st.guardian_mobile),11))
             from public.students st
            where st.madrasa_id = v_madrasa and st.is_active
              and st.class_id = c.id)
          + (select count(*) from public.teacher_classes tc
              join public.admin_users au
                on au.id = tc.admin_user_id and au.is_active
             where tc.class_id = c.id and tc.madrasa_id = v_madrasa)
          + (select count(*) from public.admin_users au
              where au.madrasa_id = v_madrasa and au.is_active
                and au.role = 'muhtamim'),
        'unread_count', (
          select count(*) from public.jamaat_group_messages msg
           where msg.class_id = c.id and msg.deleted_at is null
             and msg.created_at > coalesce(
               (select r.last_read_at
                  from public.jamaat_group_reads r
                 where r.madrasa_id = v_madrasa
                   and r.class_id = c.id
                   and r.reader_key = v->>'reader_key'),
               '-infinity'::timestamptz)
             and not (v->>'reader_key' = case
               when msg.sender_kind = 'guardian'
                 then 'guardian:' || msg.sender_guardian_mobile
               else 'admin:' || msg.sender_admin_user_id::text end)),
        'last_message', (
          select public.jamaat_group_message_json(msg, v->>'reader_key')
            from public.jamaat_group_messages msg
           where msg.class_id = c.id
           order by msg.created_at desc, msg.id desc limit 1)
      ) as g
      from public.classes c
      left join public.jamaat_group_settings gs
        on gs.madrasa_id = v_madrasa and gs.class_id = c.id
      where c.madrasa_id = v_madrasa
        and (coalesce(gs.is_enabled, true) or v_kind = 'muhtamim')
        and case
          when v_kind = 'muhtamim' then true
          when v_kind = 'guardian' then exists (
            select 1 from public.students st
             where st.madrasa_id = v_madrasa and st.is_active
               and st.class_id = c.id
               and right(public.normalize_mobile(st.guardian_mobile),11)
                   = v->>'guardian_mobile')
          when v_kind = 'teacher' then exists (
            select 1 from public.teacher_classes tc
             where tc.admin_user_id = (v->>'admin_user_id')::uuid
               and tc.class_id = c.id
               and tc.madrasa_id = v_madrasa)
            or exists (select 1 from public.user_module_permissions
                        where admin_user_id
                                = (v->>'admin_user_id')::uuid
                          and module_key = 'jamaat_group')
          else exists (select 1 from public.user_module_permissions
                        where admin_user_id
                                = (v->>'admin_user_id')::uuid
                          and module_key = 'jamaat_group')
        end
    ) x), '[]'::jsonb);
end $$;
grant execute on function public.app_jamaat_groups(uuid)
  to anon, authenticated;

-- ---------- বার্তা পড়া (পেছনের দিকে পেজ) ----------
-- p_before_id দিলে তার আগেরগুলো; উত্তর পুরোনো->নতুন ক্রমে।
create or replace function public.app_jamaat_messages(
  p_token uuid, p_class_id uuid,
  p_before_id uuid default null, p_limit int default 50)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v jsonb; v_before timestamptz; v_limit int;
begin
  v := public.jamaat_group_require(p_token, p_class_id);
  v_limit := greatest(1, least(coalesce(p_limit, 50), 100));
  if p_before_id is not null then
    select created_at into v_before
      from public.jamaat_group_messages
     where id = p_before_id and class_id = p_class_id;
    if v_before is null then
      raise exception 'বার্তা পাওয়া যায়নি।';
    end if;
  end if;
  return coalesce((
    select jsonb_agg(
             public.jamaat_group_message_json(m, v->>'reader_key')
             order by m.created_at, m.id)
    from (
      select * from public.jamaat_group_messages
       where class_id = p_class_id
         and (v_before is null
              or (created_at, id) < (v_before, p_before_id))
       order by created_at desc, id desc
       limit v_limit
    ) m), '[]'::jsonb);
end $$;
grant execute on function
  public.app_jamaat_messages(uuid, uuid, uuid, int)
  to anon, authenticated;

-- ---------- সদস্য তালিকা (নাম শুধু, নম্বর নয়) ----------
create or replace function public.app_jamaat_members(
  p_token uuid, p_class_id uuid)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v jsonb; v_madrasa uuid;
begin
  v := public.jamaat_group_require(p_token, p_class_id);
  v_madrasa := (v->>'madrasa_id')::uuid;
  return coalesce((
    select jsonb_agg(x order by x->>'kind', x->>'name')
    from (
      select jsonb_build_object(
               'kind', au.role,
               'name', coalesce(nullif(trim(au.display_name),''),
                                au.username)) as x
        from public.admin_users au
       where au.madrasa_id = v_madrasa and au.is_active
         and (au.role = 'muhtamim'
              or exists (select 1 from public.teacher_classes tc
                          where tc.admin_user_id = au.id
                            and tc.class_id = p_class_id
                            and tc.madrasa_id = v_madrasa))
      union all
      select jsonb_build_object(
               'kind', 'guardian',
               'name', coalesce(nullif(trim(min(st.guardian_name)),''),
                                'অভিভাবক'))
        from public.students st
       where st.madrasa_id = v_madrasa and st.is_active
         and st.class_id = p_class_id
       group by right(public.normalize_mobile(st.guardian_mobile), 11)
    ) s), '[]'::jsonb);
end $$;
grant execute on function public.app_jamaat_members(uuid, uuid)
  to anon, authenticated;

-- ---------- বার্তা পাঠানো ----------
-- p: {body, client_id?, reply_to_id?}
create or replace function public.app_jamaat_send(
  p_token uuid, p_class_id uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v jsonb; v_madrasa uuid; v_kind text; v_body text;
  v_client text; v_reply uuid; m public.jamaat_group_messages;
  v_recent int;
begin
  v := public.jamaat_group_require(p_token, p_class_id);
  v_madrasa := (v->>'madrasa_id')::uuid;
  v_kind := v->>'kind';
  if v_kind = 'guardian' and exists (
       select 1 from public.jamaat_group_settings
        where madrasa_id = v_madrasa and class_id = p_class_id
          and not guardians_can_post) then
    raise exception 'এই গ্রুপে অভিভাবক শুধু বার্তা পড়তে পারবেন।';
  end if;
  v_body := trim(coalesce(p->>'body',''));
  if char_length(v_body) < 1 or char_length(v_body) > 2000 then
    raise exception 'বার্তা ১ থেকে ২০০০ অক্ষরের মধ্যে হতে হবে।';
  end if;
  v_client := nullif(left(trim(coalesce(p->>'client_id','')), 80), '');
  v_reply := nullif(p->>'reply_to_id','')::uuid;
  if v_reply is not null and not exists (
       select 1 from public.jamaat_group_messages
        where id = v_reply and class_id = p_class_id) then
    raise exception 'যে বার্তার উত্তর দিচ্ছেন তা পাওয়া যায়নি।';
  end if;
  -- একই client_id আবার এলে আগেরটাই ফেরত (দুইবার যাবে না)
  if v_client is not null then
    select * into m from public.jamaat_group_messages
     where madrasa_id = v_madrasa and class_id = p_class_id
       and client_id = v_client
       and coalesce(sender_admin_user_id::text,
                    sender_guardian_mobile)
           = coalesce(v->>'admin_user_id', v->>'guardian_mobile');
    if m.id is not null then
      return public.jamaat_group_message_json(m, v->>'reader_key');
    end if;
  end if;
  -- spam ঠেকানো: ঘণ্টায় ৩০টার বেশি নয়
  select count(*) into v_recent
    from public.jamaat_group_messages
   where madrasa_id = v_madrasa
     and created_at > now() - interval '1 hour'
     and coalesce(sender_admin_user_id::text,
                  sender_guardian_mobile)
         = coalesce(v->>'admin_user_id', v->>'guardian_mobile');
  if v_recent >= 30 then
    raise exception 'এক ঘণ্টায় অনেক বার্তা পাঠানো হয়েছে। একটু পরে আবার চেষ্টা করুন।';
  end if;
  insert into public.jamaat_group_messages
    (madrasa_id, class_id, sender_kind, sender_admin_user_id,
     sender_guardian_mobile, sender_name, body, reply_to_id,
     client_id)
  values (v_madrasa, p_class_id, v_kind,
          nullif(v->>'admin_user_id','')::uuid,
          case when v_kind = 'guardian'
               then v->>'guardian_mobile' end,
          v->>'name', v_body, v_reply, v_client)
  returning * into m;
  -- নিজের পাঠানো নিজের কাছে unread নয়
  insert into public.jamaat_group_reads
    (madrasa_id, class_id, reader_key, last_read_at)
  values (v_madrasa, p_class_id, v->>'reader_key', m.created_at)
  on conflict (madrasa_id, class_id, reader_key)
  do update set last_read_at = greatest(
    public.jamaat_group_reads.last_read_at, excluded.last_read_at);
  return public.jamaat_group_message_json(m, v->>'reader_key');
end $$;
grant execute on function public.app_jamaat_send(uuid, uuid, jsonb)
  to anon, authenticated;

-- ---------- বার্তা মোছা (নিজের / মুহতামিম / দায়িত্বপ্রাপ্ত) ----------
create or replace function public.app_jamaat_delete(
  p_token uuid, p_message_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v jsonb; m public.jamaat_group_messages; v_mine boolean;
begin
  select * into m from public.jamaat_group_messages
   where id = p_message_id;
  if m.id is null then raise exception 'বার্তা পাওয়া যায়নি।'; end if;
  v := public.jamaat_group_require(p_token, m.class_id);
  v_mine := (v->>'reader_key') = case
    when m.sender_kind = 'guardian'
      then 'guardian:' || m.sender_guardian_mobile
    else 'admin:' || m.sender_admin_user_id::text end;
  if not v_mine and v->>'kind' <> 'muhtamim'
     and not exists (select 1 from public.user_module_permissions
                      where admin_user_id
                              = nullif(v->>'admin_user_id','')::uuid
                        and module_key = 'jamaat_group') then
    raise exception 'এই বার্তা মোছার অনুমতি আপনার নেই।';
  end if;
  update public.jamaat_group_messages
     set deleted_at = coalesce(deleted_at, now()),
         deleted_by = nullif(v->>'admin_user_id','')::uuid
   where id = m.id
  returning * into m;
  return public.jamaat_group_message_json(m, v->>'reader_key');
end $$;
grant execute on function public.app_jamaat_delete(uuid, uuid)
  to anon, authenticated;

-- ---------- পড়া হয়েছে চিহ্ন ----------
create or replace function public.app_jamaat_mark_read(
  p_token uuid, p_class_id uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v jsonb;
begin
  v := public.jamaat_group_require(p_token, p_class_id);
  insert into public.jamaat_group_reads
    (madrasa_id, class_id, reader_key, last_read_at)
  values ((v->>'madrasa_id')::uuid, p_class_id,
          v->>'reader_key', now())
  on conflict (madrasa_id, class_id, reader_key)
  do update set last_read_at = now();
  return jsonb_build_object('ok', true, 'class_id', p_class_id);
end $$;
grant execute on function public.app_jamaat_mark_read(uuid, uuid)
  to anon, authenticated;

-- ---------- মুহতামিম: গ্রুপ সেটিং ----------
create or replace function public.admin_jamaat_group_save(
  p_token uuid, p_class_id uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a public.admin_users;
begin
  a := public.require_admin(p_token, array['muhtamim']);
  if not exists (select 1 from public.classes
                  where id = p_class_id
                    and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  insert into public.jamaat_group_settings
    (madrasa_id, class_id, is_enabled, guardians_can_post,
     updated_by, updated_at)
  values (a.madrasa_id, p_class_id,
          coalesce((p->>'is_enabled')::boolean, true),
          coalesce((p->>'guardians_can_post')::boolean, true),
          a.id, now())
  on conflict (madrasa_id, class_id) do update
    set is_enabled = excluded.is_enabled,
        guardians_can_post = excluded.guardians_can_post,
        updated_by = excluded.updated_by,
        updated_at = now();
  return jsonb_build_object('ok', true, 'class_id', p_class_id,
    'is_enabled', coalesce((p->>'is_enabled')::boolean, true),
    'guardians_can_post',
      coalesce((p->>'guardians_can_post')::boolean, true));
end $$;
grant execute on function
  public.admin_jamaat_group_save(uuid, uuid, jsonb)
  to anon, authenticated;

-- ============================================================
-- Push (step50): audience 'jamaat_group' — প্রেরক বাদে
-- ওই জামাতের অভিভাবক + দায়িত্বপ্রাপ্ত শিক্ষক + মুহতামিম।
-- push_resolve_devices আবার লেখা হচ্ছে step50-এর সব kind
-- রেখে, শুধু নতুন kind যোগ করে।
-- ============================================================
create or replace function public.push_resolve_devices(
  p_madrasa_id uuid, p_audience jsonb)
returns setof public.app_devices
language plpgsql stable security definer
set search_path = public as $$
declare v_kind text := coalesce(p_audience->>'kind','');
begin
  if v_kind = 'guardian_student' then
    return query
      select d.* from public.app_devices d
       join public.students st
         on st.id = nullif(p_audience->>'student_id','')::uuid
        and st.madrasa_id = p_madrasa_id and st.is_active
       where d.is_active and d.role = 'guardian'
         and d.madrasa_id = p_madrasa_id
         and d.guardian_mobile =
             right(public.normalize_mobile(st.guardian_mobile), 11);
  elsif v_kind = 'guardian_class' then
    return query
      select distinct d.* from public.app_devices d
       join public.students st
         on st.madrasa_id = p_madrasa_id and st.is_active
        and st.class_id = nullif(p_audience->>'class_id','')::uuid
        and right(public.normalize_mobile(st.guardian_mobile), 11)
            = d.guardian_mobile
       where d.is_active and d.role = 'guardian'
         and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'jamaat_group' then
    return query
      select distinct d.* from public.app_devices d
       where d.is_active and d.madrasa_id = p_madrasa_id
         and (nullif(p_audience->>'exclude_admin_user_id','')
                is null
              or d.admin_user_id is distinct from
                 nullif(p_audience->>'exclude_admin_user_id',
                        '')::uuid)
         and (nullif(p_audience->>'exclude_guardian_mobile','')
                is null
              or d.role <> 'guardian'
              or d.guardian_mobile is distinct from
                 nullif(p_audience->>'exclude_guardian_mobile',''))
         and (
           (d.role = 'guardian' and exists (
              select 1 from public.students st
               where st.madrasa_id = p_madrasa_id and st.is_active
                 and st.class_id
                     = nullif(p_audience->>'class_id','')::uuid
                 and right(public.normalize_mobile(
                             st.guardian_mobile), 11)
                     = d.guardian_mobile))
           or (d.role = 'teacher' and exists (
              select 1 from public.teacher_classes tc
               where tc.admin_user_id = d.admin_user_id
                 and tc.class_id
                     = nullif(p_audience->>'class_id','')::uuid
                 and tc.madrasa_id = p_madrasa_id))
           or d.role = 'muhtamim'
           or exists (select 1
                        from public.user_module_permissions ump
                       where ump.admin_user_id = d.admin_user_id
                         and ump.module_key = 'jamaat_group'));
  elsif v_kind = 'guardians_all' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'guardian'
        and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'teachers_all' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'teacher'
        and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'teacher' then
    return query
      select d.* from public.app_devices d
       join public.teachers t
         on t.id = nullif(p_audience->>'teacher_id','')::uuid
        and t.madrasa_id = p_madrasa_id
        and t.admin_user_id = d.admin_user_id
       where d.is_active and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'admins' then
    return query
      select d.* from public.app_devices d
       join public.admin_users a on a.id = d.admin_user_id
        and a.is_active
       where d.is_active and d.madrasa_id = p_madrasa_id
         and (a.role = any (select jsonb_array_elements_text(
                coalesce(p_audience->'roles','[]'::jsonb)))
              or (nullif(p_audience->>'duty','') is not null
                  and public.has_duty(a, p_audience->>'duty')));
  elsif v_kind = 'admin_user' then
    return query select d.* from public.app_devices d
      where d.is_active
        and d.admin_user_id =
            nullif(p_audience->>'admin_user_id','')::uuid;
  elsif v_kind = 'institution_all' then
    return query select d.* from public.app_devices d
      where d.is_active and d.madrasa_id = p_madrasa_id;
  elsif v_kind = 'super_admins' then
    return query select d.* from public.app_devices d
      where d.is_active and d.role = 'super_admin';
  end if;
  return;
end $$;
revoke execute on function public.push_resolve_devices(uuid, jsonb)
  from public, anon, authenticated;

-- নতুন বার্তা -> push outbox (ব্যর্থ হলেও বার্তা আটকাবে না)
create or replace function public.push_on_jamaat_group()
returns trigger language plpgsql security definer
set search_path = public as $$
declare v_class text;
begin
  begin
    if to_regclass('public.push_outbox') is null then
      return new;
    end if;
    select name || case when coalesce(section,'') = ''
                        then '' else ' ' || section end
      into v_class
      from public.classes where id = new.class_id;
    perform public.push_enqueue(
      new.madrasa_id, 'jamaat_group',
      'jamaat_group:' || new.id::text,
      coalesce(v_class, 'জামাত') || ' গ্রুপ',
      left(new.sender_name || ': ' || new.body, 300),
      jsonb_build_object('type', 'jamaat_group',
                         'class_id', new.class_id,
                         'message_id', new.id),
      jsonb_build_object(
        'kind', 'jamaat_group', 'class_id', new.class_id,
        'exclude_admin_user_id', new.sender_admin_user_id,
        'exclude_guardian_mobile', new.sender_guardian_mobile));
  exception when others then null;
  end;
  return new;
end $$;
revoke execute on function public.push_on_jamaat_group()
  from public, anon, authenticated;
drop trigger if exists jamaat_group_messages_push
  on public.jamaat_group_messages;
create trigger jamaat_group_messages_push
  after insert on public.jamaat_group_messages
  for each row execute function public.push_on_jamaat_group();

-- ---------- যাচাই: সব true হতে হবে ----------
select 'step51' as step,
  to_regclass('public.jamaat_group_messages') is not null
    as messages_tbl,
  to_regclass('public.jamaat_group_settings') is not null
    as settings_tbl,
  to_regclass('public.jamaat_group_reads') is not null
    as reads_tbl,
  (select relrowsecurity from pg_class
    where oid = 'public.jamaat_group_messages'::regclass)
    as messages_rls,
  not has_table_privilege('anon',
    'public.jamaat_group_messages', 'select')
    as messages_anon_blocked,
  not has_table_privilege('authenticated',
    'public.jamaat_group_messages', 'insert')
    as messages_auth_blocked,
  to_regprocedure('public.app_jamaat_groups(uuid)') is not null
    as groups_fn,
  to_regprocedure('public.app_jamaat_messages(uuid,uuid,uuid,int)')
    is not null as messages_fn,
  to_regprocedure('public.app_jamaat_send(uuid,uuid,jsonb)')
    is not null as send_fn,
  to_regprocedure('public.app_jamaat_delete(uuid,uuid)')
    is not null as delete_fn,
  to_regprocedure('public.app_jamaat_mark_read(uuid,uuid)')
    is not null as mark_read_fn,
  to_regprocedure('public.admin_jamaat_group_save(uuid,uuid,jsonb)')
    is not null as settings_fn,
  not has_function_privilege('anon',
    'public.jamaat_group_require(uuid,uuid)', 'execute')
    as require_anon_blocked,
  (select count(*) from pg_trigger
    where tgname = 'jamaat_group_messages_push'
      and not tgisinternal) = 1 as push_trigger_ok,
  exists (select 1 from jsonb_array_elements(
            public.duty_catalog()) d
           where d->>'key' = 'jamaat_group') as duty_ok;
