-- step56: AI স্ক্যান অনুমতি বার্তা ঠিক + Iqra bismi module চালু
-- HM-এর খবর: মোহতামিম account-এ AI স্ক্যানে ঢুকলে duty-র ভুল
-- বার্তা দেখাচ্ছিল। আসল কারণ: Iqra bismi-তে ai_scan module চালু
-- ছিল না (default বন্ধ), আর module বন্ধের বার্তা পরিষ্কার ছিল না।
-- backend নিয়ম আগেই ঠিক ছিল — মোহতামিমের duty লাগে না;
-- teacher/accountant শুধু ai_scan duty থাকলে পারবেন।
-- এই step:
--   ১) ai_scan_authorize আবার বসানো, module বন্ধের বার্তা স্পষ্ট:
--      "AI স্ক্যান module চালু নেই..." (code module_off অপরিবর্তিত,
--      duty না থাকলে code duty_required অপরিবর্তিত)।
--   ২) শুধু test প্রতিষ্ঠান Iqra bismi (slug iqra-bismi)-র জন্য
--      ai_scan module চালু। অন্য কোনো প্রতিষ্ঠান বদলায় না।
-- Idempotent: বারবার চালালেও একই ফল।

-- ---------- ১) অনুমতি যাচাই: বার্তা স্পষ্ট ----------
create or replace function public.ai_scan_authorize(p_token uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, extensions as $$
declare a admin_users; v_slug text;
begin
  a := session_admin(p_token);
  if a.madrasa_id is not null then
    select slug into v_slug from madrasas where id = a.madrasa_id;
  end if;
  if a.id is null or a.madrasa_id is null
     or a.role not in ('muhtamim','teacher','accountant') then
    return jsonb_build_object('ok', false, 'code', 'unauthorized',
      'error', 'লগইন মেয়াদ শেষ বা এই কাজের অনুমতি আপনার নেই। আবার লগইন করুন।');
  end if;
  -- module আগে: বন্ধ থাকলে মোহতামিমকেও duty-র কথা নয়,
  -- module চালু নেই — এই বার্তাই যাবে।
  if not exists (select 1 from madrasa_modules
                  where madrasa_id = a.madrasa_id
                    and module_key = 'ai_scan' and is_enabled) then
    return jsonb_build_object('ok', false, 'code', 'module_off',
      'error', 'AI স্ক্যান module চালু নেই। এই প্রতিষ্ঠানের জন্য module চালু করলে মোহতামিম সরাসরি ব্যবহার করতে পারবেন।',
      'madrasa_id', a.madrasa_id, 'slug', v_slug,
      'actor_admin_id', a.id, 'role', a.role);
  end if;
  -- মোহতামিমের duty লাগে না; বাকিদের ai_scan duty লাগবে।
  if a.role <> 'muhtamim' and not exists (
       select 1 from user_module_permissions
        where admin_user_id = a.id and madrasa_id = a.madrasa_id
          and module_key = 'ai_scan') then
    return jsonb_build_object('ok', false, 'code', 'duty_required',
      'error', 'AI স্ক্যানের দায়িত্ব আপনার দেওয়া হয়নি। মোহতামিমের কাছ থেকে দায়িত্ব নিন।',
      'madrasa_id', a.madrasa_id, 'slug', v_slug,
      'actor_admin_id', a.id, 'role', a.role);
  end if;
  return jsonb_build_object('ok', true,
    'madrasa_id', a.madrasa_id, 'slug', v_slug,
    'actor_admin_id', a.id, 'role', a.role);
end $$;
revoke execute on function public.ai_scan_authorize(uuid)
  from public, anon, authenticated;

-- ---------- ২) Iqra bismi (test প্রতিষ্ঠান) module চালু ----------
insert into public.madrasa_modules (madrasa_id, module_key, is_enabled)
select id, 'ai_scan', true from public.madrasas
 where slug = 'iqra-bismi'
on conflict (madrasa_id, module_key)
  do update set is_enabled = true;

notify pgrst, 'reload schema';

-- ---------- যাচাই ----------
select
  'step56' as step,
  to_regprocedure('public.ai_scan_authorize(uuid)') is not null
    as authorize_fn,
  not has_function_privilege('anon',
    'public.ai_scan_authorize(uuid)', 'execute')
    as authorize_anon_blocked,
  pg_get_functiondef('public.ai_scan_authorize(uuid)'::regprocedure)
    like '%module_off%' as module_off_code,
  pg_get_functiondef('public.ai_scan_authorize(uuid)'::regprocedure)
    like '%AI স্ক্যান module চালু নেই%' as module_off_message,
  pg_get_functiondef('public.ai_scan_authorize(uuid)'::regprocedure)
    like '%duty_required%' as duty_required_code,
  pg_get_functiondef('public.ai_scan_authorize(uuid)'::regprocedure)
    like '%a.role <> ''muhtamim''%' as muhtamim_no_duty,
  -- Iqra bismi থাকলে তার module চালু থাকতেই হবে; প্রতিষ্ঠানটাই
  -- না থাকলে (নতুন DB) এই check বাধা নয়।
  (not exists (select 1 from public.madrasas where slug = 'iqra-bismi')
   or exists (select 1 from public.madrasas m
               join public.madrasa_modules mm
                 on mm.madrasa_id = m.id
                and mm.module_key = 'ai_scan' and mm.is_enabled
              where m.slug = 'iqra-bismi'))
    as iqra_ai_scan_enabled;
