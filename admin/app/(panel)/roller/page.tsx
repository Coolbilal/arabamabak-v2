"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { AREAS, LEVELS, rpc } from "@/lib/admin/api";
import { Msg, PageHead } from "@/components/ui";

type R = { id: string; name: string; description: string | null; is_super: boolean; staff_count: number; permissions: Record<string, string> };
type Edit = { id: string | null; name: string; description: string; perms: Record<string, string> };

export default function Roles() {
  const { sb, me } = useAdmin();
  const [rows, setRows] = useState<R[] | null>(null);
  const [edit, setEdit] = useState<Edit | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<R[]>(sb, "admin_list_roles");
    if (r.error) setMsg({ kind: "err", text: r.error }); else setRows(r.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  if (!me.is_super) return <Msg kind="err">Bu sayfa yalnızca süper yönetici içindir.</Msg>;

  async function save() {
    if (!edit) return;
    const r = await rpc(sb, "admin_save_role", { p_id: edit.id, p_name: edit.name, p_description: edit.description, p_perms: edit.perms });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "Rol kaydedildi." }); setEdit(null); await load();
  }
  async function del(r: R) {
    if (!window.confirm(`"${r.name}" rolü silinsin mi?`)) return;
    const x = await rpc(sb, "admin_delete_role", { p_id: r.id });
    if (x.error) return setMsg({ kind: "err", text: x.error });
    setMsg({ kind: "ok", text: "Rol silindi." }); await load();
  }

  return (
    <>
      <PageHead title="Roller ve yetkiler" sub="Her rol için alan alan yetki verilir: Görür < Düzenler < Onaylar. Süper yönetici her şeyi yapar ve değiştirilemez."
        right={<button type="button" className="btn btn-p" onClick={() => setEdit({ id: null, name: "", description: "", perms: {} })}>Yeni rol</button>} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {edit && (
        <section className="card">
          <h2>{edit.id ? "Rolü düzenle" : "Yeni rol"}</h2>
          <label className="fld"><span>Rol adı</span><input value={edit.name} maxLength={60} onChange={(e) => setEdit({ ...edit, name: e.target.value })} /></label>
          <label className="fld"><span>Açıklama</span><input value={edit.description} onChange={(e) => setEdit({ ...edit, description: e.target.value })} /></label>
          <table><thead><tr><th>Alan</th><th>Yetki</th></tr></thead><tbody>
            {AREAS.map((a) => (
              <tr key={a.key}><td><b>{a.label}</b><br /><small className="mute">{a.desc}</small></td><td>
                <select value={edit.perms[a.key] ?? "none"} onChange={(e) => setEdit({ ...edit, perms: { ...edit.perms, [a.key]: e.target.value } })}>
                  {LEVELS.map((l) => <option key={l.key} value={l.key}>{l.label}</option>)}
                </select></td></tr>
            ))}
          </tbody></table>
          <div className="row"><button type="button" className="btn btn-p" onClick={save}>Kaydet</button><button type="button" className="btn btn-o" onClick={() => setEdit(null)}>Vazgeç</button></div>
        </section>
      )}
      <div className="card"><table><thead><tr><th>Rol</th><th>Yetkiler</th><th>Personel</th><th /></tr></thead><tbody>
        {(rows ?? []).map((r) => (
          <tr key={r.id}>
            <td><strong>{r.name}</strong>{r.is_super && <span className="tag on">süper</span>}<br /><small className="mute">{r.description}</small></td>
            <td>{r.is_super ? "Tüm alanlarda tam yetki" : Object.keys(r.permissions).length === 0 ? "Yetki yok" :
              AREAS.filter((a) => r.permissions[a.key]).map((a) => `${a.label}: ${LEVELS.find((l) => l.key === r.permissions[a.key])?.label}`).join(" · ")}</td>
            <td>{r.staff_count}</td>
            <td>{!r.is_super && <div className="row">
              <button type="button" className="btn btn-o" onClick={() => setEdit({ id: r.id, name: r.name, description: r.description ?? "", perms: r.permissions })}>Düzenle</button>
              <button type="button" className="btn btn-o" onClick={() => del(r)}>Sil</button></div>}</td>
          </tr>
        ))}
      </tbody></table></div>
    </>
  );
}
