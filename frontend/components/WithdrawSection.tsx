"use client";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import type { createBrowserSupabase } from "@/lib/supabase/client";

type Sb = ReturnType<typeof createBrowserSupabase>;
import { formatPrice } from "@/lib/format";

type Info = {
  enabled: boolean; min: number; max: number; fee: number; wait_hours: number;
  monthly_limit: number; month_used: number; withdrawable: number; member_name: string | null;
};
type Item = {
  id: string; code: string; amount: number; fee: number; net: number; status: "requested" | "paid" | "rejected" | "cancelled";
  iban_last4: string; holder_name: string; requested_at: string; decided_at: string | null; decision_note: string | null; can_cancel: boolean;
};

const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });
const ST: Record<Item["status"], string> = { requested: "Finans ekibinde bekliyor", paid: "Ödendi", rejected: "Reddedildi", cancelled: "İptal edildi" };
const newKey = () => (typeof crypto !== "undefined" && "randomUUID" in crypto ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(36).slice(2));

// IBAN'ı 4'lü gruplara böler (yalnızca gösterim)
const groupIban = (v: string) => v.replace(/\s+/g, "").toUpperCase().replace(/(.{4})/g, "$1 ").trim();

// Cüzdan: "Para iadesi iste". Tüm kurallar sunucuda; bu bileşen yalnızca formu ve listeyi gösterir.
// Sunucu işlevi yoksa ya da iade kapalıysa hiçbir şey göstermez.
export default function WithdrawSection({ sb, onChanged }: { sb: Sb; onChanged: () => void | Promise<void> }) {
  const [info, setInfo] = useState<Info | null>(null);
  const [items, setItems] = useState<Item[]>([]);
  const [amount, setAmount] = useState("");
  const [iban, setIban] = useState("");
  const [holder, setHolder] = useState("");
  const [key, setKey] = useState(newKey);
  const [busy, setBusy] = useState(false);
  const [open, setOpen] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);

  const load = useCallback(async () => {
    const [i, l] = await Promise.all([sb.rpc("withdraw_info"), sb.rpc("my_withdrawals", { p_limit: 20, p_offset: 0 })]);
    if (i.error || !i.data) { setInfo(null); return; }
    const d = i.data as Info;
    setInfo({ ...d, min: Number(d.min), max: Number(d.max), fee: Number(d.fee), withdrawable: Number(d.withdrawable) });
    setItems(Array.isArray(l.data) ? (l.data as Item[]) : []);
    setHolder((h) => h || (d.member_name ?? ""));
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  if (!info || (!info.enabled && items.length === 0)) return null;

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!info) return;
    setMsg(null);
    const n = Number(amount.replace(",", "."));
    if (!(n > 0)) return setMsg({ kind: "err", text: "Tutarı yaz." });
    setBusy(true);
    const r = await sb.rpc("request_withdrawal", { p_amount: n, p_iban: iban, p_holder: holder, p_client_key: key });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error.message || "Talep açılamadı" });
    setKey(newKey()); setAmount(""); setIban(""); setOpen(false);
    const code = (r.data as { code?: string } | null)?.code;
    setMsg({ kind: "ok", text: `İade talebin alındı${code ? ` (${code})` : ""}. Tutar cüzdanından düşüldü; finans ekibi IBAN'ına gönderince haber vereceğiz.` });
    await load(); await onChanged();
  }

  async function cancel(it: Item) {
    if (!window.confirm(`${it.code} talebinden vazgeçmek istiyor musun? Tutar cüzdanına geri döner.`)) return;
    setBusy(true); setMsg(null);
    const r = await sb.rpc("cancel_withdrawal", { p_id: it.id });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error.message || "Vazgeçilemedi" });
    setMsg({ kind: "ok", text: "Talepten vazgeçtin, tutar cüzdanına döndü." });
    await load(); await onChanged();
  }

  const left = Math.max(0, info.monthly_limit - info.month_used);
  const net = Number(amount.replace(",", ".")) > 0 ? Math.max(0, Number(amount.replace(",", ".")) - info.fee) : 0;

  return (
    <section className="ab" aria-label="Para iadesi" style={{ marginTop: 16 }}>
      <h2 style={{ margin: 0, fontSize: 18 }}>Para iadesi iste</h2>
      {msg && <p className={`alert ${msg.kind === "ok" ? "alert-ok" : "alert-err"}`} role="status" style={{ margin: 0 }}>{msg.text}</p>}

      {info.enabled ? (
        <>
          <p style={{ margin: 0, fontSize: 14 }}>
            Cüzdan bakiyeni banka hesabına (IBAN) geri isteyebilirsin. Şu an iade isteyebileceğin tutar: <b>{formatPrice(info.withdrawable)}</b>.
            Masalarda bloke duran para ve{info.wait_hours > 0 ? ` son ${info.wait_hours} saat içinde yüklenen para` : " yeni yüklenen para (bekleme süresi varsa)"} iade edilemez.
          </p>
          <p style={{ margin: 0, fontSize: 13 }} className="mute">
            En az {formatPrice(info.min)}, en çok {formatPrice(info.max)}. Bu ay {left} talep hakkın kaldı.
            {info.fee > 0 ? ` İşlem ücreti ${formatPrice(info.fee)}, iade tutarından düşülür.` : ""}
            {" "}IBAN sahibinin adı, hesabındaki ad soyadınla aynı olmalı; aksi halde talep reddedilebilir.
          </p>
          {!open ? (
            <div><button type="button" className="btn btn-p" onClick={() => { setOpen(true); setMsg(null); }} disabled={left <= 0 || info.withdrawable < info.min}>
              Para iadesi iste</button>
              {left <= 0 && <span className="mute" style={{ marginLeft: 8, fontSize: 13 }}>Bu ayki talep hakkın doldu.</span>}
              {left > 0 && info.withdrawable < info.min && <span className="mute" style={{ marginLeft: 8, fontSize: 13 }}>İade edilebilir bakiyen en az tutarın altında.</span>}</div>
          ) : (
            <form onSubmit={submit} className="bp-row" style={{ alignItems: "flex-end" }}>
              <label className="fld" style={{ margin: 0 }}>
                <span>Tutar (₺)</span>
                <input inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} required />
              </label>
              <label className="fld" style={{ margin: 0, minWidth: 280 }}>
                <span>IBAN (TR ile başlar)</span>
                <input value={iban} onChange={(e) => setIban(groupIban(e.target.value))} placeholder="TR00 0000 0000 0000 0000 0000 00" maxLength={32} autoComplete="off" required />
              </label>
              <label className="fld" style={{ margin: 0, minWidth: 220 }}>
                <span>IBAN sahibinin adı soyadı</span>
                <input value={holder} onChange={(e) => setHolder(e.target.value)} maxLength={80} required />
              </label>
              <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Gönderiliyor…" : "Talebi gönder"}</button>
              <button type="button" className="btn btn-o" disabled={busy} onClick={() => setOpen(false)}>Vazgeç</button>
              {net > 0 && info.fee > 0 && <p style={{ margin: 0, fontSize: 13, flexBasis: "100%" }}>Hesabına geçecek tutar: <b>{formatPrice(net)}</b></p>}
              <p style={{ margin: 0, fontSize: 13, flexBasis: "100%" }}>
                Talep gönderilince tutar cüzdanından hemen düşer. Finans ekibi reddederse ya da sen vazgeçersen geri döner.
              </p>
            </form>
          )}
        </>
      ) : (
        <p style={{ margin: 0, fontSize: 14 }}>Yeni iade talebi şu an kapalı. Önceki taleplerin aşağıda.</p>
      )}

      {items.length > 0 && (
        <div style={{ overflowX: "auto" }}>
          <table className="wl-t">
            <thead><tr><th>Kod</th><th>Tarih</th><th>Tutar</th><th>Hesap</th><th>Durum</th><th /></tr></thead>
            <tbody>
              {items.map((it) => (
                <tr key={it.id}>
                  <td><b>{it.code}</b></td>
                  <td>{dt.format(new Date(it.requested_at))}</td>
                  <td className="num">{formatPrice(Number(it.net))}{Number(it.fee) > 0 && <><br /><small className="mute">{formatPrice(Number(it.amount))} − {formatPrice(Number(it.fee))} ücret</small></>}</td>
                  <td>{it.holder_name}<br /><small className="mute">…{it.iban_last4}</small></td>
                  <td>{ST[it.status]}{it.decided_at && it.status !== "requested" && <><br /><small className="mute">{dt.format(new Date(it.decided_at))}</small></>}
                    {it.decision_note && <><br /><small>{it.decision_note}</small></>}</td>
                  <td>{it.can_cancel && <button type="button" className="btn btn-o" disabled={busy} onClick={() => void cancel(it)}>Vazgeç</button>}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
