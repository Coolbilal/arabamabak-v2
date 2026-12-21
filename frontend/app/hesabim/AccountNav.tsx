"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";

const groups: { title: string; items: { href: string; label: string; icon: string }[] }[] = [
  { title: "Genel", items: [{ href: "/hesabim", label: "Özet", icon: "🏠" }] },
  { title: "İşlemlerim", items: [
    { href: "/hesabim/ilanlarim", label: "İlanlarım", icon: "🚗" },
    { href: "/hesabim/ekspertiz", label: "Ekspertiz taleplerim", icon: "🔧" },
    { href: "/cuzdan", label: "Cüzdanım", icon: "💳" },
  ] },
  { title: "Takip", items: [
    { href: "/hesabim/bildirimler", label: "Bildirimlerim", icon: "🔔" },
    { href: "/hesabim/favoriler", label: "Favori ilanlarım", icon: "♥" },
    { href: "/hesabim/aramalar", label: "Favori aramalarım", icon: "🔎" },
  ] },
  { title: "Hesap", items: [
    { href: "/hesabim/bilgilerim", label: "Hesap bilgilerim", icon: "👤" },
    { href: "/hesabim/kimlik", label: "Kimlik doğrulama (e-Devlet)", icon: "🪪" },
    { href: "/hesabim/guvenlik", label: "Güvenlik", icon: "🔒" },
    { href: "/hesabim/ayarlar", label: "Uygulama ayarları", icon: "⚙️" },
  ] },
];

export default function AccountNav() {
  const path = usePathname() ?? "";
  async function signOut() {
    await createBrowserSupabase().auth.signOut();
    window.location.assign("/");
  }
  return (
    <nav className="acc-nav" aria-label="Hesabım menüsü">
      {groups.map((g) => (
        <div key={g.title} className="acc-grp">
          <div className="acc-gt">{g.title}</div>
          {g.items.map((i) => {
            const on = i.href === "/hesabim" ? path === "/hesabim" : path.startsWith(i.href);
            return (
              <Link key={i.href} href={i.href} className={on ? "acc-it on" : "acc-it"} aria-current={on ? "page" : undefined}>
                <span aria-hidden="true">{i.icon}</span>{i.label}
              </Link>
            );
          })}
        </div>
      ))}
      <button type="button" className="acc-it acc-out" onClick={signOut}><span aria-hidden="true">🚪</span>Çıkış yap</button>
    </nav>
  );
}
