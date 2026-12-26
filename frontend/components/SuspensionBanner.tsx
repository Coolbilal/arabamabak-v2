"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

// Hesabı askıya alınan üye her sayfanın en üstünde uyarıyı görür. Asıl engel sunucudadır; bu yalnızca bilgilendirme.
// Oturum yoksa ya da 0048 henüz uygulanmamışsa hiçbir şey göstermez.
export default function SuspensionBanner() {
  const [on, setOn] = useState(false);

  useEffect(() => {
    const sb = createBrowserSupabase();
    let stop = false;
    const check = async () => {
      const { data: s } = await sb.auth.getSession();
      if (!s.session) { if (!stop) setOn(false); return; }
      const r = await sb.rpc("my_suspension");
      if (!stop) setOn(!r.error && !!(r.data as { suspended?: boolean } | null)?.suspended);
    };
    void check();
    const { data: sub } = sb.auth.onAuthStateChange(() => { void check(); });
    const t = setInterval(check, 120000);
    return () => { stop = true; clearInterval(t); sub.subscription.unsubscribe(); };
  }, []);

  if (!on) return null;
  return (
    <div className="susp-bar" role="alert">
      <div className="wrap">
        <strong>Hesabınız askıya alındı.</strong> Bu süre içinde ilan, teklif, ödeme ve diğer işlemleri yapamazsınız.
        Ayrıntı için <Link href="/bilgi/iletisim">bizimle iletişime geçin</Link>.
      </div>
    </div>
  );
}
