-- ============================================================
-- ধাপ ১৯: pathangon.com/<slug> routing-এর জন্য সংরক্ষিত slug নিষেধ
-- দোকানের নিজের পেজ/ফাইলের নাম (school, payment, preview-* ইত্যাদি)
-- প্রতিষ্ঠানের slug হলে ওই ঠিকানায় প্রতিষ্ঠান পাওয়া যাবে না,
-- তাই ডেটাবেসেই বাধা। idempotent: আবার চালালেও ক্ষতি নেই।
-- ============================================================

alter table madrasas drop constraint if exists madrasas_slug_not_reserved;
alter table madrasas add constraint madrasas_slug_not_reserved
  check (slug not in ('school', 'madrasa', 'id-card', 'payment', 'preview', 'super-admin', 'api', 'images', 'css', 'js', 'fonts', 'img', 'assets', 'admin', 'superadmin', 'porichalona', 'index', 'robots', 'sitemap', 'favicon', 'config', 'app', 'style', 'voice', 'lang', 'lang-dict', 'id-cards', 'login', 'register', 'about', 'contact', 'help', 'support', 'www', 'mail', 'ftp', 'blog', 'news', 'shop', 'store', 'pricing', 'packages', 'features', 'templates', 'template', 'demo', 'sample', 'namuna', 'test', 'pathangon', 'institute', 'account', 'accounts', 'dashboard', 'super', 'guardian', 'teacher', 'student', 'students', 'admission', 'notice', 'notices', 'gallery', 'routine', 'result', 'results', 'exam', 'exams', 'library', 'donation', 'zakat', 'fee', 'fees', 'attendance', 'settings', 'profile', 'home', 'main', 'public', 'private', 'static', 'media', 'files', 'file', 'upload', 'uploads', 'download', 'downloads', 'vercel')
         and slug not like 'preview-%');

-- যাচাই: constraint আছে কিনা
select conname from pg_constraint where conname = 'madrasas_slug_not_reserved';
