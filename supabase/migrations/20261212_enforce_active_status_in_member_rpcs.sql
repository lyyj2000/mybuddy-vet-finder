-- Enforce account status inside member-facing SECURITY DEFINER RPCs,
-- which bypass ordinary table RLS policies.
CREATE OR REPLACE FUNCTION public.assert_current_member_active()
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  IF NOT public.is_current_member_active() THEN
    RAISE EXCEPTION 'Your MyBuddy account is suspended or deactivated.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.assert_current_member_active() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assert_current_member_active() TO authenticated;

DO $$
DECLARE
  f record;
  src text;
  body_start integer;
  begin_offset integer;
  insertion_point integer;
BEGIN
  FOR f IN
    SELECT p.oid
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prokind = 'f'
      AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
      AND p.proname IN (
        'accept_connect_request', 'decline_connect_request',
        'buy_feature_pass', 'claim_referral', 'verify_meetup_gps'
      )
  LOOP
    src := pg_get_functiondef(f.oid);
    body_start := position('AS $function$' in src);
    IF body_start = 0 THEN
      RAISE EXCEPTION 'Could not locate function body for %', f.oid::regprocedure;
    END IF;
    begin_offset := position('BEGIN' in substring(src from body_start));
    IF begin_offset = 0 THEN
      RAISE EXCEPTION 'Could not locate PL/pgSQL BEGIN for %', f.oid::regprocedure;
    END IF;
    insertion_point := body_start + begin_offset + length('BEGIN');
    src := overlay(
      src placing E'\n  PERFORM public.assert_current_member_active();'
      from insertion_point for 0
    );
    EXECUTE src;
  END LOOP;
END;
$$;
