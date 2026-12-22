"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type A = { id: number; at: string; action: string; entity: string | null; entity_id: string | null; old: unknown; new: unknown; actor: string };

export default function Audit() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<A[]>([]);
  const [action, setAction] = useState("");
  const [done, setDone] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [loaded, setLoaded] = useState(false);

  const load = useCallback(async (more: boolean, act: string, before: number | null) => {
    const r = await rpc<A[]>(sb, "admin_audit_list", { p_limit: 50, p_before: more ? before : null, p_action: act || null, p_actor: null });
    if (r.error) return setErr(r.error);
    const list = r.data ?? [];
    setRows((cur) => (more ? [...cur, ...list] : list));
    setDone(list.length < 50);
    setLoaded(true);
  }, [sb]);
  useEffect(() => { void load(false, "", null); }, [load]);

  return (
    <>
      <PageHead title="Denetim kaydı" sub="Yöneticilerin yaptığı önemli işlemler. Kayıtlar silinemez ve değiştirilemez." />
      {err && <Msg kind="err">{err}</Msg>}
      <form className="toolbar" onSubmit={(e) => { e.preventDefault(); void load(false, action, null); }}>
        <input placeholder="İşlem adı (örn. setting, staff, role)" value={action} onChange={(e) => setAction(e.target.value)} aria-label="İşlem adı" />
        <button type="submit" className="btn btn-o">Süz</button>
      </form>
      <div className="card"><table><thead><tr><th>Tarih</th><th>Kim</th><th>İşlem</th><th>Nesne</th><th>Değişiklik</th></tr></thead><tbody>
        {rows.map((a) => (
          <tr key={a.id}>
            <td>{fmtDate(a.at)}</td><td>{a.actor}</td><td><code>{a.action}</code></td>
            <td>{a.entity}{a.entity_id ? <><br /><small className="mute">{a.entity_id}</small></> : null}</td>
            <td>{a.old != null || a.new != null ? <small><code>{JSON.stringify(a.old)}</code> → <code>{JSON.stringify(a.new)}</code></small> : ""}</td>
          </tr>
        ))}
      </tbody></table>
        {loaded && rows.length === 0 && <p className="sub">Kayıt yok.</p>}
      </div>
      {!done && rows.length > 0 && <button type="button" className="btn btn-o" onClick={() => load(true, action, rows[rows.length - 1].id)}>Daha eski kayıtlar</button>}
    </>
  );
}
