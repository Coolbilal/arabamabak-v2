"use client";
import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { usePathname, useRouter } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";
import { useNow } from "./ticker";
import { LegalChecks, useLegal } from "./LegalConsent";

const PRE_MS = 60_000;
const FEE_HINT = "Açık artırmada son teklifi veren, yani kazanan kişi, modül ücretini ödemeyi kabul eder. Son teklifi veren siz değilseniz blokeniz çözülür, paranız cüzdanınızda kalır.";

// Başlamadan önceki son 60 saniye: halka şeklinde geri sayım (salise dahil).
function PreStartRing({ startsAt, now }: { startsAt: number; now: number }) {
  const left = Math.max(0, startsAt - now);
  const R = 44, C = 2 * Math.PI * R;
  const frac = Math.min(1, left / PRE_MS);
  const sec = Math.floor(left / 1000);
  const cs = String(Math.floor((left % 1000) / 10)).padStart(2, "0");
  return (
    <div className="ring" role="timer" aria-label={`Açık artırmanın başlamasına ${sec} saniye`}>
      <svg viewBox="0 0 100 100" width="112" height="112" aria-hidden="true">
        <circle cx="50" cy="50" r={R} className="ring-bg" />
        <circle cx="50" cy="50" r={R} className="ring-fg" strokeDasharray={C} strokeDashoffset={C * (1 - frac)} transform="rotate(-90 50 50)" />
      </svg>
      <span className="ring-t num" suppressHydrationWarning><b>{sec}</b><small>.{cs}</small></span>
    </div>
  );
}

type Seat = { seated: boolean; is_last_bidder?: boolean; can_leave?: boolean };
type Wallet = { available: number; held: number };

// Canlı kutunun içinde: "Masaya otur" ⇄ "Masadan ayrıl" düğmesi ve teklif alanı.
// Tüm denetim sunucudadır; burası yalnızca arayüzdür.
export default function BidPanel(props: {
  auctionId: string; nextMin: number; increment: number;
  blockAmount: number; moduleFee: number; startsAt: string; endsAt: string;
}) {
  const { auctionId, nextMin, increment, blockAmount, moduleFee, startsAt, endsAt } = props;
  // Modül ücreti balonunun yazısı admin panelinden düzenlenir (text.module_fee_hint); ayar yoksa bu yazı kullanılır
  const [feeHint, setFeeHint] = useState(FEE_HINT);
  useEffect(() => {
    createBrowserSupabase().rpc("get_public_settings").then((r) => {
      const v = !r.error && r.data ? (r.data as Record<string, unknown>)["text.module_fee_hint"] : null;
      if (typeof v === "string" && v.trim()) setFeeHint(v);
    });
  }, []);
  const router = useRouter();
  const path = usePathname();
  const now = useNow();
  const [signedIn, setSignedIn] = useState<boolean | null>(null);
  const [seat, setSeat] = useState<Seat>({ seated: false });
  const [accept, setAccept] = useState(false);
  const sb0 = useState(() => createBrowserSupabase())[0];
  const legal = useLegal(sb0, "sit_down");
  const [amount, setAmount] = useState<number>(nextMin);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [wallet, setWallet] = useState<Wallet | null>(null);
  const [outbid, setOutbid] = useState(false);
  const [sound, setSound] = useState(false);
  const audio = useRef<AudioContext | null>(null);
  const wasLast = useRef(false);
  const bidding = useRef(false);
  const [msg, setMsg] = useState<{ t: "ok" | "err"; s: string } | null>(null);

  const loadSeat = useCallback(async () => {
    try {
      const sb = createBrowserSupabase();
      const { data } = await sb.auth.getSession();
      setSignedIn(!!data.session);
      if (!data.session) { setSeat({ seated: false }); return; }
      const r = await sb.rpc("my_seat", { p_auction: auctionId });
      if (!r.error && r.data) setSeat(r.data as Seat);
      const w = await sb.rpc("wallet_summary");
      const row = Array.isArray(w.data) ? w.data[0] : null;
      if (!w.error && row) setWallet({ available: Number(row.available), held: Number(row.held) });
    } catch {
      setSignedIn((v) => (v === null ? false : v));
    }
  }, [auctionId]);

  useEffect(() => {
    loadSeat();
    const { data: sub } = createBrowserSupabase().auth.onAuthStateChange(() => { loadSeat(); });
    return () => sub.subscription.unsubscribe();
  }, [loadSeat]);
  // Masadaysa durum (ör. teklifim geçildi) birkaç saniyede bir tazelenir
  useEffect(() => {
    if (!seat.seated) return;
    const id = setInterval(() => { if (document.visibilityState === "visible") loadSeat(); }, 3000);
    return () => clearInterval(id);
  }, [seat.seated, loadSeat]);
  // Teklifim geçilince uyarı (ve isteğe bağlı kısa ses)
  useEffect(() => {
    const now = !!seat.is_last_bidder;
    if (wasLast.current && !now && seat.seated && !bidding.current) {
      setOutbid(true);
      setMsg(null);
      if (sound) {
        try {
          if (!audio.current) {
            const C = (window as unknown as { AudioContext?: typeof AudioContext; webkitAudioContext?: typeof AudioContext });
            const Ctor = C.AudioContext ?? C.webkitAudioContext;
            if (Ctor) audio.current = new Ctor();
          }
          const c = audio.current as AudioContext; const o = c.createOscillator(); const g = c.createGain();
          o.connect(g); g.connect(c.destination); o.frequency.value = 880; g.gain.value = 0.08;
          o.start(); setTimeout(() => o.stop(), 350);
        } catch { /* ses çalışmazsa uyarı yine görünür */ }
      }
    }
    if (now) setOutbid(false);
    wasLast.current = now;
  }, [seat.is_last_bidder, seat.seated, sound]);
  useEffect(() => {
    try { if (localStorage.getItem("ab.sound") === "1") setSound(true); } catch { /* yok say */ }
  }, []);
  function toggleSound(on: boolean) {
    setSound(on);
    try { localStorage.setItem("ab.sound", on ? "1" : "0"); } catch { /* yok say */ }
    if (on && !audio.current) {
      try {
        const C = (window as unknown as { AudioContext?: typeof AudioContext; webkitAudioContext?: typeof AudioContext });
        const Ctor = C.AudioContext ?? C.webkitAudioContext;
        if (Ctor) audio.current = new Ctor();
      } catch { /* yok say */ }
    }
  }
  useEffect(() => {
    if (msg?.t !== "ok") return;
    const tm = setTimeout(() => setMsg(null), 3000);
    return () => clearTimeout(tm);
  }, [msg]);
  // Teklif tutarı, kullanıcı elle değiştirmediyse en düşük geçerli teklife eşitlenir
  useEffect(() => { if (!touched) setAmount(nextMin); }, [nextMin, touched]);

  const started = now !== 0 && new Date(startsAt).getTime() <= now;
  const preMs = now === 0 ? Infinity : new Date(startsAt).getTime() - now;
  const showRing = now !== 0 && preMs > 0 && preMs <= PRE_MS;
  const ended = now !== 0 && new Date(endsAt).getTime() <= now;

  async function run(fn: () => PromiseLike<{ error: { message?: string } | null }>, done: string) {
    setBusy(true); setMsg(null);
    try {
      const r = await fn();
      if (r.error) { setMsg({ t: "err", s: r.error.message || "İşlem yapılamadı" }); await loadSeat(); return false; }
      setOutbid(false);
      setMsg({ t: "ok", s: done });
      await loadSeat();
      router.refresh();
      return true;
    } catch {
      setMsg({ t: "err", s: "Bağlantı hatası, tekrar dene" });
      return false;
    } finally {
      setBusy(false);
    }
  }

  const sit = async () => {
    const lerr = await legal.accept();
    if (lerr) return setMsg({ t: "err", s: lerr });
    if (await run(() => createBrowserSupabase().rpc("sit_down", { p_auction: auctionId, p_accept_fee: accept }), "Masaya oturdun.")) {
      setAccept(false);
    }
  };
  const leave = () => run(() => createBrowserSupabase().rpc("leave_seat", { p_auction: auctionId }), "Masadan ayrıldın, blokeli tutar çözülecek.");
  async function bid() {
    bidding.current = true; setOutbid(false);
    wasLast.current = true; // teklif kabul edilirse son teklif bende olur
    const ok = await run(() => createBrowserSupabase().rpc("place_bid", { p_auction: auctionId, p_amount: amount }), "Teklifin verildi.");
    bidding.current = false;
    if (ok) { setTouched(false); setSeat((x) => ({ ...x, is_last_bidder: true })); }
    else wasLast.current = !!seat.is_last_bidder;
  }

  if (ended) return null;
  const next = Math.max(nextMin, 0);
  const loginHref = `/giris?next=${encodeURIComponent(path || "/")}`;

  return (
    <div className="bp" aria-label="Masa ve teklif">
      {outbid && seat.seated && (
        <p className="alert alert-err" role="alert" style={{ margin: 0, fontWeight: 600 }}>Teklifin geçildi! Yeni bir teklif vererek öne geçebilirsin.</p>
      )}
      {msg && <p className={`alert ${msg.t === "ok" ? "alert-ok" : "alert-err"}`} role="status" style={{ margin: 0 }}>{msg.s}</p>}

      {showRing && (
        <div className="ring-wrap">
          <PreStartRing startsAt={new Date(startsAt).getTime()} now={now} />
          <p style={{ margin: 0, fontSize: 14 }}>
            <strong>Açık artırma başlıyor.</strong> Yerini almak için masaya otur; teklif alanı süre sıfırlanınca açılır.
          </p>
        </div>
      )}
      <div className="bp-row">
        {signedIn === false ? (
          <Link href={loginHref} className="btn btn-l">Masaya otur</Link>
        ) : seat.seated ? (
          <>
            {started && (
              <>
                <label className="fld" style={{ margin: 0 }}>
                  <span>Teklifin (₺)</span>
                  <input type="number" inputMode="numeric" min={next} step={increment || 1} value={amount}
                    onChange={(e) => { setTouched(true); setAmount(Number(e.target.value)); }} />
                </label>
                <button type="button" className="btn btn-p" disabled={busy || seat.is_last_bidder || amount < next} onClick={bid}>
                  Teklif ver ({formatPrice(amount)})
                </button>
                <div className="bp-chips" aria-label="Hızlı teklif">
                  {[0, 2, 10].map((k) => {
                    const v = next + k * (increment || 0);
                    return (
                      <button key={k} type="button" className={`btn btn-o bp-chip${amount === v ? " on" : ""}`} onClick={() => { setTouched(true); setAmount(v); }}>
                        {formatPrice(v)}
                      </button>
                    );
                  })}
                </div>
              </>
            )}
            <button type="button" className="btn btn-o" disabled={busy || seat.can_leave === false} onClick={leave}
              title={seat.can_leave === false ? "Son teklif sendeyse masadan ayrılamazsın" : undefined}>
              Masadan ayrıl
            </button>
          </>
        ) : (
          <button type="button" className="btn btn-l" disabled={signedIn === null || busy || !accept || !legal.ok} title={!accept || !legal.ok ? "Önce aşağıdaki kutuları işaretle" : undefined} onClick={sit}>
            Masaya otur
          </button>
        )}
      </div>

      {signedIn && !seat.seated && (
        <div className="bp-ask">
          <p style={{ margin: 0, fontSize: 14 }}>
            Masaya oturduğunda cüzdanından <strong>{formatPrice(blockAmount)}</strong> bloke edilir; masadan ayrılınca ya da açık artırma bitince çözülür.
            Modül ücreti: <strong>{formatPrice(moduleFee)}</strong>
            <span className="tip" tabIndex={0} role="note" aria-label="Modül ücreti nedir?">
              <span className="tip-i" aria-hidden="true">i</span>
              <span className="tip-b">{feeHint}</span>
            </span>.
          </p>
          <label className="chk">
            <input type="checkbox" checked={accept} onChange={(e) => setAccept(e.target.checked)} />
            <span>Modül ücretini ve bloke tutarını kabul ediyorum.</span>
          </label>
          <LegalChecks h={legal} />
        </div>
      )}
      {signedIn && wallet && (
        <p className="bp-wallet">
          Cüzdan: kullanılabilir <strong>{formatPrice(wallet.available)}</strong> · bloke <strong>{formatPrice(wallet.held)}</strong>
          · <Link href="/cuzdan">Bakiye yükle</Link>
        </p>
      )}
      {seat.seated && (
        <label className="chk" style={{ fontSize: 13 }}>
          <input type="checkbox" checked={sound} onChange={(e) => toggleSound(e.target.checked)} />
          <span>Teklifim geçilince sesli uyar</span>
        </label>
      )}
      {seat.seated && (
        <p style={{ margin: 0, fontSize: 14, fontWeight: 600 }}>
          {seat.is_last_bidder ? "Son teklif sende." : "Masadasın."}
          {!started && <span style={{ fontWeight: 400 }}> Açık artırma başlayınca teklif verebilirsin.</span>}
        </p>
      )}

    </div>
  );
}
