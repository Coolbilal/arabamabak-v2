"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

// Giriş ekranının üstündeki logo. Adres herkese açık görünüm ayarından gelir (api.get_theme, oturum gerekmez).
// Ayar boşsa ya da okunamazsa hiçbir şey çizilmez; giriş ekranı yazıyla eskisi gibi çalışır.
// Yalnızca https:// ya da site içi tek "/" ile başlayan adres kabul edilir.
export default function LoginLogo() {
  const [url, setUrl] = useState("");
  useEffect(() => {
    let off = false;
    (async () => {
      try {
        const sb = createBrowserSupabase();
        const { data } = await sb.rpc("get_theme");
        const u = String((data as Record<string, unknown> | null)?.panel_logo_url ?? "").trim();
        if (!off && /^(https:\/\/[^\s"'<>\\]+|\/(?!\/)[^\s"'<>\\]*)$/.test(u)) setUrl(u);
      } catch { /* logo olmadan devam */ }
    })();
    return () => { off = true; };
  }, []);
  if (!url) return null;
  // eslint-disable-next-line @next/next/no-img-element
  return <div className="login-logo"><img src={url} alt="arabamabak.com" onError={(e) => { (e.target as HTMLImageElement).style.display = "none"; }} /></div>;
}
