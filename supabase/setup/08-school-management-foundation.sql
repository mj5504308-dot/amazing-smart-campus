-- Amazing School Connect: school-management data foundation
-- Run once in Supabase SQL Editor as an authorised adult school administrator.
-- Creates empty tables only. It does not invent or import staff, admissions, notices, or dates.
-- Requires the existing public.current_user_role() and public.is_school_admin() functions.

create table if not exists public.school_admissions_info (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 2 and 140),
  entry_levels text[] not null default '{}',
  requirements text not null default '',
  application_guidance text not null default '',
  application_start date,
  application_end date,
  contact_email text,
  contact_phone text,
  status text not null default 'draft' check (status in ('draft','published','archived')),
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (application_end is null or application_start is null or application_end >= application_start)
);

create table if not exists public.staff_directory (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (length(trim(full_name)) between 2 and 120),
  role_title text not null check (length(trim(role_title)) between 2 and 100),
  department text,
  official_contact text,
  display_order integer not null default 0,
  is_published boolean not null default false,
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.school_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 2 and 160),
  body text not null check (length(trim(body)) between 1 and 10000),
  audience text not null default 'all' check (audience in ('all','students','parents','teachers')),
  status text not null default 'draft' check (status in ('draft','published','archived')),
  publish_at timestamptz,
  expires_at timestamptz,
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expires_at is null or publish_at is null or expires_at > publish_at)
);

create table if not exists public.school_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 2 and 160),
  description text not null default '',
  event_type text not null default 'school_event'
    check (event_type in ('school_event','examination','holiday','meeting','resumption')),
  starts_at timestamptz not null,
  ends_at timestamptz,
  audience text not null default 'all' check (audience in ('all','students','parents','teachers')),
  status text not null default 'draft' check (status in ('draft','published','archived')),
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or ends_at >= starts_at)
);

create table if not exists public.school_settings (
  setting_key text primary key check (length(trim(setting_key)) between 2 and 80),
  setting_value jsonb not null default '{}'::jsonb,
  description text not null default '',
  updated_by uuid not null references public.profiles(id),
  updated_at timestamptz not null default now()
);

create index if not exists school_admissions_status_idx
  on public.school_admissions_info(status, updated_at desc);
create index if not exists staff_directory_published_idx
  on public.staff_directory(is_published, display_order, full_name);
create index if not exists school_announcements_feed_idx
  on public.school_announcements(status, publish_at desc);
create index if not exists school_events_feed_idx
  on public.school_events(status, starts_at);

alter table public.school_admissions_info enable row level security;
alter table public.staff_directory enable row level security;
alter table public.school_announcements enable row level security;
alter table public.school_events enable row level security;
alter table public.school_settings enable row level security;

revoke all on public.school_admissions_info from anon, authenticated;
revoke all on public.staff_directory from anon, authenticated;
revoke all on public.school_announcements from anon, authenticated;
revoke all on public.school_events from anon, authenticated;
revoke all on public.school_settings from anon, authenticated;

grant select, insert, update, delete on public.school_admissions_info to authenticated;
grant select, insert, update, delete on public.staff_directory to authenticated;
grant select, insert, update, delete on public.school_announcements to authenticated;
grant select, insert, update, delete on public.school_events to authenticated;
grant select, insert, update, delete on public.school_settings to authenticated;

drop policy if exists "admin manages admissions info" on public.school_admissions_info;
create policy "admin manages admissions info"
on public.school_admissions_info for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists "authenticated read published admissions info" on public.school_admissions_info;
create policy "authenticated read published admissions info"
on public.school_admissions_info for select to authenticated
using (status = 'published' and public.current_user_role() is not null);

drop policy if exists "admin manages staff directory" on public.staff_directory;
create policy "admin manages staff directory"
on public.staff_directory for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists "authenticated read published staff directory" on public.staff_directory;
create policy "authenticated read published staff directory"
on public.staff_directory for select to authenticated
using (is_published = true and public.current_user_role() is not null);

drop policy if exists "admin manages announcements" on public.school_announcements;
create policy "admin manages announcements"
on public.school_announcements for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists "authenticated read published announcements" on public.school_announcements;
create policy "authenticated read published announcements"
on public.school_announcements for select to authenticated
using (
  status = 'published'
  and (publish_at is null or publish_at <= now())
  and (expires_at is null or expires_at > now())
  and (
    audience = 'all'
    or audience = case public.current_user_role()
      when 'student' then 'students'
      when 'parent' then 'parents'
      when 'teacher' then 'teachers'
      else 'all'
    end
  )
);

drop policy if exists "admin manages school events" on public.school_events;
create policy "admin manages school events"
on public.school_events for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists "authenticated read published school events" on public.school_events;
create policy "authenticated read published school events"
on public.school_events for select to authenticated
using (
  status = 'published'
  and (audience = 'all'
    or audience = case public.current_user_role()
      when 'student' then 'students'
      when 'parent' then 'parents'
      when 'teacher' then 'teachers'
      else 'all'
    end)
);

drop policy if exists "admin manages school settings" on public.school_settings;
create policy "admin manages school settings"
on public.school_settings for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

-- Prevent direct privilege escalation: this schema grants no role-management capability.
-- Existing profiles policies and trusted administrator provisioning remain authoritative.
