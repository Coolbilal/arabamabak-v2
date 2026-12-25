"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

// Profil resmi: özel kovadan 10 dakikalık imzalı bağlantı. Resim yoksa baş harf gösterilir.
export default function Avatar({ path, name, size = 64, bust }: { path: string | null; name: string; size?: number; bust?: number }) {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    let off = false;
    if (!path) { setUrl(null); return; }
    void createBrowserSupabase().storage.from("partner-photos").createSignedUrl(path, 600).then((r) => { if (!off) setUrl(r.data?.signedUrl ?? null); });
    return () => { off = true; };
  }, [path, bust]);
  const style = { width: size, height: size, borderRadius: "50%", flex: "none" as const };
  return url
    // eslint-disable-next-line @next/next/no-img-element
    ? <img src={url} alt={name} style={{ ...style, objectFit: "cover" }} />
    : <span aria-hidden style={{ ...style, display: "grid", placeItems: "center", background: "#e5e8f3", color: "#14295a", fontWeight: 700, fontSize: size / 2.4 }}>{(name || "?").trim().charAt(0).toLocaleUpperCase("tr-TR")}</span>;
}
