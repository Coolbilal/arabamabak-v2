"use client";
import { useEffect, useState, type FormEvent } from "react";
import { rpc } from "@/lib/listing/api";
import { Nav } from "./Steps";
import type { Ctx } from "./types";

type Group = { id: number; name: string; items: { id: number; name: string }[] };

// ---------- 5) Donanım ve özellikler (isteğe bağlı) ----------
export function StepFeatures({ sb, d, patch, next, back }: Ctx) {
  const [groups, setGroups] = useState<Group[] | null>(null);
  const [sel, setSel] = useState<Set<number>>(new Set(d.featureIds));
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => { rpc<Group[]>(sb, "list_features", { p_vehicle_type: d.vehicleType }).then((r) => setGroups(r.data ?? [])); }, [sb, d.vehicleType]);

  const toggle = (id: number) => setSel((o) => { const n = new Set(o); if (n.has(id)) n.delete(id); else n.add(id); return n; });
  const setGroup = (g: Group, on: boolean) => setSel((o) => { const n = new Set(o); g.items.forEach((i) => (on ? n.add(i.id) : n.delete(i.id))); return n; });

  async function save(e: FormEvent) {
    e.preventDefault(); setErr(null); setBusy(true);
    const ids = Array.from(sel);
    const { error } = await rpc(sb, "set_listing_features", { p_id: d.id, p_ids: ids });
    setBusy(false);
    if (error) return setErr(error);
    patch({ featureIds: ids });
    next();
  }
  return (
    <form onSubmit={save} noValidate>
      <h2>Donanım ve özellikler</h2>
      <p className="sub" style={{ marginTop: 0 }}>Aracında olanları işaretle. Bu adım isteğe bağlı, istersen boş geçebilirsin. İşaretli donanım alıcıların ilanı karşılaştırmasına yardımcı olur.</p>
      {err && <div className="alert alert-err" role="alert">{err}</div>}
      {!groups ? <p>Yükleniyor…</p> : groups.map((g, i) => {
        const n = g.items.filter((x) => sel.has(x.id)).length;
        return (
          <details key={g.id} className="feat-grp" open={i === 0}>
            <summary><span>{g.name}{n > 0 && <span className="cnt">{n} seçili</span>}</span></summary>
            <div className="feat-body">
              <div className="feat-tools">
                <button type="button" className="linkbtn" onClick={() => setGroup(g, true)}>Hepsini seç</button>
                <button type="button" className="linkbtn" onClick={() => setGroup(g, false)}>Temizle</button>
              </div>
              <div className="feat-list">
                {g.items.map((x) => (
                  <label key={x.id} className="chk"><input type="checkbox" checked={sel.has(x.id)} onChange={() => toggle(x.id)} />{x.name}</label>
                ))}
              </div>
            </div>
          </details>
        );
      })}
      <p className="sub">Toplam {sel.size} donanım seçili.</p>
      <Nav busy={busy} back={back} />
    </form>
  );
}
