"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

// Sayfaya şu an bakan kişi sayısı (üye ya da ziyaretçi). Supabase Realtime "presence" ile sayılır;
// veritabanına yazılmaz, kimlik ya da kişisel veri paylaşılmaz. Yalnızca gösterim içindir.
export default function ViewerCount({ id }: { id: string }) {
  const [n, setN] = useState(0);
  useEffect(() => {
    const sb = createBrowserSupabase();
    const key = Math.random().toString(36).slice(2);
    let ch: any = null;
    try {
      ch = sb.channel(`watch:${id}`, { config: { presence: { key } } });
      ch.on("presence", { event: "sync" }, () => setN(Object.keys(ch.presenceState()).length));
      ch.subscribe((status: string) => { if (status === "SUBSCRIBED") ch.track({ t: 1 }); });
    } catch {
      /* sayaç çalışmazsa sayfa etkilenmez */
    }
    return () => { try { if (ch) sb.removeChannel(ch); } catch { /* yok say */ } };
  }, [id]);
  if (n < 1) return null;
  return (
    <span className="viewers" title="Bu sayfaya şu an bakan kişi sayısı">
      <span className="dot" aria-hidden="true" /> {n} kişi bakıyor
    </span>
  );
}
