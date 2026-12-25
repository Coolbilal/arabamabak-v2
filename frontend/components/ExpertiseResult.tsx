"use client";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";
import { formatPrice } from "@/lib/format";

type Link = { token: string; amount: number; status: string; disputed: boolean };
type Result = {
  has_differences: boolean | null; opinion: string | null; decision: "agreed" | "not_buying" | null; decision_at: string | null; decided_by_admin: boolean;
  deadline: string | null; can_decide: boolean; differences: { item: string | null; text: string }[];
  declaration: { group: string; item: string; state: string; note: string | null }[];
};
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });
const gText: Record<string, string> = {
  awaiting: "Araç sahibinin güvence bedeli bekleniyor", received: "Araç sahibinin güvence bedeli alındı", refund_due: "Güvence araç sahibine iade edilecek",
  refunded: "Güvence araç sahibine iade edildi", retained: "Güvence ekspertiz bedeline sayıldı", closed: "Güvence kapandı",
};

// Talep edene: araç sahibine gönderilecek güvence bağlantısı + ekspertiz sonucu ve karar
export default function ExpertiseResult({ requestId, status, onChanged }: { requestId: string; status: string; onChanged: () => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [link, setLink] = useState<Link | null>(null);
  const [res, setRes] = useState<Result | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [choice, setChoice] = useState<"agreed" | "not_buying" | "">("");
  const [copied, setCopied] = useState(false);
  const [txt, setTxt] = useState<Record<string, string>>({});
  // Yazılar admin panelinden değiştirilebilir (herkese açık metin ayarları); okunamazsa varsayılanlar kalır
  useEffect(() => { rpc<Record<string, unknown>>(sb, "get_public_settings").then(({ data }) => {
    const o: Record<string, string> = {};
    for (const [k, v] of Object.entries(data ?? {})) if (k.startsWith("text.") && typeof v === "string") o[k] = v;
    setTxt(o);
  }); }, [sb]);
  const T = (k: string, def: string) => txt[k] || def;

  const load = useCallback(async () => {
    const [l, r] = await Promise.all([rpc<Link>(sb, "get_my_guarantee_link", { p_request: requestId }), rpc<Result>(sb, "my_expertise_result", { p_request: requestId })]);
    setLink(l.data); setRes(r.data);
  }, [sb, requestId]);
  useEffect(() => { void load(); }, [load]);

  const url = link ? `${window.location.origin}/guvence/${link.token}` : "";
  const wa = link ? `https://wa.me/?text=${encodeURIComponent(`Merhaba, aracın için ekspertiz talebi oluşturdum. Süreç gereği güvence bedelini aşağıdaki sayfadan yatırman gerekiyor: ${url}`)}` : "";
  async function copy() {
    try { await navigator.clipboard.writeText(url); setCopied(true); setTimeout(() => setCopied(false), 2000); } catch { setMsg({ kind: "err", text: "Kopyalanamadı; bağlantıyı elle seç." }); }
  }
  async function decide() {
    if (!choice) return;
    const t = choice === "agreed"
      ? "Farklı bilgilere rağmen araç sahibi ile anlaştığını onaylıyorsun. Ekspertiz ücreti iade edilmez. Devam edilsin mi?"
      : "Ekspertiz raporu beyandan farklı çıktığı için aracı almak istemediğini onaylıyorsun. Ekspertiz ücretin cüzdanına iade edilir. Devam edilsin mi?";
    if (!window.confirm(t)) return;
    setBusy(true); setMsg(null);
    const r = await rpc(sb, "decide_expertise_result", { p_request: requestId, p_decision: choice });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: choice === "agreed" ? "Kararın kaydedildi." : "Kararın kaydedildi; ücret cüzdanına iade edildi." });
    await load(); onChanged();
  }

  const showLink = link && !["completed", "cancelled", "valet_done"].includes(status);
  return (
    <>
      {showLink && link && (
        <section className="card card-wide">
          <h2>Araç sahibine gönderilecek güvence bağlantısı</h2>
          <p className="sub" style={{ marginTop: 0 }}>{gText[link.status] ?? link.status}. Araç sahibi bu bağlantıdan <strong>{formatPrice(link.amount)}</strong> güvence bedelini şirket hesabına yatırır; üye olması gerekmez. Güvence yatmadan talebin onaylanmaz.</p>
          {link.status === "awaiting" && (
            <>
              <div className="fld"><label htmlFor="gl">Bağlantı</label><input id="gl" readOnly value={url} onFocus={(e) => e.currentTarget.select()} /></div>
              <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
                <button type="button" className="btn btn-p" onClick={copy}>{copied ? "Kopyalandı ✓" : "Bağlantıyı kopyala"}</button>
                <a className="btn btn-o" href={wa} target="_blank" rel="noopener noreferrer">WhatsApp ile gönder</a>
              </div>
            </>
          )}
          {link.disputed && <p className="alert alert-err" style={{ marginTop: 12 }}>Araç sahibi sonuca itiraz etti; kararı yönetici inceleyecek.</p>}
        </section>
      )}

      {res && res.has_differences != null && ["report_uploaded", "valet_done", "completed"].includes(status) && (
        <section className="card card-wide">
          <h2>Ekspertiz sonucu</h2>
          {res.has_differences === false ? (
            <p style={{ margin: 0 }}>{T("text.expertise_result_match", "Ekspertiz sonucuna göre araç sahibi beyanıyla ekspertiz raporu uyumlu. Araç ekspertiz talebi ücreti sizin tarafınıza yansıtılmıştır.")}</p>
          ) : (
            <>
              <p className="alert alert-err" role="status">{T("text.expertise_result_differs", "Ekspertiz sonucu, araç sahibinin beyan ettiği bilgilerden farklı çıktı.")}</p>
              <ul style={{ margin: "8px 0", paddingLeft: 18 }}>{res.differences.map((d, i) => <li key={i}>{d.item ? <strong>{d.item}: </strong> : null}{d.text}</li>)}</ul>
              {res.opinion && <p><strong>Uzman görüşü:</strong> {res.opinion}</p>}
              {res.decision ? (
                <p style={{ margin: 0 }}><strong>Kararın:</strong> {res.decision === "agreed" ? T("text.expertise_decision_agreed", "Bu farklı bilgilere rağmen araç sahibi ile anlaştım.") : T("text.expertise_decision_refused", "Rapor beyandan farklı çıktı, aracı almak istemiyorum; ücret iade edildi.")}{res.decided_by_admin ? " (yönetici kararı)" : ""}</p>
              ) : res.can_decide ? (
                <>
                  <p className="sub">Müşteri temsilcimiz seni telefonla arayıp durumu anlatabilir. Kararını aşağıdan bildir{res.deadline ? ` (son gün ${dt.format(new Date(res.deadline))}; süre dolarsa karar yönetici tarafından verilir)` : ""}.</p>
                  <div role="radiogroup" aria-label="Kararın" className="stack">
                    <label className="chk"><input type="radio" name="dec" checked={choice === "agreed"} onChange={() => setChoice("agreed")} /> Bu farklı bilgilere rağmen araç sahibi ile anlaştım</label>
                    <label className="chk"><input type="radio" name="dec" checked={choice === "not_buying"} onChange={() => setChoice("not_buying")} /> Ekspertiz raporu beyandan farklı çıktı, aracı almak istemiyorum</label>
                  </div>
                  <button type="button" className="btn btn-p" style={{ marginTop: 10 }} disabled={!choice || busy} onClick={decide}>{busy ? "Kaydediliyor…" : "Kararımı onayla"}</button>
                </>
              ) : <p className="sub" style={{ margin: 0 }}>Karar bekleniyor.</p>}
            </>
          )}
          {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status" style={{ marginTop: 10 }}>{msg.text}</p>}
        </section>
      )}
    </>
  );
}
