-- The "log once" check queried hour_logs from inside an hour_logs policy, which Postgres
-- rejects as infinite recursion, so no student could log hours. The helper runs as the owner,
-- outside RLS, the same way private.is_verified_org() does for profiles.

begin;

create or replace function private.has_logged_hours(opportunity uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.hour_logs
    where opportunity_id = opportunity and student_id = auth.uid()
  );
$$;

revoke all on function private.has_logged_hours(uuid) from public;
grant execute on function private.has_logged_hours(uuid) to authenticated;

drop policy if exists "Students log hours once for events they joined" on public.hour_logs;
create policy "Students log hours once for events they joined" on public.hour_logs
  for insert to authenticated
  with check (
    student_id = auth.uid()
    and hours_logged > 0 and hours_logged <= 24
    and exists (
      select 1 from public.opportunity_signups s
      where s.opportunity_id = hour_logs.opportunity_id and s.student_id = auth.uid()
    )
    and not private.has_logged_hours(hour_logs.opportunity_id)
  );

commit;
