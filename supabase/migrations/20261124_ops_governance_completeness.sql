-- Bazary Gawra ops completeness: moderation, settings, AI usage, B2B fields, audit immutability.
-- Idempotent. Apply on the shared marketplace Supabase project (not a separate admin database).

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ---------------------------------------------------------------------------
-- Platform settings (configurable pricing and limits)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.platform_settings (
  key text PRIMARY KEY,
  value jsonb NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid
);

INSERT INTO public.platform_settings (key, value) VALUES
  ('free_listing_limit', '5'::jsonb),
  ('pro_listing_limit', '50'::jsonb),
  ('pro_monthly_price_iqd', '10000'::jsonb),
  ('sponsored_listing_price_iqd', '5000'::jsonb),
  ('sponsored_listing_days', '7'::jsonb),
  ('ai_prompt_limit', '10'::jsonb),
  ('low_stock_threshold', '5'::jsonb)
ON CONFLICT (key) DO NOTHING;

ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "admins read platform settings" ON public.platform_settings;
CREATE POLICY "admins read platform settings" ON public.platform_settings
  FOR SELECT TO authenticated USING (public.is_admin());

DROP POLICY IF EXISTS "super admins write platform settings" ON public.platform_settings;
CREATE POLICY "super admins write platform settings" ON public.platform_settings
  FOR ALL TO authenticated
  USING (public.is_super_admin())
  WITH CHECK (public.is_super_admin());

-- ---------------------------------------------------------------------------
-- Product moderation (keep status='active' as published for existing clients)
-- ---------------------------------------------------------------------------
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS moderation_status text,
  ADD COLUMN IF NOT EXISTS moderation_reason text,
  ADD COLUMN IF NOT EXISTS moderated_at timestamptz,
  ADD COLUMN IF NOT EXISTS moderated_by uuid,
  ADD COLUMN IF NOT EXISTS original_price numeric(14,2),
  ADD COLUMN IF NOT EXISTS stock_quantity integer,
  ADD COLUMN IF NOT EXISTS discount_iqd numeric(14,2) DEFAULT 0;

UPDATE public.products
SET moderation_status = CASE
  WHEN status IN ('draft') THEN 'draft'
  WHEN status IN ('archived') THEN 'archived'
  WHEN status IN ('out_of_stock') THEN 'out_of_stock'
  WHEN status IN ('pending', 'pending_review') THEN 'pending_review'
  WHEN status IN ('rejected') THEN 'rejected'
  WHEN status IN ('suspended') THEN 'suspended'
  ELSE 'published'
END
WHERE moderation_status IS NULL;

ALTER TABLE public.products DROP CONSTRAINT IF EXISTS products_moderation_status_check;
ALTER TABLE public.products
  ADD CONSTRAINT products_moderation_status_check
  CHECK (moderation_status IN (
    'draft', 'pending_review', 'approved', 'published',
    'rejected', 'suspended', 'archived', 'out_of_stock'
  ));

CREATE INDEX IF NOT EXISTS products_moderation_idx ON public.products (moderation_status, status, created_at DESC);
CREATE INDEX IF NOT EXISTS products_seller_status_idx ON public.products (seller_id, status);

CREATE OR REPLACE FUNCTION public.product_is_storefront_visible(p_status text, p_moderation text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(p_moderation, 'published') IN ('published', 'approved')
     AND coalesce(p_status, 'active') IN ('active', 'published');
$$;

-- Restrict anonymous/client updates; admins retain access via is_admin().
DROP POLICY IF EXISTS "client insert pending products only" ON public.products;
CREATE POLICY "client insert pending products only" ON public.products
  FOR INSERT TO authenticated
  WITH CHECK (
    public.is_admin()
    OR coalesce(moderation_status, 'pending_review') IN ('draft', 'pending_review')
  );

DROP POLICY IF EXISTS "client cannot self-publish" ON public.products;
CREATE POLICY "client cannot self-publish" ON public.products
  FOR UPDATE TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (
      SELECT 1 FROM public.sellers s
      WHERE s.id = products.seller_id AND s.owner_id = auth.uid()
    )
  )
  WITH CHECK (
    public.is_admin()
    OR coalesce(moderation_status, 'pending_review') NOT IN ('published', 'approved')
  );

-- ---------------------------------------------------------------------------
-- Order / RFQ / quotation operational columns
-- ---------------------------------------------------------------------------
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS payment_method text,
  ADD COLUMN IF NOT EXISTS subtotal_amount numeric(14,2),
  ADD COLUMN IF NOT EXISTS discount_amount numeric(14,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS delivery_fee numeric(14,2) DEFAULT 0,
  ADD COLUMN IF NOT EXISTS is_demo boolean NOT NULL DEFAULT false;

ALTER TABLE public.rfqs
  ADD COLUMN IF NOT EXISTS specifications text,
  ADD COLUMN IF NOT EXISTS delivery_requirements text;

ALTER TABLE public.quotations
  ADD COLUMN IF NOT EXISTS min_order_quantity integer,
  ADD COLUMN IF NOT EXISTS quantity_tiers jsonb,
  ADD COLUMN IF NOT EXISTS delivery_terms text,
  ADD COLUMN IF NOT EXISTS payment_terms text;

ALTER TABLE public.purchase_orders
  ADD COLUMN IF NOT EXISTS payment_status text,
  ADD COLUMN IF NOT EXISTS is_demo boolean NOT NULL DEFAULT false;

CREATE INDEX IF NOT EXISTS orders_status_created_idx ON public.orders (status, created_at DESC);
CREATE INDEX IF NOT EXISTS rfqs_status_created_idx ON public.rfqs (status, created_at DESC);
CREATE INDEX IF NOT EXISTS quotations_status_created_idx ON public.quotations (status, created_at DESC);
CREATE INDEX IF NOT EXISTS purchase_orders_status_created_idx ON public.purchase_orders (status, created_at DESC);

-- ---------------------------------------------------------------------------
-- AI usage, quotas, and training consent (separate from ordinary analytics)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.ai_usage_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  feature text NOT NULL DEFAULT 'text_search'
    CHECK (feature IN ('text_search', 'camera_scan', 'voice_query', 'assistant')),
  source_language text,
  prompt_preview text,
  prompt_text text,
  is_failed boolean NOT NULL DEFAULT false,
  processing_ms integer,
  matching_products_count integer NOT NULL DEFAULT 0,
  is_zero_result boolean NOT NULL DEFAULT false,
  training_consent boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.ai_user_quotas (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  prompt_limit integer NOT NULL DEFAULT 10,
  prompts_used integer NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.ai_training_consent (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  consented boolean NOT NULL DEFAULT false,
  consented_at timestamptz,
  revoked_at timestamptz,
  notes text,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ai_usage_user_created_idx ON public.ai_usage_events (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS ai_usage_feature_idx ON public.ai_usage_events (feature, created_at DESC);

ALTER TABLE public.ai_usage_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_user_quotas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_training_consent ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "admins read ai usage" ON public.ai_usage_events;
CREATE POLICY "admins read ai usage" ON public.ai_usage_events
  FOR SELECT TO authenticated USING (public.is_admin());

DROP POLICY IF EXISTS "users insert own ai usage" ON public.ai_usage_events;
CREATE POLICY "users insert own ai usage" ON public.ai_usage_events
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "admins manage ai quotas" ON public.ai_user_quotas;
CREATE POLICY "admins manage ai quotas" ON public.ai_user_quotas
  FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "users read own quota" ON public.ai_user_quotas;
CREATE POLICY "users read own quota" ON public.ai_user_quotas
  FOR SELECT TO authenticated USING (user_id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "admins read consent" ON public.ai_training_consent;
CREATE POLICY "admins read consent" ON public.ai_training_consent
  FOR SELECT TO authenticated USING (public.is_admin());

DROP POLICY IF EXISTS "users manage own consent" ON public.ai_training_consent;
CREATE POLICY "users manage own consent" ON public.ai_training_consent
  FOR ALL TO authenticated
  USING (user_id = auth.uid() OR public.is_admin())
  WITH CHECK (user_id = auth.uid() OR public.is_admin());

-- ---------------------------------------------------------------------------
-- Support replies
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.support_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid NOT NULL REFERENCES public.support_requests(id) ON DELETE CASCADE,
  author_id uuid,
  body text NOT NULL,
  is_admin boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.support_messages ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "admins manage support messages" ON public.support_messages;
CREATE POLICY "admins manage support messages" ON public.support_messages
  FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "participants read support messages" ON public.support_messages;
CREATE POLICY "participants read support messages" ON public.support_messages
  FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (
      SELECT 1 FROM public.support_requests r
      WHERE r.id = support_messages.request_id AND r.requester_id = auth.uid()
    )
  );

-- ---------------------------------------------------------------------------
-- Supplier extra contact fields
-- ---------------------------------------------------------------------------
ALTER TABLE public.supplier_applications
  ADD COLUMN IF NOT EXISTS city text,
  ADD COLUMN IF NOT EXISTS categories text[],
  ADD COLUMN IF NOT EXISTS wholesale_capable boolean DEFAULT true;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS phone text,
  ADD COLUMN IF NOT EXISTS created_at timestamptz DEFAULT now();

-- ---------------------------------------------------------------------------
-- Audit logs: readable/insertable by admins, never updatable or deletable
-- ---------------------------------------------------------------------------
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "admins update audit" ON public.admin_audit_logs;
DROP POLICY IF EXISTS "admins delete audit" ON public.admin_audit_logs;
REVOKE UPDATE, DELETE ON public.admin_audit_logs FROM authenticated, anon;

-- ---------------------------------------------------------------------------
-- Product moderation RPC
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_moderate_product(
  p_product_id uuid,
  p_status text,
  p_reason text DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_before jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_status NOT IN ('draft', 'pending_review', 'approved', 'published', 'rejected', 'suspended', 'archived', 'out_of_stock') THEN
    RAISE EXCEPTION 'Unsupported product status';
  END IF;
  IF p_status IN ('rejected', 'suspended') AND coalesce(trim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;

  SELECT to_jsonb(p.*) INTO v_before FROM public.products p WHERE p.id = p_product_id;
  IF v_before IS NULL THEN
    RAISE EXCEPTION 'Product not found';
  END IF;

  UPDATE public.products
  SET
    moderation_status = p_status,
    status = CASE WHEN p_status = 'published' THEN 'active' ELSE p_status END,
    moderation_reason = p_reason,
    moderated_at = now(),
    moderated_by = auth.uid(),
    updated_at = now()
  WHERE id = p_product_id;

  INSERT INTO public.admin_audit_logs (admin_id, action, affected_table, affected_record_id, before_data, after_data, reason)
  VALUES (
    auth.uid(),
    'product_moderated',
    'products',
    p_product_id::text,
    v_before,
    jsonb_build_object('moderation_status', p_status),
    p_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_moderate_product(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_moderate_product(uuid, text, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  tbl_name text;
BEGIN
  FOREACH tbl_name IN ARRAY ARRAY[
    'ai_usage_events', 'ai_user_quotas', 'support_messages',
    'platform_settings', 'supplier_applications', 'rfqs', 'quotations',
    'purchase_orders', 'notifications', 'support_requests'
  ] LOOP
    IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = tbl_name)
       AND NOT EXISTS (
         SELECT 1 FROM pg_publication_tables
         WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = tbl_name
       )
    THEN
      BEGIN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl_name);
      EXCEPTION WHEN OTHERS THEN
        NULL;
      END;
    END IF;
  END LOOP;
END;
$$;
