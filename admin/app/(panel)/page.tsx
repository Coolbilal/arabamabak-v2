"use client";
import { useEffect, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Msg, PageHead } from "@/components/ui";

type Dash = Record<string, number>;
const CARDS: { key: string; label: string; area: string; warn?: boolean; href?: string }[] = [
  { key: "listings_pending", label: "Onay bekleyen açık artırma ilanı", area: "auction", warn: true, href: "/ilanlar?durum=pending_approval" },
  { key: "listings_live", label: "Yayındaki açık artırma ilanı", area: "auction", href: "/ilanlar?durum=live" },
  { key: "auctions_live", label: "Canlı açık artırma", area: "auction", href: "/acik-artirmalar" },
  { key: "auctions_scheduled", label: "Yaklaşan açık artırma", area: "auction", href: "/acik-artirmalar" },
  { key: "auctions_awaiting_owner", label: "Satıcı onayı bekleyen", area: "auction", warn: true, href: "/acik-artirmalar" },
  { key: "free_pending", label: "Onay bekleyen ücretsiz ilan", area: "free_listing", warn: true, href: "/ucretsiz-ilanlar?durum=pending_approval" },
  { key: "free_live", label: "Yayındaki ücretsiz ilan", area: "free_listing", href: "/ucretsiz-ilanlar?durum=live" },
  { key: "vote_offers_waiting", label: "Açık artırma teklifi (yanıt bekleyen)", area: "free_listing", warn: true, href: "/oylar" },
  { key: "vote_offers_accepted_week", label: "Son 7 günde oyla açık artırmaya çıkan", area: "free_listing", href: "/oylar" },
  { key: "expertise_pending", label: "Onay bekleyen ekspertiz talebi", area: "expertise", warn: true },
  { key: "expertise_active", label: "Süren ekspertiz işi", area: "expertise" },
  { key: "complaints_open", label: "Açık şikayet", area: "expertise", warn: true },
  { key: "valet_applications", label: "Vale başvurusu (bekleyen)", area: "dealer", warn: true },
  { key: "dealer_applications", label: "Bayi başvurusu (bekleyen)", area: "dealer", warn: true },
  { key: "users_total", label: "Toplam üye", area: "users" },
  { key: "suspended_total", label: "Askıdaki hesap", area: "users" },
  { key: "suspended_overdue", label: "Uzun süredir askıda (sonuçlandır)", area: "users", warn: true },
  { key: "held_sales", label: "Yönetici kararı bekleyen satış", area: "users", warn: true },
  { key: "corporate_pending", label: "Kurumsal başvuru (bekleyen)", area: "users", warn: true },
  { key: "job_failures_24h", label: "Son 24 saatte hatalı iş", area: "general", warn: true },
];

export default function Dashboard() {
  const { sb, me } = useAdmin();
  const [d, setD] = useState<Dash | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    rpc<Dash>(sb, "admin_dashboard").then((r) => { if (r.error) setErr(r.error); else setD(r.data ?? {}); });
  }, [sb]);

  const cards = CARDS.filter((c) => d && c.key in d);
  return (
    <>
      <PageHead title={`Hoş geldin, ${me.full_name ?? me.username}`} sub="Bekleyen işler ve genel durum" />
      {err && <Msg kind="err">{err}</Msg>}
      {!d && !err && <p className="sub">Yükleniyor…</p>}
      {d && cards.length === 0 && <p className="sub">Rolünde görüntülenecek bir özet yok. Yetkilerin için süper yöneticiye başvur.</p>}
      <div className="cards">
        {cards.map((c) => {
          const body = <><strong className="num">{d![c.key]}</strong><span>{c.label}</span></>;
          const cls = "card stat" + (c.warn && d![c.key] > 0 ? " warn" : "");
          return c.href
            ? <Link key={c.key} href={c.href} className={cls + " statlink"}>{body}</Link>
            : <div key={c.key} className={cls}>{body}</div>;
        })}
      </div>
    </>
  );
}
