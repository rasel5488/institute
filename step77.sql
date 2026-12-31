-- step77 pricing 550/780/1390, coupon percent super admin sets
alter table pathangon_coupons add column if not exists discount_percent int not null default 10 check(discount_percent between 1 and 90);
alter table pathangon_coupons alter column max_uses drop not null;
alter table pathangon_coupons drop constraint if exists pathangon_coupons_max_uses_check;
alter table pathangon_coupons add constraint pathangon_coupons_max_uses_check check(max_uses is null or max_uses>0);
create or replace function payment_package_amount(p_package text,p_billing text) returns int language sql immutable as $$ select case
 when p_package='small' and p_billing='monthly' then 550 when p_package='small' and p_billing='half_yearly' then 3135 when p_package='small' and p_billing='yearly' then 5940
 when p_package='medium' and p_billing='monthly' then 780 when p_package='medium' and p_billing='half_yearly' then 4446 when p_package='medium' and p_billing='yearly' then 8424
 when p_package='large' and p_billing='monthly' then 1390 when p_package='large' and p_billing='half_yearly' then 7923 when p_package='large' and p_billing='yearly' then 15012 end $$;
drop function if exists payment_coupon_amount(text,text);
create or replace function payment_coupon_amount(p_package text,p_billing text,p_percent int) returns int language sql immutable as $$ select round(payment_package_amount(p_package,p_billing)*(100-least(90,greatest(1,coalesce(p_percent,10))))/100.0)::int $$;
create or replace function payment_coupon_check(p_code text,p_package text,p_billing text) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c pathangon_coupons; v_code text:=upper(trim(coalesce(p_code,'')));
begin
 if payment_package_amount(p_package,p_billing) is null then raise exception 'প্যাকেজ ও মেয়াদ ঠিক বেছে নিন।'; end if;
 select * into c from pathangon_coupons where code=v_code;
 if c.id is null or not c.active then return jsonb_build_object('ok',false,'message_bn','Coupon ঠিক নয়।'); end if;
 if c.expires_at<=now() then return jsonb_build_object('ok',false,'message_bn','Coupon-এর মেয়াদ শেষ।'); end if;
 if c.max_uses is not null and c.used_count>=c.max_uses then return jsonb_build_object('ok',false,'message_bn','Coupon ব্যবহার শেষ।'); end if;
 if c.package is not null and c.package<>p_package then return jsonb_build_object('ok',false,'message_bn','এই coupon এই package-এর জন্য নয়।'); end if;
 return jsonb_build_object('ok',true,'code',c.code,'amount',payment_coupon_amount(p_package,p_billing,c.discount_percent),'discount_percent',c.discount_percent,'base_amount',payment_package_amount(p_package,p_billing),'expires_at',c.expires_at,'message_bn','Coupon চালু হয়েছে।');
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
  if c.id is null or not c.active or c.expires_at<=now() or (c.max_uses is not null and c.used_count>=c.max_uses) or (c.package is not null and c.package<>p_package) then raise exception 'Coupon ঠিক নয় বা মেয়াদ শেষ।'; end if;
  v_amount:=payment_coupon_amount(p_package,p_billing,c.discount_percent);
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
drop function if exists super_coupon_create(uuid,text,text,timestamptz,int);
create or replace function super_coupon_create(p_token uuid,p_code text,p_package text,p_expires_at timestamptz,p_max_uses int default null,p_discount_percent int default 10) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare a admin_users; c pathangon_coupons; v_code text:=upper(trim(coalesce(p_code,'')));
begin a:=require_admin(p_token,array['super_admin']);
 if v_code !~ '^[A-Z0-9-]{4,32}$' then raise exception 'Coupon code ৪-৩২ অক্ষরের দিন।'; end if;
 if p_package is not null and p_package not in ('small','medium','large') then raise exception 'Package ঠিক নয়।'; end if;
 if p_expires_at is null or p_expires_at<=now() then raise exception 'মেয়াদ ভবিষ্যতের তারিখ দিন।'; end if;
 if coalesce(p_discount_percent,0) not between 1 and 90 then raise exception 'ছাড় ১-৯০%% এর মধ্যে দিন।'; end if;
 insert into pathangon_coupons(code,package,expires_at,max_uses,discount_percent) values(v_code,p_package,p_expires_at,case when coalesce(p_max_uses,0)>0 then p_max_uses else null end,p_discount_percent) returning * into c;
 return to_jsonb(c); exception when unique_violation then raise exception 'এই coupon code আগেই আছে।'; end $$;
grant execute on function super_coupon_create(uuid,text,text,timestamptz,int,int) to anon,authenticated;
select payment_package_amount('small','monthly')=550 as basic_base, payment_package_amount('medium','half_yearly')=4446 as standard_half,
 payment_package_amount('large','yearly')=15012 as pro_year, payment_coupon_amount('small','monthly',10)=495 as coupon_pct,
 exists(select 1 from information_schema.columns where table_name='pathangon_coupons' and column_name='discount_percent') as pct_col;
