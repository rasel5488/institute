-- step53: app-এর p-মোড়ক আকারের group alias
-- group_message_send(p, p_token):
--   p = {class_id, body, client_id?, reply_to_id?}
--   বিকল্প key-ও চলবে: p_class_id / jamaat_id / group_id,
--   p_body / message / text, p_client_id,
--   p_reply_to_id / reply_to
-- group_message_delete(p, p_token):
--   p = {message_id} — বিকল্প key: id / p_id / p_message_id
-- আসল কাজ ও অনুমতি যাচাই step51-এর
-- app_jamaat_send / app_jamaat_delete-এই হয়; নিয়ম বদলায়নি।
-- আবার চালালেও ক্ষতি নেই (idempotent)।

create or replace function public.group_message_send(
  p jsonb, p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_class text; v_p jsonb;
begin
  v_class := coalesce(
    nullif(p->>'class_id', ''), nullif(p->>'p_class_id', ''),
    nullif(p->>'jamaat_id', ''), nullif(p->>'group_id', ''));
  if v_class is null or v_class !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then
    raise exception 'জামাত বেছে নিন।';
  end if;
  v_p := coalesce(p, '{}'::jsonb);
  if coalesce(v_p->>'body', '') = '' then
    v_p := v_p || jsonb_build_object('body', coalesce(
      p->>'p_body', p->>'message', p->>'text', ''));
  end if;
  if coalesce(v_p->>'client_id', '') = ''
     and coalesce(p->>'p_client_id', '') <> '' then
    v_p := v_p || jsonb_build_object(
      'client_id', p->>'p_client_id');
  end if;
  if coalesce(v_p->>'reply_to_id', '') = ''
     and coalesce(p->>'p_reply_to_id', p->>'reply_to', '') <> ''
  then
    v_p := v_p || jsonb_build_object('reply_to_id',
      coalesce(p->>'p_reply_to_id', p->>'reply_to'));
  end if;
  return public.app_jamaat_send(p_token, v_class::uuid, v_p);
end $$;
grant execute on function
  public.group_message_send(jsonb, uuid)
  to anon, authenticated;

create or replace function public.group_message_delete(
  p jsonb, p_token uuid)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_id text;
begin
  v_id := coalesce(
    nullif(p->>'message_id', ''), nullif(p->>'id', ''),
    nullif(p->>'p_id', ''), nullif(p->>'p_message_id', ''));
  if v_id is null or v_id !~*
       '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then
    raise exception 'বার্তা পাওয়া যায়নি।';
  end if;
  return public.app_jamaat_delete(p_token, v_id::uuid);
end $$;
grant execute on function
  public.group_message_delete(jsonb, uuid)
  to anon, authenticated;

-- সংক্ষিপ্ত নামও একই p-মোড়ক আকারে চলবে
create or replace function public.group_send(
  p jsonb, p_token uuid)
returns jsonb language sql security definer
set search_path = public as $$
  select public.group_message_send(p, p_token)
$$;
grant execute on function
  public.group_send(jsonb, uuid)
  to anon, authenticated;

create or replace function public.group_delete(
  p jsonb, p_token uuid)
returns jsonb language sql security definer
set search_path = public as $$
  select public.group_message_delete(p, p_token)
$$;
grant execute on function
  public.group_delete(jsonb, uuid)
  to anon, authenticated;

-- PostgREST schema cache নতুন function চিনুক
notify pgrst, 'reload schema';

select 'step53' as step,
  to_regprocedure('public.group_message_send(jsonb,uuid)')
    is not null as group_message_send_p_fn,
  to_regprocedure('public.group_message_delete(jsonb,uuid)')
    is not null as group_message_delete_p_fn,
  to_regprocedure('public.group_send(jsonb,uuid)')
    is not null as group_send_p_fn,
  to_regprocedure('public.group_delete(jsonb,uuid)')
    is not null as group_delete_p_fn,
  has_function_privilege('anon',
    'public.group_message_send(jsonb,uuid)', 'execute')
    as anon_send_p,
  has_function_privilege('anon',
    'public.group_message_delete(jsonb,uuid)', 'execute')
    as anon_delete_p;
