export type PlatformSettings = {
  free_listing_limit: number;
  pro_listing_limit: number;
  pro_monthly_price_iqd: number;
  sponsored_listing_price_iqd: number;
  sponsored_listing_days: number;
  ai_prompt_limit: number;
  low_stock_threshold: number;
};

export const DEFAULT_PLATFORM_SETTINGS: PlatformSettings = {
  free_listing_limit: 5,
  pro_listing_limit: 50,
  pro_monthly_price_iqd: 10000,
  sponsored_listing_price_iqd: 5000,
  sponsored_listing_days: 7,
  ai_prompt_limit: 10,
  low_stock_threshold: 5,
};

export function parsePlatformSettings(rows: Array<{ key?: string; value?: unknown }> | null | undefined): PlatformSettings {
  const next = { ...DEFAULT_PLATFORM_SETTINGS };
  for (const row of rows || []) {
    const key = String(row.key || '');
    const raw = row.value;
    const numeric = typeof raw === 'number' ? raw : Number(typeof raw === 'object' && raw && 'value' in (raw as object) ? (raw as { value: unknown }).value : raw);
    if (!Number.isFinite(numeric)) continue;
    if (key in next) {
      (next as Record<string, number>)[key] = numeric;
    }
  }
  return next;
}
