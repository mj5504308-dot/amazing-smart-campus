-- Amazing International School: secure results foundation
-- Apply only to a NEW Supabase project after an authorised adult school administrator
-- has reviewed the schema. This migration creates structure; it does not create accounts
-- or import real student records.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  role text not null check (role in ('student','parent','teacher','admin')),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.school_classes (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  is_active boolean not null default true
);

create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  is_active boolean not null default true
);

create table if not exists public.academic_terms (
  id uuid primary key default gen_random_uuid(),
  name text not null check (name in ('First Term','Second Term','Third Term')),
  academic_year text not null,
  starts_on date,
  ends_on date,
  is_active boolean not null default false,
  unique(name, academic_year)
);

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  admission_number text not null unique,
  full_name text not null,
  class_id uuid not null references public.school_classes(id),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.student_accounts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  student_id uuid not null unique references public.students(id) on delete cascade
);

create table if not exists public.parent_student_links (
  parent_user_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  relationship text,
  verified_at timestamptz,
  primary key(parent_user_id, student_id)
);

create table if not exists public.teacher_subject_assignments (
  id uuid primary key default gen_random_uuid(),
  teacher_user_id uuid not null references public.profiles(id),
  class_id uuid not null references public.school_classes(id),
  subject_id uuid not null references public.subjects(id),
  term_id uuid not null references public.academic_terms(id),
  unique(teacher_user_id, class_id, subject_id, term_id)
);

create table if not exists public.student_results (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id),
  term_id uuid not null references public.academic_terms(id),
  subject_id uuid not null references public.subjects(id),
  ca_score numeric(5,2) not null check (ca_score between 0 and 40),
  exam_score numeric(5,2) not null check (exam_score between 0 and 60),
  total_score numeric(5,2) generated always as (ca_score + exam_score) stored,
  teacher_comment text,
  teacher_user_id uuid not null references public.profiles(id),
  status text not null default 'draft' check (status in ('draft','submitted','approved','published','returned')),
  approved_by uuid references public.profiles(id),
  approved_at timestamptz,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(student_id, term_id, subject_id)
);

create table if not exists public.result_access_codes (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references public.student_results(id) on delete cascade,
  code_hash bytea not null unique,
  code_prefix text not null,
  generated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  last_used_at timestamptz,
  use_count integer not null default 0
);

create table if not exists public.result_code_attempts (
  user_id uuid not null references public.profiles(id) on delete cascade,
  window_started_at timestamptz not null default now(),
  attempts integer not null default 0,
  primary key(user_id)
);

create table if not exists public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.current_user_role()
returns text language sql stable security definer
set search_path = public
as $$
  select role from public.profiles
  where id = auth.uid() and is_active = true
$$;

create or replace function public.is_school_admin()
returns boolean language sql stable security definer
set search_path = public
as $$
  select coalesce(public.current_user_role() = 'admin', false)
$$;

alter table public.profiles enable row level security;
alter table public.school_classes enable row level security;
alter table public.subjects enable row level security;
alter table public.academic_terms enable row level security;
alter table public.students enable row level security;
alter table public.student_accounts enable row level security;
alter table public.parent_student_links enable row level security;
alter table public.teacher_subject_assignments enable row level security;
alter table public.student_results enable row level security;
alter table public.result_access_codes enable row level security;
alter table public.result_code_attempts enable row level security;
alter table public.audit_logs enable row level security;

-- Users can read their own profile. Only an admin can manage profiles and role assignments.
create policy "profile self read" on public.profiles for select to authenticated
using (id = auth.uid() or public.is_school_admin());
create policy "admin manages profiles" on public.profiles for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

create policy "school data authenticated read" on public.school_classes for select to authenticated
using (public.current_user_role() is not null);
create policy "school data admin manage classes" on public.school_classes for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
create policy "school data authenticated read subjects" on public.subjects for select to authenticated
using (public.current_user_role() is not null);
create policy "school data admin manage subjects" on public.subjects for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
create policy "school data authenticated read terms" on public.academic_terms for select to authenticated
using (public.current_user_role() is not null);
create policy "school data admin manage terms" on public.academic_terms for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

create policy "admin manages students" on public.students for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
create policy "student and linked parent read student" on public.students for select to authenticated
using (
  exists(select 1 from public.student_accounts sa where sa.student_id = id and sa.user_id = auth.uid())
  or exists(select 1 from public.parent_student_links pl where pl.student_id = id and pl.parent_user_id = auth.uid() and pl.verified_at is not null)
  or public.is_school_admin()
);

create policy "admin manages student accounts" on public.student_accounts for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
create policy "parent links self read" on public.parent_student_links for select to authenticated
using (parent_user_id = auth.uid() or public.is_school_admin());
create policy "admin manages parent links" on public.parent_student_links for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

create policy "teachers see own assignments admins all" on public.teacher_subject_assignments for select to authenticated
using (teacher_user_id = auth.uid() or public.is_school_admin());
create policy "admin manages assignments" on public.teacher_subject_assignments for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

create policy "admin reads all results" on public.student_results for select to authenticated
using (public.is_school_admin());
create policy "assigned teacher reads assigned results" on public.student_results for select to authenticated
using (
  teacher_user_id = auth.uid()
  or exists (
    select 1 from public.teacher_subject_assignments a
    join public.students s on s.class_id = a.class_id
    where a.teacher_user_id = auth.uid()
      and a.subject_id = student_results.subject_id
      and a.term_id = student_results.term_id
      and s.id = student_results.student_id
  )
);
create policy "assigned teacher creates results" on public.student_results for insert to authenticated
with check (
  public.current_user_role() = 'teacher'
  and teacher_user_id = auth.uid()
  and status in ('draft','submitted')
  and exists (
    select 1 from public.teacher_subject_assignments a
    join public.students s on s.class_id = a.class_id
    where a.teacher_user_id = auth.uid()
      and a.subject_id = student_results.subject_id
      and a.term_id = student_results.term_id
      and s.id = student_results.student_id
  )
);
create policy "assigned teacher updates unapproved results" on public.student_results for update to authenticated
using (
  teacher_user_id = auth.uid()
  and status in ('draft','returned')
  and exists (
    select 1 from public.teacher_subject_assignments a
    join public.students s on s.class_id = a.class_id
    where a.teacher_user_id = auth.uid()
      and a.subject_id = student_results.subject_id
      and a.term_id = student_results.term_id
      and s.id = student_results.student_id
  )
)
with check (
  teacher_user_id = auth.uid()
  and status in ('draft','submitted')
);
create policy "students read published own results" on public.student_results for select to authenticated
using (
  status = 'published' and (
    exists(select 1 from public.student_accounts sa where sa.student_id = student_id and sa.user_id = auth.uid())
    or exists(select 1 from public.parent_student_links pl where pl.student_id = student_id and pl.parent_user_id = auth.uid() and pl.verified_at is not null)
  )
);

-- No direct client access to code hashes, attempt counters, or audit records.
create policy "admin reads audit log" on public.audit_logs for select to authenticated
using (public.is_school_admin());

create or replace function public.issue_result_access_code(p_result_id uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_code text;
  v_result public.student_results%rowtype;
  v_school_year text;
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;

  select * into v_result
  from public.student_results
  where id = p_result_id and status = 'published';

  if not found then
    raise exception 'Only published results can receive an access code';
  end if;

  select right(regexp_replace(t.academic_year, '[^0-9]', '', 'g'), 4)
    into v_school_year
  from public.academic_terms t where t.id = v_result.term_id;
  if v_school_year is null or length(v_school_year) <> 4 then
    raise exception 'Academic year must contain a four-digit ending year';
  end if;

  -- Re-issuing a code automatically disables earlier active codes for this report.
  update public.result_access_codes set revoked_at = now()
  where result_id = p_result_id and revoked_at is null;

  loop
    v_code := 'AIS-' || v_school_year || '-' ||
      upper(encode(extensions.gen_random_bytes(4), 'hex')) || '-' ||
      upper(encode(extensions.gen_random_bytes(4), 'hex'));
    begin
      insert into public.result_access_codes
        (result_id, code_hash, code_prefix, generated_by, expires_at)
      values
        (p_result_id, extensions.digest(convert_to(v_code, 'UTF8'), 'sha256'),
         left(v_code, 8), auth.uid(), now() + interval '90 days');
      exit;
    exception when unique_violation then
      -- Generate another random code if a collision ever occurs.
      null;
    end;
  end loop;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, details)
  values(auth.uid(), 'result_code_issued', 'student_result', p_result_id,
         jsonb_build_object('expires_at', now() + interval '90 days'));

  return v_code; -- shown once; only its hash is stored
end;
$$;

create or replace function public.redeem_result_access_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash bytea;
  v_code public.result_access_codes%rowtype;
  v_attempts public.result_code_attempts%rowtype;
  v_student_id uuid;
  v_report jsonb;
begin
  if auth.uid() is null or public.current_user_role() not in ('student','parent','admin') then
    raise exception 'Sign in with an authorised student or parent account first';
  end if;

  select * into v_attempts from public.result_code_attempts where user_id = auth.uid() for update;
  if not found then
    insert into public.result_code_attempts(user_id, attempts) values(auth.uid(), 0)
    on conflict (user_id) do nothing;
    select * into v_attempts from public.result_code_attempts where user_id = auth.uid() for update;
  end if;

  if v_attempts.window_started_at < now() - interval '15 minutes' then
    update public.result_code_attempts set window_started_at = now(), attempts = 0
    where user_id = auth.uid();
    v_attempts.attempts := 0;
  end if;

  if v_attempts.attempts >= 5 then
    raise exception 'Too many attempts. Please wait 15 minutes and try again';
  end if;

  update public.result_code_attempts set attempts = attempts + 1 where user_id = auth.uid();

  v_hash := extensions.digest(convert_to(upper(trim(p_code)), 'UTF8'), 'sha256');
  select * into v_code from public.result_access_codes
  where code_hash = v_hash and revoked_at is null and expires_at > now();

  if not found then
    raise exception 'Invalid, expired or revoked result code';
  end if;

  select student_id into v_student_id from public.student_results where id = v_code.result_id;
  if not (
    public.is_school_admin()
    or exists(select 1 from public.student_accounts sa where sa.student_id = v_student_id and sa.user_id = auth.uid())
    or exists(select 1 from public.parent_student_links pl where pl.student_id = v_student_id and pl.parent_user_id = auth.uid() and pl.verified_at is not null)
  ) then
    raise exception 'This code is not linked to your account';
  end if;

  select jsonb_build_object(
    'student_name', s.full_name,
    'admission_number', s.admission_number,
    'class_name', c.name,
    'term', t.name,
    'academic_year', t.academic_year,
    'subject', sub.name,
    'ca_score', r.ca_score,
    'exam_score', r.exam_score,
    'total_score', r.total_score,
    'teacher_comment', r.teacher_comment,
    'published_at', r.published_at
  ) into v_report
  from public.student_results r
  join public.students s on s.id = r.student_id
  join public.school_classes c on c.id = s.class_id
  join public.academic_terms t on t.id = r.term_id
  join public.subjects sub on sub.id = r.subject_id
  where r.id = v_code.result_id and r.status = 'published';

  if v_report is null then
    raise exception 'This result is not currently published';
  end if;

  update public.result_access_codes
  set last_used_at = now(), use_count = use_count + 1
  where id = v_code.id;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id)
  values(auth.uid(), 'result_code_redeemed', 'student_result', v_code.result_id);

  return v_report;
end;
$$;

revoke all on function public.issue_result_access_code(uuid) from public, anon;
grant execute on function public.issue_result_access_code(uuid) to authenticated;
revoke all on function public.redeem_result_access_code(text) from public, anon;
grant execute on function public.redeem_result_access_code(text) to authenticated;

-- Access-code revocation is admin-only and records the action.
create or replace function public.revoke_result_access_code(p_code_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;
  update public.result_access_codes set revoked_at = now()
  where id = p_code_id and revoked_at is null;
  if not found then
    raise exception 'Active code not found';
  end if;
  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id)
  values(auth.uid(), 'result_code_revoked', 'result_access_code', p_code_id);
end;
$$;
revoke all on function public.revoke_result_access_code(uuid) from public, anon;
grant execute on function public.revoke_result_access_code(uuid) to authenticated;

-- Important production checklist:
-- 1. Configure Supabase Auth email verification and secure password reset.
-- 2. Create the first admin profile through a trusted, adult-controlled process.
-- 3. Test every RLS policy with separate student, parent, teacher and admin accounts.
-- 4. Add a server-side/IP-aware rate limiter before exposing code redemption publicly.
-- 5. Review local data-protection requirements, backups, retention and consent before real records.
-- 6. Do not put the Supabase service-role key in browser or Android code.


-- Administrator-controlled review and publication workflow.
create or replace function public.review_student_result(
  p_result_id uuid,
  p_decision text,
  p_admin_comment text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old_status text;
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;
  if p_decision not in ('approve','return') then
    raise exception 'Decision must be approve or return';
  end if;

  select status into v_old_status
  from public.student_results where id = p_result_id for update;
  if not found or v_old_status <> 'submitted' then
    raise exception 'Only submitted results can be reviewed';
  end if;

  if p_decision = 'approve' then
    update public.student_results
    set status = 'approved', approved_by = auth.uid(),
        approved_at = now(), updated_at = now()
    where id = p_result_id;
  else
    update public.student_results
    set status = 'returned', approved_by = null,
        approved_at = null, teacher_comment = concat_ws(E'\n', teacher_comment, p_admin_comment),
        updated_at = now()
    where id = p_result_id;
  end if;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, details)
  values(auth.uid(), case when p_decision = 'approve' then 'result_approved' else 'result_returned' end,
         'student_result', p_result_id,
         jsonb_build_object('previous_status', v_old_status, 'decision', p_decision));
end;
$$;

create or replace function public.publish_student_result(p_result_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;

  update public.student_results
  set status = 'published', published_at = now(), updated_at = now()
  where id = p_result_id and status = 'approved';

  if not found then
    raise exception 'Only an approved result can be published';
  end if;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id)
  values(auth.uid(), 'result_published', 'student_result', p_result_id);
end;
$$;

revoke all on function public.review_student_result(uuid,text,text) from public, anon;
grant execute on function public.review_student_result(uuid,text,text) to authenticated;
revoke all on function public.publish_student_result(uuid) from public, anon;
grant execute on function public.publish_student_result(uuid) to authenticated;
