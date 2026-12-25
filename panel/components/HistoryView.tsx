"use client";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { dtFull, monthName, rpc, STATUS, type History } from "@/lib/api";

const PAGE = 20;

// Geçmiş işler: açık/kapalı süzgeci, tarih aralığı, durum, arama; aylık özet
export default function HistoryView({ onOpen }: { onOpen: (id: string) => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [scope, setScope] = useState<"all" | "open" | "closed">("all");
  const [from, setFrom] = useState(""); const [to, setTo] = useState("");
  const [status, setStatus] = useState(""); const [q, setQ] = useState(""); const [qq, setQq] = useState("");
  const [page, setPage] = useState(0);
  const [h, setH] = useState<History | null>(null); const [err, setErr] = useState<string | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<History>(sb, "partner_job_history", {
      p_scope: scope, p_from: from || null, p_to: to || null, p_status: status || null, p_search: qq || null, p_limit: PAGE, p_offset: page * PAGE,
    });
    if (r.error) return setErr(r.error);
    setErr(null); setH(r.data);
  }, [sb, scope, from, to, status, qq, page]);
  useEffect(() => { void load(); }, [load]);
  const reset = (fn: () => void) => { fn(); setPage(0); };
  const pickMonth = (ym: string) => {
    const [y, m] = ym.split("-").map(Number);
    const last = new Date(y, m, 0).getDate();
    reset(() => { setFrom(`${ym}-01`); setTo(`${ym}-${String(last).padStart(2, "0")}`); });
  };
  const pages = h ? Math.max(1, Math.ceil(h.total / PAGE)) : 1;

  return (
    <>
      <h2 style={{ margin: 0 }}>Geçmiş işlerim</h2>
      {h && (
        <div className="row" style={{ gap: 6 }}>
          <span className="badge">Toplam {h.summary.all}</span><span className="badge badge-y">Açık {h.summary.open}</span>
          <span className="badge badge-g">Tamamlanan {h.summary.completed}</span><span className="badge badge-r">İptal {h.summary.cancelled}</span>
        </div>
      )}
      <div className="row" role="tablist" aria-label="Açık veya kapalı">
        {([["all", "Hepsi"], ["open", "Açık"], ["closed", "Kapalı"]] as const).map(([k, t]) => (
          <button key={k} type="button" role="tab" aria-selected={scope === k} className={`btn ${scope === k ? "btn-n" : ""}`} onClick={() => reset(() => setScope(k))}>{t}</button>
        ))}
      </div>
      <section className="card">
        <div className="row">
          <label className="fld" style={{ flex: 1, minWidth: 130 }}><span>Başlangıç</span><input type="date" value={from} onChange={(e) => reset(() => setFrom(e.target.value))} /></label>
          <label className="fld" style={{ flex: 1, minWidth: 130 }}><span>Bitiş</span><input type="date" value={to} onChange={(e) => reset(() => setTo(e.target.value))} /></label>
        </div>
        <div className="row">
          <label className="fld" style={{ flex: 1, minWidth: 130 }}><span>Durum</span>
            <select value={status} onChange={(e) => reset(() => setStatus(e.target.value))}><option value="">Hepsi</option>
              {Object.entries(STATUS).filter(([k]) => k !== "pending_approval").map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select></label>
          <label className="fld" style={{ flex: 2, minWidth: 160 }}><span>Ara (talep kodu)</span>
            <input value={q} onChange={(e) => setQ(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") reset(() => setQq(q.trim())); }} placeholder="EKS-…" /></label>
        </div>
        <div className="row">
          <button type="button" className="btn" onClick={() => reset(() => setQq(q.trim()))}>Ara</button>
          {(from || to || status || qq || scope !== "all") && <button type="button" className="btn" onClick={() => { setFrom(""); setTo(""); setStatus(""); setQ(""); setQq(""); setScope("all"); setPage(0); }}>Süzgeçleri temizle</button>}
        </div>
      </section>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      {h && h.months.length > 0 && (
        <section className="card">
          <h3>Aylık özet</h3>
          {h.months.map((m) => (
            <button key={m.month} type="button" className="item" style={{ background: "none", border: 0, textAlign: "left", cursor: "pointer", font: "inherit" }} onClick={() => pickMonth(m.month)}>
              <span className="row" style={{ justifyContent: "space-between" }}><b>{monthName(m.month)}</b><span>{m.completed} tamamlanan / {m.total} iş</span></span>
            </button>
          ))}
          <p className="mute" style={{ margin: 0, fontSize: 13 }}>Bir aya dokununca liste o aya göre süzülür.</p>
        </section>
      )}
      {!h ? <p>Yükleniyor…</p> : h.items.length === 0 ? <p className="mute">Bu süzgece uyan iş yok.</p> : h.items.map((i) => (
        <button key={i.id} type="button" className="card" style={{ textAlign: "left", cursor: "pointer" }} onClick={() => onOpen(i.id)}>
          <div className="row" style={{ justifyContent: "space-between" }}><b>{i.code}</b><span className="badge">{STATUS[i.status] ?? i.status}</span></div>
          <div>{i.car_name ?? "-"} · {i.year} · {i.km.toLocaleString("tr-TR")} km</div>
          <div className="mute">{i.city ?? ""} · {i.package_name} · {dtFull.format(new Date(i.created_at))}</div>
        </button>
      ))}
      {h && h.total > PAGE && (
        <div className="row" style={{ justifyContent: "space-between" }}>
          <button type="button" className="btn" disabled={page === 0} onClick={() => setPage(page - 1)}>‹ Önceki</button>
          <span className="mute">{page + 1} / {pages}</span>
          <button type="button" className="btn" disabled={page + 1 >= pages} onClick={() => setPage(page + 1)}>Sonraki ›</button>
        </div>
      )}
    </>
  );
}
