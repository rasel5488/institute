-- step67: ফাঁক বন্ধ — marks বিষয়-সীমা, sms_report device যাচাই,
-- group partial-save, restore-এ group রক্ষা, gallery/teacher limit,
-- site_core হালকা (logo hash), super_counts (tab-load), site_logo।
-- আবার চালালেও ক্ষতি নেই (idempotent)।

-- ১) Marks: শিক্ষক শুধু routine-এ নিজের বিষয়ে নম্বর দিতে পারবেন।
--    আগে routine-এ কেউ বসানো না থাকলে যেকোনো শিক্ষক পারতেন।
--    মুহতামিম (teacher নয় এমন সবাই) আগের মতো সব বিষয়ে পারবেন।
create or replace function teacher_can_enter_subject(
  a admin_users, p_class_id uuid, p_subject text)
returns boolean language sql stable security definer
set search_path = public as $$
  select a.role <> 'teacher'
      or exists (
           select 1 from routine_entries r
           join teachers t on t.id = r.teacher_id
            where r.madrasa_id = a.madrasa_id
              and r.class_id = p_class_id
              and subject_key(r.subject) = subject_key(p_subject)
              and t.admin_user_id = a.id)
$$;
revoke execute on function teacher_can_enter_subject(admin_users, uuid, text)
  from public, anon, authenticated;

create or replace function require_teacher_subject(
  a admin_users, p_class_id uuid, p_subject text)
returns void language plpgsql stable security definer
set search_path = public as $$
begin
  if not teacher_can_enter_subject(a, p_class_id, p_subject) then
    raise exception 'এই বিষয়ের (%) নম্বর দেওয়ার দায়িত্ব রুটিনে আপনাকে দেওয়া হয়নি। মুহতামিম রুটিনে বিষয়টি আপনার নামে বসালে তবেই পারবেন।',
      p_subject;
  end if;
end $$;
revoke execute on function require_teacher_subject(admin_users, uuid, text)
  from public, anon, authenticated;

-- ২) Group partial-save: যে key আসেনি, আগের মানই থাকবে
--    (আগে default true হয়ে বন্ধ গ্রুপ চালু হয়ে যেত)।
create or replace function public.admin_jamaat_group_save(
  p_token uuid, p_class_id uuid, p jsonb)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  a public.admin_users;
  v_enabled boolean;
  v_post boolean;
begin
  a := public.require_admin(p_token, array['muhtamim']);
  if not exists (select 1 from public.classes
                  where id = p_class_id
                    and madrasa_id = a.madrasa_id) then
    raise exception 'জামাত পাওয়া যায়নি।';
  end if;
  select is_enabled, guardians_can_post into v_enabled, v_post
    from public.jamaat_group_settings
   where madrasa_id = a.madrasa_id and class_id = p_class_id;
  v_enabled := coalesce((p->>'is_enabled')::boolean, v_enabled, true);
  v_post := coalesce((p->>'guardians_can_post')::boolean, v_post, true);
  insert into public.jamaat_group_settings
    (madrasa_id, class_id, is_enabled, guardians_can_post,
     updated_by, updated_at)
  values (a.madrasa_id, p_class_id, v_enabled, v_post, a.id, now())
  on conflict (madrasa_id, class_id) do update
    set is_enabled = excluded.is_enabled,
        guardians_can_post = excluded.guardians_can_post,
        updated_by = excluded.updated_by,
        updated_at = now();
  return jsonb_build_object('ok', true, 'class_id', p_class_id,
    'is_enabled', v_enabled, 'guardians_can_post', v_post);
end $$;
grant execute on function
  public.admin_jamaat_group_save(uuid, uuid, jsonb)
  to anon, authenticated;

-- ৩) Super admin tab-load: হালকা সংখ্যা এক RPC-তে,
--    ভারী তালিকা tab খুললেই আসবে।
create or replace function public.super_counts(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users;
begin
  a := require_admin(p_token, array['super_admin']);
  return jsonb_build_object(
    'registrations_pending', (select count(*) from institution_registrations
                               where status = 'pending'),
    'payment_pending', (select count(*) from pathangon_payment_orders
                         where status in ('submitted','amount_mismatch',
                                          'sender_mismatch')),
    'payment_today_count', (select count(*) from pathangon_payment_orders
                             where (created_at at time zone 'Asia/Dhaka')::date
                                   = (now() at time zone 'Asia/Dhaka')::date),
    'payment_today_sum', (select coalesce(sum(amount),0)
                           from pathangon_payment_orders
                          where status <> 'rejected'
                            and (created_at at time zone 'Asia/Dhaka')::date
                                = (now() at time zone 'Asia/Dhaka')::date),
    'leads_new', (select count(*) from pathangon_leads where seen_at is null),
    'leads_total', (select count(*) from pathangon_leads),
    'sms_queued', (select count(*) from pathangon_sms_outbox
                    where status = 'queued'),
    'sms_sending', (select count(*) from pathangon_sms_outbox
                     where status = 'sending'),
    'sms_sent_today', (select count(*) from pathangon_sms_outbox
                        where status = 'sent'
                          and (sent_at at time zone 'Asia/Dhaka')::date
                              = (now() at time zone 'Asia/Dhaka')::date),
    'sms_failed_today', (select count(*) from pathangon_sms_outbox
                          where status = 'failed'
                            and (created_at at time zone 'Asia/Dhaka')::date
                                = (now() at time zone 'Asia/Dhaka')::date));
end $$;
revoke execute on function public.super_counts(uuid) from public;
grant execute on function public.super_counts(uuid) to anon, authenticated;

-- ৪) Logo আলাদা: hash বদলালেই panel এটা ডাকবে।
create or replace function public.site_logo(p_slug text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object('found', true,
    'logo_data', coalesce(s.logo_data, ''),
    'logo_hash', case when coalesce(s.logo_data,'') = '' then ''
                      else md5(s.logo_data) end);
end $$;
revoke execute on function public.site_logo(text) from public;
grant execute on function public.site_logo(text) to anon, authenticated;

-- ৫) sms_report device যাচাই (claim করা device ছাড়া report নয়)
create or replace function sms_report(
  p_secret text, p_id uuid, p_ok boolean, p_error text default null)
returns jsonb language plpgsql security definer
set search_path = public, extensions as $$
declare
  d pathangon_payment_devices;
  o pathangon_sms_outbox;
begin
  d := sms_device_by_secret(p_secret);
  select * into o from pathangon_sms_outbox where id = p_id;
  if o.id is null then
    raise exception 'SMS পাওয়া যায়নি।';
  end if;
  -- step67: শুধু যে device claim করেছে, সেই report করতে পারবে
  if o.status = 'sending' and o.device_id is distinct from d.id then
    raise exception 'এই SMS অন্য ডিভাইসের কাছে আছে।';
  end if;
  if o.status = 'queued' then
    raise exception 'এই SMS এখনো কোনো ডিভাইস নেয়নি।';
  end if;
  if o.status in ('sent', 'failed') then
    -- আগেই ফল জানানো হয়েছে; আবার জানালে আগেরটাই থাকবে
    return jsonb_build_object('id', o.id, 'status', o.status);
  end if;
  if coalesce(p_ok, false) then
    update pathangon_sms_outbox
       set status = 'sent', sent_at = now(), error = null,
           device_id = d.id,
           -- step47: পাঠানো শেষ, plaintext কোড আর থাকবে না
           body = case when purpose = 'password_reset'
                       then '[মুছে ফেলা হয়েছে]' else body end
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'sent');
  else
    update pathangon_sms_outbox
       set status = 'failed',
           error = left(coalesce(nullif(trim(coalesce(p_error, '')), ''),
                                 'পাঠানো যায়নি'), 500),
           device_id = d.id,
           body = case when purpose = 'password_reset'
                       then '[মুছে ফেলা হয়েছে]' else body end
     where id = p_id;
    return jsonb_build_object('id', p_id, 'status', 'failed');
  end if;
end $$;

-- ৬) Backup/restore group রক্ষা (version 3)
create or replace function admin_backup_data(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'reports');
  select * into m from madrasas where id = a.madrasa_id;
  return jsonb_build_object(
    'format', 'madrasa-backup',
    'version', 3,  -- step67: group tables
    'exported_at', now(),
    'madrasa', jsonb_build_object('slug', m.slug, 'name', m.name),
    'note', 'এই ব্যাকআপে PIN hash, QR কোড, session, মডিউল ও বিকাশের স্ক্রিনশট নেই। restore-এ মডিউল বদলায় না; অভিভাবকদের পিন আবার বসাতে হবে, QR কার্ড নতুন করে ছাপতে হবে।',
    'tables', jsonb_build_object(
      'institution_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from institution_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      -- step46: মডিউল ব্যাকআপে নয় — কেনা মডিউল restore দিয়ে
      -- চালু/বন্ধ করা যাবে না, ওটা সুপার অ্যাডমিনের হাতে।
      'sms_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from sms_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'classes', coalesce((select jsonb_agg(to_jsonb(x))
        from classes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'categories', coalesce((select jsonb_agg(to_jsonb(x))
        from categories x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'students', coalesce((select jsonb_agg(to_jsonb(x) - 'guardian_pin_hash' - 'qr_token')
        from students x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'admission_applications', coalesce((select jsonb_agg(to_jsonb(x))
        from admission_applications x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'attendance', coalesce((select jsonb_agg(to_jsonb(x))
        from attendance x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'class_fees', coalesce((select jsonb_agg(to_jsonb(x))
        from class_fees x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'fee_payments', coalesce((select jsonb_agg(to_jsonb(x))
        from fee_payments x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'donors', coalesce((select jsonb_agg(to_jsonb(x))
        from donors x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'donations', coalesce((select jsonb_agg(to_jsonb(x))
        from donations x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'ledger_entries', coalesce((select jsonb_agg(to_jsonb(x))
        from ledger_entries x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'files', coalesce((select jsonb_agg(to_jsonb(x))
        from files x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'notices', coalesce((select jsonb_agg(to_jsonb(x))
        from notices x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'gallery_photos', coalesce((select jsonb_agg(to_jsonb(x))
        from gallery_photos x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'teachers', coalesce((select jsonb_agg(to_jsonb(x))
        from teachers x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'salary_payments', coalesce((select jsonb_agg(to_jsonb(x))
        from salary_payments x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'exams', coalesce((select jsonb_agg(to_jsonb(x))
        from exams x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'exam_subjects', coalesce((select jsonb_agg(to_jsonb(x))
        from exam_subjects x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'marks', coalesce((select jsonb_agg(to_jsonb(x))
        from marks x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'routine_entries', coalesce((select jsonb_agg(to_jsonb(x))
        from routine_entries x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'leave_applications', coalesce((select jsonb_agg(to_jsonb(x))
        from leave_applications x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'library_books', coalesce((select jsonb_agg(to_jsonb(x))
        from library_books x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'book_loans', coalesce((select jsonb_agg(to_jsonb(x))
        from book_loans x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'bkash_submissions', coalesce((select jsonb_agg(to_jsonb(x) - 'screenshot_data')
        from bkash_submissions x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'sms_log', coalesce((select jsonb_agg(to_jsonb(x))
        from sms_log x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      -- step46: আগে এগুলো ব্যাকআপে ছিল না, restore-এ cascade-এ
      -- নীরবে মুছে যেত। এখন ব্যাকআপে আসে।
      'diary_entries', coalesce((select jsonb_agg(to_jsonb(x))
        from diary_entries x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'diary_comments', coalesce((select jsonb_agg(to_jsonb(x))
        from diary_comments x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'complaints', coalesce((select jsonb_agg(to_jsonb(x))
        from complaints x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'event_fees', coalesce((select jsonb_agg(to_jsonb(x))
        from event_fees x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'event_fee_claims', coalesce((select jsonb_agg(to_jsonb(x))
        from event_fee_claims x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'assistant_notes', coalesce((select jsonb_agg(to_jsonb(x))
        from assistant_notes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'teacher_classes', coalesce((select jsonb_agg(to_jsonb(x))
        from teacher_classes x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      -- step67: জামাত গ্রুপ (আগে ছিল না, restore-এ cascade-এ মুছত)
      'jamaat_group_settings', coalesce((select jsonb_agg(to_jsonb(x))
        from jamaat_group_settings x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'jamaat_group_messages', coalesce((select jsonb_agg(to_jsonb(x)
          order by x.created_at)
        from jamaat_group_messages x where x.madrasa_id = a.madrasa_id), '[]'::jsonb),
      'jamaat_group_reads', coalesce((select jsonb_agg(to_jsonb(x))
        from jamaat_group_reads x where x.madrasa_id = a.madrasa_id), '[]'::jsonb)
    ));
end $$;

create or replace function admin_restore_data(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  a admin_users; t text; row jsonb; fk text;
  v_old uuid; v_new uuid; v_counts jsonb := '{}'::jsonb; v_n int;
  v_rows jsonb; v_orig jsonb; v_template text; v_skip boolean;
  v_new_rows jsonb; v_old_text text;
  -- বাবা-টেবিল আগে (যাদের দিকে অন্য টেবিল তাকিয়ে থাকে)
  -- step46: event/diary/complaints/assistant_notes-ও restore হয়;
  -- teachers notices-এর আগে (audience_teacher_id মেলাতে)।
  v_tables text[] := array['classes','categories','students',
    'admission_applications','class_fees','event_fees','event_fee_claims',
    'fee_payments','donors','donations','ledger_entries','files','teachers',
    'notices','gallery_photos','salary_payments','exams','exam_subjects',
    'marks','routine_entries','leave_applications','library_books',
    'book_loans','bkash_submissions','attendance','sms_log',
    'diary_entries','diary_comments','complaints','assistant_notes',
    'jamaat_group_settings','jamaat_group_messages','jamaat_group_reads'];
  -- পুরনো (version 1) ব্যাকআপে এই টেবিলগুলো নেই; তখন বর্তমান
  -- ডাটাই নতুন আইডিতে মিলিয়ে থেকে যাবে, নীরবে মুছবে না।
  v_preserve text[] := array['diary_entries','diary_comments',
    'complaints','event_fees','event_fee_claims','assistant_notes',
    'teacher_classes','jamaat_group_settings','jamaat_group_messages',
    'jamaat_group_reads'];
  -- মোছার সময় উল্টো ক্রম (সন্তান-টেবিল আগে)
  v_delete text[] := array['jamaat_group_reads','jamaat_group_messages',
    'jamaat_group_settings','diary_comments','complaints','diary_entries',
    'assistant_notes','event_fee_claims','event_fees','teacher_classes',
    'sms_log','attendance','bkash_submissions',
    'book_loans','library_books','leave_applications','routine_entries',
    'marks','exam_subjects','exams','salary_payments','teachers',
    'gallery_photos','notices','files','ledger_entries','donations','donors',
    'fee_payments','class_fees','admission_applications','students',
    'categories','classes'];
  v_fks text[] := array['class_id','category_id','student_id','donor_id',
    'exam_id','exam_subject_id','teacher_id','book_id','created_student_id',
    'diary_entry_id','event_fee_id','event_claim_id',
    'audience_teacher_id','audience_class_id','audience_student_id',
    'reply_to_id'];
  v_admin_refs text[] := array['decided_by','received_by','marked_by',
    'created_by','recorded_by','replied_by','entered_by',
    'updated_by','deleted_by'];
begin
  a := require_admin(p_token, array['muhtamim']);
  perform require_module(a.madrasa_id, 'reports');
  if coalesce(p->>'format','') <> 'madrasa-backup'
     or coalesce((p->>'version')::int, 0) not in (1, 2, 3)
     or jsonb_typeof(p->'tables') is distinct from 'object' then
    raise exception 'এই ফাইলটা এই সিস্টেমের ব্যাকআপ নয়।';
  end if;

  create temp table if not exists restore_id_map (
    old_id uuid primary key, new_id uuid not null) on commit drop;
  delete from restore_id_map;

  -- step46: পুরনো ব্যাকআপে না থাকা টেবিলের বর্তমান ডাটা তুলে রাখা
  create temp table if not exists restore_snapshot (
    tbl text primary key, rows jsonb not null) on commit drop;
  delete from restore_snapshot;
  foreach t in array v_preserve loop
    execute format(
      'insert into restore_snapshot select %L, coalesce('
      || '(select jsonb_agg(to_jsonb(x)) from %I x'
      || '  where x.madrasa_id = $1), ''[]''::jsonb)', t, t)
      using a.madrasa_id;
  end loop;
  -- সংরক্ষিত সারির student/class আইডি বর্তমান আইডি; ব্যাকআপের
  -- ছাত্র (student_code) ও জামাত (নাম+শাখা) মিলিয়ে ব্যাকআপের
  -- পুরনো আইডিতে বদলে দেওয়া হয়, যাতে নতুন আইডিতে মেলে।
  foreach t in array v_preserve loop
    select rows into v_rows from restore_snapshot where tbl = t;
    v_new_rows := '[]'::jsonb;
    for row in select value from jsonb_array_elements(v_rows) loop
      if nullif(row->>'student_id','') is not null then
        select x->>'id' into v_old_text
          from jsonb_array_elements(
                 coalesce(p->'tables'->'students','[]'::jsonb)) x
         where x->>'student_code' = (select student_code from students
                  where id = (row->>'student_id')::uuid
                    and madrasa_id = a.madrasa_id)
         limit 1;
        if v_old_text is not null then
          row := jsonb_set(row, array['student_id'], to_jsonb(v_old_text));
        end if;
      end if;
      if nullif(row->>'class_id','') is not null then
        select x->>'id' into v_old_text
          from jsonb_array_elements(
                 coalesce(p->'tables'->'classes','[]'::jsonb)) x
         where x->>'name' = (select name from classes
                  where id = (row->>'class_id')::uuid
                    and madrasa_id = a.madrasa_id)
           and coalesce(x->>'section','') = coalesce(
                 (select section from classes
                   where id = (row->>'class_id')::uuid
                     and madrasa_id = a.madrasa_id), '')
         limit 1;
        if v_old_text is not null then
          row := jsonb_set(row, array['class_id'], to_jsonb(v_old_text));
        end if;
      end if;
      v_new_rows := v_new_rows || row;
    end loop;
    update restore_snapshot set rows = v_new_rows where tbl = t;
  end loop;
  select site_template into v_template from institution_settings
   where madrasa_id = a.madrasa_id;

  -- নিজের মাদ্রাসার বর্তমান ডাটা মোছা (অন্য মাদ্রাসারটা ছোঁয়া হয় না)
  foreach t in array v_delete loop
    execute format('delete from %I where madrasa_id = $1', t)
      using a.madrasa_id;
  end loop;

  -- সেটিংস (থাকলে বদলে বসে)
  if jsonb_array_length(coalesce(p->'tables'->'institution_settings','[]'::jsonb)) > 0 then
    -- step46: টেমপ্লেট সুপার অ্যাডমিনের বাছাই, restore-এ বদলাবে না
    row := (p->'tables'->'institution_settings'->0)
           || jsonb_build_object('madrasa_id', a.madrasa_id)
           || case when v_template is not null
                   then jsonb_build_object('site_template', v_template)
                   else '{}'::jsonb end;
    delete from institution_settings where madrasa_id = a.madrasa_id;
    insert into institution_settings
      select * from jsonb_populate_record(null::institution_settings, row);
    update madrasas set name = coalesce(nullif(row->>'name',''), name)
     where id = a.madrasa_id;
  end if;
  if jsonb_array_length(coalesce(p->'tables'->'sms_settings','[]'::jsonb)) > 0 then
    row := (p->'tables'->'sms_settings'->0)
           || jsonb_build_object('madrasa_id', a.madrasa_id,
                                 'is_connected', false,
                                 'gateway_url', '', 'device_id', '');
    delete from sms_settings where madrasa_id = a.madrasa_id;
    insert into sms_settings
      select * from jsonb_populate_record(null::sms_settings, row);
  end if;
  -- step46: মডিউল restore-এ ছোঁয়া হয় না। বানানো ব্যাকআপে
  -- is_enabled বসিয়ে কেনা মডিউল চালু করা যাবে না; বর্তমান
  -- মডিউল অবস্থাই থাকবে (সুপার অ্যাডমিন বদলাবেন)।

  -- বাকি টেবিল: প্রতিটা সারির আইডি নতুন, সম্পর্কগুলো নতুন আইডিতে
  foreach t in array v_tables loop
    v_n := 0;
    v_rows := case
      when p->'tables' ? t then coalesce(p->'tables'->t, '[]'::jsonb)
      when t = any(v_preserve) then coalesce(
        (select rows from restore_snapshot where restore_snapshot.tbl = t),
        '[]'::jsonb)
      else '[]'::jsonb end;
    for row in select value from jsonb_array_elements(v_rows) loop
      v_orig := row;
      v_old := nullif(row->>'id','')::uuid;
      v_new := gen_random_uuid();
      if v_old is not null then
        insert into restore_id_map values (v_old, v_new)
        on conflict (old_id) do nothing;
        select new_id into v_new from restore_id_map where old_id = v_old;
      end if;
      row := row || jsonb_build_object('id', v_new,
                                       'madrasa_id', a.madrasa_id);
      foreach fk in array v_fks loop
        if row ? fk and nullif(row->>fk,'') is not null then
          row := jsonb_set(row, array[fk], coalesce(
            (select to_jsonb(new_id) from restore_id_map
              where old_id = (row->>fk)::uuid), 'null'::jsonb));
        end if;
      end loop;
      foreach fk in array v_admin_refs loop
        if row ? fk then
          row := jsonb_set(row, array[fk], 'null'::jsonb);
        end if;
      end loop;
      row := row - 'guardian_pin_hash' - 'pin_hash' - 'screenshot_data'
             - 'qr_token';
      if t = 'students' then
        -- step46: QR কোড ব্যাকআপ থেকে নয়, নতুন করে বসে
        row := row || jsonb_build_object('qr_token', gen_random_uuid());
      end if;
      if t = 'jamaat_group_messages'
         and coalesce(row->>'sender_kind','') <> 'guardian'
         and (nullif(row->>'sender_admin_user_id','') is null
              or not exists (select 1 from admin_users au
                              where au.id = (row->>'sender_admin_user_id')::uuid
                                and au.madrasa_id = a.madrasa_id)) then
        row := jsonb_set(row, array['sender_admin_user_id'], to_jsonb(a.id));
      end if;
      if t = 'teachers' and nullif(row->>'admin_user_id','') is not null
         and not exists (select 1 from admin_users au
                          where au.id = (row->>'admin_user_id')::uuid
                            and au.madrasa_id = a.madrasa_id
                            and au.role = 'teacher') then
        -- বানানো ব্যাকআপে অন্যের/সুপারের অ্যাকাউন্টে শিক্ষক বাঁধা যাবে না
        row := jsonb_set(row, array['admin_user_id'], 'null'::jsonb);
      end if;
      -- সম্পর্ক মেলেনি এমন সারি বসালে অর্থ বদলে যাবে (ব্যক্তিগত
      -- ডায়েরি সবার হয়ে যাওয়া ইত্যাদি) — সেগুলো বাদ যাবে।
      v_skip := false;
      if t in ('diary_entries','diary_comments','complaints',
               'event_fee_claims','notices','jamaat_group_settings',
               'jamaat_group_messages','jamaat_group_reads') then
        foreach fk in array v_fks loop
          if nullif(v_orig->>fk,'') is not null
             and nullif(row->>fk,'') is null then
            v_skip := true;
          end if;
        end loop;
      end if;
      if v_skip then continue; end if;
      execute format(
        'insert into %I select * from jsonb_populate_record(null::%I, $1)',
        t, t) using row;
      v_n := v_n + 1;
    end loop;
    v_counts := v_counts || jsonb_build_object(t, v_n);
  end loop;

  -- শিক্ষকের জামাত-দায়িত্ব: শুধু নিজের প্রতিষ্ঠানের শিক্ষক ও
  -- নতুন আইডিতে মেলা জামাতই বসবে।
  v_rows := case
    when p->'tables' ? 'teacher_classes'
      then coalesce(p->'tables'->'teacher_classes', '[]'::jsonb)
    else coalesce((select rows from restore_snapshot
                    where restore_snapshot.tbl = 'teacher_classes'),
                  '[]'::jsonb) end;
  insert into teacher_classes (admin_user_id, class_id, madrasa_id)
  select (x->>'admin_user_id')::uuid, mp.new_id, a.madrasa_id
    from jsonb_array_elements(v_rows) x
    join restore_id_map mp on mp.old_id = (x->>'class_id')::uuid
    join admin_users au on au.id = (x->>'admin_user_id')::uuid
                       and au.madrasa_id = a.madrasa_id
                       and au.role = 'teacher'
  on conflict do nothing;
  get diagnostics v_n = row_count;
  v_counts := v_counts || jsonb_build_object('teacher_classes', v_n);

  -- রসিদ নম্বরের ক্রম যেন পেছনে না যায়
  perform setval('fee_receipt_seq', greatest(
    (select last_value from fee_receipt_seq),
    coalesce((select max(substring(receipt_no from 3)::bigint)
                from fee_payments where receipt_no ~ '^R-[0-9]+$'), 0)));
  perform setval('donation_receipt_seq', greatest(
    (select last_value from donation_receipt_seq),
    coalesce((select max(substring(receipt_no from 3)::bigint)
                from donations where receipt_no ~ '^D-[0-9]+$'), 0)));

  return jsonb_build_object('restored', true, 'counts', v_counts);
end $$;

-- ৭) Gallery/teacher limit + site_core হালকা
create or replace function public_site(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type,
                              'website_enabled',
                                coalesce(m.website_enabled, true),
                              'activation_status',
                                coalesce(m.activation_status, 'live'));
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  if not coalesce(m.website_enabled, true) then
    return jsonb_build_object(
      'found', true, 'active', false,
      'website_enabled', false, 'website_closed', true,
      'message_bn', 'এই প্রতিষ্ঠানের ওয়েবসাইট এখন বন্ধ আছে।',
      'name', m.name,
      'slug', m.slug, 'institution_type', m.institution_type,
      'activation_status', coalesce(m.activation_status, 'live'),
      'settings', jsonb_build_object(
        'name', coalesce(s.name, m.name),
        'site_template', coalesce(s.site_template,
          case when m.institution_type = 'school'
               then 'school-1' else 'madrasa-1' end)),
      'modules', '{}'::jsonb,
      'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
      'notices', '[]'::jsonb, 'files', '[]'::jsonb,
      'gallery', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'found', true, 'active', true,
    'website_enabled', true, 'website_closed', false,
    'activation_status', coalesce(m.activation_status, 'live'),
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
        from (select * from teachers where madrasa_id = m.id and is_active
               order by sort_order, created_at limit 40) t), '[]'::jsonb)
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
              order by sort_order, created_at limit 24) g), '[]'::jsonb)
      else '[]'::jsonb end
  );
end $$;

create or replace function site_core(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m madrasas; s institution_settings;
begin
  m := madrasa_by_slug(lower(trim(coalesce(p_slug, ''))));
  if m.id is null then return jsonb_build_object('found', false); end if;
  if not m.is_active then
    return jsonb_build_object('found', true, 'active', false, 'name', m.name,
                              'slug', m.slug, 'institution_type', m.institution_type,
                              'website_enabled',
                                coalesce(m.website_enabled, true),
                              'activation_status',
                                coalesce(m.activation_status, 'live'));
  end if;
  select * into s from institution_settings where madrasa_id = m.id;
  return jsonb_build_object(
    'found', true, 'active', true, 'core', true,
    'website_enabled', coalesce(m.website_enabled, true),
    'activation_status', coalesce(m.activation_status, 'live'),
    'slug', m.slug, 'institution_type', m.institution_type,
    -- step67: panel-এ logo প্রতিবার নয়; hash বদলালে site_logo থেকে আসবে
    'settings', (to_jsonb(s) - 'madrasa_id' - 'logo_data'
                - 'opening_balance' - 'opening_zakat_balance')
                || jsonb_build_object('logo_hash',
                     case when coalesce(s.logo_data,'') = '' then ''
                          else md5(s.logo_data) end),
    'modules', coalesce((select jsonb_object_agg(module_key, is_enabled)
                          from madrasa_modules where madrasa_id = m.id), '{}'::jsonb),
    'classes', '[]'::jsonb, 'teachers', '[]'::jsonb,
    'notices', '[]'::jsonb, 'files', '[]'::jsonb, 'gallery', '[]'::jsonb);
end $$;

-- যাচাই
select 'step67_gaps' as step,
  pg_get_functiondef('public.teacher_can_enter_subject(admin_users,uuid,text)'::regprocedure)
    not like '%not exists%' as marks_routine_only,
  pg_get_functiondef('public.sms_report(text,uuid,boolean,text)'::regprocedure)
    like '%অন্য ডিভাইসের%' as sms_device_check,
  pg_get_functiondef('public.admin_jamaat_group_save(uuid,uuid,jsonb)'::regprocedure)
    like '%v_enabled%' as group_partial_save,
  pg_get_functiondef('public.admin_backup_data(uuid)'::regprocedure)
    like '%jamaat_group_messages%' as backup_group,
  pg_get_functiondef('public.admin_restore_data(uuid,jsonb)'::regprocedure)
    like '%jamaat_group_reads%' as restore_group,
  pg_get_functiondef('public.public_site(text)'::regprocedure)
    like '%limit 24%' as gallery_limit,
  pg_get_functiondef('public.site_core(text)'::regprocedure)
    like '%logo_hash%' as site_core_light,
  to_regprocedure('public.super_counts(uuid)') is not null as super_counts_ok,
  to_regprocedure('public.site_logo(text)') is not null as site_logo_ok;
