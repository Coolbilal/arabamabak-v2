"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Msg, PageHead } from "@/components/ui";

type M = { module: string; enabled: boolean; description: string | null };
const NAMES: Record<string, string> = {
  auction: "Açık artırma ve ilanlar", expertise: "Ekspertiz hizmeti", valet_application: "Vale başvurusu",
  dealer_application: "Bayi başvurusu", corporate: "Kurumsal üyelik",
};

export default function Modules() {
  const { sb, hasAct } = useAdmin();
  const [rows, setRows] = useState<M[] | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<M[]>(sb, "admin_list_modules");
    if (r.error) setMsg({ kind: "err", text: r.error }); else setRows(r.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  async function toggle(m: M) {
    const name = NAMES[m.module] ?? m.module;
    if (!window.confirm(`${name} modülü ${m.enabled ? "KAPATILSIN" : "AÇILSIN"} mı?`)) return;
    const r = await rpc(sb, "admin_set_module", { p_module: m.module, p_enabled: !m.enabled });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: `${name}: ${m.enabled ? "kapatıldı" : "açıldı"}.` });
    await load();
  }
  return (
    <>
      <PageHead title="Modül anahtarları" sub="Kapalı modül sitede ve sunucuda reddedilir. Ekspertiz il il ayrıca açılır (il anahtarları ekranı sonra)." />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {!rows && !msg && <p className="sub">Yükleniyor…</p>}
      <div className="card"><table><thead><tr><th>Modül</th><th>Durum</th><th /></tr></thead><tbody>
        {(rows ?? []).map((m) => (
          <tr key={m.module}>
            <td><strong>{NAMES[m.module] ?? m.module}</strong><br /><small className="mute">{m.description}</small></td>
            <td><span className={"tag " + (m.enabled ? "on" : "off")}>{m.enabled ? "Açık" : "Kapalı"}</span></td>
            <td><button type="button" className="btn btn-o" disabled={!hasAct("settings.module.set")} onClick={() => toggle(m)}>{m.enabled ? "Kapat" : "Aç"}</button></td>
          </tr>
        ))}
      </tbody></table></div>
    </>
  );
}
