"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";

type Stat = { name: string; email: string; wallet: number | null; listings: number; liveListings: number; expertise: number; verified: boolean; phoneOk: boolean };

// Özet: karşılama, sayılar ve tamamlanması gereken adımlar
export default function Overview() {
  const [st, setSt] = useState<Stat | null>(null);
  const [state, setState] = useState<"loading" | "login" | "ready">("loading");

  useEffect(() => {
    (async () => {
      const sb = createBrowserSupabase();
      const { data: sess } = await sb.auth.getSession();
      if (!sess.session) return setState("login");
      const [p, w, l, e, i] = await Promise.all([
        sb.rpc("my_profile"), sb.rpc("wallet_summary"), sb.rpc("my_listings"), sb.rpc("my_expertise_requests"), sb.rpc("my_identity_status"),
      ]);
      const pr = (p.data ?? {}) as { full_name?: string; email?: string; phone_verified?: boolean };
      const wr = Array.isArray(w.data) ? w.data[0] : null;
      const ls = Array.isArray(l.data) ? (l.data as { status: string }[]) : [];
      const es = Array.isArray(e.data) ? (e.data as { status: string }[]) : [];
      setSt({
        name: pr.full_name || pr.email || "Üye", email: pr.email || "",
        wallet: wr ? Number(wr.available) : null,
        listings: ls.length, liveListings: ls.filter((x) => x.status === "live").length,
        expertise: es.filter((x) => !["completed", "cancelled"].includes(x.status)).length,
        verified: !!(i.data as { verified?: boolean } | null)?.verified, phoneOk: !!pr.phone_verified,
      });
      setState("ready");
    })().catch(() => setState("login"));
  }, []);

  if (state === "loading") return <p>Yükleniyor…</p>;
  if (state === "login" || !st) return <p>Hesabını görmek için <Link href="/giris?next=%2Fhesabim" className="lnk">giriş yapmalısın</Link>.</p>;

  const todo: { text: string; href: string; cta: string }[] = [];
  if (!st.verified) todo.push({ text: "Kimliğini e-Devlet ile doğrula. Teklif verirken ve ilan verirken gerekebilir.", href: "/hesabim/kimlik", cta: "Doğrula" });
  if (!st.phoneOk) todo.push({ text: "Telefon numaran henüz doğrulanmadı.", href: "/hesabim/bilgilerim", cta: "Bilgilerime git" });

  return (
    <div className="stack">
      <h1>Merhaba, {st.name.split(" ")[0]}</h1>
      <div className="acc-tiles">
        <Link href="/cuzdan" className="acc-tile"><small>Kullanılabilir bakiye</small><strong className="num">{st.wallet == null ? "-" : formatPrice(st.wallet)}</strong><span>Cüzdanım →</span></Link>
        <Link href="/hesabim/ilanlarim" className="acc-tile"><small>İlanlarım</small><strong className="num">{st.listings}</strong><span>{st.liveListings} yayında →</span></Link>
        <Link href="/hesabim/ekspertiz" className="acc-tile"><small>Süren ekspertiz</small><strong className="num">{st.expertise}</strong><span>Taleplerim →</span></Link>
        <Link href="/hesabim/kimlik" className="acc-tile"><small>Kimlik</small><strong>{st.verified ? "Doğrulandı" : "Doğrulanmadı"}</strong><span>Ayrıntı →</span></Link>
      </div>
      {todo.length > 0 && (
        <section className="card card-wide">
          <h2>Tamamlaman gerekenler</h2>
          {todo.map((t) => (
            <p key={t.href + t.cta} className="acc-todo">{t.text} <Link href={t.href} className="lnk">{t.cta}</Link></p>
          ))}
        </section>
      )}
      <section className="card card-wide">
        <h2>Hızlı işlemler</h2>
        <div className="acc-quick">
          <Link href="/ilan-ver" className="btn btn-p">İlan ver</Link>
          <Link href="/ilanlar" className="btn btn-o">İlanlara bak</Link>
          <Link href="/cuzdan" className="btn btn-o">Bakiye yükle</Link>
        </div>
      </section>
    </div>
  );
}
