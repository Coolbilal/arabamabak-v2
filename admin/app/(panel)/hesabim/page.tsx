"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { checkPassword } from "@/lib/admin/password";
import TotpEnroll from "@/components/TotpEnroll";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type F = { id: string; friendly_name?: string; created_at: string };

export default function Account() {
  const { sb, me } = useAdmin();
  const [pw1, setPw1] = useState("");
  const [pw2, setPw2] = useState("");
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [factors, setFactors] = useState<F[]>([]);
  const [adding, setAdding] = useState(false);
  const [busy, setBusy] = useState(false);

  const loadFactors = useCallback(async () => {
    const r = await sb.auth.mfa.listFactors();
    setFactors((r.data?.totp ?? []) as unknown as F[]);
  }, [sb]);
  useEffect(() => { void loadFactors(); }, [loadFactors]);

  async function changePw() {
    setMsg(null);
    const bad = checkPassword(pw1, me.username);
    if (bad) return setMsg({ kind: "err", text: bad });
    if (pw1 !== pw2) return setMsg({ kind: "err", text: "İki şifre aynı değil." });
    setBusy(true);
    const u = await sb.auth.updateUser({ password: pw1 });
    if (u.error) { setBusy(false); return setMsg({ kind: "err", text: u.error.message.includes("different") ? "Yeni şifre eskisiyle aynı olamaz." : "Şifre değiştirilemedi. Çıkış yapıp tekrar girerek dene." }); }
    await sb.rpc("admin_log_event", { p_action: "password.changed_by_self" });
    setBusy(false); setPw1(""); setPw2("");
    setMsg({ kind: "ok", text: "Şifren değiştirildi." });
  }
  async function remove(f: F) {
    if (factors.length <= 1) return setMsg({ kind: "err", text: "Son doğrulama cihazı silinemez; önce yenisini ekle." });
    if (!window.confirm("Bu doğrulama cihazı kaldırılsın mı?")) return;
    const r = await sb.auth.mfa.unenroll({ factorId: f.id });
    if (r.error) return setMsg({ kind: "err", text: "Cihaz kaldırılamadı." });
    await sb.rpc("admin_log_event", { p_action: "mfa.removed" });
    setMsg({ kind: "ok", text: "Cihaz kaldırıldı." }); await loadFactors();
  }

  return (
    <>
      <PageHead title="Hesabım" sub={`${me.full_name ?? ""} · ${me.username} · ${me.role_name}`} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      <section className="card">
        <h2>Şifremi değiştir</h2>
        <p className="sub">En az 12 karakter, harf ve rakam içermeli.</p>
        <div className="grid2">
          <label className="fld"><span>Yeni şifre</span><input type="password" autoComplete="new-password" value={pw1} onChange={(e) => setPw1(e.target.value)} /></label>
          <label className="fld"><span>Yeni şifre (tekrar)</span><input type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} /></label>
        </div>
        <button type="button" className="btn btn-p" disabled={busy || !pw1 || !pw2} onClick={changePw}>Şifreyi değiştir</button>
      </section>
      <section className="card">
        <h2>İki adımlı doğrulama cihazlarım</h2>
        <p className="sub">Girişte bu cihazlardaki doğrulayıcı uygulamanın kodu istenir. Telefon değişirse önce yenisini ekle, sonra eskisini kaldır.</p>
        <table><thead><tr><th>Cihaz</th><th>Eklenme</th><th /></tr></thead><tbody>
          {factors.map((f) => <tr key={f.id}><td>{f.friendly_name ?? "Doğrulayıcı uygulama"}</td><td>{fmtDate(f.created_at)}</td>
            <td><button type="button" className="btn btn-o" onClick={() => remove(f)}>Kaldır</button></td></tr>)}
        </tbody></table>
        {adding ? (
          <TotpEnroll onDone={async () => { setAdding(false); await sb.rpc("admin_log_event", { p_action: "mfa.enrolled" }); setMsg({ kind: "ok", text: "Yeni cihaz eklendi." }); await loadFactors(); }} onCancel={() => setAdding(false)} />
        ) : <button type="button" className="btn btn-p" onClick={() => setAdding(true)}>Yeni cihaz ekle</button>}
      </section>
    </>
  );
}
