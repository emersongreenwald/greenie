-- Greenie's full database structure (tables, functions, triggers, RLS policies, grants).
-- Copied from the dev project with pg_dump on 2026-12-12; no data included.
-- Run once on a brand-new, empty Supabase project in the SQL Editor.
-- Changes for the new project: removed lines Supabase already sets up itself
-- (the public schema, the auto-RLS function, supabase_admin defaults) and
-- matched the dev project's locked-down default grants before creating tables.

begin;

-- New projects grant anon/authenticated full access to new tables by default.
-- The dev project revoked that during the RLS lockdown, so do the same before
-- any table is created; the grants at the bottom of this file add back exactly what dev has.
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated, service_role;
alter default privileges for role postgres in schema public revoke all on functions from anon, authenticated, service_role;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated, service_role;

--
-- PostgreSQL database dump
--


-- Dumped from database version 17.12
-- Dumped by pg_dump version 19.0

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: private; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA private;


--
-- Name: account_type; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.account_type AS ENUM (
    'student',
    'org'
);


--
-- Name: enforce_capacity(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.enforce_capacity() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: has_logged_hours(uuid); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.has_logged_hours(opportunity uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (
    select 1 from public.hour_logs
    where opportunity_id = opportunity and student_id = auth.uid()
  );
$$;


--
-- Name: is_verified_org(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.is_verified_org() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and account_type = 'org' and verified is true
  );
$$;


--
-- Name: award_xp_on_verification(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.award_xp_on_verification() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  DECLARE
    current_week TEXT := TO_CHAR(CURRENT_DATE, 'IYYY') || '-W' || TO_CHAR(CURRENT_DATE, 'IW');
    prev_week    TEXT := TO_CHAR(CURRENT_DATE - INTERVAL '7 days', 'IYYY') || '-W' || TO_CHAR(CURRENT_DATE - INTERVAL '7 
  days', 'IW');
  BEGIN
    IF NEW.status = 'verified' AND OLD.status != 'verified' THEN
      UPDATE profiles
      SET
        xp    = xp + ROUND(NEW.hours_logged * 10)::integer,
        level = FLOOR((xp + ROUND(NEW.hours_logged * 10)::integer) / 100)::integer + 1,
        streak = CASE
          WHEN last_streak_week = current_week THEN streak
          WHEN last_streak_week = prev_week    THEN streak + 1
          ELSE 1
        END,
        last_streak_week = CASE
          WHEN last_streak_week = current_week THEN last_streak_week
          ELSE current_week
        END 
      WHERE id = NEW.student_id;
    END IF;
    RETURN NEW;
  END;
  $$;


--
-- Name: delete_my_account(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_my_account() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: get_signup_counts(uuid[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_signup_counts(opportunity_ids uuid[]) RETURNS TABLE(opportunity_id uuid, signup_count bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select s.opportunity_id, count(*)
  from public.opportunity_signups s
  where s.opportunity_id = any (opportunity_ids)
  group by s.opportunity_id;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: hour_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hour_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    opportunity_id uuid NOT NULL,
    student_id uuid NOT NULL,
    hours_logged numeric(4,1) NOT NULL,
    actual_date date NOT NULL,
    service_description text,
    status text DEFAULT 'pending'::text NOT NULL,
    submitted_at timestamp with time zone DEFAULT now(),
    verified_at timestamp with time zone,
    CONSTRAINT hour_logs_hours_logged_check CHECK (((hours_logged > (0)::numeric) AND (hours_logged <= (24)::numeric))),
    CONSTRAINT hour_logs_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);


--
-- Name: opportunities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.opportunities (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    org_id uuid NOT NULL,
    title text NOT NULL,
    description text NOT NULL,
    location text NOT NULL,
    date date NOT NULL,
    hours_value numeric(4,1) NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    capacity integer,
    CONSTRAINT opportunities_hours_value_check CHECK ((hours_value > (0)::numeric))
);


--
-- Name: opportunity_signups; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.opportunity_signups (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    opportunity_id uuid NOT NULL,
    student_id uuid NOT NULL,
    signed_up_at timestamp with time zone DEFAULT now()
);


--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    account_type public.account_type NOT NULL,
    full_name text NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    school_name text,
    graduation_year smallint,
    phone text,
    xp integer DEFAULT 0 NOT NULL,
    level integer DEFAULT 1 NOT NULL,
    streak integer DEFAULT 0 NOT NULL,
    last_streak_week text,
    verified boolean DEFAULT false NOT NULL
);


--
-- Name: hour_logs hour_logs_opportunity_id_student_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hour_logs
    ADD CONSTRAINT hour_logs_opportunity_id_student_id_key UNIQUE (opportunity_id, student_id);


--
-- Name: hour_logs hour_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hour_logs
    ADD CONSTRAINT hour_logs_pkey PRIMARY KEY (id);


--
-- Name: opportunities opportunities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opportunities
    ADD CONSTRAINT opportunities_pkey PRIMARY KEY (id);


--
-- Name: opportunity_signups opportunity_signups_opportunity_id_student_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opportunity_signups
    ADD CONSTRAINT opportunity_signups_opportunity_id_student_id_key UNIQUE (opportunity_id, student_id);


--
-- Name: opportunity_signups opportunity_signups_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opportunity_signups
    ADD CONSTRAINT opportunity_signups_pkey PRIMARY KEY (id);


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);


--
-- Name: opportunity_signups enforce_capacity; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER enforce_capacity BEFORE INSERT ON public.opportunity_signups FOR EACH ROW EXECUTE FUNCTION private.enforce_capacity();


--
-- Name: hour_logs trigger_award_xp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_award_xp AFTER UPDATE ON public.hour_logs FOR EACH ROW EXECUTE FUNCTION public.award_xp_on_verification();


--
-- Name: hour_logs hour_logs_opportunity_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hour_logs
    ADD CONSTRAINT hour_logs_opportunity_id_fkey FOREIGN KEY (opportunity_id) REFERENCES public.opportunities(id) ON DELETE CASCADE;


--
-- Name: hour_logs hour_logs_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hour_logs
    ADD CONSTRAINT hour_logs_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: opportunities opportunities_org_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opportunities
    ADD CONSTRAINT opportunities_org_id_fkey FOREIGN KEY (org_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: opportunity_signups opportunity_signups_opportunity_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opportunity_signups
    ADD CONSTRAINT opportunity_signups_opportunity_id_fkey FOREIGN KEY (opportunity_id) REFERENCES public.opportunities(id) ON DELETE CASCADE;


--
-- Name: opportunity_signups opportunity_signups_student_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.opportunity_signups
    ADD CONSTRAINT opportunity_signups_student_id_fkey FOREIGN KEY (student_id) REFERENCES public.profiles(id) ON DELETE CASCADE;


--
-- Name: profiles profiles_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;


--
-- Name: profiles Create own student or org profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Create own student or org profile" ON public.profiles FOR INSERT TO authenticated WITH CHECK (((id = auth.uid()) AND (account_type = ANY (ARRAY['student'::public.account_type, 'org'::public.account_type]))));


--
-- Name: opportunities Logged-in users read opportunities; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Logged-in users read opportunities" ON public.opportunities FOR SELECT TO authenticated USING (true);


--
-- Name: opportunities Orgs delete their own opportunities; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Orgs delete their own opportunities" ON public.opportunities FOR DELETE TO authenticated USING ((org_id = auth.uid()));


--
-- Name: hour_logs Orgs read logs for their events; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Orgs read logs for their events" ON public.hour_logs FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.opportunities o
  WHERE ((o.id = hour_logs.opportunity_id) AND (o.org_id = auth.uid())))));


--
-- Name: opportunity_signups Orgs read signups for their events; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Orgs read signups for their events" ON public.opportunity_signups FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.opportunities o
  WHERE ((o.id = opportunity_signups.opportunity_id) AND (o.org_id = auth.uid())))));


--
-- Name: opportunity_signups Orgs remove signups from their events; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Orgs remove signups from their events" ON public.opportunity_signups FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.opportunities o
  WHERE ((o.id = opportunity_signups.opportunity_id) AND (o.org_id = auth.uid())))));


--
-- Name: profiles Read organization profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Read organization profiles" ON public.profiles FOR SELECT TO authenticated USING ((account_type = 'org'::public.account_type));


--
-- Name: profiles Read own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Read own profile" ON public.profiles FOR SELECT TO authenticated USING ((id = auth.uid()));


--
-- Name: opportunity_signups Students cancel own signups; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Students cancel own signups" ON public.opportunity_signups FOR DELETE TO authenticated USING ((student_id = auth.uid()));


--
-- Name: hour_logs Students log hours once for events they joined; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Students log hours once for events they joined" ON public.hour_logs FOR INSERT TO authenticated WITH CHECK (((student_id = auth.uid()) AND (hours_logged > (0)::numeric) AND (hours_logged <= (24)::numeric) AND (EXISTS ( SELECT 1
   FROM public.opportunity_signups s
  WHERE ((s.opportunity_id = hour_logs.opportunity_id) AND (s.student_id = auth.uid())))) AND (NOT private.has_logged_hours(opportunity_id))));


--
-- Name: hour_logs Students read own logs; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Students read own logs" ON public.hour_logs FOR SELECT TO authenticated USING ((student_id = auth.uid()));


--
-- Name: opportunity_signups Students read own signups; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Students read own signups" ON public.opportunity_signups FOR SELECT TO authenticated USING ((student_id = auth.uid()));


--
-- Name: opportunity_signups Students sign themselves up; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Students sign themselves up" ON public.opportunity_signups FOR INSERT TO authenticated WITH CHECK ((student_id = auth.uid()));


--
-- Name: profiles Update own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Update own profile" ON public.profiles FOR UPDATE TO authenticated USING ((id = auth.uid())) WITH CHECK ((id = auth.uid()));


--
-- Name: opportunities Verified orgs create their own opportunities; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Verified orgs create their own opportunities" ON public.opportunities FOR INSERT TO authenticated WITH CHECK (((org_id = auth.uid()) AND private.is_verified_org()));


--
-- Name: hour_logs Verified orgs decide pending logs for their events; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Verified orgs decide pending logs for their events" ON public.hour_logs FOR UPDATE TO authenticated USING (((status = 'pending'::text) AND private.is_verified_org() AND (EXISTS ( SELECT 1
   FROM public.opportunities o
  WHERE ((o.id = hour_logs.opportunity_id) AND (o.org_id = auth.uid())))))) WITH CHECK (((status = ANY (ARRAY['verified'::text, 'rejected'::text])) AND (EXISTS ( SELECT 1
   FROM public.opportunities o
  WHERE ((o.id = hour_logs.opportunity_id) AND (o.org_id = auth.uid()))))));


--
-- Name: opportunities Verified orgs edit their own opportunities; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Verified orgs edit their own opportunities" ON public.opportunities FOR UPDATE TO authenticated USING (((org_id = auth.uid()) AND private.is_verified_org())) WITH CHECK (((org_id = auth.uid()) AND private.is_verified_org()));


--
-- Name: profiles Verified orgs read students who joined their events; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Verified orgs read students who joined their events" ON public.profiles FOR SELECT TO authenticated USING (((account_type = 'student'::public.account_type) AND private.is_verified_org() AND (EXISTS ( SELECT 1
   FROM (public.opportunity_signups s
     JOIN public.opportunities o ON ((o.id = s.opportunity_id)))
  WHERE ((s.student_id = profiles.id) AND (o.org_id = auth.uid()))))));


--
-- Name: hour_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.hour_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: opportunities; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.opportunities ENABLE ROW LEVEL SECURITY;

--
-- Name: opportunity_signups; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.opportunity_signups ENABLE ROW LEVEL SECURITY;

--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA private; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA private TO authenticated;


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;


--
-- Name: FUNCTION has_logged_hours(opportunity uuid); Type: ACL; Schema: private; Owner: -
--

REVOKE ALL ON FUNCTION private.has_logged_hours(opportunity uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION private.has_logged_hours(opportunity uuid) TO authenticated;


--
-- Name: FUNCTION is_verified_org(); Type: ACL; Schema: private; Owner: -
--

REVOKE ALL ON FUNCTION private.is_verified_org() FROM PUBLIC;
GRANT ALL ON FUNCTION private.is_verified_org() TO authenticated;


--
-- Name: FUNCTION delete_my_account(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.delete_my_account() FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_my_account() TO authenticated;


--
-- Name: FUNCTION get_signup_counts(opportunity_ids uuid[]); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.get_signup_counts(opportunity_ids uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION public.get_signup_counts(opportunity_ids uuid[]) TO authenticated;


--
-- Name: TABLE hour_logs; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.hour_logs TO service_role;
GRANT SELECT ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.opportunity_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(opportunity_id) ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.student_id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(student_id) ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.hours_logged; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(hours_logged) ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.actual_date; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(actual_date) ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.service_description; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(service_description) ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.status; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(status) ON TABLE public.hour_logs TO authenticated;


--
-- Name: COLUMN hour_logs.verified_at; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE(verified_at) ON TABLE public.hour_logs TO authenticated;


--
-- Name: TABLE opportunities; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.opportunities TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.opportunities TO authenticated;


--
-- Name: TABLE opportunity_signups; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.opportunity_signups TO service_role;
GRANT SELECT,INSERT,DELETE ON TABLE public.opportunity_signups TO authenticated;


--
-- Name: TABLE profiles; Type: ACL; Schema: public; Owner: -
--

GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE public.profiles TO service_role;
GRANT SELECT ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.id; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(id) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.account_type; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(account_type) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.full_name; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(full_name),UPDATE(full_name) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.school_name; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(school_name) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.graduation_year; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(graduation_year),UPDATE(graduation_year) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.phone; Type: ACL; Schema: public; Owner: -
--

GRANT INSERT(phone),UPDATE(phone) ON TABLE public.profiles TO authenticated;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO postgres;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO postgres;


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO postgres;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLES TO service_role;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- PostgreSQL database dump complete
--

commit;
