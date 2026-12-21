-- ============================================================
-- ডেমো ডাটা — জামিয়া নূরুল হুদা মাদ্রাসা (slug: jamia-nurul-huda)
-- Supabase SQL Editor-এ পুরো ফাইলটা paste করে Run করুন।
-- আবার চালালে এই মাদ্রাসার আগের ডেমো ডাটা মুছে নতুন করে বসবে
-- (ডুপ্লিকেট হবে না)। সুপার অ্যাডমিন ও অন্য মাদ্রাসা অক্ষত থাকবে।
-- সব নাম/নম্বর/টাকা কাল্পনিক ডেমো — আসল কারো তথ্য নয়।
-- ডেমো লগইন: muhtamim / hisab / shikkhok, PIN 1234
-- অভিভাবক: ছাত্রের মোবাইল (01710000001 থেকে), PIN 1234
-- ============================================================

do $$
declare
  v_mid uuid;
  v_muhtamim uuid;
  v_hisab uuid;
  v_class_ids uuid[] := '{}';
  v_cid uuid;
  v_sid uuid;
  v_i int;
  v_j int;
  v_names text[] := array[
    'মোহাম্মদ আব্দুল্লাহ','মোহাম্মদ ইব্রাহিম','মোহাম্মদ ইউসুফ','মোহাম্মদ ইসমাইল',
    'আব্দুর রহমান','আব্দুল করিম','আব্দুল হাকিম','আব্দুল মালেক','আব্দুস সালাম',
    'মোহাম্মদ হাসান','মোহাম্মদ হোসাইন','মোহাম্মদ ওমর','মোহাম্মদ আলী','মোহাম্মদ বেলাল',
    'মোহাম্মদ সালমান','মোহাম্মদ তারেক','মোহাম্মদ রাকিব','মোহাম্মদ সাকিব',
    'মোহাম্মদ নাঈম','মোহাম্মদ ফাহিম','মোহাম্মদ জাহিদ','মোহাম্মদ শাহিদ',
    'মোহাম্মদ আরিফ','মোহাম্মদ শরীফ','মোহাম্মদ হাবিব','মোহাম্মদ রফিক',
    'মোহাম্মদ শফিক','মোহাম্মদ তৌফিক','মোহাম্মদ আনিস','মোহাম্মদ মনির',
    'মোহাম্মদ কবির','মোহাম্মদ নাসির','মোহাম্মদ জসিম','মোহাম্মদ রহিম',
    'মোহাম্মদ করিম','মোহাম্মদ আজিজ','মোহাম্মদ ফারুক','মোহাম্মদ খালেদ',
    'মোহাম্মদ সাইফুল','মোহাম্মদ রেজাউল','মোহাম্মদ মিজানুর','মোহাম্মদ আশরাফুল',
    'মোহাম্মদ মাহমুদুল','মোহাম্মদ নুরুল','মোহাম্মদ শামসুল','মোহাম্মদ বদরুল',
    'মোহাম্মদ আমিনুল','মোহাম্মদ হাফিজুর','মোহাম্মদ মনজুর','মোহাম্মদ মাহবুব',
    'মোহাম্মদ তানভীর','মোহাম্মদ সাজিদ','মোহাম্মদ ওয়াসিম','মোহাম্মদ নাহিদ'];
  v_fathers text[] := array[
    'মোহাম্মদ আব্দুল হক','মোহাম্মদ নুরুল ইসলাম','মোহাম্মদ শামসুল হক','মোহাম্মদ আবুল কালাম',
    'মোহাম্মদ রফিকুল ইসলাম','মোহাম্মদ সিরাজুল ইসলাম','মোহাম্মদ মনিরুল ইসলাম','মোহাম্মদ জহিরুল ইসলাম'];
  v_blood text[] := array['A+','B+','O+','AB+','A-','B-','O-','AB-'];
  v_classes text[][] := array[
    array['নূরানী','ক শাখা'], array['নাজেরা',''], array['হিফজ',''],
    array['মিজান',''], array['নাহবেমীর',''], array['হেদায়া','']];
  v_fee int[] := array[800, 1000, 1200, 1000, 1200, 1500];
  v_subjects text[] := array['কুরআন','হাদীস','ফিকহ','আরবি','বাংলা','গণিত'];
  v_exam uuid;
  v_sub uuid;
  v_donor uuid;
  v_cat uuid;
  v_teacher uuid;
  v_book uuid;
  v_receipt int := 900000;
  v_dreceipt int := 900000;
begin
  select id into v_mid from madrasas where slug = 'jamia-nurul-huda';
  if v_mid is null then
    raise exception 'jamia-nurul-huda মাদ্রাসা পাওয়া যায়নি — আগে setup.sql চালান।';
  end if;

  -- আগের ডেমো ডাটা মোছা (শুধু এই মাদ্রাসার; সুপার অ্যাডমিন অক্ষত)
  delete from sessions where madrasa_id = v_mid;
  delete from sms_log where madrasa_id = v_mid;
  delete from attendance where madrasa_id = v_mid;
  delete from bkash_submissions where madrasa_id = v_mid;
  delete from book_loans where madrasa_id = v_mid;
  delete from library_books where madrasa_id = v_mid;
  delete from leave_applications where madrasa_id = v_mid;
  delete from routine_entries where madrasa_id = v_mid;
  delete from marks where madrasa_id = v_mid;
  delete from exam_subjects where madrasa_id = v_mid;
  delete from exams where madrasa_id = v_mid;
  delete from salary_payments where madrasa_id = v_mid;
  delete from teachers where madrasa_id = v_mid;
  delete from gallery_photos where madrasa_id = v_mid;
  delete from notices where madrasa_id = v_mid;
  delete from files where madrasa_id = v_mid;
  delete from ledger_entries where madrasa_id = v_mid;
  delete from donations where madrasa_id = v_mid;
  delete from donors where madrasa_id = v_mid;
  delete from fee_payments where madrasa_id = v_mid;
  delete from class_fees where madrasa_id = v_mid;
  delete from admission_applications where madrasa_id = v_mid;
  delete from students where madrasa_id = v_mid;
  delete from categories where madrasa_id = v_mid;
  delete from classes where madrasa_id = v_mid;
  delete from admin_users where madrasa_id = v_mid;

  update madrasas set name = 'জামিয়া নূরুল হুদা মাদ্রাসা', is_active = true where id = v_mid;

  -- সব মডিউল চালু
  insert into madrasa_modules (madrasa_id, module_key, is_enabled)
  select v_mid, k, true from unnest(array[
    'attendance','fees','donors','accounts','files','notices','gallery',
    'exams','routine','leave','library','bkash','sms','reports',
    'id_card','teachers']) as k
  on conflict (madrasa_id, module_key) do update set is_enabled = true;

  -- সেটিংস (সব ডেমো তথ্য)
  insert into institution_settings (madrasa_id, name) values (v_mid, 'জামিয়া নূরুল হুদা মাদ্রাসা')
  on conflict (madrasa_id) do nothing;
  update institution_settings set
    name = 'জামিয়া নূরুল হুদা মাদ্রাসা',
    slogan = 'ইলম ও আমলের সমন্বয়ে আলোকিত প্রজন্ম গড়ি',
    address = 'ডেমো ঠিকানা: মাদ্রাসা রোড, কুমিল্লা',
    phone = '01700000000',
    email = 'demo@example.com',
    website = 'https://institute-eight-phi.vercel.app',
    about = 'জামিয়া নূরুল হুদা মাদ্রাসা একটি দ্বীনি শিক্ষা প্রতিষ্ঠান। নূরানী থেকে কিতাব বিভাগ পর্যন্ত অভিজ্ঞ শিক্ষকমণ্ডলীর তত্ত্বাবধানে কুরআন, হাদীস, ফিকহ ও আরবি ভাষা শিক্ষা দেওয়া হয়। আবাসিক ও অনাবাসিক উভয় ব্যবস্থা রয়েছে। (এটি ডেমো বিবরণ)',
    departments = E'নূরানী বিভাগ\nনাজেরা বিভাগ\nহিফজ বিভাগ\nকিতাব বিভাগ',
    admission_info = 'নতুন শিক্ষাবর্ষে সব জামাতে ভর্তি চলছে। অনলাইনে আবেদন করুন অথবা অফিসে যোগাযোগ করুন। ভর্তির সময় জন্ম নিবন্ধনের ফটোকপি ও ছবি লাগবে। (ডেমো তথ্য)',
    bkash_number = '01700000000',
    opening_balance = 50000,
    opening_zakat_balance = 20000,
    updated_at = now()
  where madrasa_id = v_mid;

  -- ডেমো অ্যাডমিন (PIN 1234)
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (v_mid, 'muhtamim', 'ডেমো মুহতামিম', 'muhtamim',
          extensions.crypt(normalize_pin('1234'), extensions.gen_salt('bf')))
  returning id into v_muhtamim;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (v_mid, 'hisab', 'ডেমো হিসাবরক্ষক', 'accountant',
          extensions.crypt(normalize_pin('1234'), extensions.gen_salt('bf')))
  returning id into v_hisab;
  insert into admin_users (madrasa_id, username, display_name, role, pin_hash)
  values (v_mid, 'shikkhok', 'ডেমো শিক্ষক', 'teacher',
          extensions.crypt(normalize_pin('1234'), extensions.gen_salt('bf')));

  -- জামাত (ক্রম ঠিক রেখে)
  for v_i in 1..6 loop
    insert into classes (madrasa_id, name, section, sort_order)
    values (v_mid, v_classes[v_i][1], v_classes[v_i][2], v_i)
    returning id into v_cid;
    v_class_ids := v_class_ids || v_cid;
  end loop;

  -- ছাত্র: প্রতি জামাতে ৯ জন, মোট ৫৪ জন (অভিভাবক PIN 1234)
  for v_i in 1..54 loop
    insert into students (madrasa_id, student_code, name, father_name, mother_name,
      class_id, roll_no, date_of_birth, blood_group, guardian_name, guardian_mobile,
      guardian_pin_hash, address, card_expiry)
    values (v_mid,
      'S' || lpad(v_i::text, 4, '0'),
      v_names[v_i],
      v_fathers[1 + (v_i % 8)],
      'মোছাম্মৎ ফাতেমা বেগম',
      v_class_ids[1 + ((v_i - 1) / 9)],
      ((v_i - 1) % 9 + 1)::text,
      date '2012-01-01' + ((v_i * 37) % 2000),
      v_blood[1 + (v_i % 8)],
      v_fathers[1 + (v_i % 8)],
      '0171' || lpad(v_i::text, 7, '0'),
      extensions.crypt(normalize_pin('1234'), extensions.gen_salt('bf')),
      'ডেমো ঠিকানা, কুমিল্লা',
      current_date + 365);
  end loop;

  -- হাজিরা: গত ৭ দিন (বেশিরভাগ উপস্থিত)
  insert into attendance (madrasa_id, student_id, att_date, status, marked_by)
  select v_mid, s.id, current_date - d,
    case when (s.student_code::text || d::text) ~ '3$' and d in (1,3) then 'absent'
         when d = 2 and right(s.student_code, 1) = '7' then 'leave'
         else 'present' end,
    v_muhtamim
  from students s, generate_series(0, 6) as d
  where s.madrasa_id = v_mid;

  -- ফি খাত: সব জামাতের ভর্তি ফি + জামাতভিত্তিক মাসিক বেতন ও খোরাকি
  insert into class_fees (madrasa_id, class_id, title, amount, sort_order)
  values (v_mid, null, 'ভর্তি ফি', 2000, 1);
  for v_i in 1..6 loop
    insert into class_fees (madrasa_id, class_id, title, amount, sort_order) values
      (v_mid, v_class_ids[v_i], 'মাসিক বেতন', v_fee[v_i], 2),
      (v_mid, v_class_ids[v_i], 'খোরাকি', 1500, 3);
  end loop;

  -- ফি পরিশোধ: প্রায় ৭০% ছাত্র ভর্তি ফি+বেতন দিয়েছে, বাকিদের বকেয়া
  for v_sid, v_i in
    select id, row_number() over (order by student_code) from students where madrasa_id = v_mid
  loop
    if v_i % 10 <> 0 then
      v_receipt := v_receipt + 1;
      insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method, receipt_no, received_by)
      values (v_mid, v_sid, 'ভর্তি ফি', 2000, current_date - 20, 'cash',
              'R-' || lpad(v_receipt::text, 6, '0'), v_hisab);
    end if;
    if v_i % 3 <> 0 then
      v_receipt := v_receipt + 1;
      insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method, receipt_no, received_by)
      select v_mid, v_sid, 'মাসিক বেতন', v_fee[1 + ((v_i - 1) / 9)], current_date - 5,
             case when v_i % 5 = 0 then 'bkash' else 'cash' end,
             'R-' || lpad(v_receipt::text, 6, '0'), v_hisab;
    end if;
    if v_i % 2 = 0 then
      v_receipt := v_receipt + 1;
      insert into fee_payments (madrasa_id, student_id, title, amount, paid_on, method, receipt_no, received_by)
      values (v_mid, v_sid, 'খোরাকি', 1500, current_date - 4, 'cash',
              'R-' || lpad(v_receipt::text, 6, '0'), v_hisab);
    end if;
  end loop;

  -- দাতা ও অনুদান (যাকাত/সদকা/লিল্লাহ/সাধারণ আলাদা)
  for v_i in 1..10 loop
    insert into donors (madrasa_id, name, mobile, address)
    values (v_mid, 'ডেমো দাতা ' || v_i, '0181' || lpad(v_i::text, 7, '0'), 'ডেমো ঠিকানা')
    returning id into v_donor;
    v_dreceipt := v_dreceipt + 1;
    insert into donations (madrasa_id, donor_id, donor_name, fund, amount, donated_on, receipt_no, method, received_by)
    values (v_mid, v_donor, 'ডেমো দাতা ' || v_i,
      (array['zakat','sadaqah','lillah','general'])[1 + (v_i % 4)],
      1000 * v_i, current_date - v_i * 2,
      'D-' || lpad(v_dreceipt::text, 6, '0'), 'cash', v_hisab);
  end loop;

  -- আয়-ব্যয় ক্যাটাগরি ও এন্ট্রি
  insert into categories (madrasa_id, kind, name, sort_order) values
    (v_mid, 'income', 'অন্যান্য আয়', 1),
    (v_mid, 'expense', 'বিদ্যুৎ বিল', 1),
    (v_mid, 'expense', 'বাজার খরচ', 2),
    (v_mid, 'expense', 'মেরামত', 3),
    (v_mid, 'file', 'ভর্তি ফরম', 1),
    (v_mid, 'file', 'রুটিন', 2);
  select id into v_cat from categories where madrasa_id = v_mid and name = 'বিদ্যুৎ বিল';
  insert into ledger_entries (madrasa_id, kind, category_id, category_name, title, amount, entry_date, fund, created_by) values
    (v_mid, 'expense', v_cat, 'বিদ্যুৎ বিল', 'মাসিক বিদ্যুৎ বিল (ডেমো)', 4500, current_date - 6, 'general', v_hisab),
    (v_mid, 'expense', null, 'বাজার খরচ', 'ছাত্রদের বাজার (ডেমো)', 12000, current_date - 3, 'general', v_hisab),
    (v_mid, 'expense', null, 'মেরামত', 'ফ্যান মেরামত (ডেমো)', 2500, current_date - 2, 'general', v_hisab),
    (v_mid, 'income', null, 'অন্যান্য আয়', 'পুরনো বই বিক্রি (ডেমো)', 3000, current_date - 8, 'general', v_hisab),
    (v_mid, 'expense', null, 'যাকাত ব্যয়', 'গরিব ছাত্রদের সহায়তা (ডেমো)', 8000, current_date - 5, 'zakat', v_hisab);

  -- পরীক্ষা: প্রতি জামাতে প্রথম সাময়িক, ৬ বিষয়, সবার নম্বর
  for v_i in 1..6 loop
    insert into exams (madrasa_id, name, exam_year, class_id, exam_date)
    values (v_mid, 'প্রথম সাময়িক পরীক্ষা', extract(year from current_date)::int,
            v_class_ids[v_i], current_date - 10)
    returning id into v_exam;
    for v_j in 1..6 loop
      insert into exam_subjects (madrasa_id, exam_id, class_id, subject, full_marks, sort_order)
      values (v_mid, v_exam, v_class_ids[v_i], v_subjects[v_j], 100, v_j)
      returning id into v_sub;
      insert into marks (madrasa_id, exam_subject_id, student_id, obtained, entered_by)
      select v_mid, v_sub, s.id,
             45 + ((right(s.student_code, 2)::int * 7 + v_j * 13) % 54),
             v_muhtamim
      from students s where s.madrasa_id = v_mid and s.class_id = v_class_ids[v_i];
    end loop;
  end loop;

  -- রুটিন: প্রতি জামাতে শনি-বৃহস্পতি ৪ পিরিয়ড
  insert into routine_entries (madrasa_id, class_id, day_of_week, period_no, subject, teacher_name, time_text, sort_order)
  select v_mid, c.id, d, p,
    (array['কুরআন','আরবি','ফিকহ','বাংলা'])[p],
    'ডেমো শিক্ষক ' || p,
    (array['সকাল ৮টা','সকাল ৯টা','সকাল ১০টা','সকাল ১১টা'])[p],
    p
  from classes c, generate_series(0, 5) as d, generate_series(1, 4) as p
  where c.madrasa_id = v_mid;

  -- নোটিশ
  insert into notices (madrasa_id, title, body, is_public, notice_date) values
    (v_mid, 'নতুন শিক্ষাবর্ষে ভর্তি চলছে', 'সব জামাতে ভর্তি চলছে। অনলাইনে আবেদন করুন অথবা অফিসে যোগাযোগ করুন। (ডেমো নোটিশ)', true, current_date),
    (v_mid, 'প্রথম সাময়িক পরীক্ষার ফলাফল', 'প্রথম সাময়িক পরীক্ষার ফলাফল প্রকাশিত হয়েছে। অভিভাবকগণ লগইন করে সন্তানের ফলাফল দেখতে পারবেন। (ডেমো নোটিশ)', true, current_date - 2),
    (v_mid, 'অভিভাবক সভা', 'আগামী শুক্রবার বাদ জুমা অভিভাবক সভা অনুষ্ঠিত হবে। সবাইকে উপস্থিত থাকার অনুরোধ করা হলো। (ডেমো নোটিশ)', true, current_date - 4),
    (v_mid, 'মাসিক বেতন পরিশোধের অনুরোধ', 'মাসের ১০ তারিখের মধ্যে বেতন পরিশোধ করার অনুরোধ করা হলো। বিকাশেও পরিশোধ করা যাবে। (ডেমো নোটিশ)', true, current_date - 6);

  -- গ্যালারি (ছোট placeholder ছবি)
  insert into gallery_photos (madrasa_id, photo_data, caption, sort_order)
  select v_mid,
    'data:image/svg+xml;utf8,' || replace(replace(
      '<svg xmlns="http://www.w3.org/2000/svg" width="600" height="400"><rect width="600" height="400" fill="' || c || '"/><text x="300" y="210" font-size="42" fill="#ffffff" text-anchor="middle">Demo</text></svg>',
      '#', '%23'), ' ', '%20'),
    cap, n
  from (values (1,'#0b5d3b','মাদ্রাসা ভবন (ডেমো)'), (2,'#c9a227','ক্লাসরুম (ডেমো)'),
               (3,'#274b73','লাইব্রেরি (ডেমো)'), (4,'#07402a','খেলার মাঠ (ডেমো)'))
       as t(n, c, cap);

  -- ফাইল (ডেমো)
  insert into files (madrasa_id, category_id, title, file_url, is_public, sort_order, file_name, size_bytes)
  select v_mid, id, 'ভর্তি ফরম (ডেমো)',
    'data:text/plain;charset=utf-8,' || replace('Demo admission form - Jamia Nurul Huda Madrasa', ' ', '%20'),
    true, 1, 'admission-form-demo.txt', 48
  from categories where madrasa_id = v_mid and name = 'ভর্তি ফরম';

  -- শিক্ষক ও বেতন
  for v_i in 1..7 loop
    insert into teachers (madrasa_id, name, mobile, designation, monthly_salary, joining_date)
    values (v_mid, 'ডেমো শিক্ষক ' || v_i, '0191' || lpad(v_i::text, 7, '0'),
      (array['মুহতামিম','নায়েবে মুহতামিম','শিক্ষক','শিক্ষক','শিক্ষক','হাফেজ সাহেব','কারি সাহেব'])[v_i],
      12000 + v_i * 2000, current_date - 700)
    returning id into v_teacher;
    insert into salary_payments (madrasa_id, teacher_id, month, amount, paid_on, note, recorded_by) values
      (v_mid, v_teacher, to_char(current_date - interval '1 month', 'YYYY-MM'),
       12000 + v_i * 2000, current_date - 25, 'ডেমো বেতন', v_hisab),
      (v_mid, v_teacher, to_char(current_date, 'YYYY-MM'),
       12000 + v_i * 2000, current_date - 2, 'ডেমো বেতন', v_hisab);
  end loop;

  -- লাইব্রেরি
  for v_i in 1..8 loop
    insert into library_books (madrasa_id, title, author, total_copies)
    values (v_mid,
      (array['রিয়াদুস সালেহীন','তাফসীরে ইবনে কাসীর','সহীহ বুখারী','ফিকহুস সুন্নাহ',
             'সীরাতে ইবনে হিশাম','আরবি ব্যাকরণ','নূরানী কায়দা','আমপারা'])[v_i],
      'ডেমো লেখক', 3 + v_i)
    returning id into v_book;
    if v_i <= 4 then
      insert into book_loans (madrasa_id, book_id, student_id, borrower_name, issued_on, returned_on, due_on)
      select v_mid, v_book, id, name, current_date - 9,
             case when v_i % 2 = 0 then current_date - 2 end,
             current_date + 5
      from students where madrasa_id = v_mid
      order by student_code offset v_i limit 1;
    end if;
  end loop;

  -- ভর্তি আবেদন (অপেক্ষমাণ ডেমো) ও ছুটির আবেদন
  insert into admission_applications (madrasa_id, student_name, father_name, class_id, class_name,
    guardian_name, guardian_mobile, status)
  select v_mid, 'ডেমো আবেদনকারী ' || n, 'ডেমো অভিভাবক', v_class_ids[1], 'নূরানী',
         'ডেমো অভিভাবক', '0161' || lpad(n::text, 7, '0'), 'pending'
  from generate_series(1, 3) as n;

  insert into leave_applications (madrasa_id, student_id, from_date, to_date, reason, status)
  select v_mid, id, current_date + 1, current_date + 2, 'পারিবারিক কাজ (ডেমো)', 'pending'
  from students where madrasa_id = v_mid order by student_code limit 2;

  -- বিকাশ জমা (অপেক্ষমাণ ডেমো)
  insert into bkash_submissions (madrasa_id, student_id, amount, trx_id, status, fee_title)
  select v_mid, id, 1000, 'DEMO123456', 'pending', 'মাসিক বেতন'
  from students where madrasa_id = v_mid order by student_code limit 1;

  -- গেট SMS সেটিংস (সংযোগ ছাড়া, শুধু কাঠামো)
  insert into sms_settings (madrasa_id) values (v_mid)
  on conflict (madrasa_id) do nothing;

  -- রসিদ ক্রম পেছনে না যাক
  perform setval('fee_receipt_seq', greatest(
    (select last_value from fee_receipt_seq), v_receipt));
  perform setval('donation_receipt_seq', greatest(
    (select last_value from donation_receipt_seq), v_dreceipt));
end $$;
