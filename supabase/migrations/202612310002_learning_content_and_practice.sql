-- Amazing School Connect: protected teacher content and student practice.
-- Apply after 01-school-tables.sql and 02-security-and-access-functions.sql.
-- Adult school administrator must first confirm classes, subjects, terms and teacher assignments exist.

create table if not exists public.learning_content (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.school_classes(id) on delete restrict,
  subject_id uuid not null references public.subjects(id) on delete restrict,
  term_id uuid not null references public.academic_terms(id) on delete restrict,
  content_type text not null check (content_type in ('lesson_note','mcq')),
  title text not null check (length(trim(title)) between 2 and 140),
  topic text not null check (length(trim(topic)) between 2 and 140),
  body text,
  question_data jsonb,
  status text not null default 'draft' check (status in ('draft','submitted','approved','published','returned')),
  teacher_user_id uuid not null references public.profiles(id) on delete restrict,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  reviewer_comment text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint learning_content_payload_check check (
    (content_type = 'lesson_note' and body is not null and length(trim(body)) between 1 and 20000 and question_data is null)
    or
    (content_type = 'mcq' and body is null and jsonb_typeof(question_data) = 'object'
      and length(coalesce(question_data->>'question','')) between 1 and 1000
      and jsonb_typeof(question_data->'options') = 'array'
      and jsonb_array_length(question_data->'options') = 4
      and (question_data->>'answer') ~ '^[0-3]$')
  )
);

create index if not exists learning_content_class_subject_status_idx
  on public.learning_content(class_id, subject_id, term_id, status, content_type);
create index if not exists learning_content_teacher_status_idx
  on public.learning_content(teacher_user_id, status, created_at desc);

alter table public.learning_content enable row level security;
revoke all on public.learning_content from anon;
grant select, insert, update on public.learning_content to authenticated;

drop policy if exists "teacher reads own learning content" on public.learning_content;
create policy "teacher reads own learning content"
on public.learning_content for select to authenticated
using (teacher_user_id = auth.uid() and public.current_user_role() = 'teacher');

drop policy if exists "teacher creates assigned learning content" on public.learning_content;
create policy "teacher creates assigned learning content"
on public.learning_content for insert to authenticated
with check (
  public.current_user_role() = 'teacher'
  and teacher_user_id = auth.uid()
  and status in ('draft','submitted')
  and exists (
    select 1 from public.teacher_subject_assignments a
    where a.teacher_user_id = auth.uid()
      and a.class_id = learning_content.class_id
      and a.subject_id = learning_content.subject_id
      and a.term_id = learning_content.term_id
  )
);

drop policy if exists "teacher updates own unreviewed content" on public.learning_content;
create policy "teacher updates own unreviewed content"
on public.learning_content for update to authenticated
using (
  teacher_user_id = auth.uid()
  and public.current_user_role() = 'teacher'
  and status in ('draft','returned')
)
with check (
  teacher_user_id = auth.uid()
  and status in ('draft','submitted')
  and exists (
    select 1 from public.teacher_subject_assignments a
    where a.teacher_user_id = auth.uid()
      and a.class_id = learning_content.class_id
      and a.subject_id = learning_content.subject_id
      and a.term_id = learning_content.term_id
  )
);

drop policy if exists "admins manage learning content" on public.learning_content;
create policy "admins manage learning content"
on public.learning_content for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

drop policy if exists "students and verified parents read published learning content" on public.learning_content;
create policy "students and verified parents read published learning content"
on public.learning_content for select to authenticated
using (
  status = 'published'
  and exists (
    select 1 from public.students s
    where s.class_id = learning_content.class_id
      and (
        exists(select 1 from public.student_accounts sa where sa.student_id = s.id and sa.user_id = auth.uid())
        or exists(select 1 from public.parent_student_links pl where pl.student_id = s.id and pl.parent_user_id = auth.uid() and pl.verified_at is not null)
      )
  )
);

create or replace function public.review_learning_content(
  p_content_id uuid,
  p_decision text,
  p_comment text default null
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
  if p_decision not in ('approve','publish','return') then
    raise exception 'Decision must be approve, publish or return';
  end if;
  select status into v_status from public.learning_content where id = p_content_id for update;
  if not found or v_status not in ('submitted','approved','returned') then
    raise exception 'This content is not awaiting review or cannot be published';
  end if;
  if p_decision = 'publish' and v_status <> 'approved' then
    raise exception 'Content must be approved before publishing';
  end if;
  update public.learning_content
  set status = case p_decision when 'approve' then 'approved' when 'publish' then 'published' else 'returned' end,
      reviewed_by = auth.uid(), reviewed_at = now(),
      reviewer_comment = nullif(trim(p_comment),''),
      updated_at = now()
  where id = p_content_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'learning_content_'||p_decision,'learning_content',p_content_id,
    jsonb_build_object('previous_status',v_status,'decision',p_decision));
end;
$$;
revoke all on function public.review_learning_content(uuid,text,text) from public, anon;
grant execute on function public.review_learning_content(uuid,text,text) to authenticated;

-- Student attempts store only the selected option indexes and calculated score.
create table if not exists public.practice_attempts (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references public.profiles(id) on delete cascade,
  class_id uuid not null references public.school_classes(id) on delete restrict,
  subject_id uuid not null references public.subjects(id) on delete restrict,
  term_id uuid not null references public.academic_terms(id) on delete restrict,
  question_count integer not null check (question_count between 1 and 100),
  score integer not null check (score between 0 and question_count),
  answers jsonb not null default '[]'::jsonb,
  completed_at timestamptz not null default now()
);
alter table public.practice_attempts enable row level security;
revoke all on public.practice_attempts from anon;
grant select, insert on public.practice_attempts to authenticated;

create policy "students read own practice attempts"
on public.practice_attempts for select to authenticated
using (student_user_id = auth.uid() and public.current_user_role() = 'student');
create policy "students create own practice attempts"
on public.practice_attempts for insert to authenticated
with check (
  student_user_id = auth.uid()
  and public.current_user_role() = 'student'
  and exists (
    select 1 from public.student_accounts sa
    join public.students s on s.id = sa.student_id
    where sa.user_id = auth.uid() and s.class_id = practice_attempts.class_id
  )
);
create policy "admins read practice attempts"
on public.practice_attempts for select to authenticated
using (public.is_school_admin());

-- Teacher content is not directly visible to students until an administrator publishes it.
-- Parent visibility is limited to a verified linked child in the relevant class.
