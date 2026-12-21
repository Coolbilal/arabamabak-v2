import type { ReactNode } from "react";
import type { Metadata, Viewport } from "next";
import { Inter } from "next/font/google";
import "./globals.css";
import { getTheme } from "@/lib/api/public";
import { themeVars } from "@/lib/theme";

const inter = Inter({ subsets: ["latin", "latin-ext"], display: "swap" });

export const metadata: Metadata = {
  title: "arabamabak.com | Araç açık artırma ve ilan",
  description: "Araç açık artırma ve ilan sitesi",
};
export const viewport: Viewport = { width: "device-width", initialScale: 1 };

export default async function RootLayout({ children }: { children: ReactNode }) {
  const theme = await getTheme();
  return (
    <html lang="tr">
      <body className={inter.className} style={themeVars(theme)}>
        {children}
      </body>
    </html>
  );
}
