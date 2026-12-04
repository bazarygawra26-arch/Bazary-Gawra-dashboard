'use client';

import React from 'react';
import { useAdmin, AdminView } from '@/lib/store';
import { adminPanelTranslations } from '@/lib/adminPanelTranslations';
import {
  LayoutDashboard,
  Store,
  Package,
  Sparkles,
  MapPin,
  ShieldCheck,
  Users,
  ShoppingCart,
  ClipboardList,
  Bell,
  Headphones,
  ScrollText,
  Building2,
  ClipboardCheck,
  ChevronDown,
  Settings,
  CreditCard,
  Languages,
  PanelLeftClose,
  PanelLeftOpen,
  X,
} from 'lucide-react';

interface SidebarProps {
  isCollapsed: boolean;
  onToggleCollapse: () => void;
  isMobileOpen: boolean;
  onCloseMobile: () => void;
}

export function Sidebar({
  isCollapsed,
  onToggleCollapse,
  isMobileOpen,
  onCloseMobile,
}: SidebarProps) {
  const { currentView, setCurrentView, language, t, sellers, products, supplierApplications, notifications } = useAdmin();
  const copy = adminPanelTranslations[language];

  const pendingSellersCount = sellers.filter(
    s => s.application_status === 'pending' || s.verification_status === 'pending'
  ).length;
  const pendingSuppliersCount = supplierApplications.filter(a => a.status === 'pending').length;
  const unreadNotificationsCount = notifications.filter(n => !n.is_read).length;
  const missingSignalCount = products.filter(p => p.transparency_score < 70).length;

  const navGroups: {
    id: string;
    label: string;
    items: { id: AdminView; label: string; icon: React.ReactNode; badge?: number; badgeColor?: string }[];
  }[] = [
    {
      id: 'dashboard',
      label: copy.groupDashboard,
      items: [{ id: 'overview', label: t.navOverview, icon: <LayoutDashboard className="h-5 w-5 shrink-0" /> }],
    },
    {
      id: 'businesses',
      label: copy.groupAccounts,
      items: [
        { id: 'users', label: copy.navUsers, icon: <Users className="h-5 w-5 shrink-0" /> },
        {
          id: 'sellers',
          label: copy.navSellerDirectory,
          icon: <Store className="h-5 w-5 shrink-0" />,
          badge: pendingSellersCount || undefined,
          badgeColor: 'bg-[#F4B83F] text-[#202820]',
        },
        {
          id: 'stores',
          label: copy.navSellerApplications,
          icon: <ClipboardCheck className="h-5 w-5 shrink-0" />,
          badge: pendingSellersCount || undefined,
          badgeColor: 'bg-[#F4B83F] text-[#202820]',
        },
        {
          id: 'suppliers',
          label: copy.navSuppliersFactories,
          icon: <Building2 className="h-5 w-5 shrink-0" />,
          badge: pendingSuppliersCount || undefined,
          badgeColor: 'bg-[#F4B83F] text-[#202820]',
        },
      ],
    },
    {
      id: 'marketplace',
      label: copy.groupMarketplace,
      items: [
        {
          id: 'products',
          label: t.navProducts,
          icon: <Package className="h-5 w-5 shrink-0" />,
          badge: missingSignalCount || undefined,
          badgeColor: 'bg-amber-100 text-amber-800 border border-amber-300',
        },
        { id: 'taxonomy', label: t.navTaxonomy, icon: <MapPin className="h-5 w-5 shrink-0" /> },
        {
          id: 'translations',
          label: language === 'ku' ? 'زاراوە و وەرگێڕان' : language === 'ar' ? 'المصطلحات والترجمة' : 'Glossary & Translations',
          icon: <Languages className="h-5 w-5 shrink-0" />,
        },
      ],
    },
    {
      id: 'trade',
      label: copy.groupTrade,
      items: [
        { id: 'orders', label: copy.navB2cOrders, icon: <ShoppingCart className="h-5 w-5 shrink-0" /> },
        { id: 'rfqs', label: copy.navRfqs, icon: <ClipboardList className="h-5 w-5 shrink-0" /> },
        { id: 'quotations', label: copy.navQuotations, icon: <ClipboardList className="h-5 w-5 shrink-0" /> },
        { id: 'purchase-orders', label: copy.navPurchaseOrders, icon: <ClipboardCheck className="h-5 w-5 shrink-0" /> },
        {
          id: 'subscriptions',
          label: language === 'ku' ? 'بەشداریکردن و داهات' : language === 'ar' ? 'الاشتراكات والإيرادات' : 'Subscriptions & Revenue',
          icon: <CreditCard className="h-5 w-5 shrink-0" />,
        },
      ],
    },
    {
      id: 'oversight',
      label: copy.groupOversight,
      items: [
        {
          id: 'notifications',
          label: copy.navNotifications,
          icon: <Bell className="h-5 w-5 shrink-0" />,
          badge: (unreadNotificationsCount + pendingSellersCount + pendingSuppliersCount) || undefined,
          badgeColor: 'bg-[#18794E] text-white',
        },
        { id: 'support', label: copy.navSupport, icon: <Headphones className="h-5 w-5 shrink-0" /> },
        { id: 'audit', label: copy.navAudit, icon: <ScrollText className="h-5 w-5 shrink-0" /> },
        { id: 'ai-insights', label: t.navAiInsights, icon: <Sparkles className="h-5 w-5 shrink-0" /> },
        { id: 'settings', label: copy.navSettings, icon: <Settings className="h-5 w-5 shrink-0" /> },
      ],
    },
  ];

  const handleSelectView = (view: AdminView) => {
    setCurrentView(view);
    onCloseMobile();
  };

  const renderSidebarContent = (collapsed: boolean, isMobile = false) => {
    const usedViewIds = new Set<AdminView>();

    return (
      <>
        <div className="flex-1 overflow-y-auto pe-1">
          {/* Brand Header & Collapse Control */}
          <div className={`flex items-center ${collapsed ? 'flex-col gap-2 py-2' : 'justify-between gap-2 px-1.5 py-2.5'}`}>
            <div className={`flex items-center gap-3 min-w-0 ${collapsed ? 'justify-center' : ''}`}>
              <div className="relative flex h-11 w-11 shrink-0 items-center justify-center overflow-hidden rounded-xl bg-white shadow-xs ring-1 ring-[#EAE7DF]">
                <img
                  src="/logo.png"
                  alt="Bazary Gawra Logo"
                  className="h-full w-full object-contain p-0.5"
                />
              </div>
              {!collapsed && (
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5">
                    <h1 className="font-extrabold text-base tracking-tight text-[#202820] truncate">
                      {t.appName}
                    </h1>
                    <span className="shrink-0 rounded bg-[#18794E]/10 px-1.5 py-0.5 text-[11px] font-bold text-[#18794E]">
                      ADMIN
                    </span>
                  </div>
                  <p className="text-xs font-medium text-[#737373] truncate">{t.adminPortal}</p>
                </div>
              )}
            </div>

            {isMobile ? (
              <button
                type="button"
                onClick={onCloseMobile}
                aria-label={copy.closeMenu}
                title={copy.closeMenu}
                className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] text-[#737373] hover:bg-white hover:text-[#202820] transition-colors"
              >
                <X className="h-5 w-5" />
              </button>
            ) : (
              <button
                type="button"
                onClick={onToggleCollapse}
                aria-label={collapsed ? copy.expandSidebar : copy.collapseSidebar}
                title={collapsed ? copy.expandSidebar : copy.collapseSidebar}
                className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] text-[#737373] hover:bg-white hover:text-[#202820] transition-colors"
              >
                {collapsed ? (
                  <PanelLeftOpen className="h-4 w-4 rtl:rotate-180" />
                ) : (
                  <PanelLeftClose className="h-4 w-4 rtl:rotate-180" />
                )}
              </button>
            )}
          </div>

          {/* Navigation List */}
          <nav aria-label={copy.navigationLabel} className="mt-4 space-y-2.5">
            {navGroups.map((group, groupIndex) => {
              const items = group.items.filter(item => {
                if (usedViewIds.has(item.id)) return false;
                usedViewIds.add(item.id);
                return true;
              });
              const groupIsActive = items.some(item => item.id === currentView);

              if (collapsed) {
                return (
                  <div
                    key={group.id}
                    className={`space-y-1.5 ${groupIndex > 0 ? 'border-t border-[#EAE7DF] pt-2.5' : ''}`}
                  >
                    {items.map(item => {
                      const isActive = currentView === item.id;
                      return (
                        <button
                          key={item.id}
                          type="button"
                          onClick={() => handleSelectView(item.id)}
                          aria-current={isActive ? 'page' : undefined}
                          aria-label={item.label}
                          title={item.label}
                          className={`relative flex h-11 w-full items-center justify-center rounded-xl transition-all ${
                            isActive
                              ? 'bg-[#18794E] text-white shadow-sm shadow-[#18794E]/25'
                              : 'text-[#737373] hover:bg-[#FAF9F6] hover:text-[#202820]'
                          }`}
                        >
                          {item.icon}
                          {item.badge !== undefined && (
                            <span
                              className={`absolute top-1 end-1 flex h-4 min-w-4 items-center justify-center rounded-full px-1 text-[10px] font-extrabold ${item.badgeColor}`}
                            >
                              {item.badge}
                            </span>
                          )}
                        </button>
                      );
                    })}
                  </div>
                );
              }

              return (
                <details key={group.id} open={groupIsActive || group.id === 'dashboard' || undefined} className="group">
                  <summary className="flex cursor-pointer list-none items-center justify-between rounded-lg px-2 py-1.5 text-xs font-bold uppercase tracking-wide text-[#737373] hover:bg-[#FAF9F6] [&::-webkit-details-marker]:hidden">
                    <span>{group.label}</span>
                    <ChevronDown className="h-4 w-4 transition-transform group-open:rotate-180" />
                  </summary>
                  <div className="mt-1 space-y-1">
                    {items.map(item => {
                      const isActive = currentView === item.id;
                      return (
                        <button
                          key={item.id}
                          type="button"
                          onClick={() => handleSelectView(item.id)}
                          aria-current={isActive ? 'page' : undefined}
                          className={`group flex w-full items-center justify-between rounded-xl px-3.5 py-2.5 text-sm font-semibold transition-all ${
                            isActive
                              ? 'bg-[#18794E] text-white shadow-sm shadow-[#18794E]/25 font-bold'
                              : 'text-[#737373] hover:bg-[#FAF9F6] hover:text-[#202820]'
                          }`}
                        >
                          <span className="flex items-center gap-3 min-w-0">
                            <span className={isActive ? 'text-white' : 'text-[#737373] group-hover:text-[#202820]'}>
                              {item.icon}
                            </span>
                            <span className="truncate">{item.label}</span>
                          </span>
                          {item.badge !== undefined && (
                            <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs font-extrabold ${item.badgeColor}`}>
                              {item.badge}
                            </span>
                          )}
                        </button>
                      );
                    })}
                  </div>
                </details>
              );
            })}
          </nav>
        </div>

        {/* Footer Info Box */}
        {collapsed ? (
          <div
            title={`${copy.adminName} · ${copy.adminLocation}`}
            className="mt-2 flex flex-col items-center justify-center rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] p-2.5"
          >
            <ShieldCheck className="h-5 w-5 text-[#18794E]" />
            <span className="mt-1.5 h-2 w-2 rounded-full bg-[#18794E]" />
          </div>
        ) : (
          <div className="rounded-xl border border-[#EAE7DF] bg-[#FAF9F6] p-3.5 mt-3">
            <div className="flex items-center gap-2">
              <ShieldCheck className="h-4 w-4 shrink-0 text-[#18794E]" />
              <span className="text-sm font-bold text-[#202820]">{copy.adminName}</span>
            </div>
            <p className="mt-1 text-xs leading-relaxed text-[#737373]">{copy.adminLocation}</p>
            <div className="mt-2 flex items-center justify-between border-t border-[#EAE7DF] pt-2 text-xs font-medium text-[#737373]">
              <span>v2.5.0-PRO</span>
              <span className="flex items-center gap-1.5 text-[#18794E] font-semibold">
                <span className="h-2 w-2 rounded-full bg-[#18794E]"></span>
                {copy.statusActive}
              </span>
            </div>
          </div>
        )}
      </>
    );
  };

  return (
    <>
      {/* Desktop Collapsible Sidebar */}
      <aside
        className={`hidden lg:flex sticky top-0 h-screen shrink-0 flex-col justify-between border-e border-[#EAE7DF] bg-[#FFFFFF] select-none transition-all duration-200 ease-in-out ${
          isCollapsed ? 'w-20 p-3' : 'w-72 p-4'
        }`}
      >
        {renderSidebarContent(isCollapsed, false)}
      </aside>

      {/* Mobile Drawer Sidebar */}
      {isMobileOpen && (
        <div className="fixed inset-0 z-50 flex lg:hidden">
          <div
            className="fixed inset-0 bg-black/40 backdrop-blur-xs"
            onClick={onCloseMobile}
            aria-hidden="true"
          />
          <aside className="relative z-10 flex h-full w-72 max-w-[85vw] flex-col justify-between border-e border-[#EAE7DF] bg-[#FFFFFF] p-4 shadow-2xl select-none">
            {renderSidebarContent(false, true)}
          </aside>
        </div>
      )}
    </>
  );
}
