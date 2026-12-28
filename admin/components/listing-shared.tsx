"use client";
// İlan listesi (satır içi işlemler) ile ilan ayrıntı sayfasının ORTAK parçaları:
// tipler, onay kontrol listesi, hızlı işlem düğmeleri, onay/ret/kaldır pencereleri, slot seçici.
import { useEffect, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { addDaysStr, dayKey, fmtDayLong, fmtMoney, fmtTime, istDate } from "@/lib/admin/format";
import { ConfirmDialog, Empty, Loading, Modal, Msg } from "@/components/ui";

export type Auc = {
  id: string; status: string; starts_at: string; ends_at: string; opening_price: number; current_price: number; bid_count: number;
  last_bidder: string | null; confirm_deadline: string | null; decided_at: string | null; decided_by_system: boolean | null;
};
export type Detail = {
  id: string; listing_no: number; public_code: string; kind: string; status: string; title: string | null; description: string | null;
  price: number | null; city: string | null; district: string | null; address?: string | null; location?: { lat: number; lng: number } | null; published_at: string | null; expires_at: string | null;
  is_premium: boolean; premium_until: string | null;
  vehicle: Record<string, string | number | boolean | null>;
  paint_parts: Record<string, string>; photos: string[]; documents: { kind: string; source: string; file_path: string }[];
  features: { id: number; name: string; group_id: number; group: string }[];
  owner: {
    id: string; full_name: string | null; email: string | null; phone: string | null; phone_verified: boolean; account_type: string; status: string;
    created_at: string; corporate_name: string | null; listings_total: number; listings_sold: number; listings_rejected: number; listings_removed: number;
  };
  plate: string | null; created_at: string; submitted_at: string | null; removed_at: string | null; decision_note: string | null;
  decided_by_name: string | null; fee_paid: boolean; converted?: boolean; votes?: number; min_photos: number; photo_count: number; auctions: Auc[]; needs_slot: boolean;
};

export type Ck = { ok: boolean; warn?: boolean; text: string };
export function buildChecks(d: Detail): Ck[] {
  const v = d.vehicle ?? {};
  const paintCount = Object.keys(d.paint_parts ?? {}).length;
  return [
    { ok: d.photo_count >= d.min_photos, text: `Fotoğraf: ${d.photo_count} adet (en az ${d.min_photos})` },
    { ok: v.plate_verified === true, text: v.plate_verified ? "Plaka doğrulandı" : "Plaka doğrulanmadı" },
    { ok: !!d.title && (d.description ?? "").trim().length >= 20, text: "Başlık ve açıklama dolu" },
    { ok: d.price != null && d.price > 0, text: d.price ? `Fiyat girildi (${fmtMoney(d.price)})` : "Fiyat girilmemiş" },
    { ok: paintCount === 13, text: `Boya durumu: ${paintCount}/13 parça girildi` },
    { ok: d.owner.phone_verified, warn: true, text: d.owner.phone_verified ? "Satıcı telefonu doğrulanmış" : "Satıcı telefonu doğrulanmamış (SMS henüz yok)" },
    { ok: d.owner.listings_rejected === 0, warn: true, text: d.owner.listings_rejected === 0 ? "Satıcının önceki reddedilen ilanı yok" : `Satıcının ${d.owner.listings_rejected} reddedilen ilanı var` },
  ];
}
export function Checklist({ checks }: { checks: Ck[] }) {
  return (
    <ul className="checklist">
      {checks.map((c) => (
        <li key={c.text}><span className={c.ok ? "ck-ok" : c.warn ? "ck-w" : "ck-no"} aria-hidden="true">{c.ok ? "✔" : c.warn ? "!" : "✖"}</span><span>{c.text}</span></li>
      ))}
    </ul>
  );
}

// ---------- Hızlı işlem düğmeleri (satırda ve açılan alanda aynı) ----------
export type DlgKind = "approve" | "reject" | "remove" | "slot";
export type ActItem = { id: string; status: string; kind: string; needs_slot: boolean };

// Yetki ilanın türüne göre aranır: açık artırma ilanı → 'auction', ücretsiz ilan → 'free_listing'.
export const listingArea = (kind: string) => (kind === "auction" ? "auction" : "free_listing");
// Düğme düğme yetki: onay, ret ve kaldırma ayrı kutucuk (anahtarlar ilan türüne göre).
export const listingAct = (kind: string, what: "approve" | "reject" | "remove" | "view_plate") => `${listingArea(kind)}.listing.${what}`;

export function RowActions({ it, onAct, withOpen = true }: { it: ActItem; onAct: (k: DlgKind) => void; withOpen?: boolean }) {
  const { hasAct } = useAdmin();
  const pend = it.status === "pending_approval";
  return (
    <div className="qacts">
      {pend && hasAct(listingAct(it.kind, "approve")) && (
        <button type="button" className="qb qb-g" onClick={() => onAct("approve")} title="İlanı onayla ve yayına al">✔ Onayla</button>
      )}
      {pend && hasAct(listingAct(it.kind, "reject")) && (
        <button type="button" className="qb qb-r" onClick={() => onAct("reject")} title="İlanı reddet">✖ Reddet</button>
      )}
      {it.needs_slot && it.kind === "auction" && hasAct("auction.slot.assign") && (
        <button type="button" className="qb qb-n" onClick={() => onAct("slot")} title="Açık artırma için slot ata">🗓 Slot ata</button>
      )}
      {it.kind === "free" && ["live", "passive"].includes(it.status) && hasAct("free_listing.listing.remove") && (
        <button type="button" className="qb qb-o" onClick={() => onAct("remove")} title="Ücretsiz ilanı yayından kaldır">Kaldır</button>
      )}
      {withOpen && <Link className="qb qb-o qb-open" href={`/ilanlar/${it.id}`} title="Tam sayfada aç" aria-label="Tam sayfada aç">Aç ↗</Link>}
    </div>
  );
}

// ---------- Onay / ret / kaldır / slot pencereleri ----------
export function ListingDialogs({ dlg, id, kind, feePaid, detail, onClose, onDone }: {
  dlg: DlgKind | null; id: string; kind: string; feePaid?: boolean; detail?: Detail | null;
  onClose: () => void; onDone: (message: string) => void | Promise<void>;
}) {
  const { sb } = useAdmin();
  async function act(fn: string, args: Record<string, unknown>, done: string): Promise<string | null> {
    const r = await rpc(sb, fn, args);
    if (r.error) return r.error;
    await onDone(done);
    return null;
  }
  if (!dlg) return null;
  if (dlg === "approve") return <ApproveDialog id={id} kind={kind} detail={detail ?? null} onClose={onClose} act={act} />;
  if (dlg === "reject") {
    return (
      <ConfirmDialog title="İlanı reddet" confirmLabel="Reddet" danger reasonLabel="Ret nedeni (satıcıya gösterilir)" minReason={5} onClose={onClose}
        text={<p>İlan reddedilecek{feePaid === true ? "; ödenen ilan ücreti iade edilecek" : feePaid === undefined && kind === "auction" ? "; ücret ödenmişse iade edilecek" : ""}. Bu işlem geri alınamaz.</p>}
        onConfirm={(r) => act("admin_reject_listing", { p_id: id, p_reason: r }, "İlan reddedildi.")} />
    );
  }
  if (dlg === "remove") {
    return (
      <ConfirmDialog title="İlanı yayından kaldır" confirmLabel="Kaldır" danger reasonLabel="Kaldırma gerekçesi" minReason={5} onClose={onClose}
        text={<p>İlan yayından kaldırılacak. Bu işlem geri alınamaz.</p>}
        onConfirm={(r) => act("admin_remove_listing", { p_id: id, p_reason: r }, "İlan kaldırıldı.")} />
    );
  }
  return <SlotPicker listingId={id} onClose={onClose} onDone={async () => { await onDone("Slot atandı, açık artırma yaklaşanlara eklendi."); onClose(); }} />;
}

function ApproveDialog({ id, kind, detail, onClose, act }: {
  id: string; kind: string; detail: Detail | null; onClose: () => void;
  act: (fn: string, args: Record<string, unknown>, done: string) => Promise<string | null>;
}) {
  const { sb } = useAdmin();
  const [d, setD] = useState<Detail | null>(detail);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    if (detail) { setD(detail); return; }
    let on = true;
    rpc<Detail>(sb, "admin_get_listing", { p_id: id }).then((r) => { if (!on) return; if (r.error) setErr(r.error); else setD(r.data); });
    return () => { on = false; };
  }, [sb, id, detail]);
  const checks = d ? buildChecks(d) : [];
  const hardFail = checks.filter((c) => !c.ok && !c.warn);
  return (
    <ConfirmDialog title="İlanı onayla" confirmLabel="Onayla ve yayına al" onClose={onClose}
      text={<>
        <p>Bu ilan yayına alınacak{kind === "auction" ? " ve slot kurallarına göre ilk uygun boş slota yerleşecek" : ""}.</p>
        {!d && !err && <small className="mute">Kontrol listesi yükleniyor…</small>}
        {err && <Msg kind="err">{err}</Msg>}
        {d && <Checklist checks={checks} />}
        {hardFail.length > 0 && <Msg kind="err">Kontrol listesinde eksik var. Yine de onaylayabilirsin.</Msg>}
      </>}
      onConfirm={() => act("admin_approve_listing", { p_id: id }, "İlan onaylandı ve yayına alındı.")} />
  );
}

// ---------- Slot seçici ----------
type SlotRow = { id: string; starts_at: string; ends_at: string; capacity: number; is_active: boolean; used: number };

export function SlotPicker({ listingId, onClose, onDone }: { listingId: string; onClose: () => void; onDone: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [slots, setSlots] = useState<SlotRow[] | null>(null);
  const [pick, setPick] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    const today = istDate();
    rpc<SlotRow[]>(sb, "admin_list_slots", { p_from: today, p_to: addDaysStr(today, 14) }).then((r) => {
      if (r.error) { setErr(r.error); return; }
      const now = Date.now();
      setSlots((r.data ?? []).filter((s) => s.is_active && s.used < s.capacity && new Date(s.starts_at).getTime() > now));
    });
  }, [sb]);
  const days = Array.from(new Set((slots ?? []).map((s) => dayKey(s.starts_at))));
  async function go() {
    if (!pick) return;
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_assign_slot", { p_listing: listingId, p_slot: pick });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    await onDone();
  }
  return (
    <Modal title="Slot ata" onClose={busy ? () => {} : onClose} footer={
      <>
        <button type="button" className="btn btn-o" onClick={onClose} disabled={busy}>Vazgeç</button>
        <button type="button" className="btn btn-p" onClick={go} disabled={!pick || busy}>{busy ? "Atanıyor…" : "Bu slota ata"}</button>
      </>}>
      <p className="sub">Önümüzdeki 14 günün boş slotları. Açık artırma slotun başında başlar, slotun bitişinde biter.</p>
      {err && <Msg kind="err">{err}</Msg>}
      {!slots && !err && <Loading />}
      {slots && slots.length === 0 && <Empty>Boş slot yok. Önce Slotlar sayfasından slot oluşturun.</Empty>}
      <div className="pick">
        {days.map((day) => (
          <div key={day} className="stack">
            <strong>{fmtDayLong(`${day}T12:00:00+03:00`)}</strong>
            {(slots ?? []).filter((s) => dayKey(s.starts_at) === day).map((s) => (
              <button key={s.id} type="button" className={"pickrow" + (pick === s.id ? " on" : "")} onClick={() => setPick(s.id)}>
                <span><strong>{fmtTime(s.starts_at)}</strong> – {fmtTime(s.ends_at)}</span>
                <span className="mute">{s.used}/{s.capacity} dolu</span>
              </button>
            ))}
          </div>
        ))}
      </div>
    </Modal>
  );
}
