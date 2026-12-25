"use client";
import { useState } from "react";
import type { Sb } from "@/lib/supabase/client";
import { rpc } from "@/lib/admin/api";
import { Badge, Modal, Msg } from "@/components/ui";
import { fmtDateTime } from "@/lib/admin/format";

export type Receipt = {
  id: string; kind: "guarantee_in" | "guarantee_refund"; status: "requested" | "uploaded" | "declined";
  requested_by: string | null; requested_at: string | null; request_note: string | null; decline_note: string | null; declined_at: string | null;
  uploaded_at: string | null; uploaded_by: string | null; file_name: string | null;
};
export const KIND_LABEL: Record<string, string> = { guarantee_in: "Güvence yatırma dekontu", guarantee_refund: "Güvence iade dekontu" };
const MAX = 10 * 1024 * 1024;
const EXT: Record<string, string> = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png" };

// Dekont durumu rozeti (liste ve ayrıntıda ortak)
export function ReceiptBadge({ r, label }: { r: Receipt | null | undefined; label?: string }) {
  if (!r) return <span className="mute">{label ? `${label}: ` : ""}yok</span>;
  const t = r.status === "uploaded" ? <Badge tone="green">Yüklendi</Badge> : r.status === "requested" ? <Badge tone="yellow">CEO istedi</Badge> : <Badge tone="red">Reddedildi</Badge>;
  return <span title={r.status === "declined" ? r.decline_note ?? "" : r.request_note ?? ""}>{label ? `${label}: ` : ""}{t}</span>;
}

// Dekont dosyasını indirir: önce sunucudan yol alınır (her indirme denetim kaydına yazılır), sonra 2 dakikalık imzalı bağlantı açılır.
export async function openReceipt(sb: Sb, requestId: string, kind: string): Promise<string | null> {
  const f = await rpc<{ path: string; name: string }>(sb, "get_receipt_file", { p_request: requestId, p_kind: kind });
  if (f.error || !f.data) return f.error ?? "Dekont bulunamadı";
  const u = await sb.storage.from("finance-receipts").createSignedUrl(f.data.path, 120, { download: f.data.name });
  if (u.error || !u.data) return "Dosya açılamadı. Yetkini kontrol et.";
  window.open(u.data.signedUrl, "_blank", "noopener");
  return null;
}

// Dosyayı kovaya yükler ve sunucuya bağlar. Başarılıysa null, değilse hata iletisi döner.
export async function uploadReceipt(sb: Sb, requestId: string, kind: string, file: File, note: string): Promise<string | null> {
  const ext = EXT[file.type];
  if (!ext) return "Yalnızca PDF, JPEG ya da PNG yüklenebilir.";
  if (file.size > MAX) return "Dosya en çok 10 MB olabilir.";
  const rand = Math.random().toString(36).slice(2, 8);
  const path = `${requestId}/${kind}-${Date.now()}-${rand}.${ext}`;
  const up = await sb.storage.from("finance-receipts").upload(path, file, { contentType: file.type, upsert: false });
  if (up.error) return "Dosya yüklenemedi. Yetkini ve dosya türünü kontrol et.";
  const r = await rpc(sb, "finance_attach_receipt", { p_request: requestId, p_kind: kind, p_path: path, p_name: file.name.slice(0, 150), p_size: file.size, p_note: note.trim() || null });
  return r.error;
}

export function ReceiptUploadDialog({ sb, requestId, code, kind, title, required, onDone, onClose }: {
  sb: Sb; requestId: string; code: string; kind: "guarantee_in" | "guarantee_refund"; title?: string; required?: boolean; onDone: () => void | Promise<void>; onClose: () => void;
}) {
  const [file, setFile] = useState<File | null>(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  async function go() {
    if (!file) return setErr("Dosya seç.");
    setBusy(true); setErr(null);
    const e = await uploadReceipt(sb, requestId, kind, file, note);
    setBusy(false);
    if (e) return setErr(e);
    await onDone(); onClose();
  }
  return (
    <Modal title={title ?? `${KIND_LABEL[kind]} · ${code}`} onClose={busy ? () => {} : onClose} footer={
      <>
        <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy || !file} onClick={go}>{busy ? "Yükleniyor…" : "Yükle"}</button>
      </>}>
      <p className="sub">Banka dekontunun PDF ya da fotoğrafını seç (en çok 10 MB). Yüklenen dosya silinmez; yenisi yüklenirse eskisi kayıtta kalır.{required ? "" : " Dekont yüklemek isteğe bağlıdır."}</p>
      <label className="fld"><span>Dekont dosyası</span>
        <input type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></label>
      <label className="fld"><span>Not (isteğe bağlı)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

export function receiptLine(r: Receipt | null | undefined): string {
  if (!r) return "";
  if (r.status === "uploaded") return `Yüklendi: ${fmtDateTime(r.uploaded_at)}`;
  if (r.status === "requested") return `İstendi: ${fmtDateTime(r.requested_at)}${r.requested_by ? ` (${r.requested_by})` : ""}`;
  return `Reddedildi: ${r.decline_note ?? ""}`;
}
