"use client";
import Link from "next/link";
import { useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { authMessage } from "@/lib/auth/messages";
import { normalizePhone, passwordProblem, validEmail } from "@/lib/auth/validate";
import { DocLink, LegalCheckbox } from "@/components/LegalModal";

type Kind = "individual" | "corporate";

export default function SignupForm() {
  const [kind, setKind] = useState<Kind>("individual");
  const [fullName, setFullName] = useState("");
  const [email, setEmail] = useState("");
  const [phone, setPhone] = useState("");
  const [password, setPassword] = useState("");
  const [password2, setPassword2] = useState("");
  const [terms, setTerms] = useState(false);
  const [marketing, setMarketing] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [sent, setSent] = useState(false);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    if (fullName.trim().length < 3) return setErr("Ad soyadını yaz.");
    if (!validEmail(email)) return setErr("E-posta adresini kontrol et.");
    const normalized = normalizePhone(phone);
    if (!normalized) return setErr("Telefon numarası geçersiz. Örnek: 05XX XXX XX XX");
    const pw = passwordProblem(password);
    if (pw) return setErr(pw);
    if (password !== password2) return setErr("Şifreler aynı değil.");
    if (!terms) return setErr("Devam etmek için üyelik sözleşmesini ve KVKK aydınlatma metnini onaylaman gerekiyor.");

    setBusy(true);
    const target = kind === "corporate" ? "/kurumsal-basvuru" : "/hesabim";
    const { data, error } = await createBrowserSupabase().auth.signUp({
      email: email.trim(),
      password,
      options: {
        emailRedirectTo: `${window.location.origin}/auth/callback?next=${encodeURIComponent(target)}`,
        // Hesap türü ve yetki buradan alınmaz; sunucu yalnızca ad, telefon ve onayları okur.
        data: { full_name: fullName.trim(), phone: normalized, accepted_terms: true, accepted_kvkk: true, accepted_marketing: marketing, intent: kind },
      },
    });
    setBusy(false);
    if (error) return setErr(authMessage(error));
    if (data.session) return window.location.assign(target); // e-posta doğrulaması kapalıysa oturum hemen açılır
    setSent(true);
  }

  if (sent) {
    return (
      <div className="card">
        <h1>E-postanı kontrol et</h1>
        <p className="alert alert-ok" role="status">
          <strong>{email.trim()}</strong> adresine bir doğrulama bağlantısı gönderdik. Bağlantıya tıkladığında üyeliğin
          {kind === "corporate" ? " açılır ve kurumsal başvuru adımına geçersin." : " açılır."}
        </p>
        <p className="sub">Mesajı göremiyorsan gereksiz (spam) klasörüne bak. Bu e-posta ile zaten üyeysen <Link href="/giris" className="lnk">giriş yap</Link>.</p>
      </div>
    );
  }

  return (
    <div className="card">
      <h1>Üye ol</h1>
      <form onSubmit={onSubmit} noValidate>
        <fieldset className="kind">
          <legend>Üyelik türü</legend>
          <label className={kind === "individual" ? "opt on" : "opt"}>
            <input type="radio" name="kind" checked={kind === "individual"} onChange={() => setKind("individual")} />
            <span><strong>Bireysel</strong><small>Hemen aktif olur</small></span>
          </label>
          <label className={kind === "corporate" ? "opt on" : "opt"}>
            <input type="radio" name="kind" checked={kind === "corporate"} onChange={() => setKind("corporate")} />
            <span><strong>Kurumsal</strong><small>Önce üye olursun, sonra firma belgelerini yüklersin; admin onayından sonra aktif olur</small></span>
          </label>
        </fieldset>
        <div className="fld">
          <label htmlFor="fullName">{kind === "corporate" ? "Yetkili ad soyad" : "Ad soyad"}</label>
          <input id="fullName" autoComplete="name" value={fullName} onChange={(e) => setFullName(e.target.value)} />
        </div>
        <div className="fld">
          <label htmlFor="email">E-posta</label>
          <input id="email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </div>
        <div className="fld">
          <label htmlFor="phone">Telefon</label>
          <input id="phone" type="tel" inputMode="tel" autoComplete="tel" placeholder="05XX XXX XX XX" value={phone} onChange={(e) => setPhone(e.target.value)} />
          <small>Numaran ilan verirken ve masaya oturmadan önce doğrulanacak.</small>
        </div>
        <div className="fld">
          <label htmlFor="password">Şifre</label>
          <input id="password" type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} />
          <small>En az 8 karakter, en az bir harf ve bir rakam.</small>
        </div>
        <div className="fld">
          <label htmlFor="password2">Şifre (tekrar)</label>
          <input id="password2" type="password" autoComplete="new-password" value={password2} onChange={(e) => setPassword2(e.target.value)} />
        </div>
        <LegalCheckbox docs={[{ code: "terms", title: "Üyelik sözleşmesi" }, { code: "kvkk", title: "KVKK aydınlatma metni" }]} checked={terms} onChange={setTerms}>
          {(open) => <><DocLink code="terms" open={open}>Üyelik sözleşmesini</DocLink> ve <DocLink code="kvkk" open={open}>KVKK aydınlatma metnini</DocLink> okudum, kabul ediyorum.</>}
        </LegalCheckbox>
        <label className="chk">
          <input type="checkbox" checked={marketing} onChange={(e) => setMarketing(e.target.checked)} />
          <span>Kampanya ve duyuru iletileri almak istiyorum. (isteğe bağlı)</span>
        </label>
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        <button type="submit" className="btn btn-p btn-block" disabled={busy}>{busy ? "Üyelik oluşturuluyor…" : "Üye ol"}</button>
      </form>
      <p className="sub">Zaten üye misin? <Link href="/giris" className="lnk">Giriş yap</Link></p>
    </div>
  );
}
