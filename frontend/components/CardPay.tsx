"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { rpc } from "@/lib/listing/api";
import { formatPrice } from "@/lib/format";

type Option = {
  label: string; installments: number; bank: string | null; charge_total: number; customer_fee: number; per_installment: number;
};
type Options = { card_enabled: boolean; test_mode: boolean; installments_enabled: boolean; min_amount: number; options: Option[] };
type Started = { id: string; test_mode: boolean; amount: number; charge_total: number; customer_fee: number; installments: number; status: string };
type Status = { id?: string; status: string; test_mode?: boolean; redirect_url?: string | null; error_message?: string | null };

type Props = {
  sb: SupabaseClient;
  /** wallet: cüzdana kartla yükleme (giriş şart). guarantee: güvence bedeli (gizli bağlantı anahtarı ile). */
  mode: "wallet" | "guarantee";
  amount: number;
  token?: string;
  /** Ödeme başlamadan önce çalışır (örn. sözleşme kabulü). Metin dönerse ödeme başlamaz ve metin hata olarak gösterilir. */
  beforeStart?: () => Promise<string | null>;
  disabled?: boolean;
  onSuccess: () => void;
};

const optKey = (o: Option) => `${o.installments}|${o.bank ?? ""}`;

// Kartla ödeme: tek çekim ya da (açıksa) taksit seçilir, toplam tutar önceden gösterilir.
// Test sağlayıcısında sahte 3D kodu (123456) istenir; gerçek sağlayıcıda sağlayıcının sayfasına yönlendirilir.
// Kart bilgisi bu sitede hiç girilmez ve saklanmaz.
export default function CardPay({ sb, mode, amount, token, beforeStart, disabled, onSuccess }: Props) {
  const [opts, setOpts] = useState<Options | null>(null);
  const [sel, setSel] = useState("1|");
  const [started, setStarted] = useState<Started | null>(null);
  const [status, setStatus] = useState<Status | null>(null);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const key = useRef<string>("");
  const doneRef = useRef(false);
  const okRef = useRef(onSuccess);
  useEffect(() => { okRef.current = onSuccess; }, [onSuccess]);

  // Seçenekler ve toplam tutar (tutar değişince yenilenir)
  useEffect(() => {
    if (!(amount > 0)) { setOpts(null); return; }
    let live = true;
    const t = setTimeout(async () => {
      const r = await rpc<Options>(sb, "get_payment_options", { p_kind: mode === "guarantee" ? "guarantee" : "topup", p_amount: amount });
      if (!live) return;
      if (r.error || !r.data) { setOpts(null); return; }
      setOpts(r.data);
      setSel((cur) => (r.data!.options.some((o) => optKey(o) === cur) ? cur : "1|"));
    }, 300);
    return () => { live = false; clearTimeout(t); };
  }, [sb, mode, amount]);

  const chosen = opts?.options.find((o) => optKey(o) === sel) ?? opts?.options[0] ?? null;

  const fetchStatus = useCallback(async (): Promise<Status | null> => {
    if (mode === "guarantee") {
      const r = await rpc<{ guarantee_status: string; payment: Status | null }>(sb, "get_guarantee_payment", { p_token: token });
      if (r.error || !r.data) return null;
      if (r.data.guarantee_status === "received" && r.data.payment?.status !== "succeeded") return { status: "succeeded" };
      return r.data.payment;
    }
    if (!started) return null;
    const r = await rpc<Status>(sb, "get_my_payment", { p_payment: started.id });
    return r.error ? null : r.data;
  }, [sb, mode, token, started]);

  // Ödeme sürerken durumu 3 sn'de bir sorar (sağlayıcı bildirimi sunucuya gelince 'succeeded' olur)
  useEffect(() => {
    if (!started) return;
    let live = true;
    const tick = async () => {
      const s = await fetchStatus();
      if (!live || !s) return;
      setStatus(s);
      if (s.status === "succeeded" && !doneRef.current) {
        doneRef.current = true;
        setMsg({ kind: "ok", text: mode === "guarantee" ? "Ödemen alındı. Teşekkürler." : "Ödemen alındı, bakiyen yüklendi." });
        setStarted(null);
        okRef.current();
      } else if (s.status === "failed") {
        setMsg({ kind: "err", text: s.error_message || "Ödeme tamamlanamadı. Tekrar deneyebilirsin." });
        setStarted(null);
      }
    };
    void tick();
    const id = setInterval(tick, 3000);
    return () => { live = false; clearInterval(id); };
  }, [started, fetchStatus, mode]);

  // Gerçek sağlayıcıda sunucu ödeme sayfası adresini yazınca oraya git
  useEffect(() => {
    const u = status?.redirect_url;
    if (u && /^https:\/\//i.test(u)) window.location.assign(u);
  }, [status]);

  async function start() {
    if (!chosen) return;
    setMsg(null); setBusy(true);
    if (beforeStart) {
      const e = await beforeStart();
      if (e) { setBusy(false); setMsg({ kind: "err", text: e }); return; }
    }
    if (!key.current) key.current = (crypto?.randomUUID?.() ?? `${Date.now()}-${Math.random().toString(36).slice(2)}-pay`);
    doneRef.current = false;
    const bank = chosen.bank ?? null;
    const r = mode === "guarantee"
      ? await rpc<Started>(sb, "start_guarantee_payment", { p_token: token, p_installments: chosen.installments, p_bank: bank, p_key: key.current })
      : await rpc<Started>(sb, "start_card_payment", { p_amount: amount, p_intent: null, p_installments: chosen.installments, p_bank: bank, p_key: key.current });
    setBusy(false);
    if (r.error || !r.data) { key.current = ""; setMsg({ kind: "err", text: r.error || "Ödeme başlatılamadı" }); return; }
    setCode(""); setStatus(null); setStarted(r.data);
  }

  async function completeTest() {
    if (!started) return;
    setBusy(true); setMsg(null);
    const r = mode === "guarantee"
      ? await rpc(sb, "test_complete_guarantee_payment", { p_payment: started.id, p_code: code })
      : await rpc(sb, "test_complete_topup", { p_payment: started.id, p_code: code });
    setBusy(false);
    if (r.error) { setMsg({ kind: "err", text: r.error }); return; }
    // durum sorgusu bir sonraki turda 'succeeded' görür; beklemeden sor
    const s = await fetchStatus();
    if (s) setStatus(s);
  }

  function cancelLocal() { setStarted(null); setStatus(null); key.current = ""; }

  if (!opts) return <p className="sub">Ödeme seçenekleri yükleniyor…</p>;
  if (!opts.card_enabled) return <p className="sub" style={{ margin: 0 }}>Kartla ödeme şu an kapalı.</p>;
  if (amount < opts.min_amount) return <p className="sub" style={{ margin: 0 }}>Kartla ödeme için en az {formatPrice(opts.min_amount)} gerekir.</p>;

  return (
    <div className="stack" style={{ gap: 10 }}>
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status" style={{ margin: 0 }}>{msg.text}</p>}

      {!started ? (
        <>
          {opts.options.length > 1 && (
            <fieldset style={{ border: 0, padding: 0, margin: 0 }}>
              <legend style={{ fontWeight: 600, marginBottom: 4 }}>Ödeme şekli</legend>
              {opts.options.map((o) => (
                <label key={optKey(o)} style={{ display: "flex", gap: 8, alignItems: "baseline", padding: "4px 0" }}>
                  <input type="radio" name="cardpay-opt" checked={sel === optKey(o)} onChange={() => setSel(optKey(o))} />
                  <span>
                    {o.bank ? `${o.bank} · ` : ""}{o.label}
                    {o.installments > 1 ? ` (${o.installments} x ${formatPrice(o.per_installment)})` : ""}
                    {" — toplam "}<strong>{formatPrice(o.charge_total)}</strong>
                  </span>
                </label>
              ))}
            </fieldset>
          )}
          {chosen && (
            <p style={{ margin: 0 }}>
              Karttan çekilecek toplam: <strong>{formatPrice(chosen.charge_total)}</strong>
              {chosen.customer_fee > 0 && <span className="sub"> (içinde {formatPrice(chosen.customer_fee)} ödeme hizmeti bedeli var)</span>}
            </p>
          )}
          <div>
            <button type="button" className="btn btn-p" disabled={busy || disabled || !chosen} onClick={start}>
              {mode === "guarantee" ? "Kartla öde" : "Kartla yükle"}
            </button>
          </div>
          <p className="sub" style={{ margin: 0, fontSize: 13 }}>Kart bilgilerin bu sitede girilmez ve saklanmaz; ödeme, ödeme kuruluşunun güvenli sayfasında 3D doğrulama ile yapılır.</p>
        </>
      ) : opts.test_mode || started.test_mode ? (
        <div className="bp-row">
          <label className="fld" style={{ margin: 0 }}>
            <span>Doğrulama kodu</span>
            <input inputMode="numeric" autoComplete="one-time-code" value={code} onChange={(e) => setCode(e.target.value)} />
          </label>
          <button type="button" className="btn btn-p" disabled={busy || !code} onClick={completeTest}>Onayla</button>
          <button type="button" className="btn btn-o" disabled={busy} onClick={cancelLocal}>Vazgeç</button>
          <p style={{ margin: 0, fontSize: 13, flexBasis: "100%" }}><strong>Test modu:</strong> gerçek para çekilmez, sahte 3D doğrulama. Kod: 123456</p>
        </div>
      ) : (
        <div className="stack" style={{ gap: 8 }}>
          <p style={{ margin: 0 }}>Ödeme sayfası açılıyor… Açılmazsa birkaç saniye bekle; bu sayfayı kapatma.</p>
          <div><button type="button" className="btn btn-o" onClick={cancelLocal}>Vazgeç</button></div>
        </div>
      )}
    </div>
  );
}
