"use client";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";

type S = { verified: boolean; verified_at?: string; source?: string };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

export default function Identity() {
  const [s, setS] = useState<S | null>(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_identity_status");
    setS((r.data as S) ?? { verified: false });
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function verifyTest() {
    setBusy(true); setMsg(null);
    const r = await createBrowserSupabase().rpc("verify_identity_test");
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: "e-Devlet doğrulaması bu ortamda henüz etkin değil." });
    setMsg({ kind: "ok", text: "Kimliğin doğrulandı." });
    await load();
  }

  return (
    <div className="stack">
      <h1>Kimlik doğrulama (e-Devlet)</h1>
      <section className="card card-wide">
        {s === null ? <p>Yükleniyor…</p> : s.verified ? (
          <>
            <p className="alert alert-ok">Kimliğin doğrulandı{s.verified_at ? ` (${dt.format(new Date(s.verified_at))})` : ""}.</p>
            <p className="sub" style={{ marginTop: 0 }}>Bir kimlik yalnızca tek bireysel hesaba bağlanabilir. Doğrulama sonrası ad soyadın değiştirilemez.</p>
          </>
        ) : (
          <>
            <p className="alert alert-info">Kimliğin henüz doğrulanmadı. e-Devlet ile doğrulama, araç sorgulama (EİDS) ve ilan vermek için kullanılır.</p>
            <p className="sub" style={{ marginTop: 0 }}>Gerçek e-Devlet bağlantısı kurulduğunda bu sayfadaki düğme seni e-Devlet’e yönlendirecek. T.C. kimlik numaran sitede saklanmaz.</p>
            <button type="button" className="btn btn-n" onClick={verifyTest} disabled={busy}>{busy ? "Doğrulanıyor…" : "Kimliğimi doğrula (test)"}</button>
          </>
        )}
        {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status" style={{ marginTop: 12 }}>{msg.text}</p>}
      </section>
    </div>
  );
}
