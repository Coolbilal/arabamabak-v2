"use client";
import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { createBrowserSupabase } from "@/lib/supabase/client";
import ExpertiseChat from "@/components/ExpertiseChat";

type Thread = { request_id: string; code: string; status: string; plate_masked: string; last_body: string | null; last_at: string | null; last_name: string | null; unread: number };
type Req = { status: string; delivery_mode: "valet" | "self"; valet: { name: string } | null };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });

export default function Messages() {
  const [threads, setThreads] = useState<Thread[] | null>(null);
  const [open, setOpen] = useState<string | null>(null);
  const [req, setReq] = useState<Req | null>(null);

  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_message_threads");
    setThreads(Array.isArray(r.data) ? (r.data as Thread[]) : []);
  }, []);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => {
    const id = new URLSearchParams(window.location.search).get("id");
    if (id) setOpen(id);
  }, []);
  useEffect(() => {
    if (!open) { setReq(null); return; }
    createBrowserSupabase().rpc("get_my_expertise_request", { p_id: open }).then((r) => setReq((r.data as Req) ?? null));
  }, [open]);

  if (!threads) return <p className="sub">Yükleniyor…</p>;
  const cur = threads.find((t) => t.request_id === open);

  return (
    <div className="card card-wide">
      <h1 style={{ marginTop: 0 }}>Mesajlarım</h1>
      <p className="sub">Ekspertiz taleplerin üzerinden vale, bayi ve arabamabak.com ekibiyle yazışmaların burada toplanır.</p>
      {threads.length === 0 ? (
        <p className="sub">Henüz bir ekspertiz talebin yok, bu yüzden mesajın da yok. <Link href="/ekspertiz">Ekspertiz talebi oluştur</Link></p>
      ) : (
        <div className="mg-wrap">
          <ul className="mg-list" aria-label="Konuşmalar">
            {threads.map((t) => (
              <li key={t.request_id}>
                <button type="button" className={"mg-it" + (t.request_id === open ? " on" : "")} onClick={() => setOpen(t.request_id)}>
                  <span className="mg-top"><strong>{t.code}</strong>{t.unread > 0 && <span className="mg-badge" aria-label={`${t.unread} okunmamış`}>{t.unread}</span>}</span>
                  <span className="mg-sub">Ekspertiz · {t.plate_masked}</span>
                  <span className="mg-last">{t.last_body ? `${t.last_name}: ${t.last_body}` : "Henüz mesaj yok"}</span>
                  {t.last_at && <small>{dt.format(new Date(t.last_at))}</small>}
                </button>
              </li>
            ))}
          </ul>
          <section className="mg-chat">
            {!open || !cur ? <p className="sub">Soldan bir konuşma seç.</p> : (
              <>
                <h2 style={{ marginTop: 0 }}>{cur.code}</h2>
                <p className="sub" style={{ marginTop: 0 }}><Link href={`/hesabim/ekspertiz?id=${cur.request_id}`}>Talep ayrıntısına git</Link></p>
                <ExpertiseChat key={open} requestId={open} closed={["completed", "cancelled"].includes(cur.status)}
                  hasValet={!!req?.valet && req.delivery_mode === "valet"} onRead={load} />
              </>
            )}
          </section>
        </div>
      )}
    </div>
  );
}
