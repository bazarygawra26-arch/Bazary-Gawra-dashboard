'use client';

import React, { useState } from 'react';
import { useAdmin } from '@/lib/store';
import {
  Search,
  Bell,
  Plus,
  AlertTriangle,
  Store,
  Package,
  Menu,
  PanelLeftClose,
  PanelLeftOpen,
  RefreshCw,
  Building2,
  LogOut,
} from 'lucide-react';
import { adminPanelTranslations } from '@/lib/adminPanelTranslations';
import { getLocalizedCity } from '@/lib/translator';
import { supabase } from '@/lib/supabase';

interface NavbarProps {
  onOpenNewProduct: () => void;
  onOpenNewSeller: () => void;
  isSidebarCollapsed: boolean;
  onToggleSidebarCollapse: () => void;
  onOpenMobileSidebar: () => void;
}

export function Navbar({
  onOpenNewProduct,
  onOpenNewSeller,
  isSidebarCollapsed,
  onToggleSidebarCollapse,
  onOpenMobileSidebar,
}: NavbarProps) {
  const {
    language,
    setLanguage,
    t,
    searchQuery,
    setSearchQuery,
    isSupabaseLive,
    sellers,
    products,
    supplierApplications,
    notifications,
    markNotificationRead,
    setCurrentView,
    refreshData,
  } = useAdmin();
  const copy = adminPanelTranslations[language];

  const [showNotifications, setShowNotifications] = useState(false);
  const [showQuickAddMenu, setShowQuickAddMenu] = useState(false);
  const [isRefreshing, setIsRefreshing] = useState(false);

  const handleRefresh = async () => {
    setIsRefreshing(true);
    try {
      await refreshData();
    } finally {
      setIsRefreshing(false);
    }
  };

  const pendingSellerRequests = sellers.filter(
    s => s.application_status === 'pending' || s.verification_status === 'pending'
  );
  const pendingSupplierRequests = supplierApplications.filter(
    app => app.status === 'pending'
  );
  const unreadNotifications = notifications.filter(n => !n.is_read);
  const missingSignalProducts = products.filter(p => p.transparency_score < 70);

  const totalAlerts =
    pendingSellerRequests.length +
    pendingSupplierRequests.length +
    unreadNotifications.length +
    (missingSignalProducts.length > 0 ? 1 : 0);

  return (
    <header className="sticky top-0 z-30 flex h-16 w-full items-center justify-between gap-3 border-b border-[#EAE7DF] bg-[#FFFFFF]/95 px-4 sm:px-6 backdrop-blur-md">
      {/* Sidebar Toggle + Search Bar */}
      <div className="flex flex-1 items-center gap-2.5 max-w-2xl">
        {/* Mobile Drawer Button */}
        <button
          type="button"
          onClick={onOpenMobileSidebar}
          aria-label={copy.openMenu}
          title={copy.openMenu}
          className="flex lg:hidden h-10 w-10 shrink-0 items-center justify-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] text-[#202820] hover:bg-white transition-colors"
        >
          <Menu className="h-5 w-5" />
        </button>

        {/* Desktop Collapse/Expand Button */}
        <button
          type="button"
          onClick={onToggleSidebarCollapse}
          aria-label={isSidebarCollapsed ? copy.expandSidebar : copy.collapseSidebar}
          title={isSidebarCollapsed ? copy.expandSidebar : copy.collapseSidebar}
          className="hidden lg:flex h-10 w-10 shrink-0 items-center justify-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] text-[#737373] hover:bg-white hover:text-[#202820] transition-colors"
        >
          {isSidebarCollapsed ? (
            <PanelLeftOpen className="h-5 w-5 rtl:rotate-180" />
          ) : (
            <PanelLeftClose className="h-5 w-5 rtl:rotate-180" />
          )}
        </button>

        <div className="relative w-full">
          <Search className="pointer-events-none absolute top-1/2 -translate-y-1/2 h-4 w-4 text-[#737373] rtl:right-3.5 ltr:left-3.5" />
          <input
            type="text"
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            placeholder={t.searchPlaceholder}
            className="w-full rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] py-2 text-sm text-[#171717] placeholder:text-[#737373] focus:border-[#F4B942] focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#F4B942]/20 rtl:pl-4 rtl:pr-10 ltr:pl-10 ltr:pr-4"
          />
          <kbd className="hidden sm:inline-block absolute top-1/2 -translate-y-1/2 rounded border border-[#EAE7DF] bg-white px-2 py-0.5 text-xs font-semibold text-[#737373] rtl:left-3 ltr:right-3">
            Ctrl+K
          </kbd>
        </div>
      </div>

      {/* Right Controls */}
      <div className="flex items-center gap-2 sm:gap-3">
        {/* Supabase Connection Status Pill */}
        <div
          className="hidden md:flex items-center gap-2 rounded-full border border-[#EAE7DF] bg-[#FAF9F6] px-3.5 py-1.5 text-sm font-medium text-[#171717]"
        >
          <div className="relative flex h-2.5 w-2.5">
            {isSupabaseLive ? (
              <>
                <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-[#657A52] opacity-75"></span>
                <span className="relative inline-flex h-2.5 w-2.5 rounded-full bg-[#657A52]"></span>
              </>
            ) : (
              <span className="relative inline-flex h-2.5 w-2.5 rounded-full bg-[#F4B942]"></span>
            )}
          </div>
          <span className="font-semibold text-xs sm:text-sm">
            {isSupabaseLive ? t.dbConnected : t.dbMock}
          </span>
        </div>

        {/* Refresh Live Data Button */}
        <button
          type="button"
          onClick={() => void handleRefresh()}
          disabled={isRefreshing}
          aria-label={t.refresh}
          title={t.refresh}
          className="flex h-10 w-10 items-center justify-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] text-[#737373] hover:bg-white hover:text-[#171717] transition-colors disabled:opacity-60"
        >
          <RefreshCw className={`h-4 w-4 ${isRefreshing ? 'animate-spin' : ''}`} />
        </button>

        {/* Quick Add Dropdown */}
        <div className="relative">
          <button
            type="button"
            onClick={() => setShowQuickAddMenu(!showQuickAddMenu)}
            className="flex items-center gap-1.5 rounded-xl bg-[#F4B942] px-3.5 py-2 text-sm font-bold text-[#171717] hover:bg-[#E2A72E] shadow-sm transition-all active:scale-95"
          >
            <Plus className="h-4 w-4" />
            <span className="hidden sm:inline">{t.quickAdd}</span>
          </button>

          {showQuickAddMenu && (
            <div className="absolute top-full mt-2 w-56 rounded-xl border border-[#EAE7DF] bg-white p-1.5 shadow-lg z-50 rtl:left-0 ltr:right-0">
              <button
                type="button"
                onClick={() => {
                  setShowQuickAddMenu(false);
                  onOpenNewSeller();
                }}
                className="flex w-full items-center gap-2.5 rounded-lg px-3 py-2.5 text-sm font-medium text-[#171717] hover:bg-[#FAF9F6]"
              >
                <Store className="h-4 w-4 text-[#657A52]" />
                {t.addMerchant}
              </button>
              <button
                type="button"
                onClick={() => {
                  setShowQuickAddMenu(false);
                  onOpenNewProduct();
                }}
                className="flex w-full items-center gap-2.5 rounded-lg px-3 py-2.5 text-sm font-medium text-[#171717] hover:bg-[#FAF9F6]"
              >
                <Package className="h-4 w-4 text-[#F4B942]" />
                {t.addProduct}
              </button>
            </div>
          )}
        </div>

        {/* Language Selector */}
        <div role="group" aria-label={copy.selectLanguage} className="flex items-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] p-0.5 text-sm">
          <button
            type="button"
            onClick={() => setLanguage('ku')}
            aria-pressed={language === 'ku'}
            className={`rounded-lg px-2.5 py-1 font-bold transition-colors ${language === 'ku' ? 'bg-[#FFFFFF] text-[#171717] shadow-xs' : 'text-[#737373] hover:text-[#171717]'
              }`}
          >
            کوردی
          </button>
          <button
            type="button"
            onClick={() => setLanguage('ar')}
            aria-pressed={language === 'ar'}
            className={`rounded-lg px-2.5 py-1 font-bold transition-colors ${language === 'ar' ? 'bg-[#FFFFFF] text-[#171717] shadow-xs' : 'text-[#737373] hover:text-[#171717]'
              }`}
          >
            عربي
          </button>
          <button
            type="button"
            onClick={() => setLanguage('en')}
            aria-pressed={language === 'en'}
            className={`rounded-lg px-2.5 py-1 font-bold transition-colors ${language === 'en' ? 'bg-[#FFFFFF] text-[#171717] shadow-xs' : 'text-[#737373] hover:text-[#171717]'
              }`}
          >
            EN
          </button>
        </div>

        {/* Notification Bell */}
        <div className="relative">
          <button
            type="button"
            onClick={() => setShowNotifications(!showNotifications)}
            aria-label={t.notifications}
            className="relative rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] p-2.5 text-[#737373] hover:bg-white hover:text-[#171717] transition-colors"
          >
            <Bell className="h-4 w-4" />
            {totalAlerts > 0 && (
              <span className="absolute -top-1 -right-1 flex h-4.5 min-w-4.5 items-center justify-center rounded-full bg-[#F4B942] px-1 text-xs font-bold text-[#171717]">
                {totalAlerts}
              </span>
            )}
          </button>

          {showNotifications && (
            <div className="absolute top-full mt-2 w-80 rounded-xl border border-[#EAE7DF] bg-white p-3.5 shadow-xl z-50 rtl:left-0 ltr:right-0">
              <div className="flex items-center justify-between border-b border-[#EAE7DF] pb-2">
                <span className="font-bold text-sm text-[#171717]">{t.notifications}</span>
                <span className="rounded-full bg-[#FAF9F6] px-2.5 py-0.5 text-xs font-medium text-[#737373]">
                  {totalAlerts} {copy.alertNew}
                </span>
              </div>
              <div className="mt-2.5 space-y-2 max-h-80 overflow-y-auto">
                {pendingSellerRequests.map(seller => (
                  <div
                    key={seller.id}
                    onClick={() => {
                      setShowNotifications(false);
                      setCurrentView('stores');
                    }}
                    className="cursor-pointer rounded-lg border border-amber-200 bg-amber-50/40 p-2.5 hover:bg-amber-50 transition-colors"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2 min-w-0">
                        <Store className="h-4 w-4 shrink-0 text-[#F4B942]" />
                        <span className="truncate text-sm font-semibold text-[#171717]">
                          {language === 'ku' ? seller.name_ku : language === 'ar' ? seller.name_ar : seller.name_en}
                        </span>
                      </div>
                      <span className="shrink-0 rounded-full bg-amber-100 px-2 py-0.5 text-[11px] font-bold text-amber-800">
                        {copy.newStoreRequestBadge}
                      </span>
                    </div>
                    <p className="mt-1 text-xs text-[#737373]">
                      {t.statusPending} — {getLocalizedCity(seller.city, language)}
                      {seller.bazaar_name ? ` (${seller.bazaar_name})` : ''}
                    </p>
                  </div>
                ))}

                {pendingSupplierRequests.map(supplier => (
                  <div
                    key={supplier.id}
                    onClick={() => {
                      setShowNotifications(false);
                      setCurrentView('suppliers');
                    }}
                    className="cursor-pointer rounded-lg border border-emerald-200 bg-emerald-50/40 p-2.5 hover:bg-emerald-50 transition-colors"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2 min-w-0">
                        <Building2 className="h-4 w-4 shrink-0 text-[#18794E]" />
                        <span className="truncate text-sm font-semibold text-[#171717]">
                          {supplier.business_name || copy.newSupplierRequestBadge}
                        </span>
                      </div>
                      <span className="shrink-0 rounded-full bg-emerald-100 px-2 py-0.5 text-[11px] font-bold text-emerald-800">
                        {copy.newSupplierRequestBadge}
                      </span>
                    </div>
                    <p className="mt-1 text-xs text-[#737373]">
                      {t.statusPending}
                      {supplier.city ? ` — ${supplier.city}` : ''}
                      {supplier.phone ? ` (${supplier.phone})` : ''}
                    </p>
                  </div>
                ))}

                {unreadNotifications.map(notif => (
                  <div
                    key={notif.id}
                    onClick={() => {
                      void markNotificationRead(notif.id);
                      setShowNotifications(false);
                      if (notif.category === 'seller_application') {
                        setCurrentView('stores');
                      } else if (notif.category === 'supplier_application') {
                        setCurrentView('suppliers');
                      } else {
                        setCurrentView('notifications');
                      }
                    }}
                    className="cursor-pointer rounded-lg border border-[#EAE7DF] bg-[#FAF9F6] p-2.5 hover:bg-white transition-colors"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2 min-w-0">
                        <Bell className="h-4 w-4 shrink-0 text-[#657A52]" />
                        <span className="truncate text-sm font-semibold text-[#171717]">
                          {notif.title}
                        </span>
                      </div>
                      <span className="shrink-0 rounded-full bg-[#EAE7DF] px-2 py-0.5 text-[11px] font-bold text-[#202820]">
                        {copy.platformNotificationBadge}
                      </span>
                    </div>
                    {notif.body && (
                      <p className="mt-1 line-clamp-2 text-xs text-[#737373]">
                        {notif.body}
                      </p>
                    )}
                  </div>
                ))}

                {missingSignalProducts.length > 0 && (
                  <div
                    onClick={() => {
                      setShowNotifications(false);
                      setCurrentView('products');
                    }}
                    className="cursor-pointer rounded-lg border border-amber-200 bg-amber-50/50 p-2.5 hover:bg-amber-50 transition-colors"
                  >
                    <div className="flex items-center gap-2 text-amber-800">
                      <AlertTriangle className="h-4 w-4" />
                      <span className="text-sm font-semibold">{t.auditMissingSignals}</span>
                    </div>
                    <p className="mt-1 text-xs text-amber-700">
                      {missingSignalProducts.length} {copy.missingProductSignals}
                    </p>
                  </div>
                )}

                {totalAlerts === 0 && (
                  <p className="py-4 text-center text-sm text-[#737373]">{copy.noRecords}</p>
                )}
              </div>
            </div>
          )}
        </div>

        {/* Admin Avatar */}
        <div className="flex items-center gap-2.5 rounded-full border border-[#EAE7DF] bg-white p-1 ps-1.5 pe-3">
          <div className="flex h-8 w-8 items-center justify-center rounded-full bg-[#657A52] text-xs font-bold text-white shadow-xs">
            BG
          </div>
          <div className="hidden xl:block text-start">
            <p className="text-sm font-bold leading-tight text-[#171717]">{copy.adminName}</p>
            <p className="text-xs text-[#737373]">{copy.adminLocation}</p>
          </div>
        </div>

        {/* Sign Out */}
        <button
          type="button"
          onClick={() => void supabase?.auth.signOut()}
          title={copy.signOut}
          aria-label={copy.signOut}
          className="flex items-center gap-1.5 rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] px-3 py-2 text-sm font-bold text-[#737373] hover:bg-white hover:text-[#171717] transition-colors"
        >
          <LogOut className="h-4 w-4" />
          <span className="hidden md:inline">{copy.signOut}</span>
        </button>
      </div>
    </header>
  );
}
