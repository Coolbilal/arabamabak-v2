"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type A = { id: number; at: string; action: string; entity: string | null; entity_id: string | null; old: unknown; new: unknown; actor: string; actor_id: string | null; code: string | null };
type Actor = { id: string; name: string };

// Denetim kaydı: kişi, tarih aralığı, işlem grubu ve metin (talep kodu, nesne numarası) süzgeci.
// Sunucu, yalnızca finans denetimi yetkisi olan kişiye finans kayıtlarını verir.
const GROUPS: { prefix: string; label: string; finance: boolean }[] = [
  { prefix: "", label: "Tümü", finance: true },
  { prefix: "finance.receipt", label: "Dekont (istek, yükleme, indirme, ret)", finance: true },
  { prefix: "finance.report", label: "Finans raporu (görme, CSV indirme)", finance: true },
  { prefix: "finance.expertise_report", label: "CEO ekspertiz ücret raporu", finance: true },
  { prefix: "expertise.guarantee", label: "Güvence bedeli (yatırıldı, iade)", finance: true },
  { prefix: "wallet.", label: "Cüzdan düzeltmeleri", finance: true },
  { prefix: "finance.guarantee", label: "IBAN görüntüleme", finance: true },
  { prefix: "setting", label: "Ayar değişiklikleri", finance: false },
  { prefix: "staff", label: "Personel", finance: false },
  { prefix: "role", label: "Roller", finance: false },
  { prefix: "listing", label: "İlanlar", finance: false },
];

export default function AuditBoard({ title, sub, financeOnly }: { title: string; sub: string; financeOnly?: boolean }) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<A[]>([]);
  const [actors, setActors] = useState<Actor[]>([]);
  const [prefix, setPrefix] = useState("");
  const [actor, setActor] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [q, setQ] = useState("");
  const [done, setDone] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [loaded, setLoaded] = useState(false);

  const load = useCallback(async (more: boolean, before: number | null) => {
    const r = await rpc<A[]>(sb, "admin_audit_search", {
      p_limit: 50, p_before: more ? before : null, p_action: prefix || null, p_actor: actor || null,
      p_from: from ? `${from}T00:00:00+03:00` : null,
      p_to: to ? new Date(new Date(`${to}T00:00:00+03:00`).getTime() + 86400000).toISOString() : null,
      p_q: q.trim() || null,
    });
    if (r.error) return setErr(r.error);
    setErr(null);
    const list = r.data ?? [];
    setRows((cur) => (more ? [...cur, ...list] : list));
    setDone(list.length < 50);
    setLoaded(true);
  }, [sb, prefix, actor, from, to, q]);
  useEffect(() => { void load(false, null); /* ilk açılış */ // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => { void rpc<Actor[]>(sb, "admin_audit_actors").then((r) => setActors(r.data ?? [])); }, [sb]);

  const groups = GROUPS.filter((g) => !financeOnly || g.finance);
  return (
    <>
      <PageHead title={title} sub={sub} />
      {err && <Msg kind="err">{err}</Msg>}
      <form className="card" onSubmit={(e) => { e.preventDefault(); void load(false, null); }}>
        <div className="grid2">
          <label className="fld"><span>İşlem grubu</span>
            <select value={prefix} onChange={(e) => setPrefix(e.target.value)}>
              {groups.map((g) => <option key={g.prefix} value={g.prefix}>{g.label}</option>)}
            </select></label>
          <label className="fld"><span>Kişi</span>
            <select value={actor} onChange={(e) => setActor(e.target.value)}>
              <option value="">Herkes</option>
              {actors.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select></label>
          <label className="fld"><span>Başlangıç günü</span><input type="date" value={from} onChange={(e) => setFrom(e.target.value)} /></label>
          <label className="fld"><span>Bitiş günü</span><input type="date" value={to} onChange={(e) => setTo(e.target.value)} /></label>
        </div>
        <label className="fld"><span>Talep kodu ya da nesne numarası (örn. EKS-AB12CD)</span>
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="EKS-…" /></label>
        <div className="row"><button type="submit" className="btn btn-p">Süz</button>
          <button type="button" className="btn btn-o" onClick={() => { setPrefix(""); setActor(""); setFrom(""); setTo(""); setQ(""); }}>Süzgeci temizle</button>
          <small className="mute">Süzgeçleri seçip "Süz" düğmesine bas.</small></div>
      </form>
      <div className="card"><table><thead><tr><th>Tarih</th><th>Kim</th><th>İşlem</th><th>Nesne</th><th>Ayrıntı</th></tr></thead><tbody>
        {rows.map((a) => (
          <tr key={a.id}>
            <td>{fmtDate(a.at)}</td><td>{a.actor}</td><td><code>{a.action}</code></td>
            <td>{a.code ? <b>{a.code}</b> : a.entity}{a.entity_id ? <><br /><small className="mute">{a.entity_id}</small></> : null}</td>
            <td>{a.old != null || a.new != null ? <small><code>{a.old != null ? JSON.stringify(a.old) + " → " : ""}{JSON.stringify(a.new)}</code></small> : ""}</td>
          </tr>
        ))}
      </tbody></table>
        {loaded && rows.length === 0 && <p className="sub">Bu süzgece uyan kayıt yok.</p>}
      </div>
      {!done && rows.length > 0 && <button type="button" className="btn btn-o" onClick={() => load(true, rows[rows.length - 1].id)}>Daha eski kayıtlar</button>}
    </>
  );
}
