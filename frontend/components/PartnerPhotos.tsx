"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

// İşi yapan vale / bayi yetkilisinin profil resmi (yalnızca talep eden görür; özel kovadan kısa süreli bağlantı)
export default function PartnerPhoto({ requestId, who, name }: { requestId: string; who: "valet" | "dealer"; name: string }) {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    let off = false;
    const sb = createBrowserSupabase();
    void (async () => {
      const r = await sb.rpc("my_request_partner_photos", { p_request: requestId });
      const path = (r.data as { valet_photo?: string | null; dealer_photo?: string | null } | null)?.[who === "valet" ? "valet_photo" : "dealer_photo"];
      if (!path) return;
      const s = await sb.storage.from("partner-photos").createSignedUrl(path, 600);
      if (!off && s.data?.signedUrl) setUrl(s.data.signedUrl);
    })();
    return () => { off = true; };
  }, [requestId, who]);
  const style = { width: 56, height: 56, borderRadius: "50%", flex: "none" as const };
  return url
    // eslint-disable-next-line @next/next/no-img-element
    ? <img src={url} alt={name} style={{ ...style, objectFit: "cover" }} />
    : <span aria-hidden style={{ ...style, display: "grid", placeItems: "center", background: "#e5e8f3", color: "#14295a", fontWeight: 700, fontSize: 22 }}>{(name || "?").charAt(0).toLocaleUpperCase("tr-TR")}</span>;
}
