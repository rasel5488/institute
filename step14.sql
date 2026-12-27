-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৪: "সার্ভিস নেবেন না" — আর ফোন নয়
-- (২০২৬-১২-২৭, রাসেল ভাইয়ের নির্দেশ)
-- step13.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- যা হয়:
--  * প্রতিষ্ঠানে do_not_call চিহ্ন থাকে। কেউ বললে সার্ভিস নেবেন
--    না, সুপার অ্যাডমিন "আর ফোন করবেন না" চিহ্ন দিলে প্রতিষ্ঠান
--    ট্রায়াল ফলো-আপ তালিকা থেকে সরে যায়, আর ফোন করা হয় না।
--  * ভুল হলে চিহ্ন তুলে আবার তালিকায় আনা যায়।
--  * নতুন ট্রায়াল চালু করলে চিহ্ন নিজে থেকে উঠে যায়।
-- ============================================================

alter table madrasas
  add column if not exists do_not_call boolean not null default false;

-- ---------- সুপার অ্যাডমিন: তালিকায় চিহ্ন ----------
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
      'do_not_call', coalesce(m.do_not_call, false),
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

-- ---------- সুপার অ্যাডমিন: চিহ্ন দেওয়া/তোলা ----------
create or replace function super_set_do_not_call(p_token uuid, p_madrasa uuid, p_on boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set do_not_call = coalesce(p_on, true)
   where id = p_madrasa
   returning * into m;
  if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
  perform super_audit(a, 'do_not_call_set', jsonb_build_object(
    'madrasa_id', m.id, 'slug', m.slug, 'name', m.name,
    'do_not_call', m.do_not_call));
  return jsonb_build_object('id', m.id, 'do_not_call', m.do_not_call);
end $$;

-- ---------- নতুন ট্রায়ালে চিহ্ন ওঠে ----------
create or replace function super_start_trial(p_token uuid, p_madrasa uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a admin_users; m madrasas;
begin
  a := require_admin(p_token, array['super_admin']);
  update madrasas
     set is_trial = true,
         do_not_call = false,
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
revoke execute on function super_set_do_not_call(uuid, uuid, boolean) from public;
grant execute on function super_set_do_not_call(uuid, uuid, boolean) to anon, authenticated;
