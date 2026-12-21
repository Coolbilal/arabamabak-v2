"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

type User = { name: string } | null;

// Oturum durumu tarayıcıda okunur; böylece anasayfa 1 saniyelik önbellekle sunulmaya devam eder.
export default function HeaderAuth() {
  const [user, setUser] = useState<User>(null);
  const [unread, setUnread] = useState(0);

  useEffect(() => {
    const sb = createBrowserSupabase();
    const toUser = (s: { user: { email?: string; user_metadata?: Record<string, unknown> } } | null): User => {
      if (!s) return null;
      const full = typeof s.user.user_metadata?.full_name === "string" ? (s.user.user_metadata.full_name as string) : "";
      return { name: (full || s.user.email || "Hesabım").split(" ")[0] };
    };
    sb.auth.getSession().then(({ data }) => setUser(toUser(data.session)));
    const { data: sub } = sb.auth.onAuthStateChange((_e, session) => setUser(toUser(session)));
    return () => sub.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (!user) return;
    const sb = createBrowserSupabase();
    let stop = false;
    const tick = async () => {
      const r = await sb.rpc("unread_notification_count");
      if (!stop && !r.error && typeof r.data === "number") setUnread(r.data);
    };
    void tick();
    const t = setInterval(tick, 60000);
    return () => { stop = true; clearInterval(t); };
  }, [user]);

  async function signOut() {
    await createBrowserSupabase().auth.signOut();
    window.location.assign("/");
  }

  if (!user) {
    return (
      <Link href="/giris" className="plain" style={{ fontSize: 14, fontWeight: 500 }}>
        Giriş / Üye Ol
      </Link>
    );
  }
  return (
    <span style={{ display: "inline-flex", alignItems: "center", gap: 12, fontSize: 14, fontWeight: 500 }}>
      <Link href="/hesabim/bildirimler" className="plain bell" aria-label={unread ? `${unread} okunmamış bildirim` : "Bildirimler"}>
        🔔{unread > 0 && <span className="bell-n">{unread > 99 ? "99+" : unread}</span>}
      </Link>
      <Link href="/hesabim" className="plain">{user.name}</Link>
      <Link href="/cuzdan" className="plain">Cüzdan</Link>
      <button type="button" className="linkbtn" onClick={signOut}>Çıkış</button>
    </span>
  );
}
