"use client";
import { useEffect, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";

type C = { state: "open" | "sealed" | "login" | "own" | "hidden"; kind: "free" | "auction" | null; full_name?: string | null; phone?: string | null; city?: string | null };

// Tüm ilanlarda aynı yerde "İlan sahibi iletişim" alanı.
// Ücretsiz ilan: bilgiler açık (kime açık olacağı admin ayarı). Açık artırma ilanı: kapalı zarf, kazanana açılır.
export default function ListingContact({ listingId }: { listingId: string }) {
  const [c, setC] = useState<C | null>(null);
  const path = usePathname() ?? "/";
  useEffect(() => {
    let alive = true;
    const load = async () => {
      try {
        const r = await createBrowserSupabase().rpc("get_listing_contact", { p_listing: listingId });
        if (alive && r.data) setC(r.data as C);
      } catch { /* sessiz */ }
    };
    void load();
    const t = setInterval(load, 10000);
    return () => { alive = false; clearInterval(t); };
  }, [listingId]);

  if (!c || c.state === "hidden") return null;

  if (c.state === "sealed") {
    return (
      <div className="lc sealed" aria-label="İlan sahibi iletişim bilgileri kapalı zarfta">
        <span className="lc-env" aria-hidden="true">✉️🔒</span>
        <strong className="lc-t">İlan sahibi iletişim bilgileri: kapalı zarf</strong>
        <p className="lc-note">Zarf, son teklifi verip açık artırmayı kazanan kişiye satış onaylandıktan sonra açılır.</p>
      </div>
    );
  }
  if (c.state === "login") {
    return (
      <div className="lc">
        <strong className="lc-t">İlan sahibi iletişim bilgileri</strong>
        <p className="lc-note">Bilgileri görmek için <Link href={`/giris?next=${encodeURIComponent(path)}`}>giriş yap</Link> ya da <Link href="/uye-ol">üye ol</Link>.</p>
      </div>
    );
  }
  return (
    <div className="lc">
      <strong className="lc-t">İlan sahibi iletişim bilgileri{c.state === "own" ? " (ilanını herkes böyle görür)" : ""}</strong>
      <span className="lc-v">{c.full_name ?? "-"}{c.city ? ` · ${c.city}` : ""}</span>
      <span className="lc-v">{c.phone ? <a href={`tel:${c.phone}`}>{c.phone}</a> : "Telefon eklenmemiş"}</span>
    </div>
  );
}
