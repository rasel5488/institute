-- step76 final pricing + coupon
alter table pathangon_payment_orders drop constraint if exists pathangon_payment_orders_billing_check;
alter table pathangon_payment_orders add constraint pathangon_payment_orders_billing_check check (billing in ('monthly','half_yearly','yearly'));
alter table pathangon_payment_orders add column if not exists coupon_code text;
alter table pathangon_payment_orders add column if not exists base_amount int;
create table if not exists pathangon_coupons(
 id uuid primary key default gen_random_uuid(), code text unique not null,
 package text check(package in ('small','medium','large')),
 expires_at timestamptz not null, max_uses int not null default 1 check(max_uses>0),
 used_count int not null default 0, active boolean not null default true,
 created_at timestamptz not null default now());
alter table pathangon_coupons enable row level security;
revoke all on pathangon_coupons from public,anon,authenticated;
create or replace function public.suggested_package(p_count int) returns text language sql immutable as $$ select case when p_count is null then null when p_count<=200 then 'small' when p_count<=500 then 'medium' else 'large' end $$;
create or replace function payment_package_amount(p_package text,p_billing text) returns int language sql immutable as $$ select case
 when p_package='small' and p_billing='monthly' then 625 when p_package='small' and p_billing='half_yearly' then 3563 when p_package='small' and p_billing='yearly' then 6750
 when p_package='medium' and p_billing='monthly' then 930 when p_package='medium' and p_billing='half_yearly' then 5301 when p_package='medium' and p_billing='yearly' then 10044
 when p_package='large' and p_billing='monthly' then 1425 when p_package='large' and p_billing='half_yearly' then 8123 when p_package='large' and p_billing='yearly' then 15390 end $$;
create or replace function payment_coupon_amount(p_package text,p_billing text) returns int language sql immutable as $$ select case
 when p_package='small' and p_billing='monthly' then 499 when p_package='small' and p_billing='half_yearly' then 2844 when p_package='small' and p_billing='yearly' then 5389
 when p_package='medium' and p_billing='monthly' then 699 when p_package='medium' and p_billing='half_yearly' then 3984 when p_package='medium' and p_billing='yearly' then 7549
 when p_package='large' and p_billing='monthly' then 999 when p_package='large' and p_billing='half_yearly' then 5694 when p_package='large' and p_billing='yearly' then 10789 end $$;
create or replace function payment_coupon_check(p_code text,p_package text,p_billing text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c pathangon_coupons; v_code text:=upper(trim(coalesce(p_code,'')));
begin
 if payment_package_amount(p_package,p_billing) is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 select * into c from pathangon_coupons where code=v_code;
 if c.id is null or not c.active then return jsonb_build_object('ok',false,'message_bn','Coupon ঠিক নয়।'); end if;
 if c.expires_at<=now() then return jsonb_build_object('ok',false,'message_bn','Coupon-এর মেয়াদ শেষ।'); end if;
 if c.used_count>=c.max_uses then return jsonb_build_object('ok',false,'message_bn','Coupon ব্যবহার শেষ।'); end if;
 if c.package is not null and c.package<>p_package then return jsonb_build_object('ok',false,'message_bn','এই coupon এই package-এর জন্য নয়।'); end if;
 return jsonb_build_object('ok',true,'code',c.code,'amount',payment_coupon_amount(p_package,p_billing),'base_amount',payment_package_amount(p_package,p_billing),'expires_at',c.expires_at,'message_bn','Coupon চালু হয়েছে।');
end $$;
grant execute on function payment_coupon_check(text,text,text) to anon,authenticated;
create or replace function payment_insert_order(p_institution_id uuid,p_institution_name text,p_contact text,p_phone text,p_package text,p_billing text,p_product text,p_order_type text,p_public_code text,p_coupon text default null)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_base int:=payment_package_amount(p_package,p_billing); v_amount int; v_code text; v_id uuid; v_alphabet text:='ABCDEFGHJKMNPQRSTUVWXYZ23456789'; i int; v_coupon text:=upper(trim(coalesce(p_coupon,''))); c pathangon_coupons;
begin
 if v_base is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 v_amount:=v_base;
 if v_coupon<>'' then
  select * into c from pathangon_coupons where code=v_coupon for update;
  if c.id is null or not c.active or c.expires_at<=now() or c.used_count>=c.max_uses or (c.package is not null and c.package<>p_package) then raise exception 'Coupon ঠিক নয় বা মেয়াদ শেষ।'; end if;
  v_amount:=payment_coupon_amount(p_package,p_billing);
 end if;
 if p_institution_id is not null then
  declare v_students int; v_needed text; v_rank int:=case p_package when 'small' then 1 when 'medium' then 2 else 3 end; v_need_rank int;
  begin
   select greatest((select count(*) from students st where st.madrasa_id=p_institution_id and st.is_active),coalesce(m.student_count,0)) into v_students from madrasas m where m.id=p_institution_id;
   v_needed:=suggested_package(v_students); v_need_rank:=case v_needed when 'small' then 1 when 'medium' then 2 else 3 end;
   if v_students is not null and v_rank<v_need_rank then raise exception 'আপনার প্রতিষ্ঠানে ছাত্রসংখ্যা % জন — বড় প্যাকেজ বেছে নিন।',v_students; end if;
  end;
 end if;
 for attempt in 1..20 loop
  v_code:='PA-'; for i in 1..6 loop v_code:=v_code||substr(v_alphabet,1+(get_byte(gen_random_bytes(1),0)%length(v_alphabet)),1); end loop;
  begin
   insert into pathangon_payment_orders(order_code,institution_id,institution_name,contact_name,phone,package,billing,product,order_type,amount,base_amount,coupon_code)
   values(v_code,p_institution_id,p_institution_name,p_contact,p_phone,p_package,p_billing,p_product,p_order_type,v_amount,v_base,nullif(v_coupon,'')) returning id into v_id; exit;
  exception when unique_violation then v_id:=null; end;
 end loop;
 if v_id is null then raise exception 'অর্ডার তৈরি করা যায়নি। আবার চেষ্টা করুন।'; end if;
 if c.id is not null then update pathangon_coupons set used_count=used_count+1 where id=c.id; end if;
 return jsonb_build_object('order_id',v_id,'order_code',v_code,'amount',v_amount,'base_amount',v_base,'coupon_code',nullif(v_coupon,''),'package',p_package,'billing',p_billing,'product',p_product,'order_type',p_order_type,'institution_id',p_institution_id,'public_code',p_public_code,'status','created','message_bn',payment_status_message('created'));
end $$;
revoke execute on function payment_insert_order(uuid,text,text,text,text,text,text,text,text,text) from public,anon,authenticated;
-- old 9-arg callers
create or replace function payment_insert_order(p_institution_id uuid,p_institution_name text,p_contact text,p_phone text,p_package text,p_billing text,p_product text,p_order_type text,p_public_code text)
returns jsonb language sql security definer set search_path=public,extensions as $$ select payment_insert_order(p_institution_id,p_institution_name,p_contact,p_phone,p_package,p_billing,p_product,p_order_type,p_public_code,null) $$;
revoke execute on function payment_insert_order(uuid,text,text,text,text,text,text,text,text) from public,anon,authenticated;
create or replace function payment_apply_subscription(p_order_id uuid)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare
  o pathangon_payment_orders;
  v_today date := (now() at time zone 'Asia/Dhaka')::date;
  v_until date;
begin
  select * into o from pathangon_payment_orders
   where id = p_order_id for update;
  if o.id is null or o.order_type <> 'renewal'
     or o.institution_id is null
     or o.subscription_applied_at is not null
     or o.status not in ('matched', 'approved') then
    return;
  end if;
  if coalesce(o.is_test, false)
     or exists (select 1 from pathangon_payment_sms s
                 where s.id = o.matched_sms_id
                   and coalesce(s.is_test, false)) then
    return;
  end if;
  update madrasas
     set subscription_until =
           (greatest(v_today, coalesce(subscription_until, v_today))
            + case o.billing when 'yearly' then interval '1 year' when 'half_yearly' then interval '6 months' else interval '1 month' end)::date,
         subscription_status = 'active',
         is_trial = false,
         activation_status = 'live',
         -- step72: website চালু/বন্ধ শুধু প্রথম activation-এ
         -- product অনুযায়ী বসবে; live প্রতিষ্ঠানের renewal
         -- (public হলেও) website_enabled বদলাতে পারবে না।
         website_enabled = case
           when coalesce(activation_status, 'live')
                  = 'payment_pending'
           then o.product in ('website', 'both')
           else website_enabled end
   where id = o.institution_id
   returning subscription_until into v_until;
  if v_until is null then
    return;
  end if;
  update pathangon_payment_orders
     set subscription_applied_at = now(),
         subscription_extended_until = v_until,
         updated_at = now()
   where id = o.id;
end $$;

revoke execute on function payment_apply_subscription(uuid) from public,anon,authenticated;
drop function if exists payment_create_order(text,text,text,text,text,text,text);
create or replace function payment_create_order(p_institution text,p_contact text,p_phone text,p_package text,p_billing text,p_product text default 'both',p_institution_code text default null,p_coupon text default null)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_institution text:=trim(coalesce(p_institution,'')); v_contact text:=trim(coalesce(p_contact,'')); v_phone text:=payment_normalize_number(p_phone); v_package text:=lower(trim(coalesce(p_package,''))); v_billing text:=lower(trim(coalesce(p_billing,''))); v_product text:=lower(trim(coalesce(nullif(p_product,''),'both'))); v_code text:=upper(trim(coalesce(p_institution_code,''))); m madrasas;
begin
 if v_code<>'' then select * into m from madrasas where public_code=v_code; if m.id is null then raise exception 'প্রতিষ্ঠানের আইডি ঠিক নয়।'; end if; v_institution:=m.name; end if;
 if v_institution='' or length(v_institution)>200 then raise exception 'প্রতিষ্ঠানের নাম দিন।'; end if;
 if v_contact='' or length(v_contact)>200 then raise exception 'যোগাযোগের ব্যক্তির নাম দিন।'; end if;
 if v_phone is null then raise exception 'সঠিক মোবাইল নম্বর দিন।'; end if;
 if payment_package_amount(v_package,v_billing) is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 if v_product not in ('website','app','both') then raise exception 'পণ্য ঠিক বেছে নিন।'; end if;
 return payment_insert_order(m.id,v_institution,v_contact,v_phone,v_package,v_billing,v_product,case when m.id is not null then 'renewal' else 'new' end,m.public_code,p_coupon);
end $$;
grant execute on function payment_create_order(text,text,text,text,text,text,text,text) to anon,authenticated;
drop function if exists admin_payment_create_order(uuid,text,text,text);
create or replace function admin_payment_create_order(p_token uuid,p_package text,p_billing text,p_product text default 'both',p_coupon text default null)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare a admin_users; m madrasas; v_package text:=lower(trim(coalesce(p_package,''))); v_billing text:=lower(trim(coalesce(p_billing,''))); v_product text:=lower(trim(coalesce(nullif(p_product,''),'both'))); v_phone text;
begin
 a:=require_admin(p_token,array['muhtamim']); if a.madrasa_id is null then raise exception 'এই কাজের অনুমতি আপনার নেই।'; end if;
 select * into m from madrasas where id=a.madrasa_id; if m.id is null then raise exception 'প্রতিষ্ঠান পাওয়া যায়নি।'; end if;
 if payment_package_amount(v_package,v_billing) is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 if v_product not in ('website','app','both') then raise exception 'পণ্য ঠিক বেছে নিন।'; end if;
 select payment_normalize_number(phone) into v_phone from institution_settings where madrasa_id=m.id;
 return payment_insert_order(m.id,m.name,coalesce(nullif(trim(a.display_name),''),a.username),v_phone,v_package,v_billing,v_product,'renewal',m.public_code,p_coupon);
end $$;
grant execute on function admin_payment_create_order(uuid,text,text,text,text) to anon,authenticated;
create or replace function super_coupon_list(p_token uuid) returns jsonb language plpgsql stable security definer set search_path=public,extensions as $$
declare a admin_users; begin a:=require_admin(p_token,array['super_admin']);
 return coalesce((select jsonb_agg(to_jsonb(c) order by c.created_at desc) from pathangon_coupons c),'[]'::jsonb); end $$;
grant execute on function super_coupon_list(uuid) to anon,authenticated;
create or replace function super_coupon_create(p_token uuid,p_code text,p_package text,p_expires_at timestamptz,p_max_uses int default 1) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare a admin_users; c pathangon_coupons; v_code text:=upper(trim(coalesce(p_code,'')));
begin a:=require_admin(p_token,array['super_admin']);
 if v_code !~ '^[A-Z0-9-]{4,32}$' then raise exception 'Coupon code ৪-৩২ অক্ষরের দিন।'; end if;
 if p_package is not null and p_package not in ('small','medium','large') then raise exception 'Package ঠিক নয়।'; end if;
 if p_expires_at is null or p_expires_at<=now() then raise exception 'মেয়াদ ভবিষ্যতের তারিখ দিন।'; end if;
 insert into pathangon_coupons(code,package,expires_at,max_uses) values(v_code,p_package,p_expires_at,greatest(1,coalesce(p_max_uses,1))) returning * into c;
 return to_jsonb(c); exception when unique_violation then raise exception 'এই coupon code আগেই আছে।'; end $$;
grant execute on function super_coupon_create(uuid,text,text,timestamptz,int) to anon,authenticated;
create or replace function super_coupon_set_active(p_token uuid,p_id uuid,p_active boolean) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare a admin_users; c pathangon_coupons; begin a:=require_admin(p_token,array['super_admin']);
 update pathangon_coupons set active=p_active where id=p_id returning * into c; if c.id is null then raise exception 'Coupon পাওয়া যায়নি।'; end if; return to_jsonb(c); end $$;
grant execute on function super_coupon_set_active(uuid,uuid,boolean) to anon,authenticated;
select payment_package_amount('small','monthly')=625 as basic_base, payment_coupon_amount('small','monthly')=499 as basic_coupon,
 payment_package_amount('medium','half_yearly')=5301 as standard_half, payment_coupon_amount('large','yearly')=10789 as pro_year_coupon,
 suggested_package(500)='medium' as limit500, suggested_package(501)='large' as limit501,
 exists(select 1 from pg_proc where proname='super_coupon_create') as super_coupon;
