"use client";
import Link from "next/link";
import { useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { authMessage } from "@/lib/auth/messages";
import { validEmail } from "@/lib/auth/validate";

export default function LoginForm({ next, linkError }: { next: string; linkError: boolean }) {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    if (!validEmail(email)) return setErr("E-posta adresini kontrol et.");
    if (!password) return setErr("Şifreni yaz.");
    setBusy(true);
    const { error } = await createBrowserSupabase().auth.signInWithPassword({ email: email.trim(), password });
    if (error) {
      setBusy(false);
      return setErr(authMessage(error));
    }
    window.location.assign(next);
  }

  return (
    <div className="card">
      <h1>Giriş yap</h1>
      {linkError && (
        <p className="alert alert-info" role="status">
          Bağlantı geçersiz ya da süresi dolmuş. E-postanı doğruladıysan aşağıdan giriş yapabilirsin; şifreni unuttuysan yeni bağlantı iste.
        </p>
      )}
      <form onSubmit={onSubmit} noValidate>
        <div className="fld">
          <label htmlFor="email">E-posta</label>
          <input id="email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </div>
        <div className="fld">
          <label htmlFor="password">Şifre</label>
          <input id="password" type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} />
        </div>
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        <button type="submit" className="btn btn-p btn-block" disabled={busy}>{busy ? "Giriş yapılıyor…" : "Giriş yap"}</button>
      </form>
      <p className="sub"><Link href="/sifremi-unuttum">Şifremi unuttum</Link></p>
      <p className="sub">Hesabın yok mu? <Link href="/uye-ol" className="lnk">Üye ol</Link></p>
    </div>
  );
}
