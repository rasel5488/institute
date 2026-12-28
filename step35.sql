-- ============================================================
-- step35: হাজিরা কল সহজ — মাত্র দুইটা ভয়েস
-- Rasel-এর নির্দেশ 2026-12-28 রাত: ছেলে/মেয়ে/ছুটি আলাদা
-- নয়, সবাই "আপনার সন্তান"। ভয়েস মাত্র দুইটা:
-- "আসসালামু আলাইকুম। <প্রতিষ্ঠান> থেকে বলছি। আজ আপনার
-- সন্তান মাদ্রাসায় উপস্থিত হয়েছে।" / "...উপস্থিত হয়নি।"
-- স্কুল হলে "স্কুলে"। ছুটি থাকলে অনুপস্থিতর ভয়েসই বাজবে
-- (status তবু 'leave' ফিরবে, অ্যাপ চাইলে দেখাতে পারবে)।
-- step33-এর ৯ variant-এর পুরনো সারি মুছে যায়।
-- ============================================================

-- কলের কথা: লিঙ্গ আর দেখা হয় না, ছুটি = উপস্থিত হয়নি
create or replace function hajira_call_text(
  p_name text, p_type text, p_gender text, p_status text)
returns text language sql immutable as $$
  select 'আসসালামু আলাইকুম। ' || p_name || ' থেকে বলছি। '
    || 'আজ আপনার সন্তান'
    || case when p_type = 'school' then ' স্কুলে' else ' মাদ্রাসায়' end
    || case when p_status = 'present' then ' উপস্থিত হয়েছে।'
            else ' উপস্থিত হয়নি।' end
$$;
revoke execute on function hajira_call_text(text, text, text, text)
  from public, anon, authenticated;

-- পুরনো ৯ variant-এর সারি মুছে, variant শুধু present/absent
delete from hajira_voice_files
 where variant not in ('present', 'absent');
alter table hajira_voice_files
  drop constraint if exists hajira_voice_files_variant_check;
alter table hajira_voice_files
  add constraint hajira_voice_files_variant_check
  check (variant in ('present', 'absent'));

-- প্রতিষ্ঠানের সেটিং + দুই variant-এর সারি নিশ্চিত করা।
-- নাম/ধরন বদলালে কথা বদলায়, তাই ওই variant আবার pending হয়
-- (পুরনো ফাইল একই path-এ নতুন করে লেখা হবে)।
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
    v_text := hajira_call_text(m.name,
                coalesce(m.institution_type, 'madrasa'), '', s);
    insert into hajira_voice_files
      (madrasa_id, variant, text_content, storage_path)
    values (m.id, s, v_text, m.id::text || '/' || s || '.wav')
    on conflict (madrasa_id, variant) do update
      set text_content = excluded.text_content,
          status = case
            when hajira_voice_files.text_content
                   <> excluded.text_content then 'pending'
            else hajira_voice_files.status end,
          updated_at = now()
      where hajira_voice_files.text_content
              <> excluded.text_content;
  end loop;
end $$;
revoke execute on function hajira_voice_ensure(uuid)
  from public, anon, authenticated;

-- সব প্রতিষ্ঠানের দুই variant-এর সারি বানিয়ে/ঠিক করে রাখা
do $$
declare r record;
begin
  for r in select id from madrasas loop
    perform hajira_voice_ensure(r.id);
  end loop;
end $$;

-- অভিভাবক: আজকের হাজিরা কলের তথ্য। variant শুধু
-- present/absent; ছুটি (leave) হলে absent-এর ভয়েস।
-- status আসল অবস্থাই ফেরে (present/absent/leave/not_marked),
-- call_key-তেও আসল status থাকে।
create or replace function guardian_hajira_call(
  p_token uuid, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  st students; m madrasas; v_today date; v_status text;
  v_enabled boolean; v_att boolean; v_variant text;
  vf hajira_voice_files;
begin
  st := guardian_student(p_token, p_student_id);
  select * into m from madrasas where id = st.madrasa_id;
  perform hajira_voice_ensure(st.madrasa_id);
  v_today := (now() at time zone 'Asia/Dhaka')::date;
  v_att := not exists (select 1 from madrasa_modules
    where madrasa_id = st.madrasa_id and module_key = 'attendance'
      and not is_enabled);
  v_enabled := coalesce((select is_enabled
                           from hajira_call_settings
                          where madrasa_id = st.madrasa_id), true);
  if v_att then
    select status into v_status from attendance
     where student_id = st.id and att_date = v_today;
  end if;
  v_variant := case when v_status = 'present'
                    then 'present' else 'absent' end;
  select * into vf from hajira_voice_files
   where madrasa_id = st.madrasa_id and variant = v_variant;
  return jsonb_build_object(
    'date', v_today,
    'status', coalesce(v_status, 'not_marked'),
    'should_call', v_enabled and v_att and v_status is not null,
    'is_enabled', v_enabled,
    'call_key', case when v_status is null then null
                     else st.id::text || ':' || v_today::text
                          || ':' || v_status end,
    'institution_name', m.name,
    'institution_type', coalesce(m.institution_type, 'madrasa'),
    'gender', coalesce(st.gender, ''),
    'variant', case when v_status is null then null else v_variant end,
    'text', case when v_status is null then null
                 else hajira_call_text(m.name,
                        coalesce(m.institution_type, 'madrasa'),
                        '', v_status) end,
    'voice', case when v_status is null then null
                  else jsonb_build_object(
                    'status', coalesce(vf.status, 'pending'),
                    'bucket', 'hajira-voice',
                    'storage_path', vf.storage_path) end);
end $$;
grant execute on function guardian_hajira_call(uuid, uuid)
  to anon, authenticated;

-- যাচাই
select 'step35' as step,
  to_regprocedure('public.guardian_hajira_call(uuid,uuid)')
    is not null as guardian_fn,
  not exists (select 1 from hajira_voice_files
               where variant not in ('present', 'absent'))
    as only_two_variants,
  hajira_call_text('নমুনা মাদ্রাসা', 'madrasa', 'male', 'present')
    = 'আসসালামু আলাইকুম। নমুনা মাদ্রাসা থেকে বলছি। আজ আপনার সন্তান মাদ্রাসায় উপস্থিত হয়েছে।'
    as present_text,
  hajira_call_text('নমুনা স্কুল', 'school', 'female', 'leave')
    = 'আসসালামু আলাইকুম। নমুনা স্কুল থেকে বলছি। আজ আপনার সন্তান স্কুলে উপস্থিত হয়নি।'
    as leave_is_absent_text;
