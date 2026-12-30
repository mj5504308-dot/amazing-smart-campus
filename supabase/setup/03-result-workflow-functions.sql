-- Important production checklist:
-- 1. Configure Supabase Auth email verification and secure password reset.
-- 2. Create the first admin profile through a trusted, adult-controlled process.
-- 3. Test every RLS policy with separate student, parent, teacher and admin accounts.
-- 4. Add a server-side/IP-aware rate limiter before exposing code redemption publicly.
-- 5. Review local data-protection requirements, backups, retention and consent before real records.
-- 6. Do not put the Supabase service-role key in browser or Android code.


-- Administrator-controlled review and publication workflow.
create or replace function public.review_student_result(
  p_result_id uuid,
  p_decision text,
  p_admin_comment text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old_status text;
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;
  if p_decision not in ('approve','return') then
    raise exception 'Decision must be approve or return';
  end if;

  select status into v_old_status
  from public.student_results where id = p_result_id for update;
  if not found or v_old_status <> 'submitted' then
    raise exception 'Only submitted results can be reviewed';
  end if;

  if p_decision = 'approve' then
    update public.student_results
    set status = 'approved', approved_by = auth.uid(),
        approved_at = now(), updated_at = now()
    where id = p_result_id;
  else
    update public.student_results
    set status = 'returned', approved_by = null,
        approved_at = null, teacher_comment = concat_ws(E'\n', teacher_comment, p_admin_comment),
        updated_at = now()
    where id = p_result_id;
  end if;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, details)
  values(auth.uid(), case when p_decision = 'approve' then 'result_approved' else 'result_returned' end,
         'student_result', p_result_id,
         jsonb_build_object('previous_status', v_old_status, 'decision', p_decision));
end;
$$;

create or replace function public.publish_student_result(p_result_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_school_admin() then
    raise exception 'Administrator permission required';
  end if;

  update public.student_results
  set status = 'published', published_at = now(), updated_at = now()
  where id = p_result_id and status = 'approved';

  if not found then
    raise exception 'Only an approved result can be published';
  end if;

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id)
  values(auth.uid(), 'result_published', 'student_result', p_result_id);
end;
$$;

revoke all on function public.review_student_result(uuid,text,text) from public, anon;
grant execute on function public.review_student_result(uuid,text,text) to authenticated;
revoke all on function public.publish_student_result(uuid) from public, anon;
grant execute on function public.publish_student_result(uuid) to authenticated;
