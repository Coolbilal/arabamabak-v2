"use client";
import { useEffect, useRef, useState } from "react";
import type { ReactNode } from "react";
import type { Tone } from "@/lib/admin/format";

export function Msg({ kind, children }: { kind: "ok" | "err" | "info"; children: ReactNode }) {
  return <p className={"msg msg-" + kind} role={kind === "err" ? "alert" : "status"}>{children}</p>;
}
export function PageHead({ title, sub, right }: { title: string; sub?: string; right?: ReactNode }) {
  return (
    <header className="pagehead">
      <div><h1>{title}</h1>{sub && <p className="sub">{sub}</p>}</div>
      {right && <div className="row">{right}</div>}
    </header>
  );
}
export const fmtDate = (s: string | null | undefined) =>
  s ? new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", second: "2-digit" }).format(new Date(s)) : "-";

// ---------- Etiket ----------
export function Badge({ tone = "gray", children }: { tone?: Tone; children: ReactNode }) {
  return <span className={"badge b-" + tone}>{children}</span>;
}

// ---------- Sekmeler (sayaçlı) ----------
export type TabItem = { key: string; label: string; count?: number | null; warn?: boolean };
export function Tabs({ items, value, onChange }: { items: TabItem[]; value: string; onChange: (k: string) => void }) {
  return (
    <div className="tabs" role="tablist">
      {items.map((t) => (
        <button key={t.key} type="button" role="tab" aria-selected={value === t.key}
          className={"tab" + (value === t.key ? " on" : "")} onClick={() => onChange(t.key)}>
          {t.label}
          {t.count != null && <span className={"tabn" + (t.warn && t.count > 0 ? " warn" : "")}>{t.count}</span>}
        </button>
      ))}
    </div>
  );
}

// ---------- Sayfalama ----------
export function Pager({ total, limit, offset, onChange }: { total: number; limit: number; offset: number; onChange: (offset: number) => void }) {
  if (total <= limit) return total > 0 ? <p className="pager"><span className="mute">{total} kayıt</span></p> : null;
  const page = Math.floor(offset / limit) + 1;
  const pages = Math.ceil(total / limit);
  return (
    <div className="pager">
      <span className="mute">{offset + 1}–{Math.min(offset + limit, total)} / {total}</span>
      <div className="row">
        <button type="button" className="btn btn-o" disabled={page <= 1} onClick={() => onChange(Math.max(0, offset - limit))}>‹ Önceki</button>
        <span>Sayfa {page} / {pages}</span>
        <button type="button" className="btn btn-o" disabled={page >= pages} onClick={() => onChange(offset + limit)}>Sonraki ›</button>
      </div>
    </div>
  );
}

// ---------- Pencere ----------
export function Modal({ title, onClose, children, footer, wide }: { title: string; onClose: () => void; children: ReactNode; footer?: ReactNode; wide?: boolean }) {
  // Üst üste açılan pencerelerde Esc yalnızca en üsttekini kapatır
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  useEffect(() => {
    const stack = ((globalThis as unknown as { __abModals?: object[] }).__abModals ??= []);
    const me = {};
    stack.push(me);
    const k = (e: KeyboardEvent) => { if (e.key === "Escape" && stack[stack.length - 1] === me) closeRef.current(); };
    window.addEventListener("keydown", k);
    return () => { window.removeEventListener("keydown", k); const i = stack.indexOf(me); if (i >= 0) stack.splice(i, 1); };
  }, []);
  return (
    <div className="modal" role="dialog" aria-modal="true" aria-label={title} onMouseDown={(e) => { if (e.target === e.currentTarget) onClose(); }}>
      <div className={"modalbox" + (wide ? " wide" : "")}>
        <div className="modalhead"><h2>{title}</h2><button type="button" className="x" aria-label="Kapat" onClick={onClose}>✕</button></div>
        <div className="modalbody">{children}</div>
        {footer && <div className="modalfoot">{footer}</div>}
      </div>
    </div>
  );
}

// Gerekçe (isteğe bağlı) isteyen onay penceresi. onConfirm hata iletisi döndürürse pencerede gösterilir, null ise kapanır.
export function ConfirmDialog({ title, text, confirmLabel, danger, reasonLabel, minReason = 0, onConfirm, onClose }: {
  title: string; text?: ReactNode; confirmLabel: string; danger?: boolean; reasonLabel?: string; minReason?: number;
  onConfirm: (reason: string) => Promise<string | null>; onClose: () => void;
}) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const bad = reasonLabel != null && reason.trim().length < minReason;
  async function go() {
    setBusy(true); setErr(null);
    const e = await onConfirm(reason.trim());
    setBusy(false);
    if (e) setErr(e); else onClose();
  }
  return (
    <Modal title={title} onClose={busy ? () => {} : onClose} footer={
      <>
        <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className={"btn " + (danger ? "btn-d" : "btn-p")} disabled={busy || bad} onClick={go}>{busy ? "İşleniyor…" : confirmLabel}</button>
      </>}>
      {text && <div className="stack">{text}</div>}
      {reasonLabel != null && (
        <label className="fld"><span>{reasonLabel}{minReason > 0 && ` (en az ${minReason} karakter)`}</span>
          <textarea rows={3} value={reason} onChange={(e) => setReason(e.target.value)} autoFocus /></label>
      )}
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <div className="empty">{children}</div>;
}
export function Loading({ children = "Yükleniyor…" }: { children?: ReactNode }) {
  return <p className="boot" role="status">{children}</p>;
}
