"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { staffEmail, type Me } from "@/lib/admin/api";
import { checkPassword } from "@/lib/admin/password";
import TotpEnroll from "@/components/TotpEnroll";
import { Msg } from "@/components/ui";
import LoginLogo from "@/components/LoginLogo";

type Step = "boot" | "creds" | "totp" | "enroll" | "newpass";

// Giriş: 1) kullanıcı adı + şifre  2) doğrulayıcı uygulama kodu (ilk girişte önce kurulum)  3) ilk girişte yeni şifre.
export default function LoginFlow() {
  const sb = useMemo(() => createBrowserSupabase(), []);
  const [step, setStep] = useState<Step>("boot");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const [factorId, setFactorId] = useState<string | null>(null);
  const [pw1, setPw1] = useState("");
  const [pw2, setPw2] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const fail = useCallback(async (text: string) => {
    await sb.auth.signOut();
    setErr(text); setStep("creds"); setPassword(""); setCode("");
  }, [sb]);

  // Oturumun hangi aşamada olduğuna bakıp doğru adıma götürür
  const proceed = useCallback(async () => {
    const { data: u } = await sb.auth.getUser();
    if (!u?.user) { setStep("creds"); return; }
    const aal = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
    if (aal.data?.currentLevel !== "aal2") {
      const f = await sb.auth.mfa.listFactors();
      const verified = (f.data?.totp ?? [])[0];
      if (verified) { setFactorId(verified.id); setStep("totp"); }
      else setStep("enroll");
      return;
    }
    const me = ((await sb.rpc("admin_me")).data ?? { is_staff: false }) as Me;
    if (!me.is_staff) { await fail("Bu hesap yönetim paneline girebilecek bir hesap değil."); return; }
    if (me.must_change_password) { setStep("newpass"); return; }
    await sb.rpc("admin_touch_login");
    window.location.assign("/");
  }, [sb, fail]);

  useEffect(() => { void proceed(); }, [proceed]);

  async function signIn() {
    setBusy(true); setErr(null);
    const { error } = await sb.auth.signInWithPassword({ email: staffEmail(username), password });
    setBusy(false);
    if (error) { setErr("Kullanıcı adı ya da şifre hatalı."); setPassword(""); return; }
    setPassword("");
    await proceed();
  }

  async function verifyCode() {
    if (!factorId) return;
    setBusy(true); setErr(null);
    const ch = await sb.auth.mfa.challenge({ factorId });
    if (ch.error || !ch.data) { setBusy(false); return setErr("Doğrulama başlatılamadı, tekrar dene."); }
    const v = await sb.auth.mfa.verify({ factorId, challengeId: ch.data.id, code: code.trim() });
    setBusy(false);
    if (v.error) { setCode(""); return setErr("Kod yanlış ya da süresi dolmuş."); }
    await proceed();
  }

  async function changePassword() {
    setErr(null);
    const bad = checkPassword(pw1, username || undefined);
    if (bad) return setErr(bad);
    if (pw1 !== pw2) return setErr("İki şifre aynı değil.");
    setBusy(true);
    const u = await sb.auth.updateUser({ password: pw1 });
    if (u.error) { setBusy(false); return setErr("Şifre değiştirilemedi: " + (u.error.message.includes("different") ? "yeni şifre eskisiyle aynı olamaz." : "tekrar dene.")); }
    const r = await sb.rpc("admin_password_changed");
    setBusy(false);
    if (r.error) return setErr("Şifre değişti ancak kayıt yapılamadı, çıkış yapıp tekrar gir.");
    await proceed();
  }

  return (
    <main className="loginwrap">
      <section className="logincard">
        <LoginLogo />
        <div className="brand big">arabamabak<span>.com</span><small>Yönetim paneli</small></div>
        {step === "boot" && <p className="sub">Yükleniyor…</p>}

        {step === "creds" && (
          <form className="stack" onSubmit={(e) => { e.preventDefault(); void signIn(); }}>
            <label className="fld"><span>Kullanıcı adı</span>
              <input autoComplete="username" autoCapitalize="none" spellCheck={false} value={username} onChange={(e) => setUsername(e.target.value)} required /></label>
            <label className="fld"><span>Şifre</span>
              <input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} required /></label>
            {err && <Msg kind="err">{err}</Msg>}
            <button type="submit" className="btn btn-p" disabled={busy || !username || !password}>Giriş yap</button>
            <p className="sub">Giriş iki adımlıdır: şifreden sonra telefonundaki doğrulayıcı uygulamanın kodu istenir.</p>
          </form>
        )}

        {step === "totp" && (
          <form className="stack" onSubmit={(e) => { e.preventDefault(); void verifyCode(); }}>
            <h2>İki adımlı doğrulama</h2>
            <p className="sub">Doğrulayıcı uygulamandaki 6 haneli kodu yaz.</p>
            <label className="fld"><span>Kod</span>
              <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} autoFocus value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))} /></label>
            {err && <Msg kind="err">{err}</Msg>}
            <div className="row">
              <button type="submit" className="btn btn-p" disabled={busy || code.length !== 6}>Doğrula</button>
              <button type="button" className="btn btn-o" onClick={() => fail("")}>Vazgeç</button>
            </div>
          </form>
        )}

        {step === "enroll" && (
          <div className="stack">
            <h2>İki adımlı doğrulamayı kur</h2>
            <p className="sub">Yönetim paneline yalnızca iki adımlı doğrulama ile girilir. Bir defa kuracaksın.</p>
            <TotpEnroll onDone={() => void proceed()} onCancel={() => fail("")} />
          </div>
        )}

        {step === "newpass" && (
          <form className="stack" onSubmit={(e) => { e.preventDefault(); void changePassword(); }}>
            <h2>Yeni şifre belirle</h2>
            <p className="sub">Hesabın geçici şifreyle açıldı. Devam etmek için kendi şifreni belirlemelisin (en az 12 karakter, harf ve rakam).</p>
            <label className="fld"><span>Yeni şifre</span>
              <input type="password" autoComplete="new-password" value={pw1} onChange={(e) => setPw1(e.target.value)} /></label>
            <label className="fld"><span>Yeni şifre (tekrar)</span>
              <input type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} /></label>
            {err && <Msg kind="err">{err}</Msg>}
            <button type="submit" className="btn btn-p" disabled={busy || !pw1 || !pw2}>Şifreyi kaydet</button>
          </form>
        )}
      </section>
    </main>
  );
}
