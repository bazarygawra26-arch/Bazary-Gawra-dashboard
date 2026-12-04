'use client';

import React from 'react';
import { Bell } from 'lucide-react';
import { useAdmin } from '@/lib/store';
import { adminPanelTranslations } from '@/lib/adminPanelTranslations';

interface PendingRequestsBannerProps {
  showUnreadNotifications?: boolean;
  variant?: 'emerald' | 'amber';
}

/**
 * Displays live pending store/supplier request counts with direct review links.
 */
export function PendingRequestsBanner({
  showUnreadNotifications = false,
  variant = 'emerald',
}: PendingRequestsBannerProps) {
  const { t, language, sellers, supplierApplications, notifications, setCurrentView } = useAdmin();
  const copy = adminPanelTranslations[language];

  const pendingSellers = sellers.filter(
    s => s.application_status === 'pending' || s.verification_status === 'pending'
  );
  const pendingSuppliers = supplierApplications.filter(a => a.status === 'pending');
  const unreadNotifs = showUnreadNotifications ? notifications.filter(n => !n.is_read) : [];

  if (pendingSellers.length === 0 && pendingSuppliers.length === 0 && unreadNotifs.length === 0) {
    return null;
  }

  const containerStyle =
    variant === 'amber'
      ? 'border-amber-200 bg-amber-50/70'
      : 'border-[#18794E]/25 bg-[#18794E]/5';
  const iconStyle =
    variant === 'amber'
      ? 'bg-[#F4B83F] text-[#202820]'
      : 'bg-[#18794E] text-white';

  return (
    <div className={`flex flex-col gap-3 rounded-2xl border p-4 shadow-xs sm:flex-row sm:items-center sm:justify-between ${containerStyle}`}>
      <div className="flex items-center gap-3">
        <div className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-xl ${iconStyle}`}>
          <Bell className="h-5 w-5" />
        </div>
        <div>
          <h4 className="text-sm font-bold text-[#202820]">
            {copy.pendingRequestsTitle}
          </h4>
          <p className="mt-0.5 text-xs text-[#525252]">
            {copy.pendingRequestsSummary
              .replace('{sellers}', String(pendingSellers.length))
              .replace('{suppliers}', String(pendingSuppliers.length))}
          </p>
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-2 shrink-0">
        {pendingSellers.length > 0 && (
          <button
            type="button"
            onClick={() => setCurrentView('stores')}
            className="rounded-xl bg-[#18794E] px-3.5 py-2 text-xs font-bold text-white hover:bg-[#135f3d] transition-colors"
          >
            {copy.reviewSellerRequests} ({pendingSellers.length})
          </button>
        )}
        {pendingSuppliers.length > 0 && (
          <button
            type="button"
            onClick={() => setCurrentView('suppliers')}
            className="rounded-xl border border-[#18794E]/30 bg-white px-3.5 py-2 text-xs font-bold text-[#18794E] hover:bg-[#FAF9F6] transition-colors"
          >
            {copy.reviewSupplierRequests} ({pendingSuppliers.length})
          </button>
        )}
        {unreadNotifs.length > 0 && (
          <button
            type="button"
            onClick={() => setCurrentView('notifications')}
            className="rounded-xl border border-[#EAE7DF] bg-white px-3.5 py-2 text-xs font-bold text-[#202820] hover:bg-[#FAF9F6] transition-colors"
          >
            {t.notifications} ({unreadNotifs.length})
          </button>
        )}
      </div>
    </div>
  );
}
