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
      and case
        when jsonb_typeof(question_data->'options') = 'array'
          then jsonb_array_length(question_data->'options') = 4
        else false
      end
      and not (question_data ? 'answer'))
  )
);

-- Answer keys are stored separately so students cannot inspect correct answers
-- before submitting a practice attempt.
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
  if p_decision is null or p_decision not in ('approve','publish','return') then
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
grant select on public.practice_attempts to authenticated;

create policy "students read own practice attempts"
on public.practice_attempts for select to authenticated
using (student_user_id = auth.uid() and public.current_user_role() = 'student');
-- Inserts are performed only by the secure grading function; students cannot forge scores.
create policy "admins read practice attempts"
on public.practice_attempts for select to authenticated
using (public.is_school_admin());

-- Secure grading: students receive the score and answer explanations only after submission.
create or replace function public.submit_learning_practice(
  p_content_ids uuid[],
  p_answers integer[]
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_student_id uuid;
  v_class_id uuid;
  v_subject_id uuid;
  v_term_id uuid;
  v_count integer;
  v_subject_count integer;
  v_term_count integer;
  v_score integer;
  v_feedback jsonb;
  v_attempt_id uuid;
begin
  if auth.uid() is null or public.current_user_role() <> 'student' then
    raise exception 'An active student account is required';
  end if;
  if p_content_ids is null or p_answers is null
     or cardinality(p_content_ids) < 1 or cardinality(p_content_ids) > 100
     or cardinality(p_content_ids) <> cardinality(p_answers)
     or cardinality(p_content_ids) <> (select count(distinct x) from unnest(p_content_ids) as ids(x)) then
    raise exception 'Invalid practice submission';
  end if;
  select s.id,s.class_id into v_student_id,v_class_id
  from public.student_accounts sa
  join public.students s on s.id = sa.student_id
  where sa.user_id = auth.uid() and s.is_active = true;
  if v_student_id is null then raise exception 'Student class link is not configured'; end if;
  if exists(select 1 from unnest(p_answers) as answer(value) where value is null or value < 0 or value > 3) then
    raise exception 'Invalid answer selection';
  end if;
  select count(*),count(distinct c.subject_id),count(distinct c.term_id),
    (array_agg(c.subject_id))[1],(array_agg(c.term_id))[1],
    count(*) filter (where k.answer_index = a.answer_value),
    jsonb_agg(jsonb_build_object(
      'content_id',c.id,'correct_answer',k.answer_index,
      'explanation',coalesce(k.explanation,'')
    ) order by a.ord)
  into v_count,v_subject_count,v_term_count,v_subject_id,v_term_id,v_score,v_feedback
  from unnest(p_content_ids,p_answers) with ordinality a(content_id,answer_value,ord)
  join public.learning_content c on c.id = a.content_id
  join public.learning_content_answer_keys k on k.content_id = c.id
  where c.status = 'published' and c.content_type = 'mcq' and c.class_id = v_class_id;
  if coalesce(v_count,0) <> cardinality(p_content_ids) or coalesce(v_subject_count,0) <> 1 or coalesce(v_term_count,0) <> 1 then
    raise exception 'Questions must all be published for your class, subject and term';
  end if;
  insert into public.practice_attempts(student_user_id,class_id,subject_id,term_id,question_count,score,answers)
  values(auth.uid(),v_class_id,v_subject_id,v_term_id,v_count,v_score,
    (select jsonb_agg(jsonb_build_object('content_id',x.content_id,'answer',x.answer_value) order by x.ord)
     from unnest(p_content_ids,p_answers) with ordinality x(content_id,answer_value,ord)))
  returning id into v_attempt_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'practice_attempt_submitted','practice_attempt',v_attempt_id,
    jsonb_build_object('question_count',v_count,'score',v_score));
  return jsonb_build_object('attempt_id',v_attempt_id,'score',v_score,
    'question_count',v_count,'feedback',v_feedback);
end;
$$;
revoke all on function public.submit_learning_practice(uuid[],integer[]) from public, anon;
grant execute on function public.submit_learning_practice(uuid[],integer[]) to authenticated;


-- Single transactional teacher submission: creates content and its private answer key together.
create or replace function public.submit_teacher_learning_content(
  p_class_id uuid,p_subject_id uuid,p_term_id uuid,p_content_type text,
  p_title text,p_topic text,p_body text default null,
  p_question text default null,p_options jsonb default null,
  p_answer_index integer default null,p_explanation text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare v_id uuid;
begin
  if auth.uid() is null or public.current_user_role() <> 'teacher' then
    raise exception 'Authorised teacher account required';
  end if;
  if not exists(select 1 from public.teacher_subject_assignments a
    where a.teacher_user_id=auth.uid() and a.class_id=p_class_id
      and a.subject_id=p_subject_id and a.term_id=p_term_id) then
    raise exception 'You are not assigned to this class, subject and term';
  end if;
  if p_content_type='lesson_note' then
    insert into public.learning_content(class_id,subject_id,term_id,content_type,title,topic,body,status,teacher_user_id)
    values(p_class_id,p_subject_id,p_term_id,'lesson_note',trim(p_title),trim(p_topic),trim(p_body),'submitted',auth.uid())
    returning id into v_id;
  elsif p_content_type='mcq' then
    if p_answer_index is null or p_answer_index not between 0 and 3
       or p_options is null or jsonb_typeof(p_options)<>'array'
       or case when jsonb_typeof(p_options)='array' then jsonb_array_length(p_options)<>4 else true end
       or p_question is null or length(trim(p_question)) not between 1 and 1000
       or exists(select 1 from jsonb_array_elements_text(p_options) as opt(value)
          where length(trim(value)) not between 1 and 300) then
      raise exception 'A question needs four options and one correct answer';
    end if;
    insert into public.learning_content(class_id,subject_id,term_id,content_type,title,topic,question_data,status,teacher_user_id)
    values(p_class_id,p_subject_id,p_term_id,'mcq',trim(p_title),trim(p_topic),
      jsonb_build_object('question',trim(p_question),'options',p_options),'submitted',auth.uid())
    returning id into v_id;
    insert into public.learning_content_answer_keys(content_id,answer_index,explanation)
    values(v_id,p_answer_index,nullif(trim(p_explanation),''));
  else
    raise exception 'Unsupported content type';
  end if;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'learning_content_submitted','learning_content',v_id,
    jsonb_build_object('content_type',p_content_type,'class_id',p_class_id,'subject_id',p_subject_id));
  return v_id;
end;
$$;
revoke all on function public.submit_teacher_learning_content(uuid,uuid,uuid,text,text,text,text,text,jsonb,integer,text) from public, anon;
grant execute on function public.submit_teacher_learning_content(uuid,uuid,uuid,text,text,text,text,text,jsonb,integer,text) to authenticated;

-- Returns published content only for the signed-in student's class or a parent's verified linked child.
create or replace function public.get_published_learning_content()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare v_class_ids uuid[];
begin
  if auth.uid() is null or public.current_user_role() not in ('student','parent') then
    raise exception 'Student or parent sign-in required';
  end if;
  if public.current_user_role()='student' then
    select array_agg(distinct s.class_id) into v_class_ids
    from public.student_accounts sa join public.students s on s.id=sa.student_id
    where sa.user_id=auth.uid() and s.is_active=true;
  else
    select array_agg(distinct s.class_id) into v_class_ids
    from public.parent_student_links pl join public.students s on s.id=pl.student_id
    where pl.parent_user_id=auth.uid() and pl.verified_at is not null and s.is_active=true;
  end if;
  if coalesce(cardinality(v_class_ids),0)=0 then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',c.id,'content_type',c.content_type,'title',c.title,'topic',c.topic,
      'body',c.body,'question_data',c.question_data,
      'class_name',cl.name,'subject_name',su.name,
      'term_name',t.name,'academic_year',t.academic_year
    ) order by c.created_at desc)
    from public.learning_content c
    join public.school_classes cl on cl.id=c.class_id
    join public.subjects su on su.id=c.subject_id
    join public.academic_terms t on t.id=c.term_id
    where c.status='published' and c.class_id=any(v_class_ids)
  ),'[]'::jsonb);
end;
$$;
revoke all on function public.get_published_learning_content() from public, anon;
grant execute on function public.get_published_learning_content() to authenticated;

-- Teacher content is not directly visible to students until an administrator publishes it.
-- Parent visibility is limited to a verified linked child in the relevant class.
