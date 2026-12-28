"use client";
import { useEffect, useState } from "react";
import { usePathname } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";

type Info = { enabled: boolean; votes: number; threshold: number; my_vote: boolean; can_vote: boolean; reason: string | null };

const HINT = 'Fiyatı piyasaya göre yüksek buluyorsan oy ver. İlan {esik} oya ulaşırsa sahibine "açık artırmaya çıkarmak ister misin?" önerisi gider; açık artırmada fiyat teklifler ile belirlenir. Karar ilan sahibinindir. Her üye bir ilana bir oy verebilir.';

const WHY: Record<string, string> = {
  login: "Oy vermek için üye girişi gerekir.",
  own: "Kendi ilanına oy veremezsin.",
  voted: "Bu ilana oy verdin, teşekkürler.",
  reached: "Bu ilan yeterli oya ulaştı; sahibine teklif gönderildi.",
  limit: "Günlük oy sınırına ulaştın, yarın tekrar dene.",
  suspended: "Hesabın oy vermeye uygun değil.",
};

// YALNIZCA ücretsiz ilan sayfasında kullanılır. Ziyaretçi oy sayısını görür, oy vermek için giriş yapar.
export default function VoteButton({ listingId }: { listingId: string }) {
  const path = usePathname() ?? "/";
  const [info, setInfo] = useState<Info | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [hintTpl, setHintTpl] = useState(HINT);

  useEffect(() => {
    createBrowserSupabase().rpc("get_vote_info", { p_listing: listingId }).then((r) => {
      if (!r.error && r.data) setInfo(r.data as Info);
    });
    // Açıklama yazısı admin panelinden düzenlenir (text.vote_hint); ayar yoksa eski sabit cümle kullanılır
    createBrowserSupabase().rpc("get_public_settings").then((r) => {
      const v = !r.error && r.data ? (r.data as Record<string, unknown>)["text.vote_hint"] : null;
      if (typeof v === "string" && v.trim()) setHintTpl(v);
    });
  }, [listingId]);

  async function vote() {
    if (info?.reason === "login") { window.location.assign(`/giris?next=${encodeURIComponent(path)}`); return; }
    setBusy(true); setErr("");
    const r = await createBrowserSupabase().rpc("vote_for_auction", { p_listing: listingId });
    setBusy(false);
    if (r.error) { setErr(r.error.message); return; }
    setInfo(r.data as Info);
  }

  if (!info || !info.enabled || info.reason === "closed" || info.reason === "disabled") return null;
  const pct = Math.min(100, Math.round((info.votes / Math.max(info.threshold, 1)) * 100));
  const canClick = info.can_vote || info.reason === "login";
  return (
    <div className="vote">
      <div className="vote-top">
        <button type="button" className="fav-b" disabled={busy || !canClick} onClick={vote}>
          🗳️ Açık artırmaya çıkar, oy ver
        </button>
        <span className="vote-tip" tabIndex={0} aria-label="Oy nedir?">ⓘ
          <span className="vote-bal" role="tooltip">{hintTpl.replace(/\{esik\}/g, String(info.threshold))}</span>
        </span>
      </div>
      <div className="vote-bar" role="progressbar" aria-valuenow={info.votes} aria-valuemax={info.threshold}><span style={{ width: pct + "%" }} /></div>
      <small>{info.votes} / {info.threshold} oy{info.reason && info.reason !== "login" && WHY[info.reason] ? ` · ${WHY[info.reason]}` : ""}{info.reason === "login" ? " · " + WHY.login : ""}</small>
      {err && <small className="fav-err" role="alert"> {err}</small>}
    </div>
  );
}
