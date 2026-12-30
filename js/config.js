// ============================================================
// শুধু এই ফাইলটাতেই ব্যাকএন্ডের তথ্য থাকে।
// নতুন Supabase প্রজেক্টে গেলে এখানে নতুন URL আর anon key বসালেই হবে।
// (Supabase ড্যাশবোর্ড → Project Settings → API থেকে পাবেন)
// ============================================================
window.APP_CONFIG = {
  SUPABASE_URL: "https://tqrtftnqtpiawfcqqgqz.supabase.co",        // যেমন: https://xxxxxxxx.supabase.co
  SUPABASE_ANON_KEY: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRxcnRmdG5xdHBpYXdmY3FxZ3F6Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc3NzI0MjAsImV4cCI6MjExMzM0ODQyMH0.3f9ZK-FQ-hglFMCzmdf4rBBNPiVCT6QUreAQO342tkU",   // anon / public key
  MADRASA_SLUG: "jamia-nurul-huda",  // এই সাইট কোন মাদ্রাসার
  paymentBkashNumber: "01773622548",  // পাঠাঙ্গন সাবস্ক্রিপশন পেমেন্টের নম্বর — বিকাশ ও নগদ দুটোতেই একই নম্বর (এক জায়গায়); খালি থাকলে রিনিউতে "নম্বর শীঘ্রই জানানো হবে" দেখাবে
};
