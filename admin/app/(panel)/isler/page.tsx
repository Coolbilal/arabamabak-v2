"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type J = { id: number; job: string; at: string; ok: boolean; detail: unknown };

export default function Jobs() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<J[] | null>(null);
  const [onlyFailed, setOnlyFailed] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<J[]>(sb, "admin_job_log", { p_limit: 100, p_only_failed: onlyFailed });
    if (r.error) setErr(r.error); else setRows(r.data ?? []);
  }, [sb, onlyFailed]);
  useEffect(() => { void load(); }, [load]);
  return (
    <>
      <PageHead title="Zamanlanmış işler" sub="Açık artırma yaşam döngüsü, ilan süresi, para tutarlılık kontrolü, bildirimler. Hata olursa kırmızı görünür." />
      {err && <Msg kind="err">{err}</Msg>}
      <div className="toolbar">
        <label className="chk"><input type="checkbox" checked={onlyFailed} onChange={(e) => setOnlyFailed(e.target.checked)} /> Yalnızca hatalılar</label>
        <button type="button" className="btn btn-o" onClick={load}>Yenile</button>
      </div>
      <div className="card"><table><thead><tr><th>Tarih</th><th>İş</th><th>Sonuç</th><th>Ayrıntı</th></tr></thead><tbody>
        {(rows ?? []).map((j) => (
          <tr key={j.id}><td>{fmtDate(j.at)}</td><td><code>{j.job}</code></td>
            <td><span className={"tag " + (j.ok ? "on" : "off")}>{j.ok ? "Başarılı" : "Hata"}</span></td>
            <td><small><code>{j.detail ? JSON.stringify(j.detail) : ""}</code></small></td></tr>
        ))}
      </tbody></table>{rows && rows.length === 0 && <p className="sub">Kayıt yok.</p>}</div>
    </>
  );
}
