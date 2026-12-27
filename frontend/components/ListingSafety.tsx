"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { usePathname } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";

// İlan sayfasında "Şikayet et" ve "Satıcıyı engelle" (mağaza kuralları: kullanıcı içeriği şikayeti ve engelleme).
// Giriş yoksa giriş sayfasına götürür. Kendi ilanında hiçbir şey göstermez. Tüm denetim sunucuda (api.report_listing, api.block_listing_owner).
// 0059 uygulanmadan önce de form bozulmaz: my_listing_flags yoksa bileşen sessizce hiçbir şey göstermez.

type Flags = { logged_in: boolean; own: boolean; reported: boolean; owner_blocked: boolean };

const REASONS: { code: string; label: string }[] = [
  { code: "wrong_info", label: "Yanlış ya da eksik bilgi" },
  { code: "fake_listing", label: "Sahte ilan" },
  { code: "inappropriate", label: "Uygunsuz içerik" },
  { code: "fraud", label: "Dolandırıcılık şüphesi" },
  { code: "other", label: "Diğer" },
];

export default function ListingSafety({ listingId }: { listingId: string }) {
  const path = usePathname() ?? "/";
  const [sb] = useState(() => createBrowserSupabase());
  const [flags, setFlags] = useState<Flags | null>(null);
  const [panel, setPanel] = useState<null | "report" | "block">(null);
  const [reason, setReason] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [done, setDone] = useState("");

  const load = useCallback(async () => {
    try {
      const r = await sb.rpc("my_listing_flags", { p_listing: listingId });
      if (r.error || !r.data) { setFlags(null); return; }
      setFlags(r.data as Flags);
    } catch { setFlags(null); }
  }, [sb, listingId]);
  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    if (panel !== "report") return;
    const k = (e: KeyboardEvent) => { if (e.key === "Escape") setPanel(null); };
    document.addEventListener("keydown", k);
    return () => document.removeEventListener("keydown", k);
  }, [panel]);

  if (!flags || flags.own) return null;

  const login = () => window.location.assign(`/giris?next=${encodeURIComponent(path)}`);

  function open(which: "report" | "block") {
    if (!flags?.logged_in) return login();
    setErr(""); setDone(""); setPanel(which);
  }

  async function sendReport() {
    setErr("");
    if (!reason) return setErr("Lütfen bir neden seç.");
    if (reason === "other" && note.trim().length < 5) return setErr("“Diğer” için şikayetini en az 5 karakterle açıkla.");
    setBusy(true);
    const r = await rpc<{ ok: boolean; already?: boolean }>(sb, "report_listing", { p_listing: listingId, p_reason: reason, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setPanel(null); setReason(""); setNote("");
    setDone(r.data?.already ? "Bu ilanı daha önce şikayet etmiştin." : "Şikayetin alındı. Ekibimiz inceleyecek, teşekkür ederiz.");
    void load();
  }

  async function doBlock() {
    setErr(""); setBusy(true);
    const r = await rpc<{ ok: boolean }>(sb, "block_listing_owner", { p_listing: listingId });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setPanel(null);
    setDone("Satıcı engellendi. İlanları senin listelerinde görünmeyecek.");
    void load();
  }

  return (
    <div className="ls" role="group" aria-label="İlan güvenliği">
      <div className="ls-row">
        {flags.reported
          ? <span className="ls-note">⚑ Bu ilanı şikayet ettin</span>
          : <button type="button" className="ls-b" onClick={() => open("report")}>⚑ Şikayet et</button>}
        {flags.owner_blocked
          ? <span className="ls-note">⛔ Satıcıyı engelledin · <Link href="/hesabim/engellediklerim" className="lnk">Engellediklerim</Link></span>
          : <button type="button" className="ls-b" onClick={() => open("block")}>⛔ Satıcıyı engelle</button>}
      </div>
      {done && <p className="ls-ok" role="status">{done}</p>}

      {panel === "block" && (
        <div className="ls-box" role="alertdialog" aria-label="Satıcıyı engelle">
          <p style={{ margin: "0 0 8px" }}><strong>Bu satıcıyı engellemek istiyor musun?</strong></p>
          <p className="muted" style={{ margin: "0 0 10px", fontSize: 13 }}>
            Satıcının ilanları senin ilan listelerinde görünmez. Satıcı ücretsiz ilanlarındaki iletişim bilgilerini sana gösteremez.
            Açık artırma teklifleri ve açık artırma satışları etkilenmez. İstediğin zaman Hesabım &gt; Engellediklerim’den kaldırabilirsin.
          </p>
          {err && <p className="alert alert-err" role="alert">{err}</p>}
          <div className="ls-act">
            <button type="button" className="btn btn-o" onClick={() => setPanel(null)} disabled={busy}>Vazgeç</button>
            <button type="button" className="btn btn-n" onClick={doBlock} disabled={busy}>{busy ? "Engelleniyor…" : "Evet, engelle"}</button>
          </div>
        </div>
      )}

      {panel === "report" && (
        <div className="lg-back" onClick={() => !busy && setPanel(null)}>
          <div className="lg-box" role="dialog" aria-modal="true" aria-label="İlanı şikayet et" style={{ width: "min(520px,100%)" }} onClick={(e) => e.stopPropagation()}>
            <div className="lg-head">
              <div><h2>İlanı şikayet et</h2><small>Şikayetin gizli kalır, ilan sahibine iletilmez.</small></div>
              <button type="button" className="lg-x" onClick={() => setPanel(null)} aria-label="Kapat">×</button>
            </div>
            <div className="lg-scroll">
              <fieldset className="ls-fs">
                <legend>Şikayet nedeni</legend>
                {REASONS.map((x) => (
                  <label key={x.code} className="chk">
                    <input type="radio" name="reason" checked={reason === x.code} onChange={() => setReason(x.code)} />
                    <span>{x.label}</span>
                  </label>
                ))}
              </fieldset>
              <div className="fld">
                <label htmlFor="ls-note">Açıklama {reason === "other" ? "(zorunlu)" : "(isteğe bağlı)"}</label>
                <textarea id="ls-note" maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Neyi şikayet ettiğini kısaca yaz" />
                <small>{note.length}/500</small>
              </div>
              {err && <p className="alert alert-err" role="alert">{err}</p>}
            </div>
            <div className="lg-foot">
              <button type="button" className="btn btn-ghost" onClick={() => setPanel(null)} disabled={busy}>Vazgeç</button>
              <button type="button" className="btn btn-p" onClick={sendReport} disabled={busy}>{busy ? "Gönderiliyor…" : "Şikayeti gönder"}</button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
