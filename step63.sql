-- step63: অ্যাডমিন প্যানেল গতি — বাকি index গুলো।
-- ছাত্র তালিকা/হাজিরা/ড্যাশবোর্ডের query যেন পুরো টেবিল না ঘাঁটে।
create index if not exists students_madrasa_class_idx
  on public.students (madrasa_id, class_id) where is_active;
create index if not exists attendance_madrasa_date_idx
  on public.attendance (madrasa_id, att_date);
create index if not exists classes_madrasa_sort_idx
  on public.classes (madrasa_id, sort_order, created_at);
create index if not exists admin_users_madrasa_role_idx
  on public.admin_users (madrasa_id, role) where is_active;
create index if not exists fee_payments_madrasa_student_idx
  on public.fee_payments (madrasa_id, student_id);
create index if not exists sessions_expires_idx
  on public.sessions (expires_at);

analyze public.students;
analyze public.attendance;
analyze public.classes;
analyze public.admin_users;
analyze public.fee_payments;
analyze public.sessions;
analyze public.madrasas;
analyze public.institution_settings;

select 'step63_panel_perf_indexes' as step,
  (select count(*) from pg_indexes
    where schemaname = 'public'
      and indexname in ('students_madrasa_class_idx',
        'attendance_madrasa_date_idx', 'classes_madrasa_sort_idx',
        'admin_users_madrasa_role_idx',
        'fee_payments_madrasa_student_idx',
        'sessions_expires_idx')) = 6 as indexes_ok;
