-- ============================================================
-- step66: জামাত গ্রুপ বার্তা ৭ দিনে physical auto-delete
-- তারিখ: ২০২৬-১২-৩০।
-- নির্ভরতা: step51 (গ্রুপ টেবিল), step54 (pg_cron চালু)।
--
-- নিয়ম (HM): গ্রুপ বার্তা ৭ দিনের বেশি থাকে না। এতদিন শুধু
-- soft-delete ছিল (deleted_at), পুরোনো বার্তা database-এ
-- থেকে যেত। এখন প্রতিদিনের cron job ৭ দিনের পুরোনো বার্তা
-- সত্যিকারভাবে মুছে ফেলবে (physical delete)।
--  * reply reference: নতুন বার্তা পুরোনো বার্তার উত্তর হলে
--    reply_to_id null হয়ে যাবে (FK-তেও on delete set null
--    আছে; এখানে আগেই স্পষ্ট করে null করা হয়) — নতুন বার্তা
--    নিজে মুছবে না, শুধু পুরোনো reference ছিন্ন হবে।
--  * reads: ৭ দিনের বেশি পুরোনো last_read_at সারিও মুছবে।
--    বাকি বার্তা সব ৭ দিনের ভেতরের, তাই unread হিসাব ঠিক
--    থাকবে (অনেকদিন না পড়লে বাকি সবই unread — সঠিক)।
--  * soft-delete করা (deleted_at) বার্তাও ৭ দিন হলে মুছবে।
--  * cron: প্রতিদিন ১৮:২০ UTC = রাত ০০:২০ (Asia/Dhaka)।
--  * বসানোর সময় একবার সঙ্গে সঙ্গে চালানো হয়, যাতে আগের
--    জমে থাকা ৭ দিনের পুরোনো বার্তা তখনই পরিষ্কার হয়।
-- আবার চালালেও ক্ষতি নেই (idempotent)।
-- ============================================================

-- cleanup-এর জন্য created_at index (class index আলাদা আছে)
create index if not exists jamaat_group_messages_created_idx
  on public.jamaat_group_messages (created_at);

create or replace function public.jamaat_group_cleanup_old()
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v_cutoff timestamptz := now() - interval '7 days';
  v_replies int; v_messages int; v_reads int;
begin
  -- নতুন বার্তার reply reference পুরোনো বার্তা থেকে ছিন্ন করা
  update public.jamaat_group_messages m
     set reply_to_id = null
   where m.reply_to_id is not null
     and m.created_at >= v_cutoff
     and exists (select 1 from public.jamaat_group_messages old
                  where old.id = m.reply_to_id
                    and old.created_at < v_cutoff);
  get diagnostics v_replies = row_count;

  -- ৭ দিনের পুরোনো বার্তা physical delete
  delete from public.jamaat_group_messages
   where created_at < v_cutoff;
  get diagnostics v_messages = row_count;

  -- ৭ দিনের বেশি পুরোনো read-চিহ্ন delete
  delete from public.jamaat_group_reads
   where last_read_at < v_cutoff;
  get diagnostics v_reads = row_count;

  return jsonb_build_object(
    'ok', true,
    'cutoff', v_cutoff,
    'replies_detached', v_replies,
    'deleted_messages', v_messages,
    'deleted_reads', v_reads);
end $$;
revoke execute on function public.jamaat_group_cleanup_old()
  from public, anon, authenticated;
grant execute on function public.jamaat_group_cleanup_old()
  to service_role;

-- ---------- প্রতিদিনের cron job (idempotent) ----------
-- ১৮:২০ UTC = ০০:২০ Asia/Dhaka। pg_cron না থাকলে বাদ
-- (step54-এ pg_cron চালু করা আছে)।
do $$
begin
  if to_regclass('cron.job') is null then
    raise notice 'pg_cron নেই: group cleanup cron বসেনি, extension চালু করে step66 আবার চালান';
    return;
  end if;
  begin
    execute 'select cron.unschedule(jobid) from cron.job'
         || ' where jobname = $1'
      using 'pathangon_group_cleanup';
    execute 'select cron.schedule($1, $2, $3)'
      using 'pathangon_group_cleanup', '20 18 * * *',
            'select public.jamaat_group_cleanup_old()';
  exception when others then
    raise notice 'group cleanup cron বসেনি (%): pg_cron চালু আছে কিনা দেখে step66 আবার চালান', sqlerrm;
  end;
end $$;

-- ---------- বসানোর সময় একবার পরিষ্কার ----------
do $$
declare v jsonb;
begin
  v := public.jamaat_group_cleanup_old();
  raise notice 'step66 প্রথম cleanup: %', v;
end $$;

-- ---------- যাচাই: সব true হতে হবে ----------
select 'step66_group_auto_delete' as step,
  to_regprocedure('public.jamaat_group_cleanup_old()') is not null
    as cleanup_fn_ok,
  exists (select 1 from pg_indexes
           where schemaname = 'public'
             and indexname = 'jamaat_group_messages_created_idx')
    as created_idx_ok,
  exists (select 1 from cron.job
           where jobname = 'pathangon_group_cleanup'
             and schedule = '20 18 * * *' and active)
    as cron_job_ok,
  not has_function_privilege('anon',
    'public.jamaat_group_cleanup_old()', 'execute')
    as anon_blocked,
  not exists (select 1 from public.jamaat_group_messages
               where created_at < now() - interval '7 days')
    as no_old_messages,
  not exists (select 1 from public.jamaat_group_reads
               where last_read_at < now() - interval '7 days')
    as no_old_reads;
