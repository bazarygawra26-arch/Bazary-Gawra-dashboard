import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { NextRequest, NextResponse } from 'next/server';

export type AdminRole = 'admin' | 'super_admin';

export type AdminAuthContext = {
  client: SupabaseClient;
  userId: string;
  role: AdminRole;
  email?: string;
};

export function unauthorized(message = 'Unauthorized') {
  return NextResponse.json({ error: message }, { status: 401 });
}

export function forbidden(message = 'Forbidden') {
  return NextResponse.json({ error: message }, { status: 403 });
}

export async function authorizeAdmin(req: NextRequest): Promise<AdminAuthContext | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  const token = req.headers.get('authorization')?.replace(/^Bearer\s+/i, '').trim();
  if (!url || !anonKey || !token) return null;

  const client = createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: auth, error: authError } = await client.auth.getUser(token);
  if (authError || !auth?.user) return null;

  const { data: profile } = await client
    .from('profiles')
    .select('role, account_status')
    .eq('id', auth.user.id)
    .maybeSingle();
  const role = String(profile?.role || '').toLowerCase();
  if (profile?.account_status && profile.account_status !== 'active') return null;
  if (role === 'super_admin' || role === 'superadmin') {
    return { client, userId: auth.user.id, role: 'super_admin', email: auth.user.email };
  }
  if (role === 'admin') {
    return { client, userId: auth.user.id, role: 'admin', email: auth.user.email };
  }
  return null;
}

export async function requireAdmin(req: NextRequest): Promise<AdminAuthContext | NextResponse> {
  const admin = await authorizeAdmin(req);
  if (!admin) return unauthorized();
  return admin;
}

export async function insertAudit(
  admin: AdminAuthContext,
  entry: {
    action: string;
    affected_table?: string;
    affected_record_id?: string;
    before_data?: Record<string, unknown> | null;
    after_data?: Record<string, unknown> | null;
    reason?: string | null;
  }
) {
  await admin.client.from('admin_audit_logs').insert({
    admin_id: admin.userId,
    action: entry.action,
    affected_table: entry.affected_table ?? null,
    affected_record_id: entry.affected_record_id ?? null,
    before_data: entry.before_data ?? null,
    after_data: entry.after_data ?? null,
    reason: entry.reason ?? null,
  });
}

export async function notifyUser(
  admin: AdminAuthContext,
  payload: {
    recipient_id?: string | null;
    category: string;
    title: string;
    body?: string;
    link?: string;
  }
) {
  await admin.client.from('notifications').insert({
    recipient_id: payload.recipient_id ?? null,
    category: payload.category,
    title: payload.title,
    body: payload.body ?? null,
    link: payload.link ?? null,
  });
}
