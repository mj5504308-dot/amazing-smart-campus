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
      and case
        when jsonb_typeof(question_data->'options') = 'array'
          then jsonb_array_length(question_data->'options') = 4
        else false
      end
      and not (question_data ? 'answer'))
  )
);

create table if not exists public.learning_content_answer_keys (
  content_id uuid primary key references public.learning_content(id) on delete cascade,
  answer_index integer not null check (answer_index between 0 and 3),
  explanation text,
  updated_at timestamptz not null default now()
);
alter table public.learning_content_answer_keys enable row level security;
revoke all on public.learning_content_answer_keys from anon;
revoke all on public.learning_content_answer_keys from authenticated;
create policy "teachers manage answer keys for own content"
on public.learning_content_answer_keys for all to authenticated
using (
  exists(select 1 from public.learning_content c
    where c.id = content_id and c.teacher_user_id = auth.uid()
      and public.current_user_role() = 'teacher')
)
with check (
  exists(select 1 from public.learning_content c
    where c.id = content_id and c.teacher_user_id = auth.uid()
      and public.current_user_role() = 'teacher')
);
create policy "admins manage learning answer keys"
on public.learning_content_answer_keys for all to authenticated
using (public.is_school_admin())
with check (public.is_school_admin());

create index if not exists learning_content_class_subject_status_idx
  on public.learning_content(class_id, subject_id, term_id, status, content_type);
create index if not exists learning_content_teacher_status_idx
  on public.learning_content(teacher_user_id, status, created_at desc);

alter table public.learning_content enable row level security;
revoke all on public.learning_content from anon;
revoke insert, update, delete on public.learning_content from authenticated;
grant select on public.learning_content to authenticated;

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
