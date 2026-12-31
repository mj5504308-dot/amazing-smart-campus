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
       or p_options is null or jsonb_typeof(p_options) <> 'array'
       or p_question is null or length(trim(p_question)) not between 1 and 1000 then
      raise exception 'A question needs four options and one correct answer';
    end if;
    if jsonb_array_length(p_options) <> 4 then
      raise exception 'A question needs exactly four options';
    end if;
    if exists (
      select 1
      from jsonb_array_elements_text(p_options) as opt(value)
      where length(trim(value)) not between 1 and 300
    ) then
      raise exception 'Each option must contain 1 to 300 characters';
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
