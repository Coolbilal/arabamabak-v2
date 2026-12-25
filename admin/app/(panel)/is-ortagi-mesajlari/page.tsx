"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Msg, PageHead, Tabs, fmtDate } from "@/components/ui";

type Thread = { partner_id: string; kind: "valet" | "dealer"; name: string; city_id?: number; city: string | null; phone: string | null; mine: boolean; last_body: string | null; last_at: string | null; last_from: string | null; unread: number };
type M = { id: number; role: "partner" | "staff"; mine: boolean; name: string; body: string; at: string };
type Conv = { partner: { id: string; name: string; kind: string; city: string | null; phone: string | null }; messages: M[] };

// Vale ve bayilerle genel (işe bağlı olmayan) yazışma. Kendi ilindekiler "İlimdekiler" sekmesinde çıkar.
export default function PartnerMessages() {
  const { sb, act: actOk, hasAct } = useAdmin();
  const [scope, setScope] = useState("mine");
  const [kind, setKind] = useState(""); const [qIn, setQIn] = useState(""); const [q, setQ] = useState("");
  const [threads, setThreads] = useState<Thread[] | null>(null);
  const [sel, setSel] = useState<string | null>(null);
  const [conv, setConv] = useState<Conv | null>(null);
  const selCity = (threads ?? []).find((t) => t.partner_id === sel)?.city_id ?? null;
  const canWrite = hasAct("expertise.partner_chat.write") && actOk("expertise.partner_chat.write", selCity);
  const [text, setText] = useState(""); const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const box = useRef<HTMLDivElement | null>(null); const lastId = useRef(0);

  const loadThreads = useCallback(async () => {
    const r = await rpc<Thread[]>(sb, "admin_partner_threads", { p_scope: scope, p_kind: kind || null, p_search: q || null, p_limit: 100, p_offset: 0 });
    if (r.error) return setErr(r.error);
    setErr(null); setThreads(r.data ?? []);
  }, [sb, scope, kind, q]);
  useEffect(() => { void loadThreads(); const t = setInterval(loadThreads, 8000); return () => clearInterval(t); }, [loadThreads]);

  const loadConv = useCallback(async () => {
    if (!sel) return;
    const r = await rpc<Conv>(sb, "admin_partner_messages", { p_partner: sel, p_after: 0 });
    if (r.error) return setErr(r.error);
    setConv(r.data);
    const max = r.data?.messages.length ? r.data.messages[r.data.messages.length - 1].id : 0;
    if (max !== lastId.current) { lastId.current = max; await rpc(sb, "admin_partner_mark_read", { p_partner: sel }); void loadThreads(); }
  }, [sb, sel, loadThreads]);
  useEffect(() => { lastId.current = 0; setConv(null); if (!sel) return; void loadConv(); const t = setInterval(loadConv, 5000); return () => clearInterval(t); }, [sel, loadConv]);
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [conv?.messages.length]);

  async function send() {
    if (!sel || !text.trim()) return;
    setBusy(true);
    const r = await rpc(sb, "admin_partner_send", { p_partner: sel, p_body: text.trim() });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setText(""); await loadConv();
  }
  const unreadTotal = (threads ?? []).reduce((s, t) => s + t.unread, 0);

  return (
    <>
      <PageHead title="Vale ve bayi mesajları" sub="Vale ve bayilerle işe bağlı olmayan yazışmalar. Bir şehrin yöneticisi olarak atandıysan o ildekiler 'İlimdekiler' sekmesinde görünür." />
      <Tabs items={[{ key: "mine", label: "İlimdekiler" }, { key: "unread", label: "Okunmamış", count: scope === "unread" ? threads?.length ?? 0 : unreadTotal || null, warn: true }, { key: "all", label: "Hepsi" }]}
        value={scope} onChange={(k) => { setScope(k); setSel(null); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qIn.trim()); }}>
        <input type="search" value={qIn} onChange={(e) => setQIn(e.target.value)} placeholder="Ad ya da telefon" aria-label="Ara" />
        <select value={kind} onChange={(e) => setKind(e.target.value)} aria-label="Tür"><option value="">Vale ve bayi</option><option value="valet">Yalnızca vale</option><option value="dealer">Yalnızca bayi</option></select>
        <button type="submit" className="btn btn-o">Ara</button>
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      <div style={{ display: "grid", gridTemplateColumns: "minmax(260px, 340px) 1fr", gap: 12, alignItems: "start" }}>
        <div className="tcard" style={{ maxHeight: "70vh", overflowY: "auto" }}>
          {!threads ? <Loading /> : threads.length === 0 ? <Empty>Kayıt yok.</Empty> : threads.map((t) => (
            <button key={t.partner_id} type="button" onClick={() => setSel(t.partner_id)} aria-current={sel === t.partner_id}
              style={{ display: "block", width: "100%", textAlign: "left", padding: "10px 12px", border: 0, borderBottom: "1px solid #e3e6ef", background: sel === t.partner_id ? "#eef2fb" : "#fff", cursor: "pointer", font: "inherit" }}>
              <span style={{ display: "flex", justifyContent: "space-between", gap: 6 }}>
                <b>{t.name}</b>{t.unread > 0 && <Badge tone="red">{t.unread} yeni</Badge>}
              </span>
              <small className="mute">{t.kind === "valet" ? "Vale" : "Bayi"} · {t.city ?? "-"}{t.mine ? " · ilim" : ""}</small>
              {t.last_body && <small style={{ display: "block", overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{t.last_from === "staff" ? "Biz: " : ""}{t.last_body}</small>}
            </button>
          ))}
        </div>
        <div className="tcard" style={{ padding: 12 }}>
          {!sel ? <Empty>Soldan bir vale ya da bayi seç.</Empty> : !conv ? <Loading /> : (
            <>
              <div style={{ display: "flex", justifyContent: "space-between", flexWrap: "wrap", gap: 6 }}>
                <b>{conv.partner.name}</b><span className="mute">{conv.partner.kind === "valet" ? "Vale" : "Bayi"} · {conv.partner.city ?? "-"} · {conv.partner.phone ?? "-"}</span>
              </div>
              <div ref={box} aria-live="polite" style={{ height: 340, overflowY: "auto", display: "grid", gap: 6, alignContent: "start", background: "#f6f7fb", borderRadius: 8, padding: 8, margin: "8px 0" }}>
                {conv.messages.length === 0 ? <span className="mute">Henüz mesaj yok.</span> : conv.messages.map((m) => (
                  <div key={m.id} style={{ justifySelf: m.role === "staff" ? "end" : "start", maxWidth: "80%", background: m.role === "staff" ? "#fff4b3" : "#fff", border: "1px solid #dfe3ee", borderRadius: 10, padding: "6px 10px", whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>
                    <small className="mute" style={{ display: "block" }}>{m.mine ? "Sen" : m.name} · {fmtDate(m.at)}</small>{m.body}
                  </div>
                ))}
              </div>
              {canWrite ? (
                <div style={{ display: "flex", gap: 8 }}>
                  <input style={{ flex: 1 }} value={text} maxLength={1000} placeholder="Mesajını yaz…" aria-label="Mesaj" onChange={(e) => setText(e.target.value)}
                    onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); void send(); } }} />
                  <button type="button" className="btn btn-p" disabled={busy || !text.trim()} onClick={send}>Gönder</button>
                </div>
              ) : <p className="sub" style={{ margin: 0 }}>{hasAct("expertise.partner_chat.write") ? "Bu il için yazma yetkin yok." : "Yazmak için 'Vale ve bayilerle genel sohbette yazışır' yetkisi gerekir."}</p>}
            </>
          )}
        </div>
      </div>
    </>
  );
}
