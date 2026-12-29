-- step52: app-এর group RPC নামের alias (step51-এর একই আকার/নিয়ম)
create or replace function public.group_messages(
  p_token uuid, p_class_id uuid,
  p_before_id uuid default null, p_limit int default 50)
returns jsonb language sql stable security definer
set search_path = public as $$
  select public.app_jamaat_messages(
    p_token, p_class_id, p_before_id, p_limit)
$$;
grant execute on function
  public.group_messages(uuid, uuid, uuid, int)
  to anon, authenticated;

create or replace function public.group_message_send(
  p_token uuid, p_class_id uuid, p jsonb)
returns jsonb language sql security definer
set search_path = public as $$
  select public.app_jamaat_send(p_token, p_class_id, p)
$$;
grant execute on function
  public.group_message_send(uuid, uuid, jsonb)
  to anon, authenticated;

create or replace function public.group_message_delete(
  p_token uuid, p_message_id uuid)
returns jsonb language sql security definer
set search_path = public as $$
  select public.app_jamaat_delete(p_token, p_message_id)
$$;
grant execute on function
  public.group_message_delete(uuid, uuid)
  to anon, authenticated;

-- সংক্ষিপ্ত নামও একই কাজ করবে
create or replace function public.group_send(
  p_token uuid, p_class_id uuid, p jsonb)
returns jsonb language sql security definer
set search_path = public as $$
  select public.group_message_send(p_token, p_class_id, p)
$$;
grant execute on function
  public.group_send(uuid, uuid, jsonb)
  to anon, authenticated;

create or replace function public.group_delete(
  p_token uuid, p_message_id uuid)
returns jsonb language sql security definer
set search_path = public as $$
  select public.group_message_delete(p_token, p_message_id)
$$;
grant execute on function
  public.group_delete(uuid, uuid)
  to anon, authenticated;

select 'step52' as step,
  to_regprocedure('public.group_messages(uuid,uuid,uuid,int)')
    is not null as group_messages_fn,
  to_regprocedure('public.group_message_send(uuid,uuid,jsonb)')
    is not null as group_message_send_fn,
  to_regprocedure('public.group_message_delete(uuid,uuid)')
    is not null as group_message_delete_fn,
  to_regprocedure('public.group_send(uuid,uuid,jsonb)')
    is not null as group_send_fn,
  to_regprocedure('public.group_delete(uuid,uuid)')
    is not null as group_delete_fn,
  has_function_privilege('anon',
    'public.group_messages(uuid,uuid,uuid,int)', 'execute')
    as anon_messages,
  has_function_privilege('anon',
    'public.group_message_send(uuid,uuid,jsonb)', 'execute')
    as anon_send,
  has_function_privilege('anon',
    'public.group_message_delete(uuid,uuid)', 'execute')
    as anon_delete;
