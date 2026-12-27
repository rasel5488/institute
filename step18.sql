-- ============================================================
-- পাঠাঙ্গন — ধাপ ১৮: pgcrypto search_path বাগ ঠিক করা
-- (২০২৬-১২-২৭, সুপার অ্যাডমিন থেকে নতুন মাদ্রাসা যোগ করতে গিয়ে
--  এরর: "function gen_salt(unknown) does not exist")
-- step17.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- কারণ: Supabase-এ pgcrypto (crypt / gen_salt / digest /
-- gen_random_bytes) extensions স্কিমায় থাকে। যেসব ফাংশনে
-- "set search_path = public" আছে (extensions নেই), তারা ওগুলো
-- খুঁজে পায় না।
--
-- শুরুর দিকে ৪টি ফাংশনে alter করে extensions যোগ করা হয়েছিল
-- (login_admin, login_guardian, admin_save_student,
-- super_create_admin)। কিন্তু পরে create or replace দিয়ে ফাংশন
-- আবার বানালে আগের alter মুছে যায়:
--   * step9:  super_create_institution, super_create_admin,
--             super_create_super_admin, super_reset_admin_pin
--             — এগুলোতে extensions কখনো যোগই হয়নি / মুছে গেছে।
--   * step13: login_guardian ও super_create_institution আবার
--             বানানোয় search_path আবার শুধু public হয়ে গেছে।
--   * step17: login_admin ঠিকভাবে public, extensions দিয়ে
--             বানানো, তাই অ্যাডমিন লগইন চলছিল।
-- ফলে নতুন প্রতিষ্ঠান তৈরি (super_create_institution-এর
-- crypt/gen_salt) ভেঙে পড়ছিল; একই কারণে অভিভাবক লগইন,
-- অ্যাডমিন তৈরি, সুপার অ্যাডমিন তৈরি ও PIN রিসেটও ভাঙার কথা।
--
-- এই ধাপে public স্কিমার যেসব ফাংশনের ভেতরে সরাসরি
-- crypt / gen_salt / digest / hmac / gen_random_bytes /
-- gen_random_uuid / pgp_* / armor / dearmor ব্যবহার আছে,
-- সবগুলোর search_path = public, extensions করে দেওয়া হয়।
-- তালিকা হাতে না লিখে pg_proc থেকে খুঁজে করা হয়, যাতে
-- কোনোটা বাদ না পড়ে এবং পরে নতুন ফাংশন এলেও ধরা পড়ে।
-- বর্তমান setup.sql অনুযায়ী আক্রান্ত ফাংশন:
--   login_admin(text, text, text)                [আগেই ঠিক ছিল]
--   login_guardian(text, text, text)             [ভাঙা ছিল]
--   admin_save_student(uuid, jsonb)              [alter-এ ঠিক ছিল]
--   admin_restore_data(uuid, jsonb)              [gen_random_uuid]
--   super_create_institution(uuid, jsonb)        [ভাঙা ছিল — এই এরর]
--   super_create_admin(uuid, jsonb)              [ভাঙা ছিল]
--   super_create_super_admin(uuid, jsonb)        [ভাঙা ছিল]
--   super_reset_admin_pin(uuid, uuid, text)      [ভাঙা ছিল]
--   payment_insert_order(uuid, text, text, text, text, text,
--                        text, text, text)       [আগেই ঠিক ছিল]
--   payment_ingest_sms(text, text, text, timestamptz)
--                                                [আগেই ঠিক ছিল]
--   super_payment_device_create(uuid, text)      [আগেই ঠিক ছিল]
--   payment_create_test_transaction(text, text, int)
--                                                [আগেই ঠিক ছিল]
--   sms_device_by_secret(text)                   [আগেই ঠিক ছিল]
--   password_reset_send(uuid)                    [আগেই ঠিক ছিল]
--   password_reset_confirm(uuid, text, text)     [আগেই ঠিক ছিল]
--
-- সতর্কতা (ভবিষ্যতের জন্য): কোনো ফাংশন create or replace দিয়ে
-- আবার বানালে তার সংজ্ঞাতেই
-- "set search_path = public, extensions" লিখতে হবে, নইলে
-- এই বাগ আবার ফিরবে।
-- ============================================================

-- pgcrypto extensions স্কিমাতেই থাকুক (আগে থেকে থাকলে কিছু হয় না)
create extension if not exists pgcrypto with schema extensions;

-- pgcrypto ব্যবহারকারী সব public ফাংশনের search_path ঠিক করা
do $$
declare
  r record;
begin
  for r in
    select p.proname as fname,
           pg_get_function_identity_arguments(p.oid) as fargs
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind = 'f'
      and p.prosrc ~ '\m(crypt|gen_salt|digest|hmac|gen_random_bytes|gen_random_uuid|pgp_sym_encrypt|pgp_sym_decrypt|pgp_pub_encrypt|pgp_pub_decrypt|armor|dearmor)[[:space:]]*\('
  loop
    execute format(
      'alter function public.%I(%s) set search_path = public, extensions',
      r.fname, r.fargs);
  end loop;
end $$;

-- যাচাই: pgcrypto ব্যবহারকারী ফাংশনগুলোর বর্তমান search_path
-- (সবগুলোতে search_path=public, extensions দেখানোর কথা)
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       p.proconfig as settings
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind = 'f'
  and p.prosrc ~ '\m(crypt|gen_salt|digest|hmac|gen_random_bytes|gen_random_uuid|pgp_sym_encrypt|pgp_sym_decrypt|pgp_pub_encrypt|pgp_pub_decrypt|armor|dearmor)[[:space:]]*\('
order by p.proname;
