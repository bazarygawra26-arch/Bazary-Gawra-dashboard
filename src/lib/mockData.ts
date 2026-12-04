import {
  Seller,
  Product,
  AiSearchQuery,
  AiProductScan,
  Category,
  CityInfo,
  Subscription,
  Promotion,
  Payment,
  MarketplaceGlossaryTerm,
} from '@/types/database';

// Production mode: no pre-seeded mock or demo data.
export const initialCities: CityInfo[] = [];
export const initialCategories: Category[] = [];
export const initialSellers: Seller[] = [];
export const initialProducts: Product[] = [];
export const initialAiQueries: AiSearchQuery[] = [];
export const initialAiScans: AiProductScan[] = [];
export const initialSubscriptions: Subscription[] = [];
export const initialPromotions: Promotion[] = [];
export const initialPayments: Payment[] = [];
export const initialGlossaryTerms: MarketplaceGlossaryTerm[] = [];
