"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

const groups: { title: string; items: { href: string; label: string; icon: string }[] }[] = [
  { title: "Genel", items: [{ href: "/hesabim", label: "Özet", icon: "🏠" }] },
  { title: "İşlemlerim", items: [
    { href: "/hesabim/ilanlarim", label: "İlanlarım", icon: "🚗" },
    { href: "/hesabim/ekspertiz", label: "Ekspertiz taleplerim", icon: "🔧" },
    { href: "/hesabim/mesajlar", label: "Mesajlarım", icon: "✉️" },
    { href: "/cuzdan", label: "Cüzdanım", icon: "💳" },
    { href: "/hesabim/faturalarim", label: "Faturalarım", icon: "📄" },
  ] },
  { title: "Takip", items: [
    { href: "/hesabim/bildirimler", label: "Bildirimlerim", icon: "🔔" },
    { href: "/hesabim/favoriler", label: "Favori ilanlarım", icon: "♥" },
    { href: "/hesabim/aramalar", label: "Favori aramalarım", icon: "🔎" },
    { href: "/hesabim/engellediklerim", label: "Engellediklerim", icon: "⛔" },
  ] },
  { title: "Hesap", items: [
    { href: "/hesabim/bilgilerim", label: "Hesap bilgilerim", icon: "👤" },
    { href: "/hesabim/kimlik", label: "Kimlik doğrulama (e-Devlet)", icon: "🪪" },
    { href: "/hesabim/guvenlik", label: "Güvenlik", icon: "🔒" },
    { href: "/hesabim/ayarlar", label: "Uygulama ayarları", icon: "⚙️" },
    { href: "/hesabim/hesabi-sil", label: "Hesabı sil", icon: "🗑️" },
  ] },
];

export default function AccountNav() {
  const path = usePathname() ?? "";
  const [unread, setUnread] = useState(0);
  useEffect(() => {
    let alive = true;
    const pull = async () => {
      try { const r = await createBrowserSupabase().rpc("unread_message_count"); if (alive && typeof r.data === "number") setUnread(r.data); } catch { /* sessiz */ }
    };
    void pull();
    const t = setInterval(pull, 15000);
    return () => { alive = false; clearInterval(t); };
  }, [path]);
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
                {i.href === "/hesabim/mesajlar" && unread > 0 && <span className="acc-badge" aria-label={`${unread} okunmamış mesaj`}>{unread}</span>}
              </Link>
            );
          })}
        </div>
      ))}
      <button type="button" className="acc-it acc-out" onClick={signOut}><span aria-hidden="true">🚪</span>Çıkış yap</button>
    </nav>
  );
}
