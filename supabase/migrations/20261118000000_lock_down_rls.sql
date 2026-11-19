-- Lock down Greenie's database before the school pilot.
--
-- Run once in the Supabase SQL Editor. Everything is wrapped in one transaction:
-- if any statement fails, the database is left exactly as it was.
--
-- What this enforces:
--   * Only the database awards XP. Students and orgs can't write xp, level, streak,
--     verified, or account_type.
--   * Profiles are private: students see themselves, everyone sees org profiles,
--     verified orgs see students who joined their events, verified schools see their own students.
--   * Students can only log 0-24 hours, and only for events they signed up for.
--   * Only verified orgs can post events or decide on hour logs, and a decision is final.

begin;

-- ── Helpers ──────────────────────────────────────────────────────────────
-- Policies on profiles can't query profiles directly (infinite recursion), so these run
-- as the owner. The private schema isn't exposed by the Supabase API, so nobody can call them directly.

create schema if not exists private;
grant usage on schema private to authenticated;

create or replace function private.is_verified_org()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and account_type = 'org' and verified is true
  );
$$;

create or replace function private.verified_school_name()
returns text
language sql stable security definer set search_path = ''
as $$
  select school_name from public.profiles
  where id = auth.uid() and account_type = 'school' and verified is true;
$$;

revoke all on function private.is_verified_org() from public;
revoke all on function private.verified_school_name() from public;
grant execute on function private.is_verified_org() to authenticated;
grant execute on function private.verified_school_name() to authenticated;

-- ── XP trigger ───────────────────────────────────────────────────────────
-- It ran with the verifying org's permissions, so RLS silently blocked the update to the
-- student's profile and no XP was ever awarded. Running as the owner lets it through, and the
-- fixed search_path stops anyone from swapping in a fake "profiles" table.

alter function public.award_xp_on_verification() security definer;
alter function public.award_xp_on_verification() set search_path = public;

-- ── Start from a clean slate ─────────────────────────────────────────────

do $$
declare pol record;
begin
  for pol in
    select policyname, tablename from pg_policies
    where schemaname = 'public'
      and tablename in ('profiles', 'opportunities', 'opportunity_signups', 'hour_logs')
  loop
    execute format('drop policy %I on public.%I', pol.policyname, pol.tablename);
  end loop;
end $$;

alter table public.profiles            enable row level security;
alter table public.opportunities       enable row level security;
alter table public.opportunity_signups enable row level security;
alter table public.hour_logs           enable row level security;

-- ── Table permissions: only what the app uses ────────────────────────────
-- RLS decides which rows; these grants decide which tables and columns. Both must allow an action.

revoke all on public.profiles, public.opportunities, public.opportunity_signups, public.hour_logs
  from anon, authenticated;

grant select on public.profiles to authenticated;
grant insert (id, account_type, full_name, school_name, graduation_year, phone) on public.profiles to authenticated;
grant update (full_name, phone, graduation_year) on public.profiles to authenticated;

grant select, insert, update, delete on public.opportunities to authenticated;

grant select, insert, delete on public.opportunity_signups to authenticated;

grant select on public.hour_logs to authenticated;
grant insert (opportunity_id, student_id, hours_logged, actual_date, service_description) on public.hour_logs to authenticated;
grant update (status, verified_at) on public.hour_logs to authenticated;

-- ── profiles ─────────────────────────────────────────────────────────────

create policy "Read own profile" on public.profiles
  for select to authenticated
  using (id = auth.uid());

create policy "Read organization profiles" on public.profiles
  for select to authenticated
  using (account_type = 'org');

create policy "Verified orgs read students who joined their events" on public.profiles
  for select to authenticated
  using (
    account_type = 'student'
    and private.is_verified_org()
    and exists (
      select 1
      from public.opportunity_signups s
      join public.opportunities o on o.id = s.opportunity_id
      where s.student_id = profiles.id and o.org_id = auth.uid()
    )
  );

create policy "Verified schools read their own students" on public.profiles
  for select to authenticated
  using (account_type = 'student' and school_name = private.verified_school_name());

-- School admins are created by hand, never through sign-up
create policy "Create own student or org profile" on public.profiles
  for insert to authenticated
  with check (id = auth.uid() and account_type in ('student', 'org'));

create policy "Update own profile" on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- ── opportunities ────────────────────────────────────────────────────────

create policy "Logged-in users read opportunities" on public.opportunities
  for select to authenticated
  using (true);

create policy "Verified orgs create their own opportunities" on public.opportunities
  for insert to authenticated
  with check (org_id = auth.uid() and private.is_verified_org());

create policy "Verified orgs edit their own opportunities" on public.opportunities
  for update to authenticated
  using (org_id = auth.uid() and private.is_verified_org())
  with check (org_id = auth.uid() and private.is_verified_org());

create policy "Orgs delete their own opportunities" on public.opportunities
  for delete to authenticated
  using (org_id = auth.uid());

-- ── opportunity_signups ──────────────────────────────────────────────────

create policy "Students read own signups" on public.opportunity_signups
  for select to authenticated
  using (student_id = auth.uid());

create policy "Orgs read signups for their events" on public.opportunity_signups
  for select to authenticated
  using (exists (
    select 1 from public.opportunities o
    where o.id = opportunity_signups.opportunity_id and o.org_id = auth.uid()
  ));

create policy "Students sign themselves up" on public.opportunity_signups
  for insert to authenticated
  with check (student_id = auth.uid());

create policy "Students cancel own signups" on public.opportunity_signups
  for delete to authenticated
  using (student_id = auth.uid());

create policy "Orgs remove signups from their events" on public.opportunity_signups
  for delete to authenticated
  using (exists (
    select 1 from public.opportunities o
    where o.id = opportunity_signups.opportunity_id and o.org_id = auth.uid()
  ));

-- ── hour_logs ────────────────────────────────────────────────────────────

create policy "Students read own logs" on public.hour_logs
  for select to authenticated
  using (student_id = auth.uid());

create policy "Orgs read logs for their events" on public.hour_logs
  for select to authenticated
  using (exists (
    select 1 from public.opportunities o
    where o.id = hour_logs.opportunity_id and o.org_id = auth.uid()
  ));

create policy "Verified schools read their students' verified logs" on public.hour_logs
  for select to authenticated
  using (
    status = 'verified'
    and exists (
      select 1 from public.profiles p
      where p.id = hour_logs.student_id
        and p.account_type = 'student'
        and p.school_name = private.verified_school_name()
    )
  );

create policy "Students log hours for events they joined" on public.hour_logs
  for insert to authenticated
  with check (
    student_id = auth.uid()
    and hours_logged > 0 and hours_logged <= 24
    and exists (
      select 1 from public.opportunity_signups s
      where s.opportunity_id = hour_logs.opportunity_id and s.student_id = auth.uid()
    )
  );

-- Only pending logs can be decided, and only once: flipping verified -> pending -> verified
-- would re-run the XP trigger and award XP again.
create policy "Verified orgs decide pending logs for their events" on public.hour_logs
  for update to authenticated
  using (
    status = 'pending'
    and private.is_verified_org()
    and exists (
      select 1 from public.opportunities o
      where o.id = hour_logs.opportunity_id and o.org_id = auth.uid()
    )
  )
  with check (
    status in ('verified', 'rejected')
    and exists (
      select 1 from public.opportunities o
      where o.id = hour_logs.opportunity_id and o.org_id = auth.uid()
    )
  );

commit;
