"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

type N = { id: number; kind: string; title: string; body: string | null; link: string | null; created_at: string; read_at: string | null };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

export default function Notifications() {
  const [rows, setRows] = useState<N[] | null>(null);
  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_notifications", { p_limit: 50 });
    setRows(Array.isArray(r.data) ? (r.data as N[]) : []);
  }, []);
  useEffect(() => { void load(); }, [load]);
  async function read(ids: number[] | null) {
    await createBrowserSupabase().rpc("mark_notifications_read", { p_ids: ids });
    await load();
  }
  const unread = rows?.filter((n) => !n.read_at).length ?? 0;
  return (
    <div className="stack">
      <h1>Bildirimlerim</h1>
      {unread > 0 && <div><button type="button" className="btn btn-o" onClick={() => read(null)}>Hepsini okundu işaretle ({unread})</button></div>}
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ margin: 0 }}>Bildirimin yok. Favori ilanlarında fiyat düşünce ya da açık artırma başlamadan önce burada haber vereceğiz.</p></section>
      ) : (
        <div className="acc-list">
          {rows.map((n) => (
            <article key={n.id} className={n.read_at ? "acc-row" : "acc-row acc-unread"}>
              <div className="acc-row-main">
                {n.link ? <Link href={n.link} className="acc-row-t" onClick={() => !n.read_at && read([n.id])}>{n.title}</Link> : <span className="acc-row-t">{n.title}</span>}
                {n.body && <p style={{ margin: "4px 0 0", fontSize: 14 }}>{n.body}</p>}
                <div className="acc-row-s"><span>{dt.format(new Date(n.created_at))}</span></div>
              </div>
              {!n.read_at && <div className="acc-row-r"><button type="button" className="btn btn-o" onClick={() => read([n.id])}>Okundu</button></div>}
            </article>
          ))}
        </div>
      )}
    </div>
  );
}
