-- Automatically notify all active admins in public.notifications whenever a new
-- seller/store request or supplier application is created, and ensure Realtime
-- streams notifications & application tables cleanly.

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
  app_status := COALESCE(
    NULLIF(row_data->>'application_status', ''),
    NULLIF(row_data->>'verification_status', ''),
    'pending'
  );

  IF app_status <> 'pending' THEN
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
    INSERT INTO public.notifications (
      recipient_id,
      category,
      title,
      body,
      link,
      is_read,
      dedupe_key
    ) VALUES (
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
    INSERT INTO public.notifications (
      recipient_id,
      category,
      title,
      body,
      link,
      is_read,
      dedupe_key
    ) VALUES (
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

-- Backfill notifications for any currently pending store or supplier requests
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
    OR coalesce(to_jsonb(s)->>'verification_status', '') = 'pending'
  )
  AND lower(coalesce(admin_p.role, '')) IN ('admin', 'super_admin', 'superadmin')
  AND coalesce(admin_p.account_status, 'active') = 'active'
ON CONFLICT (dedupe_key) DO NOTHING;

INSERT INTO public.notifications (recipient_id, category, title, body, link, is_read, dedupe_key)
SELECT
  admin_p.id,
  'supplier_application',
  'New supplier request: ' || COALESCE(
    NULLIF(to_jsonb(sa)->>'business_name', ''),
    NULLIF(to_jsonb(sa)->>'company_name', ''),
    'New Supplier'
  ),
  COALESCE(
    NULLIF(to_jsonb(sa)->>'business_name', ''),
    NULLIF(to_jsonb(sa)->>'company_name', ''),
    'New Supplier'
  ) || ' submitted a supplier application awaiting review.',
  '/suppliers',
  false,
  'supplier_application:' || sa.id::text || ':' || admin_p.id::text
FROM public.supplier_applications sa
CROSS JOIN public.profiles admin_p
WHERE coalesce(to_jsonb(sa)->>'status', '') = 'pending'
  AND lower(coalesce(admin_p.role, '')) IN ('admin', 'super_admin', 'superadmin')
  AND coalesce(admin_p.account_status, 'active') = 'active'
ON CONFLICT (dedupe_key) DO NOTHING;

-- Ensure Realtime streams notifications, sellers, and supplier_applications
DO $$
DECLARE
  tbl text;
BEGIN
  FOR tbl IN SELECT unnest(ARRAY['notifications', 'sellers', 'supplier_applications'])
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
