"use client";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";

type B = { user_id: string; name: string; blocked_at: string };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", dateStyle: "medium" });

export default function Blocks() {
  const [sb] = useState(() => createBrowserSupabase());
  const [rows, setRows] = useState<B[] | null>(null);
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState("");

  const load = useCallback(async () => {
    const r = await rpc<B[]>(sb, "my_blocks");
    if (r.error) { setErr(r.error); setRows([]); return; }
    setErr(""); setRows(Array.isArray(r.data) ? r.data : []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  async function unblock(id: string) {
    setBusy(id); setErr("");
    const r = await rpc(sb, "unblock_user", { p_user: id });
    setBusy("");
    if (r.error) return setErr(r.error);
    await load();
  }

  return (
    <div className="stack">
      <h1>Engellediklerim</h1>
      <p className="sub" style={{ marginTop: 0 }}>
        Engellediğin satıcıların ilanları senin ilan listelerinde görünmez ve ücretsiz ilanlarındaki iletişim bilgilerini sana gösteremezler.
        Açık artırma teklifleri ve açık artırma satışları etkilenmez. Bir satıcıyı engellemek için ilan sayfasındaki “Satıcıyı engelle” düğmesini kullan.
      </p>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ margin: 0 }}>Engellediğin kimse yok.</p></section>
      ) : (
        <div className="acc-list">
          {rows.map((b) => (
            <article key={b.user_id} className="acc-row">
              <div className="acc-row-main">
                <span className="acc-row-t">{b.name}</span>
                <div className="acc-row-s"><span>Engellendi: {dt.format(new Date(b.blocked_at))}</span></div>
              </div>
              <div className="acc-row-r">
                <div className="acc-row-b">
                  <button type="button" className="btn btn-o" onClick={() => unblock(b.user_id)} disabled={busy === b.user_id}>
                    {busy === b.user_id ? "Kaldırılıyor…" : "Engeli kaldır"}
                  </button>
                </div>
              </div>
            </article>
          ))}
        </div>
      )}
    </div>
  );
}
