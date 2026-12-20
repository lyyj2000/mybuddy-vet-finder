-- Staged migration; not applied to production.
begin;
create table public.click_connect_disconnection_history (
 id bigint generated always as identity primary key,
 actor_user_id uuid not null,
 target_user_id uuid not null,
 action text not null check (action in ('disconnect','reconnect')),
 occurred_at timestamptz not null default now(),
 check (actor_user_id <> target_user_id)
);
alter table public.click_connect_disconnection_history enable row level security;
revoke all on public.click_connect_disconnection_history from public, anon, authenticated;
grant select on public.click_connect_disconnection_history to authenticated;
create policy admin_read_disconnection_history on public.click_connect_disconnection_history
 for select to authenticated using (public.has_admin_role(array['admin','super_admin']::text[]));
create schema if not exists private;
create function private.audit_click_connect_disconnection() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
 if TG_OP = 'INSERT' then
  insert into public.click_connect_disconnection_history(actor_user_id,target_user_id,action)
  values(new.actor_user_id,new.target_user_id,'disconnect');
  return new;
 elsif TG_OP = 'DELETE' then
  insert into public.click_connect_disconnection_history(actor_user_id,target_user_id,action)
  values(old.actor_user_id,old.target_user_id,'reconnect');
  return old;
 end if;
 return null;
end;
$$;
revoke all on function private.audit_click_connect_disconnection() from public, anon, authenticated;
-- Preserve existing active disconnections with their original timestamps.
insert into public.click_connect_disconnection_history(actor_user_id,target_user_id,action,occurred_at)
select actor_user_id,target_user_id,'disconnect',created_at from public.click_connect_disconnections;
create trigger audit_click_connect_disconnection
after insert or delete on public.click_connect_disconnections
for each row execute function private.audit_click_connect_disconnection();
create function public.reconnect_click_connect_member(p_target_user_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
 v_actor uuid := auth.uid();
 v_changed boolean;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 perform public.assert_current_member_active();
 if p_target_user_id is null or p_target_user_id = v_actor then
  raise exception 'Choose another member';
 end if;
 delete from public.click_connect_disconnections
 where actor_user_id=v_actor and target_user_id=p_target_user_id;
 v_changed := found;
 if v_changed then
  delete from public.connection_preferences
  where owner_user_id=v_actor and paused_member_id=p_target_user_id;
 end if;
 -- Never remove the other member's restrictions or disclose their private choices.
 return jsonb_build_object('success',true,'changed',v_changed,
 'message','Your disconnection preference has been updated. Future matching remains subject to both members’ preferences.');
end;
$$;
revoke all on function public.reconnect_click_connect_member(uuid) from public, anon, authenticated;
grant execute on function public.reconnect_click_connect_member(uuid) to authenticated;
commit;
