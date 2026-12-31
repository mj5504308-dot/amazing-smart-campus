create or replace function public.resolve_teacher_learning_ids(
  p_class_name text,
  p_subject_name text,
  p_term_name text
)
returns table(class_id uuid, subject_id uuid, term_id uuid)
language sql
stable
security definer
set search_path = public
as $$
  select c.id, s.id, t.id
  from public.teacher_subject_assignments a
  join public.school_classes c on c.id = a.class_id and c.is_active = true
  join public.subjects s on s.id = a.subject_id and s.is_active = true
  join public.academic_terms t on t.id = a.term_id and t.is_active = true
  where a.teacher_user_id = auth.uid()
    and public.current_user_role() = 'teacher'
    and lower(trim(c.name)) = lower(trim(p_class_name))
    and lower(trim(s.name)) = lower(trim(p_subject_name))
    and lower(trim(t.name)) = lower(trim(p_term_name))
  limit 1;
$$;

revoke all on function public.resolve_teacher_learning_ids(text,text,text) from public, anon;
grant execute on function public.resolve_teacher_learning_ids(text,text,text) to authenticated;
