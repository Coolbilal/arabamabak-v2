"use client";
import { useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

export default function Security() {
  const [pw, setPw] = useState("");
  const [pw2, setPw2] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);

  async function change(e: FormEvent) {
    e.preventDefault();
    setMsg(null);
    if (pw.length < 8) return setMsg({ kind: "err", text: "Şifre en az 8 karakter olmalı." });
    if (pw !== pw2) return setMsg({ kind: "err", text: "Şifreler aynı değil." });
    setBusy(true);
    const { error } = await createBrowserSupabase().auth.updateUser({ password: pw });
    setBusy(false);
    if (error) return setMsg({ kind: "err", text: error.message });
    setPw(""); setPw2("");
    setMsg({ kind: "ok", text: "Şifren değiştirildi." });
  }
  async function allOut() {
    await createBrowserSupabase().auth.signOut({ scope: "global" });
    window.location.assign("/giris");
  }

  return (
    <div className="stack">
      <h1>Güvenlik</h1>
      <section className="card card-wide">
        <h2>Şifre değiştir</h2>
        <form onSubmit={change} noValidate>
          <div className="fld"><label htmlFor="pw">Yeni şifre</label><input id="pw" type="password" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} /></div>
          <div className="fld"><label htmlFor="pw2">Yeni şifre (tekrar)</label><input id="pw2" type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} /></div>
          {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
          <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Kaydediliyor…" : "Şifreyi değiştir"}</button>
        </form>
      </section>
      <section className="card card-wide">
        <h2>Oturumlar</h2>
        <p className="sub" style={{ marginTop: 0 }}>Başka bir cihazda oturumun açık kalmışsa tüm cihazlardan çıkış yapabilirsin.</p>
        <button type="button" className="btn btn-o" onClick={allOut}>Tüm cihazlardan çıkış yap</button>
      </section>
    </div>
  );
}
