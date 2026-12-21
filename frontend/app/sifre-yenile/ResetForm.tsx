"use client";
import Link from "next/link";
import { useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { authMessage } from "@/lib/auth/messages";
import { passwordProblem } from "@/lib/auth/validate";

export default function ResetForm() {
  const [ready, setReady] = useState<"loading" | "yes" | "no">("loading");
  const [password, setPassword] = useState("");
  const [password2, setPassword2] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [done, setDone] = useState(false);

  useEffect(() => {
    createBrowserSupabase().auth.getSession().then(({ data }) => setReady(data.session ? "yes" : "no"));
  }, []);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    const pw = passwordProblem(password);
    if (pw) return setErr(pw);
    if (password !== password2) return setErr("Şifreler aynı değil.");
    setBusy(true);
    const { error } = await createBrowserSupabase().auth.updateUser({ password });
    setBusy(false);
    if (error) return setErr(authMessage(error));
    setDone(true);
  }

  if (ready === "loading") return <div className="card"><p className="sub">Yükleniyor…</p></div>;
  if (ready === "no") {
    return (
      <div className="card">
        <h1>Bağlantı geçersiz</h1>
        <p className="alert alert-info">Şifre yenileme bağlantısı geçersiz ya da süresi dolmuş. Yeni bir bağlantı iste.</p>
        <p className="sub"><Link href="/sifremi-unuttum" className="lnk">Yeni bağlantı iste</Link></p>
      </div>
    );
  }
  if (done) {
    return (
      <div className="card">
        <h1>Şifren güncellendi</h1>
        <p className="alert alert-ok" role="status">Yeni şifrenle giriş yapabilirsin.</p>
        <p className="sub"><Link href="/hesabim" className="lnk">Hesabıma git</Link></p>
      </div>
    );
  }
  return (
    <div className="card">
      <h1>Yeni şifre belirle</h1>
      <form onSubmit={onSubmit} noValidate>
        <div className="fld">
          <label htmlFor="password">Yeni şifre</label>
          <input id="password" type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} />
          <small>En az 8 karakter, en az bir harf ve bir rakam.</small>
        </div>
        <div className="fld">
          <label htmlFor="password2">Yeni şifre (tekrar)</label>
          <input id="password2" type="password" autoComplete="new-password" value={password2} onChange={(e) => setPassword2(e.target.value)} />
        </div>
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        <button type="submit" className="btn btn-p btn-block" disabled={busy}>{busy ? "Kaydediliyor…" : "Şifreyi kaydet"}</button>
      </form>
    </div>
  );
}
