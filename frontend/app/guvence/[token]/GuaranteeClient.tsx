"use client";
import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";
import { formatPrice } from "@/lib/format";
import CardPay from "@/components/CardPay";

type Page = {
  code: string; masked_plate: string; amount: number; status: string; request_status: string; iban: string; account_name: string;
  card_enabled: boolean; description: string; refund_iban_set: boolean; disputed: boolean; paid_by_card?: boolean;
};

const statusText: Record<string, { t: string; cls: string }> = {
  awaiting: { t: "Ödeme bekleniyor", cls: "alert alert-err" },
  received: { t: "Güvence bedelin alındı. Teşekkürler.", cls: "alert alert-ok" },
  refund_due: { t: "Güvence bedelin iade edilecek.", cls: "alert alert-ok" },
  refunded: { t: "Güvence bedelin iade edildi.", cls: "alert alert-ok" },
  retained: { t: "Güvence bedeli ekspertiz bedeline sayıldı.", cls: "alert alert-err" },
  closed: { t: "Bu talep kapandı; ödeme gerekmiyor.", cls: "alert alert-ok" },
};

// Araç sahibi sayfası: üyelik yok, gizli bağlantıyla açılır. Plaka maskeli gösterilir.
export default function GuaranteeClient({ token }: { token: string }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [p, setP] = useState<Page | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [copied, setCopied] = useState<string | null>(null);
  const [iban, setIban] = useState(""); const [holder, setHolder] = useState("");
  const [dispute, setDispute] = useState(""); const [showDispute, setShowDispute] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const r = await rpc<Page>(sb, "get_guarantee_page", { p_token: token });
    if (r.error || !r.data) return setErr("Bu bağlantı geçersiz ya da süresi dolmuş. Lütfen sana gönderilen bağlantıyı kontrol et.");
    setErr(null); setP(r.data);
  }, [sb, token]);
  useEffect(() => { void load(); }, [load]);

  async function copy(label: string, text: string) {
    try { await navigator.clipboard.writeText(text); setCopied(label); setTimeout(() => setCopied(null), 1800); } catch { setMsg({ kind: "err", text: "Kopyalanamadı; metni elle seçip kopyala." }); }
  }
  async function saveIban() {
    setBusy(true); setMsg(null);
    const r = await rpc(sb, "guarantee_set_refund_iban", { p_token: token, p_iban: iban, p_holder: holder });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "IBAN bilgin kaydedildi. İade gerektiğinde bu hesaba yapılır." }); setIban(""); await load();
  }
  async function sendDispute() {
    setBusy(true); setMsg(null);
    const r = await rpc(sb, "guarantee_dispute", { p_token: token, p_note: dispute });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "İtirazın alındı. Yönetici inceleyene kadar para hareketi yapılmaz." }); setShowDispute(false); setDispute(""); await load();
  }

  if (err) return <section className="card"><h1>Güvence bedeli</h1><p className="alert alert-err" role="alert">{err}</p></section>;
  if (!p) return <p>Yükleniyor…</p>;
  const st = statusText[p.status] ?? { t: p.status, cls: "alert" };
  const row = (label: string, value: string) => (
    <div className="fld"><label>{label}</label>
      <div style={{ display: "flex", gap: 8 }}>
        <input readOnly value={value} onFocus={(e) => e.currentTarget.select()} aria-label={label} />
        <button type="button" className="btn btn-o" onClick={() => copy(label, value)}>{copied === label ? "✓" : "Kopyala"}</button>
      </div>
    </div>
  );
  return (
    <div className="stack">
      <h1>Ekspertiz güvence bedeli</h1>
      <p className={st.cls} role="status">{st.t}</p>

      <section className="card card-wide">
        <h2>Neden bu sayfadasın?</h2>
        <p style={{ marginTop: 0 }}>Aracın için <strong>{p.code}</strong> numaralı ekspertiz talebi oluşturuldu (plaka: <strong>{p.masked_plate}</strong>). Alıcı adayı, ekspertiz ücretini kendisi ödedi. Araç hakkında verdiğin bilgilerin (kaza, hasar, boya, arıza) doğru olması durumunda <strong>güvence bedelin eksiksiz iade edilir</strong>.</p>
        <ul style={{ paddingLeft: 18 }}>
          <li><strong>Bilgilerin doğru çıkarsa:</strong> Ekspertiz ücreti alıcıda kalır, güvence bedelin sana iade edilir.</li>
          <li><strong>Alıcı farklı bilgilere rağmen seninle anlaşırsa:</strong> Güvence bedelin yine sana iade edilir.</li>
          <li><strong>Bilgilerin farklı çıkar ve alıcı aracı almak istemezse:</strong> Güvence bedelin ekspertiz ücretine sayılır, alıcının ücreti ona iade edilir.</li>
        </ul>
        <p className="sub">Araç ekspertize gelmeden önce bir <strong>Araç Durum Formu</strong> doldurur ve <strong>ıslak imza</strong> ile imzalarsın. Ayrıntılar için <Link href="/ekspertiz-bilgi" className="lnk">Ekspertiz süreci nasıl işliyor?</Link></p>
      </section>

      {p.status === "awaiting" && (
        <section className="card card-wide">
          <h2>Güvence bedeli: {formatPrice(p.amount)}</h2>
          <p className="sub" style={{ marginTop: 0 }}>Aşağıdaki hesaba havale/EFT ile yatır. <strong>Açıklama kısmını aynen yaz</strong>; böylece ödemen hızla eşleşir.</p>
          {p.iban ? (
            <>
              {row("Hesap sahibi", p.account_name || "arabamabak.com")}
              {row("IBAN", p.iban)}
              {row("Tutar", String(p.amount).replace(".", ","))}
              {row("Açıklama", p.description)}
              <p className="sub">Ödemen kontrol edildikten sonra talep onaylanır. Kontroller mesai saatlerinde yapılır.</p>
            </>
          ) : <p className="alert alert-err">Ödeme bilgileri henüz tanımlanmamış. Lütfen biraz sonra tekrar dene.</p>}
          {p.card_enabled && (
            <div style={{ marginTop: 16 }}>
              <h3>Kredi / banka kartı ile öde</h3>
              <p className="sub" style={{ marginTop: 0 }}>Kartla ödersen güvence bedelin anında alınır; havale beklemen gerekmez.</p>
              <CardPay sb={sb} mode="guarantee" token={token} amount={Number(p.amount)} onSuccess={() => { void load(); }} />
            </div>
          )}
        </section>
      )}

      {p.paid_by_card && (p.status === "received" || p.status === "refund_due") && (
        <section className="card card-wide">
          <h2>İade nasıl yapılır?</h2>
          <p className="sub" style={{ marginTop: 0 }}>Güvence bedelini kartla ödediğin için iade gerektiğinde tutar, ödeme yaptığın karta geri döner; IBAN vermen gerekmez. İadenin karta yansıma süresi bankana bağlıdır.</p>
        </section>
      )}

      {!p.paid_by_card && (p.status === "awaiting" || p.status === "received" || p.status === "refund_due") && (
        <section className="card card-wide">
          <h2>İade için IBAN bilgin</h2>
          {p.refund_iban_set ? <p className="alert alert-ok">IBAN bilgin kayıtlı. Değiştirmek için yeniden girebilirsin.</p> : <p className="sub" style={{ marginTop: 0 }}>Güvence bedelin iade edilirken kullanılır. Şifreli saklanır. Şimdi girmek zorunda değilsin; iade sırasında seninle iletişime geçilir.</p>}
          <div className="fld"><label htmlFor="gh">Hesap sahibi adı soyadı</label><input id="gh" value={holder} onChange={(e) => setHolder(e.target.value)} autoComplete="name" /></div>
          <div className="fld"><label htmlFor="gi">IBAN</label><input id="gi" value={iban} onChange={(e) => setIban(e.target.value)} placeholder="TR00 0000 0000 0000 0000 0000 00" inputMode="text" autoComplete="off" /></div>
          <button type="button" className="btn btn-p" disabled={busy || iban.trim().length < 20 || holder.trim().length < 3} onClick={saveIban}>IBAN'ımı kaydet</button>
        </section>
      )}

      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}

      {!["closed", "refunded"].includes(p.status) && (
        <section className="card card-wide">
          <h2>Sonuca itiraz</h2>
          {p.disputed ? <p className="alert alert-ok" style={{ margin: 0 }}>İtirazın alındı; yönetici inceliyor.</p> : showDispute ? (
            <>
              <div className="fld"><label htmlFor="gd">İtiraz açıklaman (en az 10 karakter)</label><textarea id="gd" value={dispute} onChange={(e) => setDispute(e.target.value)} /></div>
              <button type="button" className="btn btn-p" disabled={busy || dispute.trim().length < 10} onClick={sendDispute}>İtirazı gönder</button>{" "}
              <button type="button" className="btn btn-o" onClick={() => setShowDispute(false)}>Vazgeç</button>
            </>
          ) : (
            <>
              <p className="sub" style={{ marginTop: 0 }}>Ekspertiz sonucunun hatalı olduğunu düşünüyorsan itiraz edebilirsin. İtiraz sürerken para hareketi yapılmaz.</p>
              <button type="button" className="btn btn-o" onClick={() => setShowDispute(true)}>İtiraz et</button>
            </>
          )}
        </section>
      )}
    </div>
  );
}
