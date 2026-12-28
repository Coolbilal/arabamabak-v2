"use client";
import { Fragment, useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import { fmtDateTime, fmtMoney, type Tone } from "@/lib/admin/format";

// Ödeme ayarları: sağlayıcı ve canlıya geçiş, komisyon, taksit ve kampanyalar, ödeme listesi, sağlayıcı bildirimleri.
// Asıl yetki ve kurallar veritabanındadır (finance.payment.* kutucukları); burası yalnızca düğmeleri yetkiye göre gösterir.

type Key = { key: string; label: string; required: boolean; defined: boolean; updated_at: string | null };
type Prov = { code: string; label: string; ready: boolean; keys: Key[] };
type FeeRule = { kind: string; label: string; payer: "customer" | "company"; rate_pct: number; fixed_fee: number };
type Overview = {
  can_edit: boolean; can_secret: boolean; can_go_live: boolean; can_review: boolean;
  settings: { provider: string; mode: string; card_enabled: boolean; installments_enabled: boolean; min_card_amount: number; pending_minutes: number;
    wallet_min_topup: number; wallet_max_topup: number; guarantee_card_enabled: boolean };
  providers: Prov[]; fee_rules: FeeRule[];
  checks: { key: string; label: string; ok: boolean }[];
  counts: { pending: number; succeeded_24h: number; failed_24h: number; problem_events: number };
  installment_rule_count: number;
};
type Inst = { id: number; label: string; bank: string | null; installments: number; extra_pct: number; payer: "customer" | "company"; min_amount: number;
  starts_on: string | null; ends_on: string | null; kinds: string[] | null; is_active: boolean };
type Pay = { id: string; created_at: string; completed_at: string | null; purpose: string; intent: string | null; provider: string | null; status: string;
  amount: number; charge_total: number; customer_fee: number | null; company_fee: number | null; commission_amount: number | null; commission_payer: string | null;
  installments: number | null; bank: string | null; card_last4: string | null; card_brand: string | null; card_bank: string | null;
  error_code: string | null; error_message: string | null; provider_ref: string | null; user_id: string | null; user_name: string | null; user_email: string | null; request_code: string | null;
  chargeback?: string | null; can_open_chargeback?: boolean };
type PayList = { total: number; counts: { all: number; pending: number; succeeded: number; failed: number }; rows: Pay[] };
type Ev = { id: number; provider: string; event_key: string | null; event_type: string | null; payment_id: string | null; signature_ok: boolean;
  received_at: string; processed_at: string | null; result: string | null; error: string | null };
type EvList = { total: number; rows: Ev[] };

const LIMIT = 50;
const PURPOSE: Record<string, string> = { topup: "Cüzdan yükleme", guarantee: "Güvence bedeli" };
const STATUS: Record<string, { label: string; tone: Tone }> = {
  pending: { label: "Bekliyor", tone: "yellow" }, succeeded: { label: "Başarılı", tone: "green" }, failed: { label: "Başarısız", tone: "red" },
  expired: { label: "Süresi doldu", tone: "gray" }, cancelled: { label: "İptal", tone: "gray" },
};
const RESULT: Record<string, { label: string; tone: Tone }> = {
  ok: { label: "İşlendi", tone: "green" }, duplicate: { label: "Tekrar (yok sayıldı)", tone: "gray" }, reviewed: { label: "İncelendi", tone: "blue" },
  amount_mismatch: { label: "Tutar uyuşmuyor", tone: "red" }, needs_review: { label: "İnceleme gerekiyor", tone: "red" },
  not_found: { label: "Ödeme bulunamadı", tone: "red" }, bad_signature: { label: "İmza geçersiz", tone: "red" },
};
const PROBLEMS = ["amount_mismatch", "needs_review", "not_found", "bad_signature"];
const PROV_NAME: Record<string, string> = { test: "Test", iyzico: "iyzico", paytr: "PayTR", sanal_pos: "Banka sanal pos" };
const KIND_LABEL: Record<string, string> = { topup: "Cüzdana para yükleme", listing_fee: "Açık artırma ilan ücreti", expertise_fee: "Ekspertiz ücreti",
  package_fee: "Kurumsal paket ücreti", premium_fee: "Premium ilan ücreti", guarantee: "Ekspertiz güvence bedeli" };
const PAYER: Record<string, string> = { customer: "Müşteri (karta eklenir)", company: "arabamabak.com üstlenir" };
const card = { border: "1px solid #DCE3F1", borderRadius: 8, padding: 14, marginBottom: 14, maxWidth: 760 } as const;
const help = { fontSize: 12, color: "#5B5F66" } as const;

export default function PaymentSettingsPage() {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("payments");
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [ov, setOv] = useState<Overview | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<Overview>(sb, "admin_payment_overview");
    if (r.error) return setErr(r.error);
    setErr(null); setOv(r.data);
  }, [sb]);
  useEffect(() => { void load(); const i = setInterval(() => void load(), 60000); return () => clearInterval(i); }, [load]);

  const c = ov?.counts;
  return (
    <>
      <PageHead title="Ödeme ayarları"
        sub="Kartla ödeme: sağlayıcı seçimi, canlıya geçiş, komisyon, taksit ve kampanyalar, ödeme listesi. Açık artırma blokesi her zaman cüzdanla yapılır." />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      {ov && ov.settings.mode === "test" && <Msg kind="info">Ödeme TEST modunda: gerçek para çekilmez. Canlıya geçmek için "Sağlayıcı ve canlıya geçiş" sekmesindeki kontrol listesini tamamla.</Msg>}
      {ov && ov.settings.mode === "live" && <Msg kind="ok">Ödeme CANLI modda ({PROV_NAME[ov.settings.provider] ?? ov.settings.provider}).</Msg>}
      {c && c.problem_events > 0 && <Msg kind="err">{c.problem_events} sağlayıcı bildirimi inceleme bekliyor (tutar uyuşmazlığı ya da bulunamayan ödeme). "Sağlayıcı bildirimleri" sekmesine bak.</Msg>}
      <Tabs value={tab} onChange={(v) => { setTab(v); setOk(null); }} items={[
        { key: "payments", label: "Ödemeler", count: c?.pending ?? null },
        { key: "provider", label: "Sağlayıcı ve canlıya geçiş" },
        { key: "fees", label: "Komisyon" },
        { key: "installments", label: "Taksit ve kampanyalar", count: ov?.installment_rule_count ?? null },
        { key: "events", label: "Sağlayıcı bildirimleri", count: c?.problem_events ?? null, warn: true },
      ]} />
      {!ov ? <Loading /> : (
        <>
          {tab === "payments" && <Payments setErr={setErr} ov={ov} />}
          {tab === "provider" && <Provider ov={ov} setErr={setErr} setOk={setOk} reload={load} />}
          {tab === "fees" && <Fees ov={ov} setErr={setErr} setOk={setOk} reload={load} />}
          {tab === "installments" && <Installments ov={ov} setErr={setErr} setOk={setOk} reload={load} />}
          {tab === "events" && <Events ov={ov} setErr={setErr} setOk={setOk} reload={load} />}
        </>
      )}
    </>
  );
}

type Common = { setErr: (s: string | null) => void; setOk: (s: string | null) => void };

// ---------------------------------------------------------------- Ödemeler
function Payments({ setErr, ov }: { setErr: (s: string | null) => void; ov: Overview }) {
  const { sb } = useAdmin();
  const [status, setStatus] = useState("");
  const [purpose, setPurpose] = useState("");
  const [q, setQ] = useState(""); const [qNow, setQNow] = useState("");
  const [from, setFrom] = useState(""); const [to, setTo] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<PayList | null>(null);
  const [open, setOpen] = useState<string | null>(null);
  const [cb, setCb] = useState<Pay | null>(null);
  const [okMsg, setOkMsg] = useState<string | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<PayList>(sb, "admin_payments", {
      p_status: status || null, p_purpose: purpose || null, p_search: qNow || null, p_from: from || null, p_to: to || null, p_limit: LIMIT, p_offset: offset });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, status, purpose, qNow, from, to, offset, setErr]);
  useEffect(() => { void load(); const i = setInterval(() => void load(), 30000); return () => clearInterval(i); }, [load]);
  useEffect(() => { const h = setTimeout(() => { setQNow(q.trim()); setOffset(0); }, 350); return () => clearTimeout(h); }, [q]);
  const cn = data?.counts;

  return (
    <>
      <p style={{ margin: "8px 0", fontSize: 14 }}>
        Son 24 saatte başarılı: <b>{ov.counts.succeeded_24h}</b> · başarısız: <b>{ov.counts.failed_24h}</b> · şu an bekleyen: <b>{ov.counts.pending}</b>
      </p>
      <Tabs value={status} onChange={(v) => { setStatus(v); setOffset(0); }} items={[
        { key: "", label: "Tümü", count: cn?.all }, { key: "pending", label: "Bekleyen", count: cn?.pending },
        { key: "succeeded", label: "Başarılı", count: cn?.succeeded }, { key: "failed", label: "Başarısız", count: cn?.failed },
      ]} />
      <div className="row" style={{ margin: "8px 0" }}>
        <input style={{ width: "100%", maxWidth: 340 }} placeholder="Üye adı, e-posta, sağlayıcı no ya da talep kodu ara" value={q} onChange={(e) => setQ(e.target.value)} />
        <select value={purpose} onChange={(e) => { setPurpose(e.target.value); setOffset(0); }} aria-label="Ödeme amacı">
          <option value="">Tüm amaçlar</option><option value="topup">Cüzdan yükleme</option><option value="guarantee">Güvence bedeli</option>
        </select>
        <label className="row" style={{ gap: 4 }}>Başlangıç <input type="date" value={from} onChange={(e) => { setFrom(e.target.value); setOffset(0); }} /></label>
        <label className="row" style={{ gap: 4 }}>Bitiş <input type="date" value={to} onChange={(e) => { setTo(e.target.value); setOffset(0); }} /></label>
      </div>
      {!data ? <Loading /> : data.rows.length === 0 ? <Empty>Kayıt yok.</Empty> : (
        <div className="ltable ltable-auto" style={{ overflowX: "auto" }}>
          <table>
            <thead><tr><th>Tarih</th><th>Kim</th><th>Amaç</th><th>Tutar</th><th>Kart</th><th>Komisyon</th><th>Durum</th></tr></thead>
            <tbody>
              {data.rows.map((p) => {
                const st = STATUS[p.status] ?? { label: p.status, tone: "gray" as Tone };
                const isOpen = open === p.id;
                return (
                  <Fragment key={p.id}>
                    <tr className="lmain" onClick={() => setOpen(isOpen ? null : p.id)}>
                      <td>{fmtDateTime(p.created_at)}</td>
                      <td>{p.user_name ? <>{p.user_name}<div style={help}>{p.user_email}</div></> : p.request_code ? <>Araç sahibi<div style={help}>{p.request_code}</div></> : "-"}</td>
                      <td>{PURPOSE[p.purpose] ?? p.purpose}</td>
                      <td><b>{fmtMoney(p.amount)}</b>{p.charge_total !== p.amount ? <div style={help}>Karttan çekilen: {fmtMoney(p.charge_total)}</div> : null}</td>
                      <td>{p.card_last4 ? <>•••• {p.card_last4}<div style={help}>{[p.card_brand, p.card_bank].filter(Boolean).join(" · ")}{p.installments && p.installments > 1 ? ` · ${p.installments} taksit` : ""}</div></> : "-"}</td>
                      <td>{p.commission_amount != null ? <>{fmtMoney(p.commission_amount)}<div style={help}>{p.commission_payer ? PAYER[p.commission_payer] : ""}</div></> : "-"}</td>
                      <td><Badge tone={st.tone}>{st.label}</Badge>{p.chargeback && <> <Badge tone={p.chargeback === "open" ? "red" : "gray"}>İtiraz: {CB_ST[p.chargeback] ?? p.chargeback}</Badge></>}</td>
                    </tr>
                    {isOpen && (
                      <tr className="ldetail"><td colSpan={7} style={{ padding: 12, whiteSpace: "normal" }}>
                        <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit,minmax(220px,1fr))", gap: 8, fontSize: 13 }}>
                          <div><b>Ödeme no</b><br /><code>{p.id}</code></div>
                          <div><b>Sağlayıcı</b><br />{PROV_NAME[p.provider ?? ""] ?? p.provider ?? "-"}{p.provider_ref ? <> · <code>{p.provider_ref}</code></> : null}</div>
                          <div><b>Tamamlanma</b><br />{fmtDateTime(p.completed_at)}</div>
                          <div><b>Müşteriden alınan ek ücret</b><br />{fmtMoney(p.customer_fee)}</div>
                          <div><b>Şirketin üstlendiği</b><br />{fmtMoney(p.company_fee)}</div>
                          {p.request_code ? <div><b>Ekspertiz talebi</b><br />{p.request_code}</div> : null}
                          {p.error_code || p.error_message ? <div style={{ color: "#B3261E" }}><b>Hata</b><br />{p.error_code} {p.error_message}</div> : null}
                        </div>
                        {p.status === "succeeded" && p.can_open_chargeback && (
                          <div style={{ marginTop: 10 }}>
                            <button type="button" className="btn btn-o" onClick={(e) => { e.stopPropagation(); setCb(p); }}>İtiraz kaydı aç</button>
                            <span style={{ ...help, marginLeft: 8 }}>Kart sahibi bankasına itiraz ettiyse: ödemenin cüzdanda duran kısmı dondurulur.</span>
                          </div>)}
                      </td></tr>
                    )}
                  </Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      {data && <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
      {okMsg && <Msg kind="ok">{okMsg}</Msg>}
      {cb && <ChargebackDialog pay={cb} onClose={() => setCb(null)} onDone={async (m) => { setOkMsg(m); await load(); }} />}
    </>
  );
}

const CB_ST: Record<string, string> = { open: "açık", refunded_card: "karta iade", lost: "kaybedildi", won: "kazanıldı" };

function ChargebackDialog({ pay, onClose, onDone }: { pay: Pay; onClose: () => void; onDone: (m: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [amount, setAmount] = useState(String(pay.amount));
  const [reason, setReason] = useState("");
  const [ref, setRef] = useState("");
  const [due, setDue] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  async function go() {
    const n = Number(amount);
    if (!(n > 0) || n > pay.amount) return setErr(`İtiraz tutarı 0 ile ${fmtMoney(pay.amount)} arasında olmalı.`);
    if (reason.trim().length < 5) return setErr("İtiraz nedenini en az 5 karakterle yaz.");
    setBusy(true); setErr(null);
    const r = await rpc<{ code: string; held: number; spent: number }>(sb, "admin_open_chargeback", {
      p_payment: pay.id, p_amount: n, p_reason: reason.trim(), p_provider_ref: ref.trim() || null, p_due: due || null });
    setBusy(false);
    if (r.error || !r.data) return setErr(r.error ?? "Kayıt açılamadı");
    await onDone(`${r.data.code}: itiraz kaydı açıldı. Dondurulan: ${fmtMoney(r.data.held)}, harcanan (gelirde kalan): ${fmtMoney(r.data.spent)}. Sonuçlandırmak için Finans > İtirazlar.`);
    onClose();
  }
  return (
    <Modal title="İtiraz kaydı aç" onClose={busy ? () => {} : onClose} footer={
      <><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy} onClick={go}>{busy ? "İşleniyor…" : "İtiraz kaydını aç"}</button></>}>
      <p>Ödeme: <b>{fmtMoney(pay.amount)}</b>{pay.card_last4 ? ` · •••• ${pay.card_last4}` : ""} · {pay.user_name ?? "Araç sahibi"}. Üyenin cüzdanında bu ödemeden duran tutar <b>donduruluyor</b>, üye para iadesi isteyemez. Daha önce karta iade edilen kısım itirazdan düşülür. Harcanan kısım ücret olarak gelirde kalır.</p>
      <label className="fld"><span>İtiraz tutarı (TL)</span><input type="number" min={0.01} step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} /></label>
      <label className="fld"><span>Neden (5-300 karakter)</span><input value={reason} maxLength={300} onChange={(e) => setReason(e.target.value)} /></label>
      <label className="fld"><span>Sağlayıcı / banka dosya numarası (isteğe bağlı)</span><input value={ref} maxLength={80} onChange={(e) => setRef(e.target.value)} /></label>
      <label className="fld"><span>Son cevap tarihi (isteğe bağlı)</span><input type="date" value={due} onChange={(e) => setDue(e.target.value)} /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

// ---------------------------------------------------------------- Sağlayıcı ve canlıya geçiş
function Provider({ ov, setErr, setOk, reload }: Common & { ov: Overview; reload: () => Promise<void> }) {
  const { sb } = useAdmin();
  const s = ov.settings;
  const [d, setD] = useState<Partial<{ provider: string; mode: string; card_enabled: boolean; installments_enabled: boolean; min_card_amount: string; pending_minutes: string }>>({});
  const [secret, setSecret] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState<string | null>(null);
  const [clear, setClear] = useState<string | null>(null);

  const cur = { provider: d.provider ?? s.provider, mode: d.mode ?? s.mode, card_enabled: d.card_enabled ?? s.card_enabled,
    installments_enabled: d.installments_enabled ?? s.installments_enabled,
    min_card_amount: d.min_card_amount ?? String(s.min_card_amount), pending_minutes: d.pending_minutes ?? String(s.pending_minutes) };
  const dirty = Object.keys(d).length > 0;
  const real = cur.provider !== "test";

  async function save() {
    const p: Record<string, unknown> = {};
    if (d.provider !== undefined) p.provider = d.provider;
    if (d.mode !== undefined) p.mode = d.mode;
    if (d.card_enabled !== undefined) p.card_enabled = d.card_enabled;
    if (d.installments_enabled !== undefined) p.installments_enabled = d.installments_enabled;
    if (d.min_card_amount !== undefined) p.min_card_amount = Number(d.min_card_amount);
    if (d.pending_minutes !== undefined) p.pending_minutes = Number(d.pending_minutes);
    setBusy("save"); setErr(null); setOk(null);
    const r = await rpc(sb, "admin_set_payment_settings", { p });
    setBusy(null);
    if (r.error) return setErr(r.error);
    setD({}); setOk("Kaydedildi."); await reload();
  }
  async function saveSecret(key: string) {
    const v = (secret[key] ?? "").trim(); if (!v) return;
    setBusy("k:" + key); setErr(null); setOk(null);
    const r = await rpc(sb, "admin_set_payment_secret", { p_key: key, p_value: v });
    setBusy(null);
    if (r.error) return setErr(r.error);
    setSecret((x) => ({ ...x, [key]: "" })); setOk("Anahtar şifreli olarak kaydedildi. Değeri bir daha gösterilmez."); await reload();
  }

  return (
    <>
      <div style={card}>
        <h3 style={{ marginTop: 0 }}>Canlıya geçiş kontrol listesi</h3>
        <ul style={{ listStyle: "none", padding: 0, margin: 0 }}>
          {ov.checks.map((c) => <li key={c.key} style={{ margin: "4px 0" }}><span style={{ color: c.ok ? "#0F5A2B" : "#8C1A12", fontWeight: 700 }}>{c.ok ? "✓" : "○"}</span> {c.label}</li>)}
        </ul>
        <p style={help}>Canlı mod yalnızca gerçek bir sağlayıcı seçili ve zorunlu anahtarlar tamsa açılır; bu kural sunucuda da denetlenir.</p>
      </div>

      <div style={card}>
        <h3 style={{ marginTop: 0 }}>Sağlayıcı ve mod</h3>
        <div className="stack">
          <label className="fld"><span>Sağlayıcı</span>
            <select value={cur.provider} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, provider: e.target.value })}>
              {ov.providers.map((p) => <option key={p.code} value={p.code}>{p.label}</option>)}
            </select></label>
          {real && <Msg kind="info">Gerçek sağlayıcının (iyzico, PayTR, sanal pos) bağlantı kodu henüz yazılmadı. Anahtarları şimdiden girebilirsin; kart ödemesi o kod yazılıp denenene kadar canlıya alınmamalıdır.</Msg>}
          <label className="fld"><span>Mod</span>
            <select value={cur.mode} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, mode: e.target.value })}>
              <option value="test">Test (gerçek para yok)</option>
              <option value="live" disabled={!ov.can_go_live && s.mode !== "live"}>Canlı (gerçek para)</option>
            </select>
            <span style={help}>{ov.can_go_live ? "Canlıya geçmek ayrı yetkidir (finance.payment.go_live)." : "Canlıya geçme yetkin yok."}</span></label>
          <label><input type="checkbox" checked={cur.card_enabled} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, card_enabled: e.target.checked })} /> <b>Kartla ödeme açık</b>
            <div style={help}>Kapalıyken yalnızca cüzdan kullanılır; kartla bakiye yükleme ve güvence bedelinin karttan ödenmesi durur.</div></label>
          <label><input type="checkbox" checked={cur.installments_enabled} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, installments_enabled: e.target.checked })} /> <b>Taksit seçenekleri gösterilsin</b>
            <div style={help}>Kurallar "Taksit ve kampanyalar" sekmesindedir. Kural yoksa taksit seçeneği çıkmaz.</div></label>
          <label className="fld"><span>Tek kart ödemesinde en az tutar (TL)</span>
            <input type="number" min={0} step="0.01" style={{ maxWidth: 200 }} value={cur.min_card_amount} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, min_card_amount: e.target.value })} /></label>
          <label className="fld"><span>Tamamlanmayan ödeme kaç dakika sonra süresi doldu sayılsın</span>
            <input type="number" min={5} step="1" style={{ maxWidth: 200 }} value={cur.pending_minutes} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, pending_minutes: e.target.value })} /></label>
          <p style={help}>Cüzdan para yükleme sınırları ({fmtMoney(s.wallet_min_topup)} – {fmtMoney(s.wallet_max_topup)}) ve güvence kartı anahtarı ({s.guarantee_card_enabled ? "açık" : "kapalı"}) diğer ekranlardadır: Ayarlar ve Ekspertiz ayarları.</p>
        </div>
        {ov.can_edit && <div style={{ marginTop: 12 }}><button type="button" className="btn btn-p" disabled={!dirty || busy !== null} onClick={save}>{busy === "save" ? "Kaydediliyor…" : "Kaydet"}</button></div>}
      </div>

      {ov.providers.filter((p) => p.code !== "test").map((p) => (
        <div key={p.code} style={card}>
          <h3 style={{ marginTop: 0 }}>{p.label} anahtarları {p.ready ? <Badge tone="green">Zorunlular tam</Badge> : <Badge tone="yellow">Eksik</Badge>}</h3>
          {!ov.can_secret && <p style={help}>Anahtar girmek için ayrı yetki gerekir (finance.payment.secret). Burada yalnızca "tanımlı mı" görünür.</p>}
          {p.keys.map((k) => (
            <div key={k.key} style={{ margin: "10px 0" }}>
              <b>{k.label}</b>{k.required ? <span style={help}> (zorunlu)</span> : null}{" "}
              {k.defined ? <Badge tone="green">{`Tanımlı${k.updated_at ? " · " + fmtDateTime(k.updated_at) : ""}`}</Badge> : <Badge tone="yellow">Tanımlı değil</Badge>}
              {ov.can_secret && (
                <div style={{ display: "flex", gap: 8, marginTop: 4, flexWrap: "wrap" }}>
                  <input type="password" autoComplete="new-password" style={{ width: 320 }} placeholder={k.defined ? "Değiştirmek için yeni değeri yaz" : "Değeri yapıştır"}
                    value={secret[k.key] ?? ""} onChange={(e) => setSecret({ ...secret, [k.key]: e.target.value })} />
                  <button type="button" className="btn btn-p btn-s" disabled={busy !== null || !(secret[k.key] ?? "").trim()} onClick={() => saveSecret(k.key)}>{busy === "k:" + k.key ? "Kaydediliyor…" : "Şifreli kaydet"}</button>
                  {k.defined && <button type="button" className="btn btn-o btn-s" disabled={busy !== null} onClick={() => setClear(k.key)}>Sil</button>}
                </div>
              )}
            </div>
          ))}
          <p style={help}>Anahtarlar sunucuda şifreli saklanır, tarayıcıya ve kayıtlara hiç yazılmaz, bir daha gösterilmez. Sohbete ya da e-postaya yazma; yalnızca bu kutulara gir.</p>
        </div>
      ))}
      {clear && (
        <ConfirmDialog title="Anahtar silinsin mi?" confirmLabel="Sil" danger
          text={<p>Bu anahtar silinirse bu sağlayıcıyla ödeme alınamaz. Canlı moddayken aktif sağlayıcının zorunlu anahtarı silinemez.</p>}
          onClose={() => setClear(null)}
          onConfirm={async () => {
            const r = await rpc(sb, "admin_clear_payment_secret", { p_key: clear });
            if (r.error) return r.error;
            setOk("Anahtar silindi."); await reload(); return null;
          }} />
      )}
    </>
  );
}

// ---------------------------------------------------------------- Komisyon
function Fees({ ov, setErr, setOk, reload }: Common & { ov: Overview; reload: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [d, setD] = useState<Record<string, Partial<{ payer: string; rate_pct: string; fixed_fee: string }>>>({});
  const [busy, setBusy] = useState<string | null>(null);

  async function save(r: FeeRule) {
    const x = d[r.kind]; if (!x) return;
    setBusy(r.kind); setErr(null); setOk(null);
    const res = await rpc(sb, "admin_save_fee_rule", {
      p_kind: r.kind, p_payer: x.payer ?? r.payer, p_rate_pct: Number(x.rate_pct ?? r.rate_pct), p_fixed_fee: Number(x.fixed_fee ?? r.fixed_fee) });
    setBusy(null);
    if (res.error) return setErr(`${r.label}: ${res.error}`);
    setD((v) => { const n = { ...v }; delete n[r.kind]; return n; });
    setOk(`${r.label} kaydedildi.`); await reload();
  }
  return (
    <>
      <p style={{ margin: "8px 0" }}>Kartla ödemede sağlayıcının aldığı komisyonu her ücret türü için kimin üstleneceğini seç. <b>Müşteri</b> seçilirse komisyon kartın çekeceği tutara eklenir (cüzdana ya da hizmete tam tutar gider). <b>arabamabak.com</b> seçilirse müşteri yalnızca kendi tutarını öder, komisyon şirket giderine yazılır. Başlangıçta hepsi "şirket üstlenir, oran 0".</p>
      <div className="ltable ltable-auto" style={{ overflowX: "auto" }}>
        <table>
          <thead><tr><th>Ücret türü</th><th>Komisyonu kim üstlenir</th><th>Oran (%)</th><th>Sabit ücret (TL)</th><th></th></tr></thead>
          <tbody>
            {ov.fee_rules.map((r) => {
              const x = d[r.kind] ?? {};
              return (
                <tr key={r.kind}>
                  <td><b>{r.label}</b><div style={help}>{KIND_LABEL[r.kind] ?? r.kind}</div></td>
                  <td><select value={x.payer ?? r.payer} disabled={!ov.can_edit} onChange={(e) => setD({ ...d, [r.kind]: { ...x, payer: e.target.value } })}>
                    <option value="company">{PAYER.company}</option><option value="customer">{PAYER.customer}</option></select></td>
                  <td><input type="number" min={0} max={20} step="0.01" style={{ width: 90 }} value={x.rate_pct ?? String(r.rate_pct)} disabled={!ov.can_edit}
                    onChange={(e) => setD({ ...d, [r.kind]: { ...x, rate_pct: e.target.value } })} /></td>
                  <td><input type="number" min={0} max={100} step="0.01" style={{ width: 90 }} value={x.fixed_fee ?? String(r.fixed_fee)} disabled={!ov.can_edit}
                    onChange={(e) => setD({ ...d, [r.kind]: { ...x, fixed_fee: e.target.value } })} /></td>
                  <td>{ov.can_edit && <button type="button" className="btn btn-p btn-s" disabled={!d[r.kind] || busy !== null} onClick={() => save(r)}>{busy === r.kind ? "…" : "Kaydet"}</button>}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      <p style={help}>Oran en çok %20, sabit ücret en çok 100 TL. Açık artırma blokesi yalnızca cüzdanla yapıldığı için komisyon doğrudan blokeye değil, cüzdana yükleme sırasında uygulanır.</p>
    </>
  );
}

// ---------------------------------------------------------------- Taksit ve kampanyalar
type InstForm = { id: number | null; label: string; bank: string; installments: string; extra_pct: string; payer: "customer" | "company"; min_amount: string;
  starts_on: string; ends_on: string; kinds: string[]; is_active: boolean };
const emptyInst: InstForm = { id: null, label: "", bank: "", installments: "3", extra_pct: "0", payer: "customer", min_amount: "0", starts_on: "", ends_on: "", kinds: [], is_active: true };

function Installments({ ov, setErr, setOk, reload }: Common & { ov: Overview; reload: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Inst[] | null>(null);
  const [form, setForm] = useState<InstForm | null>(null);
  const [del, setDel] = useState<Inst | null>(null);
  const [fErr, setFErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const r = await rpc<Inst[]>(sb, "admin_installment_rules");
    if (r.error) return setErr(r.error);
    setErr(null); setRows(r.data ?? []);
  }, [sb, setErr]);
  useEffect(() => { void load(); }, [load]);

  function edit(x: Inst) {
    setFErr(null);
    setForm({ id: x.id, label: x.label, bank: x.bank ?? "", installments: String(x.installments), extra_pct: String(x.extra_pct), payer: x.payer, min_amount: String(x.min_amount),
      starts_on: x.starts_on ?? "", ends_on: x.ends_on ?? "", kinds: x.kinds ?? [], is_active: x.is_active });
  }
  async function save() {
    if (!form) return;
    if (form.label.trim().length < 2) return setFErr("Ad en az 2 karakter olmalı.");
    const n = Number(form.installments);
    if (!Number.isInteger(n) || n < 2 || n > 12) return setFErr("Taksit sayısı 2 ile 12 arasında olmalı.");
    if (form.bank.trim().length < 2) return setFErr("Banka adı zorunlu: sitede taksit yalnızca bankanın kendi kart kampanyası olarak tanımlanır.");
    setBusy(true); setFErr(null);
    const r = await rpc(sb, "admin_save_installment_rule", {
      p_id: form.id, p_label: form.label.trim(), p_bank: form.bank.trim() || null, p_installments: n, p_extra_pct: 0, p_payer: "company",
      p_min_amount: Number(form.min_amount || 0), p_starts_on: form.starts_on || null, p_ends_on: form.ends_on || null,
      p_kinds: form.kinds.length ? form.kinds : null, p_active: form.is_active });
    setBusy(false);
    if (r.error) return setFErr(r.error);
    setForm(null); setOk("Kural kaydedildi."); await load(); await reload();
  }
  const kindList = ov.fee_rules.map((f) => ({ key: f.kind, label: f.label }));

  return (
    <>
      {!ov.settings.installments_enabled && <Msg kind="info">Taksit seçenekleri şu an KAPALI: kurallar kayıtlı kalır ama müşteriye gösterilmez. Açmak için "Sağlayıcı ve canlıya geçiş" sekmesindeki taksit kutusunu işaretle.</Msg>}
      <p style={{ margin: "8px 0" }}>Yalnızca <b>bankanın kendi kart kampanyası</b> kadar taksit tanımlanır: banka adı zorunludur ve sitede <b>vade farkı ya da ek ücret alınmaz</b> (taksit farkını banka kendi kart koşullarına göre yönetir). İade de bankanın kendi kural ve süreleriyle karta döner. Tarih aralığı ve ücret türü boş bırakılırsa süresiz ve her tür için geçerlidir.</p>
      {ov.can_edit && <div style={{ margin: "8px 0" }}><button type="button" className="btn btn-p" onClick={() => { setFErr(null); setForm({ ...emptyInst }); }}>＋ Yeni taksit / kampanya kuralı</button></div>}
      {!rows ? <Loading /> : rows.length === 0 ? <Empty>Henüz kural yok.</Empty> : (
        <div className="ltable ltable-auto" style={{ overflowX: "auto" }}>
          <table>
            <thead><tr><th>Ad</th><th>Banka</th><th>Taksit</th><th>En az tutar</th><th>Tarih</th><th>Ücret türleri</th><th>Durum</th><th></th></tr></thead>
            <tbody>
              {rows.map((x) => (
                <tr key={x.id}>
                  <td><b>{x.label}</b></td>
                  <td>{x.bank ?? "-"}</td>
                  <td>{x.installments}</td>
                  <td>{x.min_amount > 0 ? fmtMoney(x.min_amount) : "-"}</td>
                  <td>{x.starts_on || x.ends_on ? `${x.starts_on ?? "…"} → ${x.ends_on ?? "…"}` : "Süresiz"}</td>
                  <td>{x.kinds && x.kinds.length ? x.kinds.map((k) => KIND_LABEL[k] ?? k).join(", ") : "Hepsi"}</td>
                  <td>{x.is_active ? <Badge tone="green">Açık</Badge> : <Badge tone="gray">Kapalı</Badge>}</td>
                  <td style={{ whiteSpace: "nowrap" }}>
                    {ov.can_edit && <><button type="button" className="btn btn-o btn-s" onClick={() => edit(x)}>Düzenle</button>{" "}
                      <button type="button" className="btn btn-o btn-s" onClick={() => setDel(x)}>Sil</button></>}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {form && (
        <Modal title={form.id ? "Kuralı düzenle" : "Yeni taksit / kampanya kuralı"} onClose={() => !busy && setForm(null)}
          footer={<><button type="button" className="btn btn-o" disabled={busy} onClick={() => setForm(null)}>Vazgeç</button>
            <button type="button" className="btn btn-p" disabled={busy} onClick={save}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
          <div className="stack">
            <label className="fld"><span>Ad (müşteri görebilir)</span><input value={form.label} maxLength={80} placeholder="Örn. 3 taksit, Bankaya özel 6 taksit" onChange={(e) => setForm({ ...form, label: e.target.value })} /></label>
            <label className="fld"><span>Banka (zorunlu)</span><input value={form.bank} maxLength={60} placeholder="Örn. Garanti BBVA" onChange={(e) => setForm({ ...form, bank: e.target.value })} /></label>
            <div className="row">
              <label className="fld"><span>Taksit sayısı (2-12)</span><input type="number" min={2} max={12} style={{ width: 110 }} value={form.installments} onChange={(e) => setForm({ ...form, installments: e.target.value })} /></label>
              <label className="fld"><span>En az tutar (TL)</span><input type="number" min={0} step="0.01" style={{ width: 130 }} value={form.min_amount} onChange={(e) => setForm({ ...form, min_amount: e.target.value })} /></label>
            </div>
            <div className="row">
              <label className="fld"><span>Başlangıç tarihi</span><input type="date" value={form.starts_on} onChange={(e) => setForm({ ...form, starts_on: e.target.value })} /></label>
              <label className="fld"><span>Bitiş tarihi</span><input type="date" value={form.ends_on} onChange={(e) => setForm({ ...form, ends_on: e.target.value })} /></label>
            </div>
            <fieldset style={{ border: "1px solid #DCE3F1", borderRadius: 8, padding: 10 }}>
              <legend style={{ fontSize: 13, fontWeight: 700 }}>Hangi ücret türlerinde geçerli (hiçbiri = hepsi)</legend>
              {kindList.map((k) => (
                <label key={k.key} style={{ display: "block" }}>
                  <input type="checkbox" checked={form.kinds.includes(k.key)}
                    onChange={(e) => setForm({ ...form, kinds: e.target.checked ? [...form.kinds, k.key] : form.kinds.filter((z) => z !== k.key) })} /> {k.label}
                </label>
              ))}
            </fieldset>
            <label><input type="checkbox" checked={form.is_active} onChange={(e) => setForm({ ...form, is_active: e.target.checked })} /> <b>Kural açık</b></label>
            {fErr && <Msg kind="err">{fErr}</Msg>}
          </div>
        </Modal>
      )}
      {del && (
        <ConfirmDialog title="Kural silinsin mi?" confirmLabel="Sil" danger
          text={<p><b>{del.label}</b> kuralı silinecek. Yapılmış ödemeler etkilenmez. Geçici kapatmak için kuralı düzenleyip "Kural açık" işaretini kaldırabilirsin.</p>}
          onClose={() => setDel(null)}
          onConfirm={async () => {
            const r = await rpc(sb, "admin_delete_installment_rule", { p_id: del.id });
            if (r.error) return r.error;
            setOk("Kural silindi."); await load(); await reload(); return null;
          }} />
      )}
    </>
  );
}

// ---------------------------------------------------------------- Sağlayıcı bildirimleri
function Events({ ov, setErr, setOk, reload }: Common & { ov: Overview; reload: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [only, setOnly] = useState(true);
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<EvList | null>(null);
  const [rev, setRev] = useState<Ev | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<EvList>(sb, "admin_payment_events", { p_only_problems: only, p_limit: LIMIT, p_offset: offset });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, only, offset, setErr]);
  useEffect(() => { void load(); const i = setInterval(() => void load(), 30000); return () => clearInterval(i); }, [load]);

  return (
    <>
      <p style={{ margin: "8px 0" }}>Sağlayıcının sunucumuza gönderdiği ödeme sonuç bildirimleri. Tutar uyuşmazlığı, bulunamayan ödeme ya da geçersiz imza varsa kayıt burada kırmızı görünür; sebebini inceleyip "İncelendi" işaretle (işaretlenince yöneticilere giden uyarı kapanır).</p>
      <label style={{ display: "block", margin: "8px 0" }}><input type="checkbox" checked={only} onChange={(e) => { setOnly(e.target.checked); setOffset(0); }} /> Yalnızca sorunlu bildirimler</label>
      {ov.counts.problem_events === 0 && only && <Msg kind="ok">İnceleme bekleyen bildirim yok.</Msg>}
      {!data ? <Loading /> : data.rows.length === 0 ? <Empty>Kayıt yok.</Empty> : (
        <div className="ltable ltable-auto" style={{ overflowX: "auto" }}>
          <table>
            <thead><tr><th>Alındığı zaman</th><th>Sağlayıcı</th><th>Olay</th><th>Ödeme</th><th>Sonuç</th><th></th></tr></thead>
            <tbody>
              {data.rows.map((e) => {
                const r = RESULT[e.result ?? ""] ?? { label: e.result ?? "Bekliyor", tone: "gray" as Tone };
                const problem = PROBLEMS.includes(e.result ?? "") || !e.signature_ok;
                return (
                  <tr key={e.id}>
                    <td>{fmtDateTime(e.received_at)}{e.processed_at ? <div style={help}>İşlendi: {fmtDateTime(e.processed_at)}</div> : null}</td>
                    <td>{PROV_NAME[e.provider] ?? e.provider}</td>
                    <td>{e.event_type ?? "-"}{e.event_key ? <div style={help}><code>{e.event_key}</code></div> : null}</td>
                    <td>{e.payment_id ? <code style={{ fontSize: 11 }}>{e.payment_id.slice(0, 8)}…</code> : "-"}</td>
                    <td><Badge tone={r.tone}>{r.label}</Badge>{!e.signature_ok ? <> <Badge tone="red">İmza geçersiz</Badge></> : null}{e.error ? <div style={{ ...help, color: "#B3261E" }}>{e.error}</div> : null}</td>
                    <td>{ov.can_review && problem && e.result !== "reviewed" && PROBLEMS.includes(e.result ?? "") && <button type="button" className="btn btn-o btn-s" onClick={() => setRev(e)}>İncelendi</button>}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      {data && <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
      {rev && (
        <ConfirmDialog title="Bildirim incelendi olarak işaretlensin mi?" confirmLabel="İncelendi" reasonLabel="Ne yapıldı? (isteğe bağlı not)" minReason={0}
          text={<p>Bildirimi sağlayıcı panelinden ve ödeme kaydından kontrol ettiysen işaretle. Para ya da hesap düzeltmesi gerekiyorsa önce onu yap.</p>}
          onClose={() => setRev(null)}
          onConfirm={async (note) => {
            const r = await rpc(sb, "admin_payment_resolve_event", { p_id: rev.id, p_note: note || null });
            if (r.error) return r.error;
            setOk("Bildirim incelendi olarak işaretlendi."); await load(); await reload(); return null;
          }} />
      )}
    </>
  );
}
