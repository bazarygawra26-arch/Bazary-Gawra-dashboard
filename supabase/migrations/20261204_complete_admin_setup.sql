-- One-shot idempotent setup script for Bazary Gawra Admin Panel.
-- Safe to run on top of an existing database (fixes missing supplier_applications,
-- notifications, admin_audit_logs tables, seller approval columns, triggers that
-- notify admins on new requests, auto-enable login when verified/approved, and
-- refreshes the PostgREST schema cache).

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Profiles & Sellers columns
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS role text NOT NULL DEFAULT 'customer',
  ADD COLUMN IF NOT EXISTS account_status text NOT NULL DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS suspended_reason text,
  ADD COLUMN IF NOT EXISTS suspended_at timestamptz,
  ADD COLUMN IF NOT EXISTS suspended_by uuid;

ALTER TABLE public.sellers
  ADD COLUMN IF NOT EXISTS application_status text NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS application_reason text,
  ADD COLUMN IF NOT EXISTS application_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS application_reviewed_by uuid;

UPDATE public.sellers
SET application_status = CASE
  WHEN verification_status::text = 'verified' THEN 'approved'
  WHEN verification_status::text = 'suspended' THEN 'suspended'
  ELSE 'pending'
END
WHERE application_status = 'pending';

ALTER TABLE public.sellers
  DROP CONSTRAINT IF EXISTS sellers_application_status_check;
ALTER TABLE public.sellers
  ADD CONSTRAINT sellers_application_status_check
  CHECK (application_status IN ('pending', 'approved', 'rejected', 'changes_requested', 'suspended'));

-- 2. Missing central admin tables (supplier_applications, notifications, admin_audit_logs)
CREATE TABLE IF NOT EXISTS public.supplier_applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  applicant_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  business_name text NOT NULL,
  contact_name text,
  phone text,
  description text,
  business_details jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected', 'changes_requested', 'suspended')),
  decision_reason text,
  reviewed_at timestamptz,
  reviewed_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS supplier_applications_applicant_idx
  ON public.supplier_applications (applicant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS supplier_applications_status_idx
  ON public.supplier_applications (status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.admin_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id uuid NOT NULL,
  action text NOT NULL,
  affected_table text,
  affected_record_id text,
  before_data jsonb,
  after_data jsonb,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  recipient_id uuid,
  category text NOT NULL,
  title text NOT NULL,
  body text,
  link text,
  is_read boolean NOT NULL DEFAULT false,
  read_at timestamptz,
  dedupe_key text UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 3. Admin role helpers
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = auth.uid()
      AND lower(coalesce(role, '')) IN ('admin', 'super_admin', 'superadmin')
      AND coalesce(account_status, 'active') = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = auth.uid()
      AND lower(coalesce(role, '')) IN ('super_admin', 'superadmin')
      AND coalesce(account_status, 'active') = 'active'
  );
$$;

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_super_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_super_admin() TO authenticated;

-- 4. RLS & Grants for sellers, supplier_applications, notifications, admin_audit_logs, profiles
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sellers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.supplier_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "profiles self read" ON public.profiles;
CREATE POLICY "profiles self read" ON public.profiles
  FOR SELECT TO authenticated USING (id = auth.uid());
DROP POLICY IF EXISTS "admins read profiles" ON public.profiles;
CREATE POLICY "admins read profiles" ON public.profiles
  FOR SELECT TO authenticated USING (public.is_admin());

DROP POLICY IF EXISTS "admins read audit" ON public.admin_audit_logs;
CREATE POLICY "admins read audit" ON public.admin_audit_logs
  FOR SELECT TO authenticated USING (public.is_admin());

DROP POLICY IF EXISTS "recipient read notifications" ON public.notifications;
CREATE POLICY "recipient read notifications" ON public.notifications
  FOR SELECT TO authenticated USING (recipient_id = auth.uid() OR public.is_admin());
DROP POLICY IF EXISTS "recipient update notifications" ON public.notifications;
CREATE POLICY "recipient update notifications" ON public.notifications
  FOR UPDATE TO authenticated USING (recipient_id = auth.uid() OR public.is_admin())
  WITH CHECK (recipient_id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "admins read sellers" ON public.sellers;
CREATE POLICY "admins read sellers" ON public.sellers
  FOR SELECT TO authenticated USING (public.is_admin());
DROP POLICY IF EXISTS "public read active sellers" ON public.sellers;
CREATE POLICY "public read active sellers" ON public.sellers
  FOR SELECT TO anon, authenticated USING (is_active IS TRUE AND application_status = 'approved');
DROP POLICY IF EXISTS "owners read own seller" ON public.sellers;
CREATE POLICY "owners read own seller" ON public.sellers
  FOR SELECT TO authenticated USING (owner_id = auth.uid());
DROP POLICY IF EXISTS "users submit own seller applications" ON public.sellers;
CREATE POLICY "users submit own seller applications" ON public.sellers
  FOR INSERT TO authenticated
  WITH CHECK (owner_id = auth.uid() AND application_status = 'pending');
DROP POLICY IF EXISTS "owners update pending seller applications" ON public.sellers;
CREATE POLICY "owners update pending seller applications" ON public.sellers
  FOR UPDATE TO authenticated
  USING (owner_id = auth.uid() AND application_status IN ('pending', 'changes_requested'))
  WITH CHECK (owner_id = auth.uid() AND application_status IN ('pending', 'changes_requested'));

DROP POLICY IF EXISTS "applicants read own supplier applications" ON public.supplier_applications;
CREATE POLICY "applicants read own supplier applications" ON public.supplier_applications
  FOR SELECT TO authenticated USING (applicant_id = auth.uid());
DROP POLICY IF EXISTS "admins read supplier applications" ON public.supplier_applications;
CREATE POLICY "admins read supplier applications" ON public.supplier_applications
  FOR SELECT TO authenticated USING (public.is_admin());
DROP POLICY IF EXISTS "users submit supplier applications" ON public.supplier_applications;
CREATE POLICY "users submit supplier applications" ON public.supplier_applications
  FOR INSERT TO authenticated
  WITH CHECK (applicant_id = auth.uid() AND status = 'pending');

GRANT SELECT ON public.profiles, public.sellers, public.supplier_applications, public.admin_audit_logs, public.notifications TO authenticated;
GRANT SELECT ON public.sellers TO anon;
GRANT INSERT, UPDATE ON public.sellers TO authenticated;
GRANT INSERT ON public.supplier_applications TO authenticated;
GRANT UPDATE (is_read, read_at) ON public.notifications TO authenticated;

-- 5. Helper to enable Supabase Auth login when approved by admin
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
    id, role, account_status, suspended_reason, suspended_at, suspended_by
  )
  VALUES (
    p_user_id, 'customer', 'active', NULL, NULL, NULL
  )
  ON CONFLICT (id) DO UPDATE
  SET account_status = 'active',
      suspended_reason = NULL,
      suspended_at = NULL,
      suspended_by = NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_enable_auth_login(uuid) FROM PUBLIC, anon, authenticated;

-- 6. Admin approval & verification RPCs (safe with verification_status enum values 'unverified' / 'verified')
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
  IF lower(coalesce(old_profile.role, '')) IN ('super_admin', 'superadmin')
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
  next_verif_text text;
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

  IF EXISTS (
    SELECT 1 FROM pg_enum e
    JOIN pg_type t ON t.oid = e.enumtypid
    WHERE t.typname = 'verification_status' AND e.enumlabel = p_status
  ) THEN
    next_verif_text := p_status;
  ELSE
    next_verif_text := CASE WHEN p_status = 'verified' THEN 'verified' ELSE 'unverified' END;
  END IF;

  PERFORM set_config('app.seller_verification_review', 'on', true);
  PERFORM set_config('app.seller_application_review', 'on', true);

  UPDATE public.sellers
  SET verification_status = next_verif_text::public.verification_status,
      application_status = CASE
        WHEN p_status = 'verified' THEN 'approved'
        WHEN p_status = 'suspended' THEN 'suspended'
        WHEN p_status = 'pending' THEN 'pending'
        ELSE 'rejected'
      END,
      is_active = (p_status = 'verified'),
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
    jsonb_build_object('verification_status', old_seller.verification_status::text, 'application_status', old_seller.application_status),
    jsonb_build_object('verification_status', next_verif_text, 'application_status', CASE WHEN p_status = 'verified' THEN 'approved' ELSE p_status END),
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
      verification_status = (CASE WHEN p_status = 'approved' THEN 'verified' ELSE 'unverified' END)::public.verification_status,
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

REVOKE ALL ON FUNCTION public.admin_allow_user_login(uuid, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_set_account_status(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_update_seller_verification(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_review_seller_application(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_review_supplier_application(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_allow_user_login(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_account_status(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_seller_verification(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_seller_application(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_supplier_application(uuid, text, text) TO authenticated;

-- 7. Triggers: notify admins on new requests + enable login when verified directly in DB
CREATE OR REPLACE FUNCTION public.notify_admins_on_seller_request()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  row_data jsonb;
  store_label text;
  city_label text;
  app_status text;
  admin_rec record;
BEGIN
  row_data := to_jsonb(NEW);
  app_status := COALESCE(NULLIF(row_data->>'application_status', ''), NULLIF(row_data->>'verification_status', ''), 'unverified');

  IF app_status NOT IN ('pending', 'unverified') THEN
    RETURN NEW;
  END IF;

  store_label := COALESCE(
    NULLIF(row_data->>'name_ku', ''),
    NULLIF(row_data->>'name_en', ''),
    NULLIF(row_data->>'name_ar', ''),
    NULLIF(row_data->>'store_name', ''),
    NULLIF(row_data->>'owner_name', ''),
    'New Store'
  );
  city_label := COALESCE(NULLIF(row_data->>'city', ''), '');

  FOR admin_rec IN
    SELECT id
    FROM public.profiles
    WHERE lower(coalesce(role, '')) IN ('admin', 'super_admin', 'superadmin')
      AND coalesce(account_status, 'active') = 'active'
  LOOP
    INSERT INTO public.notifications (recipient_id, category, title, body, link, is_read, dedupe_key)
    VALUES (
      admin_rec.id,
      'seller_application',
      'New seller request: ' || store_label,
      CASE
        WHEN city_label <> '' THEN store_label || ' (' || city_label || ') submitted a store request awaiting review.'
        ELSE store_label || ' submitted a store request awaiting review.'
      END,
      '/stores',
      false,
      'seller_application:' || NEW.id::text || ':' || admin_rec.id::text
    )
    ON CONFLICT (dedupe_key) DO NOTHING;
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_admins_on_seller_request ON public.sellers;
CREATE TRIGGER trg_notify_admins_on_seller_request
  AFTER INSERT ON public.sellers
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_admins_on_seller_request();

CREATE OR REPLACE FUNCTION public.sync_seller_approval_auth_login()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  new_data jsonb := to_jsonb(NEW);
BEGIN
  IF NEW.owner_id IS NOT NULL
     AND (
       coalesce(new_data->>'verification_status', '') = 'verified'
       OR coalesce(new_data->>'application_status', '') = 'approved'
     ) THEN
    PERFORM public.admin_enable_auth_login(NEW.owner_id);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_seller_approval_auth_login ON public.sellers;
CREATE TRIGGER trg_sync_seller_approval_auth_login
  AFTER INSERT OR UPDATE OF verification_status, application_status ON public.sellers
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_seller_approval_auth_login();

CREATE OR REPLACE FUNCTION public.notify_admins_on_supplier_request()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  row_data jsonb;
  supplier_label text;
  city_label text;
  app_status text;
  admin_rec record;
BEGIN
  row_data := to_jsonb(NEW);
  app_status := COALESCE(NULLIF(row_data->>'status', ''), 'pending');

  IF app_status <> 'pending' THEN
    RETURN NEW;
  END IF;

  supplier_label := COALESCE(
    NULLIF(row_data->>'business_name', ''),
    NULLIF(row_data->>'company_name', ''),
    NULLIF(row_data->>'contact_name', ''),
    'New Supplier'
  );
  city_label := COALESCE(NULLIF(row_data->>'city', ''), '');

  FOR admin_rec IN
    SELECT id
    FROM public.profiles
    WHERE lower(coalesce(role, '')) IN ('admin', 'super_admin', 'superadmin')
      AND coalesce(account_status, 'active') = 'active'
  LOOP
    INSERT INTO public.notifications (recipient_id, category, title, body, link, is_read, dedupe_key)
    VALUES (
      admin_rec.id,
      'supplier_application',
      'New supplier request: ' || supplier_label,
      CASE
        WHEN city_label <> '' THEN supplier_label || ' (' || city_label || ') submitted a supplier application awaiting review.'
        ELSE supplier_label || ' submitted a supplier application awaiting review.'
      END,
      '/suppliers',
      false,
      'supplier_application:' || NEW.id::text || ':' || admin_rec.id::text
    )
    ON CONFLICT (dedupe_key) DO NOTHING;
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_admins_on_supplier_request ON public.supplier_applications;
CREATE TRIGGER trg_notify_admins_on_supplier_request
  AFTER INSERT ON public.supplier_applications
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_admins_on_supplier_request();

-- 8. Backfill admin notifications for existing pending/unverified stores & suppliers
INSERT INTO public.notifications (recipient_id, category, title, body, link, is_read, dedupe_key)
SELECT
  admin_p.id,
  'seller_application',
  'New seller request: ' || COALESCE(
    NULLIF(to_jsonb(s)->>'name_ku', ''),
    NULLIF(to_jsonb(s)->>'name_en', ''),
    NULLIF(to_jsonb(s)->>'name_ar', ''),
    NULLIF(to_jsonb(s)->>'store_name', ''),
    NULLIF(to_jsonb(s)->>'owner_name', ''),
    'New Store'
  ),
  COALESCE(
    NULLIF(to_jsonb(s)->>'name_ku', ''),
    NULLIF(to_jsonb(s)->>'name_en', ''),
    NULLIF(to_jsonb(s)->>'name_ar', ''),
    NULLIF(to_jsonb(s)->>'store_name', ''),
    NULLIF(to_jsonb(s)->>'owner_name', ''),
    'New Store'
  ) || ' submitted a store request awaiting review.',
  '/stores',
  false,
  'seller_application:' || s.id::text || ':' || admin_p.id::text
FROM public.sellers s
CROSS JOIN public.profiles admin_p
WHERE (
    coalesce(to_jsonb(s)->>'application_status', '') = 'pending'
    OR coalesce(to_jsonb(s)->>'verification_status', '') IN ('pending', 'unverified')
  )
  AND lower(coalesce(admin_p.role, '')) IN ('admin', 'super_admin', 'superadmin')
  AND coalesce(admin_p.account_status, 'active') = 'active'
ON CONFLICT (dedupe_key) DO NOTHING;

-- Backfill login confirmation for any sellers already verified in Supabase Table Editor
DO $$
DECLARE
  rec record;
BEGIN
  FOR rec IN
    SELECT owner_id
    FROM public.sellers
    WHERE owner_id IS NOT NULL
      AND (verification_status::text = 'verified' OR coalesce(application_status, '') = 'approved')
  LOOP
    PERFORM public.admin_enable_auth_login(rec.owner_id);
  END LOOP;
END;
$$;

-- 9. Realtime publication + PostgREST schema cache reload
DO $$
DECLARE
  tbl text;
BEGIN
  FOR tbl IN SELECT unnest(ARRAY['profiles', 'sellers', 'supplier_applications', 'notifications'])
  LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = tbl
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
    END IF;
  END LOOP;
END;
$$;

NOTIFY pgrst, 'reload schema';
