"use client";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";

type Row = { id: string; code: string; status: string; package_name: string; total_price: number; dealer: string; created_at: string };
type Detail = {
  id: string; code: string; status: string; package_name: string; total_price: number; refunded_amount: number | null; cancel_reason: string | null;
  dealer: { name: string }; valet: { name: string; phone: string } | null; events: { status: string; at: string }[];
  reports: string[]; rating: { rating: number; comment: string | null } | null;
};

const stText: Record<string, string> = {
  pending_approval: "Onay bekliyor", approved: "Onaylandı", assigned: "Vale atandı", accepted: "Vale kabul etti",
  picked_up: "Araç teslim alındı", inspecting: "Ekspertizde", report_uploaded: "Rapor yüklendi",
  valet_done: "Araç sana teslim edildi", completed: "Tamamlandı", cancelled: "İptal edildi",
};
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

export default function Expertise() {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [open, setOpen] = useState<Detail | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [star, setStar] = useState(5);
  const [comment, setComment] = useState("");
  const [complaint, setComplaint] = useState("");
  const [target, setTarget] = useState("valet");

  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_expertise_requests");
    setRows(Array.isArray(r.data) ? (r.data as Row[]) : []);
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function show(id: string) {
    setMsg(null);
    const r = await createBrowserSupabase().rpc("get_my_expertise_request", { p_id: id });
    if (r.error || !r.data) return setMsg({ kind: "err", text: "Talep açılamadı." });
    setOpen(r.data as Detail);
    setStar(5); setComment(""); setComplaint("");
  }
  async function run(fn: string, args: Record<string, unknown>, ok: string) {
    if (!open) return;
    setBusy(true); setMsg(null);
    const r = await createBrowserSupabase().rpc(fn, args);
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error.message });
    setMsg({ kind: "ok", text: ok });
    await show(open.id);
    await load();
  }
  const cancel = () => {
    if (!window.confirm("Talebi iptal etmek istediğine emin misin? Araç teslim alındıysa kesinti uygulanabilir.")) return;
    void run("cancel_expertise_request", { p_id: open!.id, p_reason: "Kullanıcı iptal etti" }, "Talep iptal edildi, iade yapıldı.");
  };

  if (open) {
    const canCancel = !["valet_done", "completed", "cancelled"].includes(open.status);
    return (
      <div className="stack">
        <button type="button" className="linkbtn lnk" onClick={() => setOpen(null)} style={{ alignSelf: "flex-start" }}>← Taleplerime dön</button>
        <h1>Talep {open.code}</h1>
        {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
        <section className="card card-wide">
          <p style={{ margin: 0 }}><strong>{stText[open.status] ?? open.status}</strong> · {open.package_name} · {formatPrice(open.total_price)} · {open.dealer.name}</p>
          {open.valet && <p className="sub">Vale: <strong>{open.valet.name}</strong>{open.valet.phone ? ` · ${open.valet.phone}` : ""}</p>}
          {open.status === "cancelled" && <p className="sub">İade: {formatPrice(Number(open.refunded_amount ?? 0))}{open.cancel_reason ? ` · ${open.cancel_reason}` : ""}</p>}
          {open.reports.length > 0 && <p className="alert alert-ok" style={{ marginTop: 12 }}>Ekspertiz raporun hazır ({open.reports.length} dosya).</p>}
          <h2 style={{ marginTop: 20 }}>Süreç</h2>
          <ol className="acc-tl">
            {open.events.map((e, i) => <li key={i}><strong>{stText[e.status] ?? e.status}</strong><span>{dt.format(new Date(e.at))}</span></li>)}
          </ol>
          {canCancel && <button type="button" className="btn btn-o" disabled={busy} onClick={cancel}>Talebi iptal et</button>}
        </section>

        {open.status === "completed" && (
          <section className="card card-wide">
            <h2>Valeyi oyla</h2>
            {open.rating ? (
              <p style={{ margin: 0 }}>Verdiğin puan: <strong>{"★".repeat(open.rating.rating)}{"☆".repeat(5 - open.rating.rating)}</strong>{open.rating.comment ? ` · ${open.rating.comment}` : ""}</p>
            ) : (
              <>
                <div className="acc-stars" role="radiogroup" aria-label="Puan">
                  {[1, 2, 3, 4, 5].map((n) => (
                    <button key={n} type="button" role="radio" aria-checked={star === n} className={n <= star ? "on" : ""} onClick={() => setStar(n)}>★<span style={{ position: "absolute", left: -9999 }}>{n}</span></button>
                  ))}
                </div>
                <div className="fld"><label htmlFor="rc">Yorumun (isteğe bağlı)</label><textarea id="rc" value={comment} onChange={(e) => setComment(e.target.value)} /></div>
                <button type="button" className="btn btn-p" disabled={busy} onClick={() => run("rate_expertise", { p_id: open.id, p_rating: star, p_comment: comment }, "Oylaman için teşekkürler.")}>Oyu gönder</button>
              </>
            )}
          </section>
        )}

        {open.status !== "cancelled" && (
          <section className="card card-wide">
            <h2>Şikayet bildir</h2>
            <div className="fld"><label htmlFor="ct">Kime ilişkin</label>
              <select id="ct" value={target} onChange={(e) => setTarget(e.target.value)}><option value="valet">Vale</option><option value="dealer">Ekspertiz bayisi</option><option value="other">Diğer</option></select></div>
            <div className="fld"><label htmlFor="cb">Şikayetin</label><textarea id="cb" value={complaint} onChange={(e) => setComplaint(e.target.value)} /></div>
            <button type="button" className="btn btn-o" disabled={busy || complaint.trim().length < 5} onClick={() => run("open_expertise_complaint", { p_id: open.id, p_target: target, p_body: complaint }, "Şikayetin alındı.")}>Şikayeti gönder</button>
          </section>
        )}
      </div>
    );
  }

  return (
    <div className="stack">
      <h1>Ekspertiz taleplerim</h1>
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ margin: 0 }}>Henüz ekspertiz talebin yok.</p></section>
      ) : (
        <div className="acc-list">
          {rows.map((r) => (
            <button key={r.id} type="button" className="acc-row acc-row-btn" onClick={() => show(r.id)}>
              <div className="acc-row-main">
                <span className="acc-row-t">{r.code} · {r.package_name}</span>
                <div className="acc-row-s"><span className={`acc-badge s-${r.status}`}>{stText[r.status] ?? r.status}</span><span>{r.dealer}</span><span>{dt.format(new Date(r.created_at))}</span></div>
              </div>
              <div className="acc-row-r"><strong className="num">{formatPrice(r.total_price)}</strong></div>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
