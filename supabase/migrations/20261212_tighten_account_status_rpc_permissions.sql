-- Restrict internal SECURITY DEFINER and trigger functions from direct API execution.
REVOKE ALL ON FUNCTION public.assert_current_member_active() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.assert_current_member_active() TO postgres, service_role;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.initialize_member_account_status() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.buy_feature_pass(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.buy_feature_pass(text, integer) TO authenticated;
ALTER FUNCTION public.buy_feature_pass(text, integer) SET search_path = pg_catalog, public;

REVOKE ALL ON FUNCTION public.has_admin_role(text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_admin_role(text[]) TO authenticated;
