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
