"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { dtFull, rpc, STATUS, type ChatMsg, type JobThread, type Manager } from "@/lib/api";

function Chat({ msgs, onSend, placeholder, disabled }: { msgs: ChatMsg[]; onSend: (t: string) => Promise<string | null>; placeholder: string; disabled?: boolean }) {
  const [t, setT] = useState(""); const [busy, setBusy] = useState(false); const [err, setErr] = useState<string | null>(null);
  const box = useRef<HTMLDivElement | null>(null);
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [msgs.length]);
  async function send() {
    if (!t.trim()) return;
    setBusy(true); setErr(null);
    const e = await onSend(t.trim());
    setBusy(false);
    if (e) setErr(e); else setT("");
  }
  return (
    <div style={{ display: "grid", gap: 8 }}>
      <div ref={box} aria-live="polite" style={{ maxHeight: 340, minHeight: 120, overflowY: "auto", display: "grid", gap: 6, alignContent: "start", background: "#f6f7fb", borderRadius: 8, padding: 8 }}>
        {msgs.length === 0 ? <p className="mute" style={{ margin: 0 }}>Henüz mesaj yok.</p> : msgs.map((m) => (
          <div key={m.id} style={{ justifySelf: m.mine ? "end" : "start", maxWidth: "85%", background: m.mine ? "#fff4b3" : "#fff", border: "1px solid var(--line)", borderRadius: 10, padding: "6px 10px", whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>
            <small className="mute" style={{ display: "block" }}>{m.mine ? "Sen" : m.name} · {dtFull.format(new Date(m.at))}</small>{m.body}
          </div>
        ))}
      </div>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      {disabled ? <p className="mute" style={{ margin: 0 }}>Bu iş kapandığı için yeni mesaj yazılamaz.</p> : (
        <div className="row" style={{ flexWrap: "nowrap" }}>
          <input style={{ flex: 1, font: "inherit", padding: 10, border: "1px solid #b9bdca", borderRadius: 8, minWidth: 0 }} value={t} maxLength={1000} placeholder={placeholder} aria-label="Mesaj"
            onChange={(e) => setT(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); void send(); } }} />
          <button type="button" className="btn btn-p" disabled={busy || !t.trim()} onClick={send}>Gönder</button>
        </div>
      )}
    </div>
  );
}

// Mesajlarım: şehir yöneticileriyle genel sohbet + işe bağlı yazışmalar (talep eden / yönetim)
export default function MessagesView({ onUnread, startJob }: { onUnread?: (n: number) => void; startJob?: string | null }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [tab, setTab] = useState<"general" | "jobs">(startJob ? "jobs" : "general");
  const [mgrs, setMgrs] = useState<Manager[]>([]);
  const [gen, setGen] = useState<ChatMsg[]>([]);
  const [threads, setThreads] = useState<JobThread[]>([]);
  const [open, setOpen] = useState<string | null>(startJob ?? null);
  const [jobMsgs, setJobMsgs] = useState<ChatMsg[]>([]);
  const lastGen = useRef(0); const lastJob = useRef(0);

  const refreshUnread = useCallback(async () => { const r = await rpc<number>(sb, "partner_unread_count"); if (r.data !== null) onUnread?.(Number(r.data)); }, [sb, onUnread]);

  const pullGeneral = useCallback(async () => {
    const r = await rpc<ChatMsg[]>(sb, "partner_list_messages", { p_after: 0 });
    if (!Array.isArray(r.data)) return;
    setGen(r.data);
    const max = r.data.length ? r.data[r.data.length - 1].id : 0;
    if (max !== lastGen.current) { lastGen.current = max; if (tab === "general") { await rpc(sb, "partner_mark_messages_read"); } }
    void refreshUnread();
  }, [sb, tab, refreshUnread]);
  const pullThreads = useCallback(async () => { const r = await rpc<JobThread[]>(sb, "partner_job_threads"); if (Array.isArray(r.data)) setThreads(r.data); }, [sb]);
  const pullJob = useCallback(async () => {
    if (!open) return;
    const r = await sb.rpc("list_expertise_messages", { p_request: open });
    if (!Array.isArray(r.data)) return;
    const list = r.data as (ChatMsg & { channel?: string })[];
    setJobMsgs(list);
    const max = list.length ? list[list.length - 1].id : 0;
    if (max !== lastJob.current) { lastJob.current = max; await sb.rpc("mark_expertise_messages_read", { p_request: open }); void pullThreads(); void refreshUnread(); }
  }, [sb, open, pullThreads, refreshUnread]);

  useEffect(() => { void rpc<Manager[]>(sb, "partner_managers").then((r) => setMgrs(r.data ?? [])); }, [sb]);
  useEffect(() => { void pullGeneral(); void pullThreads(); const t = setInterval(() => { void pullGeneral(); void pullThreads(); }, 5000); return () => clearInterval(t); }, [pullGeneral, pullThreads]);
  useEffect(() => { lastJob.current = 0; setJobMsgs([]); if (!open) return; void pullJob(); const t = setInterval(pullJob, 5000); return () => clearInterval(t); }, [open, pullJob]);
  useEffect(() => { if (tab === "general") { void rpc(sb, "partner_mark_messages_read").then(refreshUnread); } }, [tab, sb, refreshUnread, gen.length]);

  const sendGeneral = async (t: string) => { const r = await rpc(sb, "partner_send_message", { p_body: t }); if (!r.error) await pullGeneral(); return r.error; };
  const sendJob = async (t: string) => {
    const r = await sb.rpc("send_expertise_message", { p_request: open, p_body: t, p_channel: null });
    if (r.error) return r.error.message || "Mesaj gönderilemedi";
    await pullJob(); return null;
  };
  const jobsUnread = threads.reduce((s, t) => s + t.unread, 0);
  const cur = threads.find((t) => t.request_id === open);

  return (
    <>
      <h2 style={{ margin: 0 }}>Mesajlarım</h2>
      <div className="row" role="tablist">
        <button type="button" role="tab" aria-selected={tab === "general"} className={`btn ${tab === "general" ? "btn-n" : ""}`} onClick={() => setTab("general")}>Yönetim</button>
        <button type="button" role="tab" aria-selected={tab === "jobs"} className={`btn ${tab === "jobs" ? "btn-n" : ""}`} onClick={() => setTab("jobs")}>İş yazışmaları{jobsUnread > 0 ? ` (${jobsUnread})` : ""}</button>
      </div>

      {tab === "general" && (
        <>
          <section className="card">
            <h3>Şehir yöneticilerim</h3>
            {mgrs.length === 0 ? <p className="mute" style={{ margin: 0 }}>İlin için henüz yönetici atanmamış. Yazdığın mesajı yetkili ekip yine de görür.</p> : mgrs.map((m, i) => (
              <div key={i} className="item">
                <b>{m.name}</b>{m.title && <span className="mute">{m.title}</span>}
                {m.phone && <a href={`tel:${m.phone}`}>{m.phone}</a>}
              </div>
            ))}
          </section>
          <section className="card">
            <h3>Yönetimle yazışma</h3>
            <p className="mute" style={{ margin: 0, fontSize: 13 }}>Bu sohbet bir işe bağlı değildir. İlinin yöneticileri ve yetkili ekip görür.</p>
            <Chat msgs={gen} onSend={sendGeneral} placeholder="Mesajını yaz…" />
          </section>
        </>
      )}

      {tab === "jobs" && (open ? (
        <section className="card">
          <div className="row" style={{ justifyContent: "space-between" }}>
            <button type="button" className="btn" onClick={() => setOpen(null)}>‹ Geri</button>
            <b>{cur?.code ?? "İş"}</b>
          </div>
          {cur && <span className="mute">{cur.car_name ?? ""} · {STATUS[cur.status] ?? cur.status}</span>}
          <p className="mute" style={{ margin: 0, fontSize: 13 }}>Bu yazışmada işi talep eden kişi ve arabamabak.com ekibi vardır.</p>
          <Chat msgs={jobMsgs} onSend={sendJob} placeholder="İş için mesajını yaz…" disabled={cur ? ["completed", "cancelled"].includes(cur.status) : false} />
        </section>
      ) : threads.length === 0 ? <p className="mute">Henüz işe bağlı yazışma yok. Talep eden sana yazınca burada görünür.</p> : threads.map((t) => (
        <button key={t.request_id} type="button" className="card" style={{ textAlign: "left", cursor: "pointer" }} onClick={() => setOpen(t.request_id)}>
          <div className="row" style={{ justifyContent: "space-between" }}>
            <b>{t.code}</b>{t.unread > 0 && <span className="badge badge-r">{t.unread} yeni</span>}
          </div>
          <div>{t.car_name ?? "-"} · <span className="mute">{STATUS[t.status] ?? t.status}</span></div>
          {t.last_body && <div className="mute" style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{t.last_mine ? "Sen: " : ""}{t.last_body}</div>}
        </button>
      )))}
    </>
  );
}
