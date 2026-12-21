"use client";
import Link from "next/link";
import { useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { authMessage } from "@/lib/auth/messages";
import { validEmail } from "@/lib/auth/validate";

export default function ForgotForm() {
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [sent, setSent] = useState(false);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    if (!validEmail(email)) return setErr("E-posta adresini kontrol et.");
    setBusy(true);
    const { error } = await createBrowserSupabase().auth.resetPasswordForEmail(email.trim(), {
      redirectTo: `${window.location.origin}/auth/callback?next=${encodeURIComponent("/sifre-yenile")}`,
    });
    setBusy(false);
    // Üyelik olup olmadığı belli edilmez: sınır aşımı dışındaki hatalar da aynı mesajı verir.
    if (error && (error.status === 429 || error.code === "over_email_send_rate_limit")) return setErr(authMessage(error));
    setSent(true);
  }

  if (sent) {
    return (
      <div className="card">
        <h1>E-postanı kontrol et</h1>
        <p className="alert alert-ok" role="status">
          Bu e-posta ile bir üyelik varsa şifre yenileme bağlantısı gönderildi. Bağlantı kısa süre geçerlidir.
        </p>
        <p className="sub"><Link href="/giris" className="lnk">Giriş sayfasına dön</Link></p>
      </div>
    );
  }
  return (
    <div className="card">
      <h1>Şifremi unuttum</h1>
      <p className="sub" style={{ marginTop: 0 }}>Üyelikte kullandığın e-posta adresini yaz, sana şifre yenileme bağlantısı gönderelim.</p>
      <form onSubmit={onSubmit} noValidate>
        <div className="fld">
          <label htmlFor="email">E-posta</label>
          <input id="email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </div>
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        <button type="submit" className="btn btn-p btn-block" disabled={busy}>{busy ? "Gönderiliyor…" : "Bağlantı gönder"}</button>
      </form>
    </div>
  );
}
