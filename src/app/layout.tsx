import type { Metadata } from "next";
import { Plus_Jakarta_Sans, Vazirmatn } from "next/font/google";
import "./globals.css";

const plusJakartaSans = Plus_Jakarta_Sans({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700", "800"],
  variable: "--font-jakarta",
  display: "swap",
});

const vazirmatn = Vazirmatn({
  subsets: ["arabic", "latin"],
  weight: ["400", "500", "600", "700", "800"],
  variable: "--font-vazirmatn",
  display: "swap",
});

export const metadata: Metadata = {
  title: "Bazary Gawra (بازاڕی گەورە) — Admin & Operations Dashboard",
  description: "Operations management, merchant verification and listing transparency moderation for Bazary Gawra - Kurdistan's AI-powered local marketplace.",
  icons: {
    icon: "/logo.png",
    shortcut: "/logo.png",
    apple: "/logo.png",
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="ku"
      dir="rtl"
      className={`h-full ${plusJakartaSans.variable} ${vazirmatn.variable}`}
    >
      <body className="min-h-full flex flex-col bg-[#FAF9F6] text-[#171717] text-[15px] leading-relaxed antialiased">
        {children}
      </body>
    </html>
  );
}
