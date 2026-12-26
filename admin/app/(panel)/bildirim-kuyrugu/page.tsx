"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import { fmtDateTime, type Tone } from "@/lib/admin/format";

type Status = { enabled: boolean; provider_email: string; provider_sms: string; pending_email: number; pending_sms: number; failed: number; oldest_pending: string | null };
type Item = { id: number; channel: "email" | "sms"; kind: string; subject: string; status: string; attempts: number; last_error: string | null;
  created_at: string; sent_at: string | null; user_name: string | null; to: string; can_edit: boolean };
type Data = { counts: Record<string, number>; total: number; items: Item[] };
type S = { key: string; value: unknown; value_type: string; description: string | null; editable: boolean };
type Staff = { profile_id: string; username: string; title: string | null; full_name: string | null; status: string; notify_email: string | null; notify_phone: string | null; notify_alerts: boolean };

const ST: Record<string, { label: string; tone: Tone }> = {
  pending: { label: "Bekliyor", tone: "yellow" }, sending: { label: "Gönderiliyor", tone: "blue" }, sent: { label: "Gönderildi", tone: "green" },
  failed: { label: "Hata", tone: "red" }, expired: { label: "Süresi doldu", tone: "gray" }, cancelled: { label: "İptal", tone: "gray" },
};
const KINDS: { key: string; label: string; note?: string }[] = [
  { key: "withdraw", label: "Para iadesi (talep alındı, ödendi, reddedildi)", note: "Zorunlu bildirim: üye tercihi ne olursa olsun gider" },
  { key: "vote_offer", label: "Açık artırmaya çıkar teklifi" },
  { key: "conversion_rejected", label: "Açık artırmaya dönüşüm reddi" },
  { key: "expertise_status", label: "Ekspertiz durumu değişti" },
  { key: "expertise_message", label: "Ekspertiz mesajı" },
  { key: "expertise_result", label: "Ekspertiz sonucu" },
  { key: "expertise_appointment", label: "Ekspertiz randevusu" },
  { key: "price_drop", label: "Favori ilanın fiyatı düştü" },
  { key: "went_auction", label: "Favori ilan açık artırmaya çıktı" },
  { key: "auction_soon", label: "Favori açık artırma yakında başlıyor" },
  { key: "account", label: "Hesap askıya alma / kaldırma", note: "Üyeye gider" },
  { key: "admin_alert", label: "Yönetici uyarıları (hatalı iş, yeni iade talebi)", note: "Personelin bildirim adresine gider" },
];
const MODES: [string, string][] = [["none", "Gönderme"], ["email", "Yalnızca e-posta"], ["sms", "Yalnızca SMS"], ["both", "E-posta ve SMS"]];
const kindLabel = (k: string) => KINDS.find((x) => x.key === k)?.label ?? k;
const LIMIT = 50;

export default function OutboxPage() {
  const { sb, me } = useAdmin();
  const [tab, setTab] = useState("queue");
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [status, setStatus] = useState<Status | null>(null);

  const loadStatus = useCallback(async () => {
    const r = await rpc<Status>(sb, "admin_outbox_status");
    if (r.error) return setErr(r.error);
    setErr(null); setStatus(r.data);
  }, [sb]);
  useEffect(() => { void loadStatus(); }, [loadStatus]);

  const noProvider = status && (status.provider_email === "none" && status.provider_sms === "none");
  return (
    <>
      <PageHead title="Bildirim kuyruğu"
        sub="Zildeki bildirimlerin e-posta ve SMS olarak da gönderilmesi için hazırlık. Mesajlar önce burada bekler; sağlayıcı bağlanınca sunucu işi gönderir." />
      {err && <Msg kind="err">{err}</Msg>}
      {ok && <Msg kind="ok">{ok}</Msg>}
      {status && !status.enabled && <Msg kind="info">Kuyruk KAPALI: bildirimler şimdilik yalnızca zile düşer. Açmak için "Genel ayarlar" sekmesinden "Kuyruğu aç" seçeneğini işaretle.</Msg>}
      {status && status.enabled && noProvider && <Msg kind="info">Sağlayıcı bağlı değil: mesajlar kuyrukta bekler, GÖNDERİLMEZ. Bekleyen mesajlar {" "}en çok ayardaki süre kadar (varsayılan 48 saat) saklanır, sonra süresi doldu sayılır.</Msg>}
      {status && status.failed > 0 && <Msg kind="err">{status.failed} mesaj gönderilemedi. "Hata" sekmesinden yeniden deneyebilirsin.</Msg>}
      <Tabs value={tab} onChange={(v) => { setTab(v); setOk(null); }} items={[
        { key: "queue", label: "Kuyruk" }, { key: "kinds", label: "Olaylar ve kanallar" }, { key: "general", label: "Genel ayarlar" },
        ...(me?.is_super ? [{ key: "staff", label: "Personel adresleri" }] : []),
      ]} />
      {tab === "queue" && <Queue onChanged={loadStatus} setErr={setErr} setOk={setOk} status={status} />}
      {tab === "kinds" && <Kinds setErr={setErr} setOk={setOk} onSaved={loadStatus} />}
      {tab === "general" && <General setErr={setErr} setOk={setOk} onSaved={loadStatus} />}
      {tab === "staff" && me?.is_super && <StaffAddr setErr={setErr} setOk={setOk} />}
    </>
  );
}

type Common = { setErr: (s: string | null) => void; setOk: (s: string | null) => void };

function Queue({ onChanged, setErr, setOk, status }: Common & { onChanged: () => void; status: Status | null }) {
  const { sb } = useAdmin();
  const [t, setT] = useState("pending");
  const [q, setQ] = useState(""); const [qNow, setQNow] = useState("");
  const [offset, setOffset] = useState(0);
  const [data, setData] = useState<Data | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<Data>(sb, "admin_outbox", { p_tab: t, p_q: qNow || null, p_limit: LIMIT, p_offset: offset });
    if (r.error) return setErr(r.error);
    setErr(null); setData(r.data);
  }, [sb, t, qNow, offset, setErr]);
  useEffect(() => { void load(); const i = setInterval(() => void load(), 30000); return () => clearInterval(i); }, [load]);
  useEffect(() => { const h = setTimeout(() => { setQNow(q.trim()); setOffset(0); }, 350); return () => clearTimeout(h); }, [q]);
  const c = data?.counts ?? {};

  async function act(fn: "admin_outbox_retry" | "admin_outbox_cancel", id: number, okText: string) {
    const r = await rpc(sb, fn, { p_id: id });
    if (r.error) return setErr(r.error);
    setOk(okText); await load(); onChanged();
  }
  return (
    <>
      {status && (
        <p style={{ margin: "8px 0", fontSize: 14 }}>
          Bekleyen e-posta: <b>{status.pending_email}</b> · Bekleyen SMS: <b>{status.pending_sms}</b>
          {status.oldest_pending ? <> · En eski bekleyen: {fmtDateTime(status.oldest_pending)}</> : null}
          {" "}· Sağlayıcı: e-posta <b>{status.provider_email === "none" ? "bağlı değil" : status.provider_email}</b>, SMS <b>{status.provider_sms === "none" ? "bağlı değil" : status.provider_sms}</b>
        </p>
      )}
      <Tabs value={t} onChange={(v) => { setT(v); setOffset(0); }} items={[
        { key: "pending", label: "Bekleyen", count: c.pending }, { key: "sent", label: "Gönderilen", count: c.sent },
        { key: "failed", label: "Hatalı", count: c.failed, warn: (c.failed ?? 0) > 0 }, { key: "other", label: "Süresi dolan / iptal", count: c.other }, { key: "all", label: "Tümü", count: c.all },
      ]} />
      <div style={{ margin: "8px 0" }}>
        <input style={{ width: "100%", maxWidth: 420 }} placeholder="Konu, olay, kişi adı ya da adres ara" value={q} onChange={(e) => setQ(e.target.value)} />
      </div>
      {!data ? <Loading /> : data.items.length === 0 ? <Empty>Kayıt yok.</Empty> : (
        <div style={{ overflowX: "auto" }}>
          <table className="ltable">
            <thead><tr><th>Tarih</th><th>Kanal</th><th>Olay</th><th>Kime</th><th>Konu</th><th>Durum</th><th></th></tr></thead>
            <tbody>
              {data.items.map((it) => (
                <tr key={it.id}>
                  <td>{fmtDateTime(it.created_at)}</td>
                  <td>{it.channel === "email" ? "E-posta" : "SMS"}</td>
                  <td>{kindLabel(it.kind)}</td>
                  <td>{it.user_name ? `${it.user_name} · ` : ""}{it.to}</td>
                  <td>{it.subject}{it.last_error ? <div style={{ color: "#B3261E", fontSize: 12 }}>{it.last_error}</div> : null}</td>
                  <td><Badge tone={ST[it.status]?.tone ?? "gray"}>{ST[it.status]?.label ?? it.status}</Badge>{it.attempts > 0 ? <span style={{ fontSize: 12 }}> ({it.attempts}. deneme)</span> : null}{it.sent_at ? <div style={{ fontSize: 12 }}>{fmtDateTime(it.sent_at)}</div> : null}</td>
                  <td style={{ whiteSpace: "nowrap" }}>
                    {it.can_edit && (it.status === "failed" || it.status === "expired") && <button type="button" className="btn btn-o btn-s" onClick={() => act("admin_outbox_retry", it.id, "Mesaj yeniden sıraya alındı.")}>Yeniden dene</button>}
                    {it.can_edit && it.status === "pending" && <button type="button" className="btn btn-o btn-s" onClick={() => act("admin_outbox_cancel", it.id, "Mesaj iptal edildi.")}>İptal et</button>}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {data && <Pager total={data.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
    </>
  );
}

function useOutboxSettings(setErr: (s: string | null) => void) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Record<string, S> | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<S[]>(sb, "admin_list_settings");
    if (r.error) return setErr(r.error);
    const m: Record<string, S> = {};
    (r.data ?? []).forEach((s) => { if (s.key.startsWith("outbox.")) m[s.key] = s; });
    setRows(m);
  }, [sb, setErr]);
  useEffect(() => { void load(); }, [load]);
  return { sb, rows, load };
}

function Kinds({ setErr, setOk, onSaved }: Common & { onSaved: () => void }) {
  const { sb, rows, load } = useOutboxSettings(setErr);
  const [draft, setDraft] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  if (!rows) return <Loading />;
  const cur = (k: string) => draft[k] ?? String(rows["outbox.kind." + k]?.value ?? "none");
  const dirty = KINDS.filter((k) => cur(k.key) !== String(rows["outbox.kind." + k.key]?.value ?? "none"));
  const editable = KINDS.some((k) => rows["outbox.kind." + k.key]?.editable);
  async function save() {
    setBusy(true); setErr(null); setOk(null);
    for (const k of dirty) {
      const r = await rpc(sb, "admin_set_setting", { p_key: "outbox.kind." + k.key, p_value: cur(k.key) });
      if (r.error) { setErr(`${k.label}: ${r.error}`); setBusy(false); await load(); return; }
    }
    setDraft({}); setOk("Kaydedildi."); setBusy(false); await load(); onSaved();
  }
  return (
    <>
      <p style={{ margin: "8px 0" }}>Her olay için gönderim kanalını seç. Zil bildirimi her zaman çalışır. SMS yalnızca üyenin DOĞRULANMIŞ telefonuna gider; üye "Bildirim tercihlerim"den e-posta ve SMS'i kapatabilir (zorunlu bildirimler hariç).</p>
      <table className="ltable">
        <thead><tr><th>Olay</th><th>Kanal</th></tr></thead>
        <tbody>
          {KINDS.map((k) => (
            <tr key={k.key}>
              <td>{k.label}{k.note ? <div style={{ fontSize: 12, color: "#5B5F66" }}>{k.note}</div> : null}</td>
              <td>
                <select value={cur(k.key)} disabled={!rows["outbox.kind." + k.key]?.editable} onChange={(e) => setDraft({ ...draft, [k.key]: e.target.value })}>
                  {MODES.map(([v, l]) => <option key={v} value={v}>{l}</option>)}
                </select>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {editable && <div style={{ marginTop: 12 }}><button type="button" className="btn btn-p" disabled={busy || dirty.length === 0} onClick={save}>{busy ? "Kaydediliyor…" : `Kaydet${dirty.length ? ` (${dirty.length})` : ""}`}</button></div>}
    </>
  );
}

const GEN: { key: string; label: string; type: "bool" | "text" | "num"; help: string }[] = [
  { key: "outbox.enabled", label: "Kuyruğu aç", type: "bool", help: "Kapalıyken hiçbir e-posta/SMS kuyruğa yazılmaz. Sağlayıcıyı bağlamadan açarsan mesajlar bekler ama gönderilmez." },
  { key: "outbox.provider_email", label: "E-posta sağlayıcısı", type: "text", help: "Bağlı değilse none. Sağlayıcı bağlanınca sunucu işi bu adı görüp göndermeye başlar." },
  { key: "outbox.provider_sms", label: "SMS sağlayıcısı", type: "text", help: "Bağlı değilse none." },
  { key: "outbox.max_attempts", label: "En çok deneme sayısı", type: "num", help: "Bir mesaj bu kadar denemeden sonra 'Hata' olur. Denemeler arası bekleme her seferinde 5 dakika artar." },
  { key: "outbox.max_age_hours", label: "Bekleme süresi (saat)", type: "num", help: "Bu süreyi geçen bekleyen mesaj gönderilmez, 'süresi doldu' sayılır." },
  { key: "outbox.retention_days", label: "Kayıt saklama (gün)", type: "num", help: "Gönderilmiş, süresi dolmuş ve iptal edilmiş kayıtlar bu süreden sonra silinir." },
];
function General({ setErr, setOk, onSaved }: Common & { onSaved: () => void }) {
  const { sb, rows, load } = useOutboxSettings(setErr);
  const [draft, setDraft] = useState<Record<string, string | boolean>>({});
  const [busy, setBusy] = useState(false);
  if (!rows) return <Loading />;
  const cur = (k: string) => (k in draft ? draft[k] : (rows[k]?.value as string | boolean | number));
  const dirty = GEN.filter((g) => g.key in draft && String(draft[g.key]) !== String(rows[g.key]?.value));
  async function save() {
    setBusy(true); setErr(null); setOk(null);
    for (const g of dirty) {
      const v = g.type === "num" ? Number(draft[g.key]) : draft[g.key];
      const r = await rpc(sb, "admin_set_setting", { p_key: g.key, p_value: v });
      if (r.error) { setErr(`${g.label}: ${r.error}`); setBusy(false); await load(); return; }
    }
    setDraft({}); setOk("Kaydedildi."); setBusy(false); await load(); onSaved();
  }
  return (
    <>
      <div className="stack" style={{ maxWidth: 640 }}>
        {GEN.map((g) => (
          <label key={g.key} style={{ display: "block" }}>
            {g.type === "bool" ? (
              <span><input type="checkbox" checked={Boolean(cur(g.key))} disabled={!rows[g.key]?.editable} onChange={(e) => setDraft({ ...draft, [g.key]: e.target.checked })} /> <b>{g.label}</b></span>
            ) : (
              <>
                <b>{g.label}</b><br />
                <input type={g.type === "num" ? "number" : "text"} value={String(cur(g.key) ?? "")} disabled={!rows[g.key]?.editable}
                  onChange={(e) => setDraft({ ...draft, [g.key]: e.target.value })} />
              </>
            )}
            <div style={{ fontSize: 12, color: "#5B5F66" }}>{g.help}</div>
          </label>
        ))}
      </div>
      <div style={{ marginTop: 12 }}><button type="button" className="btn btn-p" disabled={busy || dirty.length === 0} onClick={save}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></div>
      <p style={{ fontSize: 13, marginTop: 12 }}>Sağlayıcının gizli anahtarı buraya yazılmaz; sağlayıcı seçildiğinde sunucuya güvenli biçimde ayrıca eklenir.</p>
    </>
  );
}

function StaffAddr({ setErr, setOk }: Common) {
  const { sb } = useAdmin();
  const [list, setList] = useState<Staff[] | null>(null);
  const [draft, setDraft] = useState<Record<string, { email: string; phone: string; alerts: boolean }>>({});
  const [busy, setBusy] = useState<string | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<Staff[]>(sb, "admin_staff_notify_list");
    if (r.error) return setErr(r.error);
    setList(r.data ?? []);
  }, [sb, setErr]);
  useEffect(() => { void load(); }, [load]);
  if (!list) return <Loading />;
  async function save(s: Staff) {
    const d = draft[s.profile_id]; if (!d) return;
    setBusy(s.profile_id); setErr(null); setOk(null);
    const r = await rpc(sb, "admin_staff_notify_set", { p_profile: s.profile_id, p_email: d.email, p_phone: d.phone, p_alerts: d.alerts });
    setBusy(null);
    if (r.error) return setErr(`${s.username}: ${r.error}`);
    setOk(`${s.username} için kaydedildi.`);
    setDraft((x) => { const n = { ...x }; delete n[s.profile_id]; return n; });
    await load();
  }
  return (
    <>
      <p style={{ margin: "8px 0" }}>Yönetici uyarıları (hatalı iş, yeni iade talebi) buradaki adreslere gider. Giriş için kullanılan sahte e-posta adresi değil, gerçek adres yazılmalı. Adres boşsa o kişiye uyarı gitmez.</p>
      <table className="ltable">
        <thead><tr><th>Kullanıcı</th><th>Bildirim e-postası</th><th>Bildirim telefonu</th><th>Uyarı alsın</th><th></th></tr></thead>
        <tbody>
          {list.map((s) => {
            const d = draft[s.profile_id] ?? { email: s.notify_email ?? "", phone: s.notify_phone ?? "", alerts: s.notify_alerts };
            const set = (p: Partial<typeof d>) => setDraft({ ...draft, [s.profile_id]: { ...d, ...p } });
            return (
              <tr key={s.profile_id}>
                <td>{s.username}{s.full_name ? ` · ${s.full_name}` : ""}{s.status !== "active" ? " (askıda)" : ""}</td>
                <td><input type="email" value={d.email} onChange={(e) => set({ email: e.target.value })} placeholder="ad@firma.com" /></td>
                <td><input value={d.phone} onChange={(e) => set({ phone: e.target.value })} placeholder="05XX XXX XX XX" /></td>
                <td><input type="checkbox" checked={d.alerts} onChange={(e) => set({ alerts: e.target.checked })} /></td>
                <td><button type="button" className="btn btn-o" disabled={!draft[s.profile_id] || busy === s.profile_id} onClick={() => save(s)}>Kaydet</button></td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </>
  );
}
