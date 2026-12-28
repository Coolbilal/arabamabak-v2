"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import { fmtDateTime, type Tone } from "@/lib/admin/format";
import type { Sb } from "@/lib/supabase/client";

type Line = {
  id: string; payment_id: string; amount: number; status: "pending" | "done" | "cancelled"; provider_ref: string | null;
  card_brand: string | null; card_last4: string | null; card_bank: string | null; payment_ref: string | null; paid_at: string | null; provider: string;
};
type Item = {
  id: string; code: string; user_id: string; user_name: string | null; user_phone: string | null; method: "iban" | "card"; lines: Line[];
  amount: number; fee: number; net: number; status: "requested" | "paid" | "rejected" | "cancelled";
  iban_last4: string | null; holder_name: string | null; name_match: boolean | null; requested_at: string; decided_at: string | null;
  decision_note: string | null; decided_by: string | null; receipt_name: string | null;
  can_pay: boolean; can_reject: boolean; can_iban: boolean;
};
type Data = { counts: Record<string, number>; total: number; items: Item[] };

const ST: Record<Item["status"], { label: string; tone: Tone }> = {
  requested: { label: "Bekliyor", tone: "yellow" }, paid: { label: "Ödendi", tone: "green" },
  rejected: { label: "Reddedildi", tone: "red" }, cancelled: { label: "Üye vazgeçti", tone: "gray" },
};
const money = (n: number) => `${new Intl.NumberFormat("tr-TR", { minimumFractionDigits: 0, maximumFractionDigits: 2 }).format(Number(n))} ₺`;
const LIMIT = 25;
const EXT: Record<string, string> = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png" };

type Dlg =
  | { kind: "iban"; it: Item }
  | { kind: "ibanShow"; it: Item; iban: string; holder: string }
  | { kind: "pay"; it: Item }
  | { kind: "card"; it: Item }
  | { kind: "reject"; it: Item }
  | null;

export default function WithdrawalsPage() {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("requested");
  const [q, setQ] = useState("");
  const [qNow, setQNow] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<Data | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Dlg>(null);

  const load = useCallback(async (t: string, qq: string, off: number) => {
    const r = await rpc<Data>(sb, "admin_withdrawals", { p_tab: t, p_q: qq || null, p_limit: LIMIT, p_offset: off });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb]);
  useEffect(() => { void load(tab, qNow, offset); const i = setInterval(() => void load(tab, qNow, offset), 20000); return () => clearInterval(i); }, [load, tab, qNow, offset]);
  const reload = () => load(tab, qNow, offset);
  const c = data?.counts ?? {};

  async function openReceipt(it: Item) {
    const f = await rpc<{ path: string; name: string }>(sb, "admin_withdraw_receipt", { p_id: it.id });
    if (f.error || !f.data) return setErr(f.error ?? "Dekont bulunamadı");
    const u = await sb.storage.from("finance-receipts").createSignedUrl(f.data.path, 120, { download: f.data.name });
    if (u.error || !u.data) return setErr("Dosya açılamadı. Yetkini kontrol et.");
    window.open(u.data.signedUrl, "_blank", "noopener");
  }

  return (
    <>
      <PageHead title="Üye para iadeleri"
        sub="Üyelerin cüzdan bakiyesini iade talepleri. KARTA İADE (esas yöntem): bakiye yalnızca yüklendiği karta döner; sağlayıcı panelinden her kart için iadeyi yap, iade numarasını girip 'Karta iade yapıldı' de. IBAN iadesi ayrı ayardan açılmadıkça gelmez: IBAN'ı göster → havale → dekontu yükle. Uygun değilse gerekçeyle reddet, tutar cüzdana döner." />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs value={tab} onChange={(v) => { setTab(v); setOffset(0); setOk(null); }} items={[
        { key: "requested", label: "Bekleyen", count: c.requested, warn: (c.requested ?? 0) > 0 },
        { key: "paid", label: "Ödenen", count: c.paid },
        { key: "rejected", label: "Reddedilen", count: c.rejected },
        { key: "cancelled", label: "Üyenin vazgeçtiği", count: c.cancelled },
        { key: "all", label: "Tümü", count: c.all },
      ]} />
      <form className="toolbar" onSubmit={(e) => { e.preventDefault(); setOffset(0); setQNow(q.trim()); }}>
        <input type="search" placeholder="Talep kodu (IAD-…), üye adı, IBAN sahibi, IBAN ya da kart son 4 hane" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {qNow && <button type="button" className="btn btn-o" onClick={() => { setQ(""); setQNow(""); }}>Temizle</button>}
      </form>

      {!data ? <Loading /> : data.items.length === 0 ? <Empty>{tab === "requested" ? "Bekleyen iade talebi yok." : "Bu sekmede kayıt yok."}</Empty> : (
        <div className="card" style={{ overflowX: "auto" }}>
          <table className="ltable ltable-auto"><thead><tr><th>Talep</th><th>Üye</th><th>Tutar</th><th>Hesap / kart</th><th>Durum</th><th>İşlemler</th></tr></thead><tbody>
            {data.items.map((it) => {
              const st = ST[it.status];
              return (
                <tr key={it.id}>
                  <td><b>{it.code}</b><br /><small className="mute">{fmtDateTime(it.requested_at)}</small></td>
                  <td>{it.user_name ?? "-"}{it.user_phone && <><br /><small className="mute">{it.user_phone}</small></>}</td>
                  <td><b>{money(it.net)}</b>{it.fee > 0 && <><br /><small className="mute">{money(it.amount)} − {money(it.fee)} ücret</small></>}</td>
                  <td>{it.method === "card" ? (
                    <>
                      <Badge tone="blue">Karta iade</Badge>
                      {it.lines.map((l) => (
                        <div key={l.id}><small>{l.card_brand ?? "Kart"} ****{l.card_last4 ?? "????"}{l.card_bank ? ` · ${l.card_bank}` : ""}: <b>{money(l.amount)}</b>
                          {l.status === "done" && <span className="mute"> · iade no {l.provider_ref}</span>}
                          {l.status === "cancelled" && <span className="mute"> · iptal</span>}</small></div>))}
                    </>
                  ) : (
                    <>{it.holder_name}<br /><small className="mute">IBAN …{it.iban_last4}</small>
                      {it.name_match ? <> <Badge tone="green">Ad uyuyor</Badge></> : <> <Badge tone="red">Ad UYMUYOR</Badge></>}</>
                  )}</td>
                  <td><Badge tone={st.tone}>{st.label}</Badge>
                    {it.decided_at && <><br /><small className="mute">{fmtDateTime(it.decided_at)}{it.decided_by ? ` · ${it.decided_by}` : ""}</small></>}
                    {it.decision_note && <><br /><small>{it.decision_note}</small></>}</td>
                  <td><div className="row" style={{ flexWrap: "wrap", gap: 4 }}>
                    {it.status === "requested" && it.method === "card" && it.can_pay && <button type="button" className="btn btn-p" onClick={() => setDlg({ kind: "card", it })}>Karta iade yapıldı</button>}
                    {it.status === "requested" && it.method === "iban" && it.can_iban && <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "iban", it })}>IBAN'ı göster</button>}
                    {it.status === "requested" && it.method === "iban" && it.can_pay && <button type="button" className="btn btn-p" onClick={() => setDlg({ kind: "pay", it })}>Ödendi + dekont</button>}
                    {it.status === "requested" && it.can_reject && <button type="button" className="btn btn-o" onClick={() => setDlg({ kind: "reject", it })}>Reddet</button>}
                    {it.receipt_name && <button type="button" className="btn btn-o" onClick={() => void openReceipt(it)}>Dekontu aç</button>}
                  </div></td>
                </tr>);
            })}
          </tbody></table>
          <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />
        </div>)}

      {dlg?.kind === "iban" && (
        <ConfirmDialog title={`IBAN'ı göster · ${dlg.it.code}`} confirmLabel="Göster" reasonLabel="Neden görüntülüyorsun? (kayda geçer)" minReason={5}
          text={<p>IBAN şifreli saklanır. Görüntüleme kim tarafından, hangi talep için, hangi gerekçeyle yapıldığıyla denetim kaydına yazılır.</p>}
          onConfirm={async (reason) => {
            const r = await rpc<{ iban: string; holder: string }>(sb, "admin_withdraw_reveal_iban", { p_id: dlg.it.id, p_reason: reason });
            if (r.error || !r.data) return r.error ?? "IBAN alınamadı";
            setDlg({ kind: "ibanShow", it: dlg.it, iban: r.data.iban, holder: r.data.holder });
            return null;
          }} onClose={() => setDlg((d) => (d?.kind === "ibanShow" ? d : null))} />)}
      {dlg?.kind === "ibanShow" && (
        <Modal title={`İade IBAN'ı · ${dlg.it.code}`} onClose={() => setDlg(null)} footer={<button type="button" className="btn btn-p" onClick={() => setDlg(null)}>Kapat</button>}>
          <p><b>Üye:</b> {dlg.it.user_name ?? "-"}</p>
          <p><b>Hesap sahibi:</b> {dlg.holder} {dlg.it.name_match ? <Badge tone="green">Üyenin adıyla uyuyor</Badge> : <Badge tone="red">Üyenin adıyla UYMUYOR</Badge>}</p>
          <p><b>IBAN:</b> <code>{dlg.iban.replace(/(.{4})/g, "$1 ").trim()}</code></p>
          <p><b>Gönderilecek tutar:</b> {money(dlg.it.net)}</p>
          <button type="button" className="btn btn-o" onClick={() => void navigator.clipboard?.writeText(dlg.iban)}>IBAN'ı kopyala</button>
        </Modal>)}
      {dlg?.kind === "pay" && (
        <PayDialog it={dlg.it} sb={sb} onDone={async () => { setOk(`${dlg.it.code}: iade ödendi olarak işaretlendi, üyeye bildirim gitti.`); await reload(); }} onClose={() => setDlg(null)} />)}
      {dlg?.kind === "card" && (
        <CardDialog it={dlg.it} sb={sb} onDone={async () => { setOk(`${dlg.it.code}: karta iade yapıldı olarak işaretlendi, üyeye bildirim gitti.`); await reload(); }} onClose={() => setDlg(null)} />)}
      {dlg?.kind === "reject" && (
        <ConfirmDialog title={`İade talebini reddet · ${dlg.it.code}`} danger confirmLabel="Reddet" reasonLabel="Gerekçe (üyeye gösterilir)" minReason={5}
          text={<p>Tutar (<b>{money(dlg.it.amount)}</b>) üyenin cüzdanına geri döner. Gerekçe üyenin cüzdan sayfasında ve bildiriminde görünür.</p>}
          onConfirm={async (reason) => { const r = await rpc(sb, "admin_withdraw_reject", { p_id: dlg.it.id, p_reason: reason }); if (!r.error) { setOk(`${dlg.it.code}: talep reddedildi, tutar cüzdana döndü.`); await reload(); } return r.error; }}
          onClose={() => setDlg(null)} />)}
    </>
  );
}

function PayDialog({ it, sb, onDone, onClose }: { it: Item; sb: Sb; onDone: () => Promise<void>; onClose: () => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  async function go() {
    if (!file) return setErr("Banka dekontunu seç.");
    const ext = EXT[file.type];
    if (!ext) return setErr("Yalnızca PDF, JPEG ya da PNG yüklenebilir.");
    if (file.size > 10 * 1024 * 1024) return setErr("Dosya en çok 10 MB olabilir.");
    setBusy(true); setErr(null);
    const path = `${it.id}/iade-${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
    const up = await sb.storage.from("finance-receipts").upload(path, file, { contentType: file.type, upsert: false });
    if (up.error) { setBusy(false); return setErr("Dosya yüklenemedi. Yetkini ve dosya türünü kontrol et."); }
    const r = await rpc(sb, "admin_withdraw_pay", { p_id: it.id, p_note: note.trim() || null, p_path: path, p_name: file.name.slice(0, 150), p_size: file.size });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onDone(); onClose();
  }
  return (
    <Modal title={`İade ödendi · ${it.code}`} onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy || !file} onClick={go}>{busy ? "İşleniyor…" : "Ödendi olarak işaretle"}</button></>}>
      <p><b>{it.user_name ?? "Üye"}</b> için <b>{money(it.net)}</b> havale gönderdiysen banka dekontunu yükle ve işaretle. Bu işlem geri alınamaz; üyeye "iaden gönderildi" bildirimi gider.</p>
      {it.name_match === false && <Msg kind="err">Dikkat: IBAN sahibinin adı üyenin kayıtlı adıyla uyuşmuyor. Göndermeden önce kontrol et; uygun değilse "Reddet" kullan.</Msg>}
      <label className="fld"><span>Banka dekontu (PDF/JPEG/PNG, en çok 10 MB) — zorunlu</span>
        <input type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></label>
      <label className="fld"><span>Not (isteğe bağlı, yalnızca içeride görünür)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

function CardDialog({ it, sb, onDone, onClose }: { it: Item; sb: Sb; onDone: () => Promise<void>; onClose: () => void }) {
  const pending = it.lines.filter((l) => l.status === "pending");
  const [refs, setRefs] = useState<Record<string, string>>({});
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const complete = pending.every((l) => (refs[l.id] ?? "").trim().length >= 3);
  async function go() {
    if (!complete) return setErr("Her kart için sağlayıcı iade numarasını (en az 3 karakter) gir.");
    setBusy(true); setErr(null);
    const p_refs = pending.map((l) => ({ line_id: l.id, ref: (refs[l.id] ?? "").trim() }));
    const r = await rpc(sb, "admin_card_refund_done", { p_id: it.id, p_refs, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onDone(); onClose();
  }
  return (
    <Modal title={`Karta iade yapıldı · ${it.code}`} onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy || !complete} onClick={go}>{busy ? "İşleniyor…" : "Karta iade yapıldı olarak işaretle"}</button></>}>
      <p><b>{it.user_name ?? "Üye"}</b> için toplam <b>{money(it.net)}</b>, aşağıdaki kartlara iade edilecek. Her satırı sağlayıcı panelinde (ödeme numarasıyla) iade ettikten sonra sağlayıcının verdiği iade numarasını yaz. Bu işlem geri alınamaz; üyeye bildirim gider. Para yalnızca ödeme yapılan karta döner, başka hesaba gönderilemez.</p>
      {pending.map((l) => (
        <div key={l.id} className="card" style={{ padding: 10, marginBottom: 8 }}>
          <b>{l.card_brand ?? "Kart"} ****{l.card_last4 ?? "????"}</b>{l.card_bank ? ` · ${l.card_bank}` : ""} — <b>{money(l.amount)}</b><br />
          <small className="mute">Ödeme no: {l.payment_ref ?? l.payment_id.slice(0, 8)}{l.paid_at ? ` · ${fmtDateTime(l.paid_at)}` : ""}{l.provider === "test" ? " · TEST ödemesi" : ""}</small>
          <label className="fld"><span>Sağlayıcı iade numarası</span>
            <input value={refs[l.id] ?? ""} maxLength={80} onChange={(e) => setRefs((r) => ({ ...r, [l.id]: e.target.value }))} /></label>
        </div>))}
      <label className="fld"><span>Not (isteğe bağlı, yalnızca içeride görünür)</span><input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}
