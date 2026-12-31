-- Amazing School Connect: safe public student/parent registration.
-- Run this in Supabase SQL Editor as an authorised adult administrator.
-- This trigger NEVER creates teacher or administrator profiles.

create or replace function public.handle_new_public_school_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_name text;
begin
  v_role := lower(coalesce(new.raw_user_meta_data ->> 'portal_role', 'student'));
  if v_role not in ('student', 'parent') then
    v_role := 'student';
  end if;

  v_name := nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), '');
  if v_name is null then
    v_name := split_part(coalesce(new.email, 'School user'), '@', 1);
  end if;

  insert into public.profiles (id, full_name, role, is_active)
  values (new.id, v_name, v_role, true)
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_school_profile on auth.users;
create trigger on_auth_user_created_school_profile
after insert on auth.users
for each row execute function public.handle_new_public_school_user();

-- OAuth users initially receive the safe default student role. The signed-in
-- user may choose Student or Parent, but can never self-assign Teacher/Admin.
create or replace function public.set_public_portal_role(p_role text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_current_role text;
begin
  if auth.uid() is null then
    raise exception 'Sign-in required';
  end if;
  if p_role not in ('student', 'parent') then
    raise exception 'Only public Student or Parent portals can be selected';
  end if;

  select role into v_current_role
  from public.profiles
  where id = auth.uid() and is_active = true
  for update;

  if v_current_role is null then
    raise exception 'Active school profile not found';
  end if;
  if v_current_role not in ('student', 'parent') then
    raise exception 'Staff portal roles cannot be changed here';
  end if;

  update public.profiles
  set role = p_role
  where id = auth.uid();
end;
$$;

revoke all on function public.set_public_portal_role(text) from public, anon;
grant execute on function public.set_public_portal_role(text) to authenticated;
