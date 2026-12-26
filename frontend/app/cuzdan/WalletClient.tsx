"use client";
import Link from "next/link";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";
import { LegalChecks, useLegal } from "@/components/LegalConsent";
import WithdrawSection from "@/components/WithdrawSection";

type Summary = { total: number; held: number; available: number };
type Move = {
  journal_id: string; created_at: string; type: string; description: string | null;
  delta_available: number; delta_held: number; available_after: number; held_after: number;
};

const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });
const signed = (n: number) => (n > 0 ? "+" : n < 0 ? "−" : "") + formatPrice(Math.abs(n));

// Cüzdan: bakiye, para yükleme ve hareketler. Bakiye yalnızca sunucu işlevleriyle değişir.
export default function WalletClient() {
  const [state, setState] = useState<"loading" | "login" | "ready" | "error">("loading");
  const [sum, setSum] = useState<Summary | null>(null);
  const [moves, setMoves] = useState<Move[]>([]);
  const [testMode, setTestMode] = useState(true);
  const [limits, setLimits] = useState<{ min: number; max: number }>({ min: 100, max: 100000 });
  const [amount, setAmount] = useState("1000");
  const [payment, setPayment] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [sbc] = useState(() => createBrowserSupabase());
  const legal = useLegal(sbc, "topup");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);

  const load = useCallback(async () => {
    try {
      const sb = createBrowserSupabase();
      const { data: sess } = await sb.auth.getSession();
      if (!sess.session) { setState("login"); return; }
      const [s, m, st] = await Promise.all([
        sb.rpc("wallet_summary"),
        sb.rpc("wallet_movements", { p_limit: 30 }),
        sb.rpc("get_public_settings"),
      ]);
      if (s.error) { setState("error"); return; }
      const row = Array.isArray(s.data) ? s.data[0] : null;
      setSum(row ? { total: Number(row.total), held: Number(row.held), available: Number(row.available) } : { total: 0, held: 0, available: 0 });
      setMoves(Array.isArray(m.data) ? (m.data as Move[]) : []);
      const set = (st.data ?? {}) as Record<string, unknown>;
      if (set["payment.mode"] != null) setTestMode(set["payment.mode"] === "test");
      const mn = Number(set["wallet.min_topup"]), mx = Number(set["wallet.max_topup"]);
      if (mn > 0 && mx > 0) setLimits({ min: mn, max: mx });
      setState("ready");
    } catch { setState("error"); }
  }, []);

  useEffect(() => { load(); }, [load]);

  async function startTopup(e: FormEvent) {
    e.preventDefault();
    setMsg(null);
    const n = Number(amount);
    if (!(n >= limits.min && n <= limits.max)) {
      setMsg({ kind: "err", text: `Tutar ${formatPrice(limits.min)} ile ${formatPrice(limits.max)} arasında olmalı.` });
      return;
    }
    if (!legal.ok) { setMsg({ kind: "err", text: "Önce aşağıdaki metni kabul etmelisin." }); return; }
    setBusy(true);
    const lerr = await legal.accept();
    if (lerr) { setBusy(false); setMsg({ kind: "err", text: lerr }); return; }
    const r = await createBrowserSupabase().rpc("start_topup", { p_amount: n });
    setBusy(false);
    if (r.error || !r.data) { setMsg({ kind: "err", text: r.error?.message || "Yükleme başlatılamadı" }); return; }
    setPayment(String(r.data));
    setCode("");
  }

  async function completeTopup(e: FormEvent) {
    e.preventDefault();
    if (!payment) return;
    setBusy(true); setMsg(null);
    const r = await createBrowserSupabase().rpc("test_complete_topup", { p_payment: payment, p_code: code });
    setBusy(false);
    if (r.error) { setMsg({ kind: "err", text: r.error.message || "Doğrulama başarısız" }); return; }
    setPayment(null);
    setMsg({ kind: "ok", text: "Bakiyen yüklendi." });
    await load();
  }

  if (state === "loading") return <p>Yükleniyor…</p>;
  if (state === "login") return <p>Cüzdanını görmek için <Link href="/giris?next=%2Fcuzdan">giriş yapmalısın</Link>.</p>;
  if (state === "error" || !sum) return <p className="alert alert-err">Cüzdan bilgisi alınamadı. Sayfayı yenile.</p>;

  return (
    <div className="wl">
      <h1>Cüzdanım</h1>
      {msg && <p className={`alert ${msg.kind === "ok" ? "alert-ok" : "alert-err"}`} role="status">{msg.text}</p>}

      <section className="ab" aria-label="Bakiye">
        <dl className="ab-facts" style={{ gridTemplateColumns: "repeat(3,minmax(0,1fr))" }}>
          <div><dt>Kullanılabilir</dt><dd className="num" style={{ fontSize: 24 }}>{formatPrice(sum.available)}</dd></div>
          <div><dt>Bloke (masalarda)</dt><dd className="num" style={{ fontSize: 24 }}>{formatPrice(sum.held)}</dd></div>
          <div><dt>Toplam</dt><dd className="num" style={{ fontSize: 24 }}>{formatPrice(sum.total)}</dd></div>
        </dl>
      </section>

      <section className="ab" aria-label="Para yükle" style={{ marginTop: 16 }}>
        <h2 style={{ margin: 0, fontSize: 18 }}>Para yükle</h2>
        {!testMode ? (
          <p style={{ margin: 0 }}>Online ödeme bu ortamda henüz etkin değil.</p>
        ) : !payment ? (
          <form onSubmit={startTopup} className="bp-row">
            <label className="fld" style={{ margin: 0 }}>
              <span>Tutar (₺)</span>
              <input type="number" inputMode="numeric" min={limits.min} max={limits.max} value={amount} onChange={(e) => setAmount(e.target.value)} />
            </label>
            <div style={{ flexBasis: "100%" }}><LegalChecks h={legal} /></div>
            <button type="submit" className="btn btn-p" disabled={busy || !legal.ok}>Yükle</button>
            <p style={{ margin: 0, fontSize: 13, flexBasis: "100%" }}>
              <strong>Test modu:</strong> gerçek para çekilmez. En az {formatPrice(limits.min)}, en çok {formatPrice(limits.max)}.
            </p>
          </form>
        ) : (
          <form onSubmit={completeTopup} className="bp-row">
            <label className="fld" style={{ margin: 0 }}>
              <span>Doğrulama kodu</span>
              <input inputMode="numeric" autoComplete="one-time-code" value={code} onChange={(e) => setCode(e.target.value)} />
            </label>
            <button type="submit" className="btn btn-p" disabled={busy || !code}>Onayla</button>
            <button type="button" className="btn btn-o" disabled={busy} onClick={() => setPayment(null)}>Vazgeç</button>
            <p style={{ margin: 0, fontSize: 13, flexBasis: "100%" }}><strong>Test modu:</strong> sahte 3D doğrulama. Kod: 123456</p>
          </form>
        )}
      </section>

      <WithdrawSection sb={sbc} onChanged={load} />

      <section className="ab" aria-label="Hareketler" style={{ marginTop: 16 }}>
       <details className="pv-fold">
        <summary><h2 style={{ margin: 0, fontSize: 18 }}>Hesap hareketleri{moves.length > 0 ? ` (${moves.length})` : ""}</h2></summary>
        {moves.length === 0 ? <p style={{ margin: "8px 0 0" }}>Henüz hareket yok.</p> : (
          <div style={{ overflow: "auto", maxHeight: 420, marginTop: 8 }}>
            <table className="wl-t">
              <thead><tr><th>Tarih</th><th>İşlem</th><th>Kullanılabilir</th><th>Bloke</th><th>Bakiye sonrası</th></tr></thead>
              <tbody>
                {moves.map((m) => (
                  <tr key={m.journal_id}>
                    <td>{dt.format(new Date(m.created_at))}</td>
                    <td>{m.description || m.type}</td>
                    <td className="num">{m.delta_available ? signed(Number(m.delta_available)) : "-"}</td>
                    <td className="num">{m.delta_held ? signed(Number(m.delta_held)) : "-"}</td>
                    <td className="num">{formatPrice(Number(m.available_after))}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
       </details>
      </section>
    </div>
  );
}
