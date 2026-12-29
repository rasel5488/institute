-- ============================================================
-- step43: shared হাজিরা ভয়েসের status সারানো
-- step42-তে সব প্রতিষ্ঠান shared/v2/*.wav-এ গেল, কিন্তু
-- endpoint শুধু ডাক দেওয়া প্রতিষ্ঠানের সারি ready করত।
-- ফাইল তৈরি হয়ে গেলেও (2026-12-29 10:45 Dhaka-তে দুটোই
-- তৈরি, যাচাই করা) বাকি প্রতিষ্ঠানের সারি pending থেকে
-- যাওয়ায় অ্যাপ "ভয়েস ফাইল পাওয়া যায়নি" দেখাচ্ছিল।
-- এই step: storage-এ ফাইল সত্যিই থাকলেই ওই path-এর সব
-- pending/failed সারি ready। ফাইল না থাকলে কিছু বদলায় না।
-- endpoint-ও ঠিক করা হয়েছে (markPathReady) যাতে ভবিষ্যতে
-- এক path ready হলে সব প্রতিষ্ঠান একসঙ্গে ready হয়।
-- ============================================================

update hajira_voice_files f
   set status = 'ready', error = '',
       generated_at = coalesce(f.generated_at, now()),
       updated_at = now()
 where f.status in ('pending', 'failed')
   and exists (select 1 from storage.objects o
                where o.bucket_id = 'hajira-voice'
                  and o.name = f.storage_path);

-- যাচাই: ফাইল থাকা path-এ pending/failed আর নেই;
-- shared দুই ফাইল storage-এ আছে কিনা আলাদা করে দেখা।
select 'step43' as step,
  exists (select 1 from storage.objects
           where bucket_id = 'hajira-voice'
             and name = 'shared/v2/present.wav')
    as present_file,
  exists (select 1 from storage.objects
           where bucket_id = 'hajira-voice'
             and name = 'shared/v2/absent.wav')
    as absent_file,
  not exists (select 1 from hajira_voice_files f
               where f.status in ('pending', 'failed')
                 and exists (select 1 from storage.objects o
                              where o.bucket_id = 'hajira-voice'
                                and o.name = f.storage_path))
    as no_stale_pending;
