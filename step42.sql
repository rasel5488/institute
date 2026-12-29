-- ============================================================
-- step42: হাজিরা কলের নতুন দুই ভয়েস — সব প্রতিষ্ঠানের জন্য একই
-- Rasel-এর নির্দেশ 2026-12-29: প্রতিষ্ঠানের নাম বলা হবে না।
-- মাত্র দুইটা ভয়েস, সব স্কুল/মাদ্রাসার জন্য একই ফাইল:
-- উপস্থিত: "আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে
--   নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য
--   দোয়া করুন।"
-- অনুপস্থিত/ছুটি: "আসসালামু আলাইকুম। আপনার সন্তান আজ
--   প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ
--   বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।"
-- ("মুহতামিম" বলা হয়নি, যাতে স্কুলেও একই ভয়েস চলে।)
-- ফাইল shared/v2/present.wav ও shared/v2/absent.wav —
-- একবার বানালেই সব প্রতিষ্ঠান ওই দুই ফাইলই বাজাবে।
-- লেখা বদলালে ভবিষ্যতে v3 করে নতুন path দিতে হবে,
-- নইলে পুরনো ফাইলই থেকে যাবে।
-- ============================================================

-- কলের কথা: নাম/ধরন/লিঙ্গ আর দেখা হয় না, সবার একই লেখা।
-- ছুটি (leave) হলেও অনুপস্থিতর লেখা (step35-এর নিয়মই আছে)।
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select case when p_status = 'present' then
    'আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য দোয়া করুন।'
  else
    'আসসালামু আলাইকুম। আপনার সন্তান আজ প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।'
  end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- প্রতিষ্ঠানের সেটিং + দুই variant-এর সারি নিশ্চিত করা।
-- storage_path এখন সবার একই shared ফাইল। লেখা বা path
-- বদলালে variant আবার pending হয়; /api/hajira-voice
-- shared ফাইল আগে থেকে থাকলে নতুন করে না বানিয়ে
-- ready করে দেয়, না থাকলে বানিয়ে ওই path-এ রাখে।
create or replace function hajira_voice_ensure(p_madrasa_id uuid)
returns void language plpgsql security definer
set search_path = public as $$
declare m madrasas; s text; v_text text;
begin
  select * into m from madrasas where id = p_madrasa_id;
  if m.id is null then return; end if;
  insert into hajira_call_settings (madrasa_id) values (m.id)
  on conflict (madrasa_id) do nothing;
  delete from hajira_voice_files
   where madrasa_id = m.id and variant not in ('present', 'absent');
  foreach s in array array['present', 'absent'] loop
    v_text := hajira_call_text('', '', '', s);
    insert into hajira_voice_files
      (madrasa_id, variant, text_content, storage_path)
    values (m.id, s, v_text, 'shared/v2/' || s || '.wav')
    on conflict (madrasa_id, variant) do update
      set text_content = excluded.text_content,
          storage_path = excluded.storage_path,
          status = case
            when hajira_voice_files.text_content
                   <> excluded.text_content
              or hajira_voice_files.storage_path
                   <> excluded.storage_path
            then 'pending'
            else hajira_voice_files.status end,
          updated_at = now()
      where hajira_voice_files.text_content
              <> excluded.text_content
         or hajira_voice_files.storage_path
              <> excluded.storage_path;
  end loop;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- সব প্রতিষ্ঠানের সারি নতুন লেখা/shared path-এ নিয়ে আসা।
-- পুরনো প্রতিষ্ঠানপ্রতি ফাইল আর বাজবে না; নতুন shared
-- ফাইল তৈরি না হওয়া পর্যন্ত status pending থাকবে,
-- অ্যাপ/অ্যাডমিন পেজ endpoint-এ ping দিলেই তৈরি হবে।
do $$
declare r record;
begin
  for r in select id from madrasas loop
    perform hajira_voice_ensure(r.id);
  end loop;
end $$;

-- যাচাই
select 'step42' as step,
  hajira_call_text('নমুনা মাদ্রাসা', 'madrasa', 'male', 'present')
    = 'আসসালামু আলাইকুম। আপনার সন্তান প্রতিষ্ঠানে নিরাপদে পৌঁছেছে, ক্লাস শুরু হয়েছে। সন্তানের জন্য দোয়া করুন।'
    as present_text,
  hajira_call_text('নমুনা স্কুল', 'school', 'female', 'absent')
    = 'আসসালামু আলাইকুম। আপনার সন্তান আজ প্রতিষ্ঠানে উপস্থিত হয়নি। কোনো সমস্যা থাকলে অভিযোগ বাক্সে লিখুন অথবা প্রতিষ্ঠানে যোগাযোগ করুন।'
    as absent_text,
  hajira_call_text('নমুনা স্কুল', 'school', 'female', 'leave')
    = hajira_call_text('', '', '', 'absent')
    as leave_is_absent_text,
  hajira_call_text('নমুনা মাদ্রাসা', 'madrasa', '', 'present')
    not like '%নমুনা%'
    and hajira_call_text('নমুনা স্কুল', 'school', '', 'absent')
    not like '%নমুনা%'
    as no_institution_name,
  not exists (select 1 from hajira_voice_files
               where storage_path not in
                 ('shared/v2/present.wav',
                  'shared/v2/absent.wav'))
    as shared_paths;
