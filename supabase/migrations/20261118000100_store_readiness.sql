-- App Store readiness: capacity, one log per event, and in-app account deletion.
-- Run after 20261118000000_lock_down_rls.sql. All-or-nothing, like the first file.

begin;

-- ── Sign-up counts ───────────────────────────────────────────────────────
-- Students can only read their own sign-ups, so the app couldn't count everyone's and
-- "spots left" was wrong. This returns counts only, never who signed up.

create or replace function public.get_signup_counts(opportunity_ids uuid[])
returns table (opportunity_id uuid, signup_count bigint)
language sql stable security definer set search_path = ''
as $$
  select s.opportunity_id, count(*)
  from public.opportunity_signups s
  where s.opportunity_id = any (opportunity_ids)
  group by s.opportunity_id;
$$;

revoke all on function public.get_signup_counts(uuid[]) from public, anon;
grant execute on function public.get_signup_counts(uuid[]) to authenticated;

-- ── Capacity enforcement ─────────────────────────────────────────────────
-- Locking the opportunity row makes simultaneous sign-ups wait their turn, so two students
-- can't both take the last spot.

create or replace function private.enforce_capacity()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  max_spots integer;
  taken bigint;
begin
  select capacity into max_spots
  from public.opportunities
  where id = new.opportunity_id
  for update;

  if max_spots is not null then
    select count(*) into taken
    from public.opportunity_signups
    where opportunity_id = new.opportunity_id;

    if taken >= max_spots then
      raise exception 'this opportunity is full.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists enforce_capacity on public.opportunity_signups;
create trigger enforce_capacity
  before insert on public.opportunity_signups
  for each row execute function private.enforce_capacity();

-- ── One hour log per student per event ───────────────────────────────────
-- A policy instead of a unique constraint, so existing duplicate test data doesn't block this.

drop policy if exists "Students log hours for events they joined" on public.hour_logs;
create policy "Students log hours once for events they joined" on public.hour_logs
  for insert to authenticated
  with check (
    student_id = auth.uid()
    and hours_logged > 0 and hours_logged <= 24
    and exists (
      select 1 from public.opportunity_signups s
      where s.opportunity_id = hour_logs.opportunity_id and s.student_id = auth.uid()
    )
    and not exists (
      select 1 from public.hour_logs h
      where h.opportunity_id = hour_logs.opportunity_id and h.student_id = auth.uid()
    )
  );

-- ── Account deletion (required by Apple) ─────────────────────────────────
-- Deletes everything tied to the signed-in user. For an org, that includes its events and
-- every sign-up and hour log for them. Earned XP stays on students' profiles.

create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not signed in.';
  end if;

  delete from public.hour_logs
  where student_id = uid
     or opportunity_id in (select id from public.opportunities where org_id = uid);

  delete from public.opportunity_signups
  where student_id = uid
     or opportunity_id in (select id from public.opportunities where org_id = uid);

  delete from public.opportunities where org_id = uid;
  delete from public.profiles where id = uid;
  delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

commit;
