-- Ensure accepting/approving a seller, supplier, or user in the admin panel
-- immediately enables login in Supabase Auth (without requiring an email
-- confirmation link) and keeps application/verification/active flags in sync.

CREATE OR REPLACE FUNCTION public.admin_enable_auth_login(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;

  UPDATE auth.users
  SET email_confirmed_at = COALESCE(email_confirmed_at, now()),
      banned_until = NULL
  WHERE id = p_user_id;

  PERFORM set_config('app.super_admin_provisioning', 'on', true);
  PERFORM set_config('app.admin_status_change', 'on', true);

  INSERT INTO public.profiles (
    id,
    role,
    account_status,
    suspended_reason,
    suspended_at,
    suspended_by
  )
  VALUES (
    p_user_id,
    'customer',
    'active',
    NULL,
    NULL,
    NULL
  )
  ON CONFLICT (id) DO UPDATE
  SET account_status = 'active',
      suspended_reason = NULL,
      suspended_at = NULL,
      suspended_by = NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_enable_auth_login(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_account_status(
  p_user_id uuid,
  p_status text,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  old_profile public.profiles%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
  END IF;
  IF p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'You cannot suspend your own account' USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('active', 'suspended') THEN
    RAISE EXCEPTION 'Unsupported account status' USING ERRCODE = '22023';
  END IF;
  IF p_status = 'suspended' AND (p_reason IS NULL OR length(trim(p_reason)) < 3) THEN
    RAISE EXCEPTION 'A reason is required to suspend an account' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO old_profile
  FROM public.profiles
  WHERE id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
  END IF;
  IF lower(old_profile.role) IN ('super_admin', 'superadmin')
     AND NOT public.is_super_admin() THEN
    RAISE EXCEPTION 'Only a Super Admin may modify a Super Admin account' USING ERRCODE = '42501';
  END IF;

  PERFORM set_config('app.admin_status_change', 'on', true);
  UPDATE public.profiles
  SET account_status = p_status,
      suspended_reason = CASE WHEN p_status = 'suspended' THEN trim(p_reason) ELSE NULL END,
      suspended_at = CASE WHEN p_status = 'suspended' THEN now() ELSE NULL END,
      suspended_by = CASE WHEN p_status = 'suspended' THEN auth.uid() ELSE NULL END
  WHERE id = p_user_id;

  IF p_status = 'active' THEN
    PERFORM public.admin_enable_auth_login(p_user_id);
  END IF;

  INSERT INTO public.admin_audit_logs (
    admin_id, action, affected_table, affected_record_id, before_data, after_data, reason
  )
  VALUES (
    auth.uid(), 'profile_account_status_changed', 'profiles', p_user_id::text,
    jsonb_build_object('account_status', old_profile.account_status),
    jsonb_build_object('account_status', p_status),
    nullif(trim(p_reason), '')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_seller_verification(
  p_seller_id uuid,
  p_status text,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  old_seller public.sellers%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('verified', 'pending', 'unverified', 'suspended') THEN
    RAISE EXCEPTION 'Unsupported verification status' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO old_seller
  FROM public.sellers
  WHERE id = p_seller_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Seller not found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM set_config('app.seller_verification_review', 'on', true);
  PERFORM set_config('app.seller_application_review', 'on', true);

  UPDATE public.sellers
  SET verification_status = p_status,
      application_status = CASE
        WHEN p_status = 'verified' THEN 'approved'
        WHEN p_status = 'suspended' THEN 'suspended'
        WHEN p_status = 'unverified' AND old_seller.application_status = 'approved' THEN 'rejected'
        ELSE old_seller.application_status
      END,
      is_active = CASE
        WHEN p_status = 'verified' THEN true
        WHEN p_status IN ('suspended', 'unverified') THEN false
        ELSE old_seller.is_active
      END,
      application_reviewed_at = CASE
        WHEN p_status = 'verified' THEN COALESCE(old_seller.application_reviewed_at, now())
        ELSE old_seller.application_reviewed_at
      END,
      application_reviewed_by = CASE
        WHEN p_status = 'verified' THEN COALESCE(old_seller.application_reviewed_by, auth.uid())
        ELSE old_seller.application_reviewed_by
      END,
      updated_at = now()
  WHERE id = p_seller_id;

  IF p_status = 'verified' AND old_seller.owner_id IS NOT NULL THEN
    PERFORM public.admin_enable_auth_login(old_seller.owner_id);
  END IF;

  INSERT INTO public.admin_audit_logs (
    admin_id, action, affected_table, affected_record_id, before_data, after_data, reason
  )
  VALUES (
    auth.uid(), 'seller_verification_' || p_status, 'sellers', p_seller_id::text,
    jsonb_build_object('verification_status', old_seller.verification_status, 'application_status', old_seller.application_status),
    jsonb_build_object('verification_status', p_status, 'application_status', CASE WHEN p_status = 'verified' THEN 'approved' ELSE old_seller.application_status END),
    nullif(trim(p_reason), '')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_seller_application(
  p_seller_id uuid,
  p_status text,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  old_seller public.sellers%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('approved', 'rejected', 'changes_requested', 'suspended') THEN
    RAISE EXCEPTION 'Unsupported seller application status' USING ERRCODE = '22023';
  END IF;
  IF p_status IN ('rejected', 'changes_requested', 'suspended')
     AND (p_reason IS NULL OR length(trim(p_reason)) < 3) THEN
    RAISE EXCEPTION 'A reason is required for this decision' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO old_seller
  FROM public.sellers
  WHERE id = p_seller_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Seller application not found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM set_config('app.seller_application_review', 'on', true);
  PERFORM set_config('app.seller_verification_review', 'on', true);

  UPDATE public.sellers
  SET application_status = p_status,
      verification_status = CASE
        WHEN p_status = 'approved' THEN 'verified'
        WHEN p_status = 'suspended' THEN 'suspended'
        WHEN p_status = 'rejected' THEN 'unverified'
        ELSE 'pending'
      END,
      application_reason = nullif(trim(p_reason), ''),
      application_reviewed_at = now(),
      application_reviewed_by = auth.uid(),
      is_active = (p_status = 'approved'),
      updated_at = now()
  WHERE id = p_seller_id;

  IF p_status = 'approved' AND old_seller.owner_id IS NOT NULL THEN
    PERFORM public.admin_enable_auth_login(old_seller.owner_id);
  END IF;

  UPDATE public.notifications
  SET is_read = true,
      read_at = now()
  WHERE dedupe_key LIKE ('seller_application:' || p_seller_id::text || ':%')
    AND recipient_id IN (
      SELECT id FROM public.profiles
      WHERE lower(coalesce(role, '')) IN ('admin', 'super_admin', 'superadmin')
    );

  INSERT INTO public.admin_audit_logs (
    admin_id, action, affected_table, affected_record_id, before_data, after_data, reason
  )
  VALUES (
    auth.uid(), 'seller_application_' || p_status, 'sellers', p_seller_id::text,
    jsonb_build_object('application_status', old_seller.application_status, 'is_active', old_seller.is_active),
    jsonb_build_object('application_status', p_status, 'is_active', p_status = 'approved'),
    nullif(trim(p_reason), '')
  );

  IF old_seller.owner_id IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_id, category, title, body, link, dedupe_key)
    VALUES (
      old_seller.owner_id,
      'seller_application',
      'Seller application ' || p_status,
      coalesce(nullif(trim(p_reason), ''), 'Your application status has been updated.'),
      '/account/business',
      'seller_application:' || p_seller_id::text || ':' || p_status
    )
    ON CONFLICT (dedupe_key) DO NOTHING;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_supplier_application(
  p_application_id uuid,
  p_status text,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  old_application public.supplier_applications%ROWTYPE;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('approved', 'rejected', 'changes_requested', 'suspended') THEN
    RAISE EXCEPTION 'Unsupported supplier application status' USING ERRCODE = '22023';
  END IF;
  IF p_status IN ('rejected', 'changes_requested', 'suspended')
     AND (p_reason IS NULL OR length(trim(p_reason)) < 3) THEN
    RAISE EXCEPTION 'A reason is required for this decision' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO old_application
  FROM public.supplier_applications
  WHERE id = p_application_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Supplier application not found' USING ERRCODE = 'P0002';
  END IF;

  PERFORM set_config('app.supplier_application_review', 'on', true);
  UPDATE public.supplier_applications
  SET status = p_status,
      decision_reason = nullif(trim(p_reason), ''),
      reviewed_at = now(),
      reviewed_by = auth.uid(),
      updated_at = now()
  WHERE id = p_application_id;

  IF p_status = 'approved' AND old_application.applicant_id IS NOT NULL THEN
    PERFORM public.admin_enable_auth_login(old_application.applicant_id);
  END IF;

  UPDATE public.notifications
  SET is_read = true,
      read_at = now()
  WHERE dedupe_key LIKE ('supplier_application:' || p_application_id::text || ':%')
    AND recipient_id IN (
      SELECT id FROM public.profiles
      WHERE lower(coalesce(role, '')) IN ('admin', 'super_admin', 'superadmin')
    );

  INSERT INTO public.admin_audit_logs (
    admin_id, action, affected_table, affected_record_id, before_data, after_data, reason
  )
  VALUES (
    auth.uid(), 'supplier_application_' || p_status, 'supplier_applications', p_application_id::text,
    jsonb_build_object('status', old_application.status),
    jsonb_build_object('status', p_status),
    nullif(trim(p_reason), '')
  );

  INSERT INTO public.notifications (recipient_id, category, title, body, link, dedupe_key)
  VALUES (
    old_application.applicant_id,
    'supplier_application',
    'Supplier application ' || p_status,
    coalesce(nullif(trim(p_reason), ''), 'Your application status has been updated.'),
    '/account/business',
    'supplier_application:' || p_application_id::text || ':' || p_status
  )
  ON CONFLICT (dedupe_key) DO NOTHING;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_allow_user_login(
  p_user_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
  END IF;
  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'User ID is required' USING ERRCODE = '22023';
  END IF;

  PERFORM public.admin_enable_auth_login(p_user_id);

  INSERT INTO public.admin_audit_logs (
    admin_id, action, affected_table, affected_record_id, before_data, after_data, reason
  )
  VALUES (
    auth.uid(),
    'profile_login_allowed',
    'profiles',
    p_user_id::text,
    NULL,
    jsonb_build_object('email_confirmed', true, 'account_status', 'active'),
    coalesce(nullif(trim(p_reason), ''), 'Login approved by administrator')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_allow_user_login(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_allow_user_login(uuid, text) TO authenticated;

