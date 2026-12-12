-- Require an active account for authenticated access to member-facing tables.
CREATE OR REPLACE FUNCTION public.is_current_member_active()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL THEN false
    ELSE COALESCE(
      (SELECT s.account_status = 'active'
       FROM public.member_account_status s
       WHERE s.user_id = auth.uid()),
      true
    )
  END;
$$;

REVOKE ALL ON FUNCTION public.is_current_member_active() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_current_member_active() TO authenticated;

-- Restrictive policies are ANDed with existing permissive policies.
-- Anonymous public browsing remains governed by existing policies.
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'active_pings', 'appointments', 'connect_requests', 'feature_passes',
    'map_reports', 'notifications', 'pets', 'profiles', 'referral_claims',
    'token_transactions', 'user_trust'
  ]
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS member_account_active_guard ON public.%I', t);
    EXECUTE format(
      'CREATE POLICY member_account_active_guard ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING (public.is_current_member_active()) WITH CHECK (public.is_current_member_active())',
      t
    );
  END LOOP;
END;
$$;
