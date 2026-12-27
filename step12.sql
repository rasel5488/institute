-- ============================================================
-- পাঠাঙ্গন — ধাপ ১২: বার্ষিক দাম বদল (২০২৬-১২-২৭)
-- step10.sql-এর পর চালাতে হবে। idempotent: আবার চালালেও ক্ষতি নেই।
--
-- রাসেল ভাইয়ের সিদ্ধান্ত: বার্ষিকে ছোট প্যাকেজে প্রায় ২৫%,
-- মাঝারিতে প্রায় ৩০%, বড়তে প্রায় ৩৫% ছাড়, গোল সংখ্যায়।
-- মাসিক দাম আগের মতোই।
--   ছোট:   মাসে ৫৯০,  বছরে ৫,৩০০
--   মাঝারি: মাসে ৮৯০,  বছরে ৭,৫০০
--   বড়:    মাসে ১,৩৯০, বছরে ১০,৮০০
--
-- দাম শুধু payment_package_amount ফাংশনেই হিসাব হয়
-- (payment_create_order ও admin_payment_create_order দুটোই
-- এটাই ডাকে), তাই শুধু এই ফাংশনটা বদলালেই নতুন অর্ডারে
-- নতুন দাম আসবে। পুরনো অর্ডারের পরিমাণ বদলাবে না।
-- ============================================================

create or replace function payment_package_amount(p_package text, p_billing text)
returns int language sql immutable as $$
  select case
    when p_package = 'small'  and p_billing = 'monthly' then 590
    when p_package = 'small'  and p_billing = 'yearly'  then 5300
    when p_package = 'medium' and p_billing = 'monthly' then 890
    when p_package = 'medium' and p_billing = 'yearly'  then 7500
    when p_package = 'large'  and p_billing = 'monthly' then 1390
    when p_package = 'large'  and p_billing = 'yearly'  then 10800
  end
$$;
