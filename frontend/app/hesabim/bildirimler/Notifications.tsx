"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

type N = { id: number; kind: string; title: string; body: string | null; link: string | null; created_at: string; read_at: string | null };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

type Prefs = { email_enabled: boolean; sms_enabled: boolean; email: string | null; phone: string | null; phone_verified: boolean; outbox_on: boolean };

// E-posta ve SMS tercihleri. Kuyruk kapalıyken ya da işlev yokken hiçbir şey gösterilmez.
function PrefsBox() {
  const [p, setP] = useState<Prefs | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    void (async () => {
      const r = await createBrowserSupabase().rpc("my_notify_prefs");
      if (!r.error && r.data) setP(r.data as Prefs);
    })();
  }, []);
  if (!p || !p.outbox_on) return null;
  async function save(email: boolean, sms: boolean) {
    setBusy(true); setMsg(null);
    const r = await createBrowserSupabase().rpc("set_notify_prefs", { p_email: email, p_sms: sms });
    setBusy(false);
    if (r.error) { setMsg("Kaydedilemedi. Biraz sonra tekrar dene."); return; }
    setP((x) => (x ? { ...x, email_enabled: email, sms_enabled: sms } : x));
    setMsg("Tercihin kaydedildi.");
  }
  return (
    <section className="card card-wide">
      <details className="pv-fold">
        <summary><h2 style={{ margin: 0, fontSize: 18 }}>Bildirim tercihlerim</h2></summary>
        <p style={{ margin: "8px 0" }}>Bildirimlerin burada (zilde) her zaman görünür. Ayrıca e-posta ya da SMS ile de haber almak isteyip istemediğini seç. Para iadesi gibi zorunlu bildirimler tercihine bakılmadan gönderilir.</p>
        <label className="chk" style={{ display: "flex", gap: 8, margin: "6px 0" }}>
          <input type="checkbox" checked={p.email_enabled} disabled={busy} onChange={(e) => save(e.target.checked, p.sms_enabled)} />
          <span>E-posta ile haber ver{p.email ? ` (${p.email})` : ""}</span>
        </label>
        <label className="chk" style={{ display: "flex", gap: 8, margin: "6px 0" }}>
          <input type="checkbox" checked={p.sms_enabled} disabled={busy} onChange={(e) => save(p.email_enabled, e.target.checked)} />
          <span>SMS ile haber ver{p.phone ? ` (${p.phone})` : ""}</span>
        </label>
        {p.sms_enabled && !p.phone_verified && <p style={{ margin: "4px 0", fontSize: 13 }}>SMS yalnızca doğrulanmış telefon numarasına gönderilir. Telefonun henüz doğrulanmadığı için şimdilik SMS gelmez.</p>}
        {msg && <p style={{ margin: "4px 0", fontSize: 13 }}>{msg}</p>}
      </details>
    </section>
  );
}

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
      <PrefsBox />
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
