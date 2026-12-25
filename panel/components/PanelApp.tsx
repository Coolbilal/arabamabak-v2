"use client";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { partnerEmail, rpc, type Job, type Me } from "@/lib/api";
import { checkPassword } from "@/lib/password";
import JobDetail from "./JobDetail";
import JobList from "./JobList";

type Phase = "loading" | "login" | "change" | "denied" | "ready";

// Vale ve bayi paneli: giriş (kullanıcı adı + şifre) → ilk girişte şifre değişimi → işler
export default function PanelApp() {
  const [sb] = useState(() => createBrowserSupabase());
  const [phase, setPhase] = useState<Phase>("loading");
  const [me, setMe] = useState<Me | null>(null);
  const [jobs, setJobs] = useState<Job[] | null>(null);
  const [openId, setOpenId] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  const boot = useCallback(async () => {
    const { data } = await sb.auth.getSession();
    if (!data.session) return setPhase("login");
    const r = await rpc<Me>(sb, "partner_me");
    if (r.error || !r.data || r.data.role === "none") return setPhase("denied");
    setMe(r.data);
    setPhase(r.data.must_change_password ? "change" : "ready");
  }, [sb]);
  useEffect(() => { void boot(); }, [boot]);

  const loadJobs = useCallback(async () => {
    const r = await rpc<Job[]>(sb, "partner_jobs");
    if (r.error) return setErr(r.error);
    setErr(null); setJobs(r.data ?? []);
  }, [sb]);
  useEffect(() => {
    if (phase !== "ready") return;
    void loadJobs();
    const t = setInterval(loadJobs, 20000);
    return () => clearInterval(t);
  }, [phase, loadJobs]);

  async function logout() { await sb.auth.signOut(); setMe(null); setJobs(null); setOpenId(null); setPhase("login"); }

  if (phase === "loading") return <main><p>Yükleniyor…</p></main>;
  if (phase === "login") return <main><Login onDone={boot} /></main>;
  if (phase === "denied") return (
    <main><section className="card"><h2>Erişim yok</h2><p>Bu hesap vale ya da bayi hesabı değil veya pasife alınmış.</p>
      <button type="button" className="btn" onClick={logout}>Çıkış</button></section></main>
  );
  if (phase === "change") return <main><ChangePassword username={me?.username} onDone={boot} /></main>;

  const open = jobs?.find((j) => j.id === openId) ?? null;
  return (
    <>
      <header className="top">
        <span><b>arabamabak.com</b> · {me?.role === "valet" ? "Vale" : "Bayi"}: {me?.name}</span>
        <button type="button" className="btn" onClick={logout}>Çıkış</button>
      </header>
      <main>
        {err && <p className="alert alert-err" role="alert">{err}</p>}
        {open ? <JobDetail job={open} onBack={() => setOpenId(null)} onChanged={loadJobs} /> : <JobList jobs={jobs} onOpen={setOpenId} />}
      </main>
    </>
  );
}

function Login({ onDone }: { onDone: () => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [u, setU] = useState(""); const [p, setP] = useState("");
  const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  async function go(e: FormEvent) {
    e.preventDefault(); setBusy(true); setErr(null);
    const { error } = await sb.auth.signInWithPassword({ email: partnerEmail(u), password: p });
    setBusy(false);
    if (error) return setErr("Kullanıcı adı ya da şifre hatalı.");
    onDone();
  }
  return (
    <form className="card" onSubmit={go}>
      <h2>İş ortakları paneli</h2>
      <p className="mute">Vale ve bayi girişi. Kullanıcı adını ve şifreni yönetim sana verdi.</p>
      <label className="fld"><span>Kullanıcı adı</span><input value={u} onChange={(e) => setU(e.target.value)} autoComplete="username" autoCapitalize="none" required /></label>
      <label className="fld"><span>Şifre</span><input type="password" value={p} onChange={(e) => setP(e.target.value)} autoComplete="current-password" required /></label>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      <button type="submit" className="btn btn-p" disabled={busy || !u || !p}>{busy ? "Giriş yapılıyor…" : "Giriş yap"}</button>
    </form>
  );
}

function ChangePassword({ username, onDone }: { username?: string; onDone: () => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [a, setA] = useState(""); const [b, setB] = useState("");
  const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  async function go(e: FormEvent) {
    e.preventDefault(); setErr(null);
    const bad = checkPassword(a, username);
    if (bad) return setErr(bad);
    if (a !== b) return setErr("Şifreler aynı değil.");
    setBusy(true);
    const u = await sb.auth.updateUser({ password: a });
    if (u.error) { setBusy(false); return setErr("Şifre değiştirilemedi: " + u.error.message); }
    const r = await rpc(sb, "partner_password_changed");
    setBusy(false);
    if (r.error) return setErr(r.error);
    onDone();
  }
  return (
    <form className="card" onSubmit={go}>
      <h2>Yeni şifre belirle</h2>
      <p className="mute">İlk giriş: sana verilen geçici şifreyi kendi şifrenle değiştirmen gerekiyor. En az 12 karakter, en az bir harf ve bir rakam.</p>
      <label className="fld"><span>Yeni şifre</span><input type="password" value={a} onChange={(e) => setA(e.target.value)} autoComplete="new-password" required /></label>
      <label className="fld"><span>Yeni şifre (tekrar)</span><input type="password" value={b} onChange={(e) => setB(e.target.value)} autoComplete="new-password" required /></label>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Kaydediliyor…" : "Şifreyi değiştir"}</button>
    </form>
  );
}
