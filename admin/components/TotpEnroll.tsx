"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { Msg } from "./ui";

// Doğrulayıcı uygulama (Google Authenticator, Microsoft Authenticator, Authy vb.) kurulumu.
// QR kodu okutulur, uygulamadaki 6 haneli kod girilir.
export default function TotpEnroll({ onDone, onCancel }: { onDone: () => void; onCancel?: () => void }) {
  const [factor, setFactor] = useState<{ id: string; qr: string; secret: string } | null>(null);
  const [code, setCode] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    let alive = true;
    (async () => {
      const sb = createBrowserSupabase();
      // yarım kalmış eski kurulumları temizle
      const list = await sb.auth.mfa.listFactors();
      for (const f of list.data?.all ?? []) {
        if (f.status === "unverified") await sb.auth.mfa.unenroll({ factorId: f.id });
      }
      const { data, error } = await sb.auth.mfa.enroll({ factorType: "totp", friendlyName: "Telefon " + new Date().toLocaleDateString("tr-TR") });
      if (!alive) return;
      if (error || !data) { setErr("2 adımlı doğrulama başlatılamadı. Biraz sonra tekrar dene."); return; }
      setFactor({ id: data.id, qr: data.totp.qr_code, secret: data.totp.secret });
    })();
    return () => { alive = false; };
  }, []);

  async function verify() {
    if (!factor) return;
    setBusy(true); setErr(null);
    const sb = createBrowserSupabase();
    const ch = await sb.auth.mfa.challenge({ factorId: factor.id });
    if (ch.error || !ch.data) { setBusy(false); return setErr("Doğrulama başlatılamadı. Tekrar dene."); }
    const v = await sb.auth.mfa.verify({ factorId: factor.id, challengeId: ch.data.id, code: code.trim() });
    setBusy(false);
    if (v.error) return setErr("Kod yanlış ya da süresi dolmuş. Uygulamadaki güncel kodu gir.");
    onDone();
  }

  return (
    <div className="stack">
      <ol className="steps">
        <li>Telefonuna bir doğrulayıcı uygulama kur (Google Authenticator, Microsoft Authenticator, Authy).</li>
        <li>Uygulamada &quot;hesap ekle&quot; de, aşağıdaki QR kodu okut.</li>
        <li>Uygulamada görünen 6 haneli kodu yaz ve onayla.</li>
      </ol>
      {factor ? (
        <>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={factor.qr} alt="2 adımlı doğrulama QR kodu" width={200} height={200} className="qr" />
          <details><summary>QR okutamıyorum</summary><p className="sub">Uygulamaya şu anahtarı elle gir:</p><code className="secret">{factor.secret}</code></details>
          <label className="fld"><span>6 haneli kod</span>
            <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
              onKeyDown={(e) => { if (e.key === "Enter" && code.length === 6) void verify(); }} />
          </label>
          {err && <Msg kind="err">{err}</Msg>}
          <div className="row">
            <button type="button" className="btn btn-p" disabled={busy || code.length !== 6} onClick={verify}>Onayla ve kur</button>
            {onCancel && <button type="button" className="btn btn-o" onClick={onCancel}>Vazgeç</button>}
          </div>
        </>
      ) : err ? <Msg kind="err">{err}</Msg> : <p className="sub">Hazırlanıyor…</p>}
    </div>
  );
}
