-- Restrict direct notification creation to signed-in members.
-- Click & Connect and Lost Pet alerts still insert notifications from the
-- authenticated user's session; the active-member restrictive policy remains
-- in force. Admin account-status notifications are created by the protected
-- SECURITY DEFINER RPC and are unaffected.
BEGIN;

DROP POLICY IF EXISTS "Users can insert notifications for buddies"
ON public.notifications;

CREATE POLICY "Authenticated members can insert buddy notifications"
ON public.notifications
FOR INSERT
TO authenticated
WITH CHECK (auth.uid() IS NOT NULL);

REVOKE INSERT ON TABLE public.notifications FROM anon;

COMMIT;
