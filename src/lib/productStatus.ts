import type { ProductStatus } from '@/types/database';

export const PUBLIC_PRODUCT_STATUSES = new Set(['published', 'active']);

export const MODERATION_STATUSES = [
  'draft',
  'pending_review',
  'approved',
  'published',
  'rejected',
  'suspended',
  'archived',
  'out_of_stock',
] as const;

export function normalizeProductStatus(status: unknown, moderationStatus?: unknown): ProductStatus {
  const raw = String(moderationStatus || status || 'draft').toLowerCase();
  if (raw === 'active') return 'published';
  if (raw === 'pending') return 'pending_review';
  if ((MODERATION_STATUSES as readonly string[]).includes(raw)) {
    return raw as ProductStatus;
  }
  return 'draft';
}

export function toDatabaseProductStatus(status: ProductStatus): string {
  if (status === 'published') return 'active';
  if (status === 'pending_review') return 'pending_review';
  return status;
}

export function isPubliclyVisibleProduct(status: ProductStatus): boolean {
  return PUBLIC_PRODUCT_STATUSES.has(status);
}
