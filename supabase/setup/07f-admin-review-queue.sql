create or replace function public.get_admin_learning_review_queue()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',c.id,
      'content_type',c.content_type,
      'title',c.title,
      'topic',c.topic,
      'status',c.status,
      'created_at',c.created_at,
      'class_id',c.class_id,
      'subject_id',c.subject_id,
      'term_id',c.term_id,
      'teacher_user_id',c.teacher_user_id,
      'class_name',cl.name,
      'subject_name',su.name,
      'term_name',t.name,
      'academic_year',t.academic_year,
      'teacher_name',coalesce(p.full_name,'Teacher')
    ) order by c.created_at asc)
    from public.learning_content c
    join public.school_classes cl on cl.id=c.class_id
    join public.subjects su on su.id=c.subject_id
    join public.academic_terms t on t.id=c.term_id
    left join public.profiles p on p.id=c.teacher_user_id
    where c.status in ('submitted','approved')
  ),'[]'::jsonb);
end;
$$;
revoke all on function public.get_admin_learning_review_queue() from public, anon;
grant execute on function public.get_admin_learning_review_queue() to authenticated;
