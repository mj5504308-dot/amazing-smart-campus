-- Student unanswered-question submission and teacher response workflow.
-- Apply once in Supabase SQL Editor as an authorised school administrator.
-- Questions are visible only to the submitting student, assigned teacher(s), and school admin.

create table if not exists public.student_question_submissions (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references public.profiles(id) on delete cascade,
  class_id uuid not null references public.school_classes(id) on delete restrict,
  subject_id uuid not null references public.subjects(id) on delete restrict,
  term_id uuid not null references public.academic_terms(id) on delete restrict,
  question text not null check (length(trim(question)) between 3 and 800),
  status text not null default 'pending' check (status in ('pending','answered','closed')),
  teacher_response text,
  answered_by uuid references public.profiles(id) on delete set null,
  answered_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint student_question_answer_state_check check (
    (status = 'pending' and teacher_response is null and answered_by is null and answered_at is null)
    or
    (status in ('answered','closed') and teacher_response is not null and answered_by is not null and answered_at is not null)
  )
);

create index if not exists student_question_queue_idx
  on public.student_question_submissions(class_id, subject_id, term_id, status, created_at);

create index if not exists student_question_student_idx
  on public.student_question_submissions(student_user_id, created_at desc);

alter table public.student_question_submissions enable row level security;
revoke all on public.student_question_submissions from anon, authenticated;

create or replace function public.submit_student_question(
  p_subject_name text,
  p_question text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_class_id uuid;
  v_subject_id uuid;
  v_term_id uuid;
  v_id uuid;
begin
  if auth.uid() is null
     or not exists (
       select 1 from public.profiles p
       where p.id = auth.uid() and p.role = 'student' and p.is_active = true
     ) then
    raise exception 'An active student account is required';
  end if;

  if p_question is null or length(trim(p_question)) not between 3 and 800 then
    raise exception 'Question must be between 3 and 800 characters';
  end if;
  if p_subject_name is null or length(trim(p_subject_name)) < 2 then
    raise exception 'Choose a valid subject';
  end if;

  select s.class_id into v_class_id
  from public.student_accounts sa
  join public.students s on s.id = sa.student_id
  where sa.user_id = auth.uid() and s.is_active = true
  limit 1;

  if v_class_id is null then
    raise exception 'Your student account is not linked to an active class. Ask the school administrator for help';
  end if;

  select id into v_subject_id
  from public.subjects
  where is_active = true and lower(trim(name)) = lower(trim(p_subject_name))
  limit 1;

  if v_subject_id is null then
    raise exception 'The selected subject is not in the school subject list';
  end if;

  select id into v_term_id
  from public.academic_terms
  where is_active = true
  order by starts_on desc nulls last
  limit 1;

  if v_term_id is null then
    raise exception 'The school has not activated an academic term yet';
  end if;

  insert into public.student_question_submissions
    (student_user_id, class_id, subject_id, term_id, question)
  values
    (auth.uid(), v_class_id, v_subject_id, v_term_id, trim(p_question))
  returning id into v_id;

  return jsonb_build_object('id',v_id,'status','pending');
end;
$$;

create or replace function public.get_teacher_question_queue()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  if auth.uid() is null then
    raise exception 'Sign in required';
  end if;

  select role into v_role from public.profiles
  where id = auth.uid() and is_active = true;

  if coalesce(v_role,'') not in ('teacher','admin') then
    raise exception 'Teacher or administrator permission required';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',q.id,
      'question',q.question,
      'status',q.status,
      'teacher_response',q.teacher_response,
      'created_at',q.created_at,
      'answered_at',q.answered_at,
      'class_name',cl.name,
      'subject_name',su.name,
      'term_name',t.name,
      'academic_year',t.academic_year,
      'student_name',coalesce(p.full_name,'Student')
    ) order by q.created_at asc)
    from public.student_question_submissions q
    join public.school_classes cl on cl.id=q.class_id
    join public.subjects su on su.id=q.subject_id
    join public.academic_terms t on t.id=q.term_id
    left join public.profiles p on p.id=q.student_user_id
    where q.status = 'pending'
      and (
        v_role = 'admin'
        or exists (
          select 1 from public.teacher_subject_assignments a
          where a.teacher_user_id = auth.uid()
            and a.class_id = q.class_id
            and a.subject_id = q.subject_id
            and a.term_id = q.term_id
        )
      )
  ),'[]'::jsonb);
end;
$$;

create or replace function public.answer_student_question(
  p_question_id uuid,
  p_response text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_class_id uuid;
  v_subject_id uuid;
  v_term_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in required';
  end if;
  if p_response is null or length(trim(p_response)) not between 2 and 4000 then
    raise exception 'Answer must be between 2 and 4000 characters';
  end if;

  select role into v_role from public.profiles
  where id=auth.uid() and is_active=true;
  if coalesce(v_role,'') not in ('teacher','admin') then
    raise exception 'Teacher or administrator permission required';
  end if;

  select class_id,subject_id,term_id into v_class_id,v_subject_id,v_term_id
  from public.student_question_submissions
  where id=p_question_id and status='pending'
  for update;

  if not found then
    raise exception 'This question is no longer waiting for an answer';
  end if;

  if v_role='teacher' and not exists (
    select 1 from public.teacher_subject_assignments a
    where a.teacher_user_id=auth.uid()
      and a.class_id=v_class_id
      and a.subject_id=v_subject_id
      and a.term_id=v_term_id
  ) then
    raise exception 'You are not assigned to this class and subject';
  end if;

  update public.student_question_submissions
  set status='answered',
      teacher_response=trim(p_response),
      answered_by=auth.uid(),
      answered_at=now(),
      updated_at=now()
  where id=p_question_id;
end;
$$;

create or replace function public.get_student_question_history()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles
    where id=auth.uid() and role='student' and is_active=true
  ) then
    raise exception 'An active student account is required';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',q.id,
      'question',q.question,
      'status',q.status,
      'teacher_response',q.teacher_response,
      'created_at',q.created_at,
      'answered_at',q.answered_at,
      'subject_name',su.name,
      'term_name',t.name,
      'academic_year',t.academic_year,
      'teacher_name',coalesce(p.full_name,'Teacher')
    ) order by q.created_at desc)
    from public.student_question_submissions q
    join public.subjects su on su.id=q.subject_id
    join public.academic_terms t on t.id=q.term_id
    left join public.profiles p on p.id=q.answered_by
    where q.student_user_id=auth.uid()
  ),'[]'::jsonb);
end;
$$;

revoke all on function public.submit_student_question(text,text) from public, anon;
revoke all on function public.get_teacher_question_queue() from public, anon;
revoke all on function public.answer_student_question(uuid,text) from public, anon;
revoke all on function public.get_student_question_history() from public, anon;

grant execute on function public.submit_student_question(text,text) to authenticated;
grant execute on function public.get_teacher_question_queue() to authenticated;
grant execute on function public.answer_student_question(uuid,text) to authenticated;
grant execute on function public.get_student_question_history() to authenticated;
