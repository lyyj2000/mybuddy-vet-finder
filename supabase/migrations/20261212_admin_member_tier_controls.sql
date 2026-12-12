-- MyBuddy Admin Stage 2: audited member tier changes
-- Run once in the Supabase SQL Editor.

CREATE TABLE IF NOT EXISTS public.admin_member_tier_audit_log (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_user_id uuid NOT NULL,
    target_user_id uuid NOT NULL,
    old_tier text NOT NULL,
    new_tier text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.admin_member_tier_audit_log ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.admin_member_tier_audit_log FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_update_member_tier(
    p_target_user_id uuid,
    p_new_tier text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_actor_id uuid;
    v_old_tier text;
BEGIN
    v_actor_id := auth.uid();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF NOT public.has_admin_role(ARRAY['admin', 'super_admin']::text[]) THEN
        RAISE EXCEPTION 'Not authorised to manage member tiers';
    END IF;

    IF p_new_tier NOT IN ('Red', 'Silver', 'Gold') THEN
        RAISE EXCEPTION 'Invalid membership tier';
    END IF;

    IF p_target_user_id IS NULL THEN
        RAISE EXCEPTION 'Target member is required';
    END IF;

    IF v_actor_id = p_target_user_id THEN
        RAISE EXCEPTION 'You cannot change your own membership tier';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.admin_roles
        WHERE user_id = p_target_user_id
    ) THEN
        RAISE EXCEPTION 'Admin accounts are protected from member tier changes';
    END IF;

    SELECT COALESCE(tier, 'Red')
      INTO v_old_tier
      FROM public.profiles
     WHERE id = p_target_user_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member account not found';
    END IF;

    IF v_old_tier = p_new_tier THEN
        RETURN jsonb_build_object(
            'success', true,
            'message', 'Member already has this tier',
            'old_tier', v_old_tier,
            'new_tier', p_new_tier
        );
    END IF;

    UPDATE public.profiles
       SET tier = p_new_tier
     WHERE id = p_target_user_id;

    INSERT INTO public.admin_member_tier_audit_log
        (actor_user_id, target_user_id, old_tier, new_tier)
    VALUES
        (v_actor_id, p_target_user_id, v_old_tier, p_new_tier);

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Membership tier updated successfully',
        'old_tier', v_old_tier,
        'new_tier', p_new_tier
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_update_member_tier(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_member_tier(uuid, text) TO authenticated;
