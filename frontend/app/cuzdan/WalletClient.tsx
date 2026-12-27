"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import CardPay from "@/components/CardPay";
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
  const [limits, setLimits] = useState<{ min: number; max: number }>({ min: 100, max: 100000 });
  const [amount, setAmount] = useState("1000");
  const [sbc] = useState(() => createBrowserSupabase());
  const legal = useLegal(sbc, "topup");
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
      const mn = Number(set["wallet.min_topup"]), mx = Number(set["wallet.max_topup"]);
      if (mn > 0 && mx > 0) setLimits({ min: mn, max: mx });
      setState("ready");
    } catch { setState("error"); }
  }, []);

  useEffect(() => { load(); }, [load]);

  // Ödeme başlamadan önce: tutar sınırı ve "para yükleme" sözleşmesi kabulü (hata metni dönerse ödeme başlamaz)
  const beforePay = useCallback(async (): Promise<string | null> => {
    const n = Number(amount);
    if (!(n >= limits.min && n <= limits.max)) return `Tutar ${formatPrice(limits.min)} ile ${formatPrice(limits.max)} arasında olmalı.`;
    if (!legal.ok) return "Önce aşağıdaki metni kabul etmelisin.";
    return await legal.accept();
  }, [amount, limits, legal]);

  const afterPay = useCallback(() => { setMsg({ kind: "ok", text: "Bakiyen yüklendi." }); void load(); }, [load]);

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
        <div className="stack" style={{ gap: 10 }}>
          <label className="fld" style={{ margin: 0, maxWidth: 220 }}>
            <span>Tutar (₺)</span>
            <input type="number" inputMode="numeric" min={limits.min} max={limits.max} value={amount} onChange={(e) => setAmount(e.target.value)} />
          </label>
          <p className="sub" style={{ margin: 0, fontSize: 13 }}>En az {formatPrice(limits.min)}, en çok {formatPrice(limits.max)}. Yüklenen tutar cüzdanında kullanılabilir bakiye olur; açık artırma blokesi yalnızca cüzdandan alınır.</p>
          <LegalChecks h={legal} />
          <CardPay sb={sbc} mode="wallet" amount={Number(amount) || 0} beforeStart={beforePay} disabled={!legal.ok} onSuccess={afterPay} />
        </div>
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
