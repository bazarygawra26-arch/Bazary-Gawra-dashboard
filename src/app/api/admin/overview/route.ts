import { NextRequest, NextResponse } from 'next/server';
import type { SupabaseClient } from '@supabase/supabase-js';
import { authorizeAdmin, unauthorized } from '@/lib/adminAuth';
import { DEFAULT_PLATFORM_SETTINGS, parsePlatformSettings } from '@/lib/platformDefaults';

type FilterFn = (query: ReturnType<SupabaseClient['from']>) => unknown;

async function countExact(client: SupabaseClient, table: string, filter?: FilterFn) {
  let query = client.from(table).select('*', { count: 'exact', head: true });
  if (filter) query = filter(query) as typeof query;
  const { count, error } = await query;
  return { count: error ? 0 : count ?? 0, error: error?.message ?? null };
}

export async function GET(req: NextRequest) {
  const admin = await authorizeAdmin(req);
  if (!admin) return unauthorized();

  const url = new URL(req.url);
  const fromIso = url.searchParams.get('from') ? new Date(url.searchParams.get('from') as string).toISOString() : null;
  const toIso = url.searchParams.get('to') ? new Date(url.searchParams.get('to') as string).toISOString() : null;

  const withCreatedRange = (query: ReturnType<SupabaseClient['from']>) => {
    let next = query as { gte: (c: string, v: string) => typeof query; lte: (c: string, v: string) => typeof query };
    if (fromIso) next = next.gte('created_at', fromIso) as typeof next;
    if (toIso) next = next.lte('created_at', toIso) as typeof next;
    return next;
  };

  const settingsResult = await admin.client.from('platform_settings').select('key, value');
  const settings = parsePlatformSettings(settingsResult.data);
  const c = admin.client;

  const [
    usersTotal, usersActive, usersSuspended, usersNew,
    customers, sellersRole, suppliersRole, buyersRole,
    productsTotal, productsPublished, productsPending, productsRejected,
    productsSuspended, productsOut, productsSponsored, storesVerified,
    sellerAppsPending, supplierAppsPending,
    ordersTotal, ordersPending, ordersCompleted, ordersCancelled, ordersRefunded,
    rfqs, quotations, purchaseOrders,
  ] = await Promise.all([
    countExact(c, 'profiles'),
    countExact(c, 'profiles', q => (q as { eq: Function }).eq('account_status', 'active')),
    countExact(c, 'profiles', q => (q as { eq: Function }).eq('account_status', 'suspended')),
    countExact(c, 'profiles', q => withCreatedRange(q)),
    countExact(c, 'profiles', q => (q as { eq: Function }).eq('role', 'customer')),
    countExact(c, 'profiles', q => (q as { eq: Function }).eq('role', 'seller')),
    countExact(c, 'profiles', q => (q as { eq: Function }).eq('role', 'supplier')),
    countExact(c, 'profiles', q => (q as { in: Function }).in('role', ['business_buyer', 'b2b_retailer', 'retailer'])),
    countExact(c, 'products'),
    countExact(c, 'products', q => (q as { or: Function }).or('status.eq.active,moderation_status.eq.published,moderation_status.eq.approved')),
    countExact(c, 'products', q => (q as { or: Function }).or('status.eq.draft,status.eq.pending_review,moderation_status.eq.pending_review,moderation_status.eq.draft')),
    countExact(c, 'products', q => (q as { or: Function }).or('status.eq.rejected,moderation_status.eq.rejected')),
    countExact(c, 'products', q => (q as { or: Function }).or('status.eq.suspended,moderation_status.eq.suspended')),
    countExact(c, 'products', q => (q as { or: Function }).or('status.eq.out_of_stock,moderation_status.eq.out_of_stock')),
    countExact(c, 'promotions', q => (q as { eq: Function }).eq('status', 'active')),
    countExact(c, 'sellers', q => (q as { eq: Function }).eq('verification_status', 'verified')),
    countExact(c, 'sellers', q => (q as { eq: Function }).eq('application_status', 'pending')),
    countExact(c, 'supplier_applications', q => (q as { eq: Function }).eq('status', 'pending')),
    countExact(c, 'orders', q => withCreatedRange(q)),
    countExact(c, 'orders', q => (withCreatedRange(q) as { in: Function }).in('status', ['submitted', 'pending', 'accepted'])),
    countExact(c, 'orders', q => (withCreatedRange(q) as { in: Function }).in('status', ['delivered', 'completed'])),
    countExact(c, 'orders', q => (withCreatedRange(q) as { eq: Function }).eq('status', 'cancelled')),
    countExact(c, 'orders', q => (withCreatedRange(q) as { eq: Function }).eq('status', 'refunded')),
    countExact(c, 'rfqs', q => withCreatedRange(q)),
    countExact(c, 'quotations', q => withCreatedRange(q)),
    countExact(c, 'purchase_orders', q => withCreatedRange(q)),
  ]);

  const { data: payments, error: payErr } = await c
    .from('payments')
    .select('amount, status, is_demo, reference_type, created_at')
    .limit(2000);

  const inWindow = (iso: string) => {
    const ts = new Date(iso).getTime();
    if (Number.isNaN(ts)) return false;
    if (fromIso && ts < new Date(fromIso).getTime()) return false;
    if (toIso && ts > new Date(toIso).getTime()) return false;
    return true;
  };

  const rows = payments || [];
  const realPayments = rows.filter(p => p.status === 'completed' && !p.is_demo && inWindow(p.created_at));
  const demoPayments = rows.filter(p => p.is_demo && inWindow(p.created_at));
  const sumBy = (list: typeof rows, type?: string) =>
    list.filter(p => (type ? p.reference_type === type : true)).reduce((acc, p) => acc + Number(p.amount || 0), 0);

  const subscriptionRevenue = sumBy(realPayments, 'subscription');
  const promotionRevenue = sumBy(realPayments, 'promotion');
  const refunds = rows
    .filter(p => (p.reference_type === 'refund' || p.status === 'refunded') && inWindow(p.created_at))
    .reduce((acc, p) => acc + Number(p.amount || 0), 0);

  return NextResponse.json({
    live: true,
    settings,
    defaults: DEFAULT_PLATFORM_SETTINGS,
    warnings: [
      usersTotal.error, productsTotal.error, ordersTotal.error,
      payErr?.message, settingsResult.error?.message,
    ].filter(Boolean),
    accounts: {
      total: usersTotal.count,
      active: usersActive.count,
      suspended: usersSuspended.count,
      newRegistrations: usersNew.count,
      customers: customers.count,
      sellers: sellersRole.count,
      suppliers: suppliersRole.count,
      businessBuyers: buyersRole.count,
      pendingApplications: sellerAppsPending.count + supplierAppsPending.count,
      pendingSellerApplications: sellerAppsPending.count,
      pendingSupplierApplications: supplierAppsPending.count,
    },
    marketplace: {
      total: productsTotal.count,
      published: productsPublished.count,
      pending: productsPending.count,
      rejected: productsRejected.count,
      suspended: productsSuspended.count,
      outOfStock: productsOut.count,
      sponsored: productsSponsored.count,
      verifiedStores: storesVerified.count,
    },
    transactions: {
      orders: ordersTotal.count,
      pendingOrders: ordersPending.count,
      completedOrders: ordersCompleted.count,
      cancelledOrders: ordersCancelled.count,
      refundedOrders: ordersRefunded.count,
      rfqs: rfqs.count,
      quotations: quotations.count,
      purchaseOrders: purchaseOrders.count,
    },
    monetization: {
      subscriptionRevenue,
      promotionRevenue,
      refunds,
      platformRevenue: subscriptionRevenue + promotionRevenue - refunds,
      demoVolume: sumBy(demoPayments),
      transactionCount: realPayments.length,
    },
  });
}
