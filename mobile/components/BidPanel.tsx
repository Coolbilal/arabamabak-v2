import { router } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import { Pressable, StyleSheet, Text, TextInput, Vibration, View } from "react-native";
import { Button, ErrorText, Info } from "@/components/ui";
import { LegalSheet } from "@/components/LegalSheet";
import { Countdown } from "@/components/Countdown";
import { acceptLegal, getMySeat, getPendingLegal, getWallet, leaveSeat, placeBid, sitDown } from "@/lib/api";
import { useAuth } from "@/lib/auth";
import { formatPrice } from "@/lib/format";
import { useClock } from "@/lib/ticker";
import { getVibrate } from "@/lib/prefs";
import { useTheme } from "@/lib/theme";
import type { AuctionInfo, PendingLegal, SeatInfo, WalletInfo } from "@/lib/types";

const PRE_MS = 60_000;

// Canlı kutunun altında: "Masaya otur" ⇄ "Masadan ayrıl", teklif alanı ve hızlı teklifler.
// Tüm denetim (bakiye, bloke, süre, teklif sırası) sunucudadır; burası yalnızca arayüzdür.
// Masaya oturmak HER ZAMAN serbesttir (başlamadan çok önce de); teklif alanı yalnızca başlangıç saatinde açılır.
export default function BidPanel({ auction, onChanged }: { auction: AuctionInfo; onChanged: () => void }) {
  const t = useTheme();
  const { session } = useAuth();
  const now = useClock(250);
  const auctionId = auction.id;
  const next = Math.max(auction.next_min_bid, 0);
  const inc = auction.min_increment || 0;
  const startMs = Date.parse(auction.starts_at);
  const endMs = Date.parse(auction.ends_at);
  const started = now >= startMs;
  const ended = now >= endMs;
  const preMs = startMs - now;

  const [seat, setSeat] = useState<SeatInfo>({ seated: false });
  const [wallet, setWallet] = useState<WalletInfo | null>(null);
  const [pending, setPending] = useState<PendingLegal[]>([]);
  const [checked, setChecked] = useState<Record<string, boolean>>({});
  const [sheet, setSheet] = useState<PendingLegal | null>(null);
  const [accept, setAccept] = useState(false);
  const [amount, setAmount] = useState(String(next));
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; s: string } | null>(null);
  const [outbid, setOutbid] = useState(false);
  const wasLast = useRef(false);
  const bidding = useRef(false);

  const seatBusy = useRef(false);
  const loadSeat = useCallback(async (withWallet = false) => {
    if (!session) { setSeat({ seated: false }); setWallet(null); return; }
    if (seatBusy.current) return; // önceki istek bitmeden yenisi gönderilmez (yavaş ağda birikmesin)
    seatBusy.current = true;
    try {
      const [s, w] = await Promise.all([getMySeat(auctionId), withWallet ? getWallet() : Promise.resolve(null)]);
      if (s) setSeat(s);
      if (w) setWallet(w);
    } finally { seatBusy.current = false; }
  }, [session, auctionId]);

  useEffect(() => { void loadSeat(true); }, [loadSeat]);
  // Masadaysa durum (ör. teklifim geçildi) birkaç saniyede bir tazelenir
  useEffect(() => {
    if (!seat.seated) return;
    const iv = setInterval(() => { void loadSeat(); }, 2500);
    return () => clearInterval(iv);
  }, [seat.seated, loadSeat]);
  // Masaya oturmadan önce kabul edilecek sözleşmeler (sürümü yayınlanmış olanlar)
  useEffect(() => {
    if (!session || seat.seated) return;
    let live = true;
    void getPendingLegal("sit_down").then((p) => { if (live) setPending(p); });
    return () => { live = false; };
  }, [session, seat.seated]);

  // Teklifim geçilince uyarı + kısa titreşim
  useEffect(() => {
    const last = !!seat.is_last_bidder;
    if (wasLast.current && !last && seat.seated && !bidding.current) { setOutbid(true); setMsg(null); void getVibrate().then((on) => { if (on) Vibration.vibrate(400); }); }
    if (last) setOutbid(false);
    wasLast.current = last;
  }, [seat.is_last_bidder, seat.seated]);

  useEffect(() => {
    if (!msg?.ok) return;
    const tm = setTimeout(() => setMsg(null), 3000);
    return () => clearTimeout(tm);
  }, [msg]);

  // Teklif tutarı, kullanıcı elle değiştirmediyse en düşük geçerli teklife eşitlenir
  useEffect(() => { if (!touched) setAmount(String(next)); }, [next, touched]);

  async function run(fn: () => Promise<string | null>, done: string) {
    setBusy(true); setMsg(null);
    const t0 = Date.now();
    const e = await fn();
    const sec = ((Date.now() - t0) / 1000).toFixed(1);
    setBusy(false);
    if (e) { setMsg({ ok: false, s: e }); void loadSeat(true); return false; }
    setOutbid(false);
    setMsg({ ok: true, s: `${done} (${sec} sn)` });
    onChanged();
    void loadSeat(true); // arka planda tazelenir, sonucu beklemeden ekran güncellenir
    return true;
  }

  async function sit() {
    setBusy(true); setMsg(null);
    if (pending.length > 0) {
      const e = await acceptLegal("sit_down", pending.map((p) => p.code));
      if (e) { setBusy(false); setMsg({ ok: false, s: e }); return; }
    }
    setBusy(false);
    if (await run(() => sitDown(auctionId, accept), "Masaya oturdun.")) setAccept(false);
  }
  const leave = () => run(() => leaveSeat(auctionId), "Masadan ayrıldın, blokeli tutar çözülecek.");
  async function bid() {
    const v = Math.round(Number(amount.replace(/[^0-9]/g, "")));
    bidding.current = true; setOutbid(false);
    wasLast.current = true; // teklif kabul edilirse son teklif bende olur
    const ok = await run(() => placeBid(auctionId, v), "Teklifin verildi.");
    bidding.current = false;
    if (ok) { setTouched(false); setSeat((x) => ({ ...x, is_last_bidder: true })); } else wasLast.current = !!seat.is_last_bidder;
  }

  if (ended) return null;
  if (auction.status !== "live" && auction.status !== "scheduled") return null;

  const amt = Math.round(Number(amount.replace(/[^0-9]/g, ""))) || 0;
  const legalOk = pending.every((p) => checked[p.code]);
  const canSit = accept && legalOk && !busy;

  return (
    <View style={s.wrap}>
      {outbid && seat.seated ? <ErrorText>Teklifin geçildi! Yeni bir teklif vererek öne geçebilirsin.</ErrorText> : null}
      {msg ? (msg.ok ? <Info>{msg.s}</Info> : <ErrorText>{msg.s}</ErrorText>) : null}

      {!started && preMs > 0 && preMs <= PRE_MS ? (
        <View style={s.ringRow}>
          <View style={[s.ring, { borderColor: t.timer_glow }]}>
            <Countdown to={auction.starts_at} color={t.navy} size={22} />
          </View>
          <Text style={s.ringTxt}><Text style={{ fontWeight: "800" }}>Açık artırma başlıyor.</Text> Yerini almak için masaya otur; teklif alanı süre sıfırlanınca açılır.</Text>
        </View>
      ) : null}

      {!session ? (
        <Button title="Masaya otur (giriş yap)" onPress={() => router.push("/giris")} />
      ) : seat.seated ? (
        <>
          <Text style={s.state}>
            {seat.is_last_bidder ? "Son teklif sende." : "Masadasın."}
            {!started ? " Açık artırma başlayınca teklif verebilirsin." : ""}
          </Text>
          {started ? (
            <>
              <Text style={s.lbl}>Teklifin (₺)</Text>
              <TextInput
                style={s.input}
                keyboardType="number-pad"
                value={amount}
                onChangeText={(v) => { setTouched(true); setAmount(v.replace(/[^0-9]/g, "")); }}
              />
              <View style={s.chips}>
                {[0, 2, 10].map((k) => {
                  const v = next + k * inc;
                  return (
                    <Pressable key={k} accessibilityRole="button" onPress={() => { setTouched(true); setAmount(String(v)); }}
                      style={[s.chip, { borderColor: t.navy }, amt === v && { backgroundColor: t.navy }]}>
                      <Text style={[s.chipTxt, { color: amt === v ? "#fff" : t.navy }]}>{formatPrice(v)}</Text>
                    </Pressable>
                  );
                })}
              </View>
              <Button title={`Teklif ver (${formatPrice(amt)})`} onPress={bid} busy={busy} disabled={!!seat.is_last_bidder || amt < next} />
            </>
          ) : null}
          <Button title="Masadan ayrıl" kind="outline" onPress={leave} disabled={busy || seat.can_leave === false} />
          {seat.can_leave === false ? <Text style={s.hint}>Son teklif sendeyse masadan ayrılamazsın.</Text> : null}
        </>
      ) : (
        <>
          <View style={s.ask}>
            <Text style={s.askTxt}>
              Masaya oturduğunda cüzdanından <Text style={s.b}>{formatPrice(auction.block_amount ?? 0)}</Text> bloke edilir; masadan ayrılınca ya da açık artırma bitince çözülür.
              Modül ücreti: <Text style={s.b}>{formatPrice(auction.module_fee ?? 0)}</Text>. Açık artırmada son teklifi veren, yani kazanan kişi, modül ücretini ödemeyi kabul eder.
              Son teklifi veren siz değilseniz blokeniz çözülür, paranız cüzdanınızda kalır.
            </Text>
            <Check on={accept} onPress={() => setAccept(!accept)} label="Modül ücretini ve bloke tutarını kabul ediyorum." />
            {pending.map((p) => (
              <Check key={p.code} on={!!checked[p.code]}
                onPress={() => (checked[p.code] ? setChecked({ ...checked, [p.code]: false }) : setSheet(p))}
                label={`${p.title} metnini okudum, kabul ediyorum.`} />
            ))}
          </View>
          <Button title="Masaya otur" onPress={sit} busy={busy} disabled={!canSit} />
          {!canSit && !busy ? <Text style={s.hint}>Masaya oturmak için yukarıdaki kutuları işaretle.</Text> : null}
        </>
      )}

      {session && wallet ? (
        <Text style={s.wallet}>
          Cüzdan: kullanılabilir <Text style={s.b}>{formatPrice(wallet.available)}</Text> · bloke <Text style={s.b}>{formatPrice(wallet.held)}</Text>
          {"\n"}Bakiye yüklemek için şimdilik arabamabak.com/cuzdan (uygulamada yakında).
        </Text>
      ) : null}

      {sheet ? (
        <LegalSheet
          code={sheet.code} title={sheet.title} visible
          onClose={() => setSheet(null)}
          onAccept={() => { setChecked({ ...checked, [sheet.code]: true }); setSheet(null); }}
        />
      ) : null}
    </View>
  );
}

function Check({ on, onPress, label }: { on: boolean; onPress: () => void; label: string }) {
  return (
    <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: on }} onPress={onPress} style={s.chk}>
      <Text style={s.box}>{on ? "☑" : "☐"}</Text>
      <Text style={s.chkTxt}>{label}</Text>
    </Pressable>
  );
}

const s = StyleSheet.create({
  wrap: { marginTop: 12 },
  ringRow: { flexDirection: "row", alignItems: "center", gap: 12, marginBottom: 10 },
  ring: { minWidth: 120, height: 120, borderRadius: 60, borderWidth: 5, alignItems: "center", justifyContent: "center", paddingHorizontal: 6 },
  ringTxt: { flex: 1, fontSize: 13, color: "#374151" },
  state: { fontSize: 14, fontWeight: "700", color: "#111", marginBottom: 6 },
  lbl: { fontSize: 13, fontWeight: "600", color: "#374151", marginBottom: 4 },
  input: { borderWidth: 1, borderColor: "#C9CDD4", borderRadius: 10, paddingHorizontal: 12, paddingVertical: 11, fontSize: 20, fontWeight: "700", backgroundColor: "#fff", color: "#111" },
  chips: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginTop: 8 },
  chip: { borderWidth: 1.5, borderRadius: 999, paddingHorizontal: 12, paddingVertical: 7 },
  chipTxt: { fontSize: 13, fontWeight: "700" },
  hint: { fontSize: 12, color: "#6B7280", marginTop: 6 },
  ask: { marginTop: 10 },
  askTxt: { fontSize: 13, color: "#374151", lineHeight: 19, marginBottom: 8 },
  b: { fontWeight: "800", color: "#111" },
  chk: { flexDirection: "row", alignItems: "flex-start", paddingVertical: 6, gap: 8 },
  box: { fontSize: 20, lineHeight: 22 },
  chkTxt: { flex: 1, fontSize: 14, color: "#111" },
  wallet: { fontSize: 12, color: "#6B7280", marginTop: 12, lineHeight: 18 },
});
