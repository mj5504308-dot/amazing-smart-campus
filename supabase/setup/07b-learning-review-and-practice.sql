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
create policy "admins read practice attempts"
on public.practice_attempts for select to authenticated
using (public.is_school_admin());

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
