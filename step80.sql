-- ============================================================
-- step80: admin home read-only transaction bug fix
-- (রাসেল ভাইয়ের screenshot ২০২৭-০১-০১: Iqra bismi admin home-এ
--  'cannot execute UPDATE in a read-only transaction')
--
-- মূল কারণ: admin_dashboard ছিল STABLE, কিন্তু ভেতরে
-- admin_fee_summary ডাকে, যেটা monthly_fee_ensure() দিয়ে
-- মাসিক বেতনের charge বসায় (UPDATE/INSERT)। PostgREST STABLE
-- function read-only transaction-এ চালায়, তাই মুহতামিম/
-- হিসাবরক্ষকের home পুরোপুরি ভেঙে যাচ্ছিল।
-- Fix: admin_dashboard-কে VOLATILE করা (body হুবহু আগেরটাই,
-- শুধু 'stable' শব্দটা নেই) — lazy monthly-fee ensure আগের
-- মতোই চলবে, আচরণ/নিরাপত্তা বদলাবে না।
-- Sweep: setup.sql-এর সব STABLE/IMMUTABLE function যাচাই করা
-- হয়েছে — লেখে এমন function ডাকে শুধু এটাই ছিল।
-- ============================================================

create or replace function admin_dashboard(p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare a admin_users;
        v_today date := (now() at time zone 'Asia/Dhaka')::date;
        v_scope int; v_present int; v_absent int; v_leave int;
begin
  a := require_admin(p_token);
  select count(*) into v_scope from students st
   where st.madrasa_id = a.madrasa_id and st.is_active
     and (a.role <> 'teacher' or exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id));
  select count(*) filter (where at.status = 'present'),
         count(*) filter (where at.status = 'absent'),
         count(*) filter (where at.status = 'leave')
    into v_present, v_absent, v_leave
    from attendance at
    join students st on st.id = at.student_id
   where at.madrasa_id = a.madrasa_id and at.att_date = v_today
     and st.is_active
     and (a.role <> 'teacher' or exists (
       select 1 from teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id));
  return jsonb_build_object(
    'total_students', v_scope,
    'total_classes', (select count(*) from classes c
                       where c.madrasa_id = a.madrasa_id
                         and (a.role <> 'teacher' or exists (
                           select 1 from teacher_classes tc
                            where tc.admin_user_id = a.id
                              and tc.class_id = c.id))),
    'total_teachers', (select count(*) from teachers
                        where madrasa_id = a.madrasa_id and is_active),
    'pending_applications', case
      when a.role in ('muhtamim','accountant') then
        (select count(*) from admission_applications
          where madrasa_id = a.madrasa_id and status = 'pending')
      else null end,
    'today_present', coalesce(v_present,0),
    'today_absent', coalesce(v_absent,0),
    'today_leave', coalesce(v_leave,0),
    'today_not_marked', greatest(v_scope - coalesce(v_present,0)
                                  - coalesce(v_absent,0)
                                  - coalesce(v_leave,0), 0),
    'fees', case
      when a.role in ('muhtamim','accountant')
           and module_enabled(a.madrasa_id, 'fees')
      then admin_fee_summary(p_token) else null end);
end $$;

grant execute on function admin_dashboard(uuid)
  to anon, authenticated;

-- ---------- যাচাই ----------
select 'step80' as step,
  (select provolatile = 'v' from pg_proc
    where oid = 'public.admin_dashboard(uuid)'::regprocedure)
    as dashboard_volatile,
  (select provolatile = 'v' from pg_proc
    where oid = 'public.admin_fee_summary(uuid)'::regprocedure)
    as fee_summary_volatile,
  has_function_privilege('anon',
    'public.admin_dashboard(uuid)', 'execute')
    as dashboard_anon_execute;

-- ---------- ২) API key বসানো: service_role table grant ----------
-- (রাসেল ভাইয়ের পরীক্ষা ২০২৭-০১-০১: key বসাতে গিয়ে
--  'এখন যাচাই করা যাচ্ছে না' — key যাচাইয়ের আগেই admin token
--  যাচাইয়ে আটকাচ্ছিল।)
-- কারণ: shop সার্ভার verifyAdminToken-এ service_role দিয়ে
-- sessions/admin_users সরাসরি পড়ে, madrasaIdBySlug madrasas
-- পড়ে — কিন্তু এই তিন টেবিলে service_role-এর select grant
-- কখনো দেওয়া হয়নি (নতুন টেবিলগুলোতে স্পষ্ট grant আছে,
-- পুরনোগুলোতে নেই), তাই PostgREST permission denied দেয়।
-- একই কারণে সহকারী শেখান/AI scan/push-এর token যাচাইও
-- আটকাতে পারে। শুধু select, শুধু service_role।
grant select on table public.sessions to service_role;
grant select on table public.admin_users to service_role;
grant select on table public.madrasas to service_role;

select 'step80b' as step,
  has_table_privilege('service_role', 'public.sessions', 'select')
    as sessions_service_select,
  has_table_privilege('service_role', 'public.admin_users', 'select')
    as admin_users_service_select,
  has_table_privilege('service_role', 'public.madrasas', 'select')
    as madrasas_service_select,
  not has_table_privilege('anon', 'public.sessions', 'select')
    as sessions_anon_blocked;
