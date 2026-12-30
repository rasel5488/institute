-- step65: ছাত্র তালিকা হালকা + pagination।
-- admin_students_page: photo ছাড়া হালকা field, class/search filter,
-- limit/offset, total count, has_more। include_photo=true হলেই photo আসে।
-- admin_student_detail: একজন ছাত্রের পুরো তথ্য (সম্পাদনা/ID কার্ডের জন্য)।
-- পুরনো admin_list_students অক্ষত (app-এর পুরনো version চলবে)।
create or replace function public.admin_students_page(
  p_token uuid, p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  v_search text := trim(coalesce(p->>'search', ''));
  v_class_id uuid;
  v_limit int := least(greatest(case when coalesce(p->>'limit','') ~ '^[0-9]+$'
      then (p->>'limit')::int else 50 end, 1), 200);
  v_offset int := greatest(case when coalesce(p->>'offset','') ~ '^[0-9]+$'
      then (p->>'offset')::int else 0 end, 0);
  v_photo boolean := coalesce(p->>'include_photo','') in ('true','t','1');
  v_total bigint;
  v_rows jsonb;
begin
  a := require_admin(p_token);
  if coalesce(p->>'class_id', '') ~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_class_id := (p->>'class_id')::uuid;
  end if;
  with filtered as (
    select st.*, c.name as c_name, c.section as c_section,
           c.sort_order as c_sort
      from public.students st
      left join public.classes c on c.id = st.class_id
     where st.madrasa_id = a.madrasa_id
       and (v_class_id is null or st.class_id = v_class_id)
       and (a.role <> 'teacher' or exists (
         select 1 from public.teacher_classes tc
          where tc.admin_user_id = a.id and tc.class_id = st.class_id))
       and (v_search = '' or st.name ilike '%'||v_search||'%'
            or st.student_code ilike '%'||v_search||'%'
            or st.roll_no ilike '%'||v_search||'%'
            or st.guardian_mobile ilike '%'||v_search||'%'
            or st.guardian_name ilike '%'||v_search||'%')
  ), page as (
    select * from filtered
     order by c_sort nulls last, roll_no, name
     limit v_limit offset v_offset
  )
  select (select count(*) from filtered),
         coalesce((select jsonb_agg(jsonb_build_object(
           'id', pg.id, 'student_code', pg.student_code, 'name', pg.name,
           'roll_no', pg.roll_no, 'class_id', pg.class_id,
           'is_active', pg.is_active,
           'guardian_name', pg.guardian_name,
           'guardian_mobile', pg.guardian_mobile,
           'has_pin', pg.guardian_pin_hash is not null,
           'has_photo', coalesce(pg.photo_data, '') <> '',
           'photo_data', case when v_photo then pg.photo_data else null end,
           'class_name', coalesce(pg.c_name,'') ||
             case when coalesce(pg.c_section,'') <> ''
                  then ' ('||pg.c_section||')' else '' end)
           order by pg.c_sort nulls last, pg.roll_no, pg.name)
           from page pg), '[]'::jsonb)
    into v_total, v_rows;
  return jsonb_build_object(
    'ok', true, 'total', v_total, 'limit', v_limit, 'offset', v_offset,
    'has_more', v_offset + jsonb_array_length(v_rows) < v_total,
    'students', v_rows);
end $$;

create or replace function public.admin_student_detail(
  p_token uuid, p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer
set search_path = public, extensions as $$
declare
  a public.admin_users;
  v_id uuid;
  v_row jsonb;
begin
  a := require_admin(p_token);
  if coalesce(p->>'student_id', p->>'id', '') !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return jsonb_build_object('ok', false, 'error', 'শিক্ষার্থী পাওয়া যায়নি।');
  end if;
  v_id := coalesce(p->>'student_id', p->>'id')::uuid;
  select jsonb_build_object(
      'id', st.id, 'student_code', st.student_code, 'name', st.name,
      'father_name', st.father_name, 'mother_name', st.mother_name,
      'class_id', st.class_id, 'roll_no', st.roll_no,
      'date_of_birth', st.date_of_birth, 'blood_group', st.blood_group,
      'guardian_name', st.guardian_name,
      'guardian_mobile', st.guardian_mobile,
      'address', st.address, 'photo_data', st.photo_data,
      'card_expiry', st.card_expiry, 'is_active', st.is_active,
      'admission_fee', st.admission_fee, 'monthly_fee', st.monthly_fee,
      'has_pin', st.guardian_pin_hash is not null,
      'class_name', coalesce(c.name,'') ||
        case when coalesce(c.section,'') <> ''
             then ' ('||c.section||')' else '' end)
    into v_row
    from public.students st
    left join public.classes c on c.id = st.class_id
   where st.id = v_id and st.madrasa_id = a.madrasa_id
     and (a.role <> 'teacher' or exists (
       select 1 from public.teacher_classes tc
        where tc.admin_user_id = a.id and tc.class_id = st.class_id));
  if v_row is null then
    return jsonb_build_object('ok', false, 'error', 'শিক্ষার্থী পাওয়া যায়নি।');
  end if;
  return jsonb_build_object('ok', true, 'student', v_row);
end $$;

revoke execute on function public.admin_students_page(uuid, jsonb) from public;
revoke execute on function public.admin_student_detail(uuid, jsonb) from public;
grant execute on function public.admin_students_page(uuid, jsonb)
  to anon, authenticated;
grant execute on function public.admin_student_detail(uuid, jsonb)
  to anon, authenticated;

select 'step65_students_page' as step,
  to_regprocedure('public.admin_students_page(uuid,jsonb)') is not null
    as students_page_ok,
  to_regprocedure('public.admin_student_detail(uuid,jsonb)') is not null
    as student_detail_ok,
  to_regprocedure('public.admin_list_students(uuid,text,boolean)') is not null
    as old_rpc_kept,
  pg_get_functiondef('public.admin_students_page(uuid,jsonb)'::regprocedure)
    like '%include_photo%' as photo_opt_in;
