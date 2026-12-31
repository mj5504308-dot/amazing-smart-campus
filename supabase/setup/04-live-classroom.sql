-- Amazing School Connect: supervised Live Classroom sessions
-- Apply after the core school tables and RLS policies have been installed.
-- An authorised adult school administrator should review this migration before use.

create table if not exists public.lesson_sessions (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.school_classes(id) on delete restrict,
  teacher_user_id uuid not null references public.profiles(id) on delete restrict,
  title text not null check (length(trim(title)) between 3 and 100),
  lesson_type text not null check (lesson_type in ('video','voice')),
  meeting_url text not null check (meeting_url ~ '^https://'),
  starts_at timestamptz not null,
  duration_minutes integer not null default 40 check (duration_minutes between 15 and 180),
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  admin_comment text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists lesson_sessions_class_start_idx
  on public.lesson_sessions(class_id, starts_at);

create index if not exists lesson_sessions_teacher_status_idx
  on public.lesson_sessions(teacher_user_id, status);

alter table public.lesson_sessions enable row level security;

-- Teachers can submit sessions only for classes to which they are assigned.
create policy "assigned teachers submit lesson sessions"
on public.lesson_sessions for insert to authenticated
with check (
  public.current_user_role() = 'teacher'
  and teacher_user_id = auth.uid()
  and status = 'pending'
  and exists (
    select 1 from public.teacher_subject_assignments a
    where a.teacher_user_id = auth.uid()
      and a.class_id = lesson_sessions.class_id
  )
);

-- Teachers can view and edit their own sessions while awaiting review.
create policy "teachers read own lesson sessions"
on public.lesson_sessions for select to authenticated
using (teacher_user_id = auth.uid());

create policy "teachers update own pending lesson sessions"
on public.lesson_sessions for update to authenticated
using (
  teacher_user_id = auth.uid()
  and status = 'pending'
)
with check (
  teacher_user_id = auth.uid()
  and status = 'pending'
  and exists (
    select 1 from public.teacher_subject_assignments a
    where a.teacher_user_id = auth.uid()
      and a.class_id = lesson_sessions.class_id
  )
);

-- Administrators can review and manage all sessions.
create policy "admins manage lesson sessions"
on public.lesson_sessions for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

-- Students and verified parents see only approved sessions for their linked class.
create policy "students and parents read approved class sessions"
on public.lesson_sessions for select to authenticated
using (
  status = 'approved'
  and exists (
    select 1
    from public.students s
    where s.class_id = lesson_sessions.class_id
      and (
        exists (
          select 1 from public.student_accounts sa
          where sa.student_id = s.id and sa.user_id = auth.uid()
        )
        or exists (
          select 1 from public.parent_student_links pl
          where pl.student_id = s.id
            and pl.parent_user_id = auth.uid()
            and pl.verified_at is not null
        )
      )
  )
);

-- Only an administrator can approve, reject or cancel a submitted session.
create or replace function public.review_lesson_session(
  p_session_id uuid,
  p_decision text,
  p_admin_comment text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;

  if p_decision is null or p_decision not in ('approve','reject','cancel') then
    raise exception 'Decision must be approve, reject or cancel';
  end if;

  select status into v_status
  from public.lesson_sessions
  where id = p_session_id
  for update;

  if not found or v_status not in ('pending','approved') then
    raise exception 'This session cannot be reviewed in its current state';
  end if;

  update public.lesson_sessions
  set status = case p_decision
        when 'approve' then 'approved'
        when 'reject' then 'rejected'
        else 'cancelled'
      end,
      admin_comment = nullif(trim(p_admin_comment), ''),
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      updated_at = now()
  where id = p_session_id;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, details)
  values (
    auth.uid(),
    'lesson_session_' || p_decision,
    'lesson_session',
    p_session_id,
    jsonb_build_object('previous_status', v_status, 'decision', p_decision)
  );
end;
$$;

revoke all on function public.review_lesson_session(uuid,text,text) from public, anon;
grant execute on function public.review_lesson_session(uuid,text,text) to authenticated;

-- Do not grant anonymous access. RLS controls all authenticated reads and writes.
revoke all on public.lesson_sessions from anon;
grant select, insert, update on public.lesson_sessions to authenticated;
