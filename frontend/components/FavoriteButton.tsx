"use client";
import { useEffect, useState } from "react";
import { usePathname } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";

// Favoriye ekle/çıkar kalbi. Giriş yoksa giriş sayfasına götürür. Kendi ilanında gizlenir (sunucu da reddeder).
export default function FavoriteButton({ listingId }: { listingId: string }) {
  const path = usePathname() ?? "/";
  const [state, setState] = useState<"loading" | "guest" | "on" | "off" | "hidden">("loading");
  const [err, setErr] = useState("");

  useEffect(() => {
    (async () => {
      try {
        const sb = createBrowserSupabase();
        const { data: sess } = await sb.auth.getSession();
        if (!sess.session) return setState("guest");
        const r = await sb.rpc("my_favorite_ids");
        if (r.error) return setState("hidden");
        setState(Array.isArray(r.data) && (r.data as string[]).includes(listingId) ? "on" : "off");
      } catch { setState("hidden"); }
    })();
  }, [listingId]);

  async function toggle() {
    if (state === "guest") { window.location.assign(`/giris?next=${encodeURIComponent(path)}`); return; }
    if (state !== "on" && state !== "off") return;
    setErr("");
    const was = state;
    setState(was === "on" ? "off" : "on");
    const r = await createBrowserSupabase().rpc(was === "on" ? "remove_favorite" : "add_favorite", { p_listing: listingId });
    if (r.error) { setState(was); setErr(r.error.message); }
  }

  if (state === "hidden" || state === "loading") return null;
  return (
    <span className="fav">
      <button type="button" className={state === "on" ? "fav-b on" : "fav-b"} onClick={toggle} aria-pressed={state === "on"}>
        <span aria-hidden="true">{state === "on" ? "♥" : "♡"}</span> {state === "on" ? "Favorilerde" : "Favoriye ekle"}
      </button>
      {err && <small className="fav-err" role="alert">{err}</small>}
    </span>
  );
}
