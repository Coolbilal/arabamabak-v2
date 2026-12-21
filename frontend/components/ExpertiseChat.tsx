"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

type Msg = { id: number; role: string; channel: "valet" | "dealer" | "team"; mine: boolean; name: string; body: string; at: string };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });
const chLabel: Record<string, string> = { valet: "Vale", dealer: "Bayi", team: "arabamabak.com" };

// Ekspertiz talebi yazışması: alıcı seçilir (vale, bayi, arabamabak.com). arabamabak.com ekibi tüm yazışmayı görür.
export default function ExpertiseChat({ requestId, closed, hasValet, onRead }: { requestId: string; closed: boolean; hasValet: boolean; onRead?: () => void }) {
  const [msgs, setMsgs] = useState<Msg[]>([]);
  const [text, setText] = useState("");
  const [to, setTo] = useState<"valet" | "dealer" | "team">("team");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const box = useRef<HTMLDivElement | null>(null);
  const lastId = useRef(0);

  const pull = useCallback(async () => {
    const sb = createBrowserSupabase();
    const r = await sb.rpc("list_expertise_messages", { p_request: requestId });
    if (!Array.isArray(r.data)) return;
    const list = r.data as Msg[];
    setMsgs(list);
    const max = list.length ? list[list.length - 1].id : 0;
    if (max !== lastId.current) {
      lastId.current = max;
      await sb.rpc("mark_expertise_messages_read", { p_request: requestId });
      onRead?.();
    }
  }, [requestId, onRead]);

  useEffect(() => {
    lastId.current = 0;
    void pull();
    const t = setInterval(pull, 5000);
    return () => clearInterval(t);
  }, [pull]);
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [msgs.length]);
  useEffect(() => { if (!hasValet && to === "valet") setTo("team"); }, [hasValet, to]);

  async function send() {
    if (!text.trim()) return;
    setBusy(true); setErr(null);
    const r = await createBrowserSupabase().rpc("send_expertise_message", { p_request: requestId, p_body: text.trim(), p_channel: to });
    setBusy(false);
    if (r.error) return setErr(r.error.message || "Mesaj gönderilemedi");
    setText("");
    await pull();
  }

  return (
    <div>
      <div className="xp-chat" ref={box} aria-live="polite">
        {msgs.length === 0 ? <p className="sub" style={{ margin: 0 }}>Henüz mesaj yok.</p> : msgs.map((m) => (
          <div key={m.id} className={"xp-m" + (m.mine ? " me" : "")}>
            <small>{m.mine ? `Sen → ${chLabel[m.channel]}` : m.name} · {dt.format(new Date(m.at))}</small>{m.body}
          </div>
        ))}
      </div>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      {closed ? <p className="sub" style={{ margin: 0 }}>Bu talep kapandığı için yeni mesaj yazılamaz.</p> : (
        <>
          <div className="xp-to" role="radiogroup" aria-label="Mesajı kime yazıyorsun">
            <span>Kime:</span>
            {hasValet && <label><input type="radio" name={"to-" + requestId} checked={to === "valet"} onChange={() => setTo("valet")} /> Vale</label>}
            <label><input type="radio" name={"to-" + requestId} checked={to === "dealer"} onChange={() => setTo("dealer")} /> Bayi</label>
            <label><input type="radio" name={"to-" + requestId} checked={to === "team"} onChange={() => setTo("team")} /> arabamabak.com</label>
          </div>
          <p className="sub" style={{ margin: "0 0 8px", fontSize: 12 }}>arabamabak.com ekibi bu talepteki tüm yazışmaları görebilir.</p>
          <div className="xp-send">
            <input value={text} maxLength={1000} onChange={(e) => setText(e.target.value)} placeholder={`${chLabel[to]} için mesajını yaz…`} aria-label="Mesaj"
              onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); void send(); } }} />
            <button type="button" className="btn btn-p" disabled={busy || !text.trim()} onClick={send}>Gönder</button>
          </div>
        </>
      )}
    </div>
  );
}
