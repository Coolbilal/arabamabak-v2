"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Modal, Msg, PageHead } from "@/components/ui";

type VType = { code: string; label: string };
type Item = { id: number; name: string; sort_order: number; is_active: boolean; vehicle_types: string[] };
type Group = { id: number; name: string; sort_order: number; is_active: boolean; items: Item[] };
type Edit = { kind: "group"; group: Group | null } | { kind: "item"; group: Group; item: Item | null };

export default function FeaturesPage() {
  const { sb, hasAct } = useAdmin();
  const canEdit = hasAct("catalog.feature.save");
  const [groups, setGroups] = useState<Group[] | null>(null);
  const [types, setTypes] = useState<VType[]>([]);
  const [q, setQ] = useState("");
  const [showPassive, setShowPassive] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [edit, setEdit] = useState<Edit | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<Group[]>(sb, "admin_features");
    if (r.error) setErr(r.error); else setGroups(r.data ?? []);
  }, [sb]);
  useEffect(() => {
    load();
    rpc<VType[]>(sb, "list_vehicle_types").then((r) => { if (r.data) setTypes(r.data); });
  }, [sb, load]);

  const typeLabel = (c: string) => types.find((t) => t.code === c)?.label ?? c;
  const norm = (s: string) => s.toLocaleLowerCase("tr");
  const needle = norm(q.trim());
  const shown = useMemo(() => (groups ?? []).map((g) => ({
    g, items: g.items.filter((i) => (showPassive || i.is_active) && (!needle || norm(i.name).includes(needle))),
  })).filter((x) => (showPassive || x.g.is_active) && (!needle || x.items.length > 0 || norm(x.g.name).includes(needle))), [groups, needle, showPassive]);

  async function toggleItem(g: Group, i: Item) {
    setErr(null); setOk(null);
    const r = await rpc(sb, "admin_save_feature", { p_id: i.id, p_group: g.id, p_name: i.name, p_sort: i.sort_order, p_active: !i.is_active, p_vehicle_types: i.vehicle_types });
    if (r.error) { setErr(r.error); return; }
    setOk(`${i.name} ${i.is_active ? "pasife alındı" : "aktif edildi"}.`); load();
  }
  async function toggleGroup(g: Group) {
    setErr(null); setOk(null);
    const r = await rpc(sb, "admin_save_feature_group", { p_id: g.id, p_name: g.name, p_sort: g.sort_order, p_active: !g.is_active });
    if (r.error) { setErr(r.error); return; }
    setOk(`${g.name} ${g.is_active ? "pasife alındı" : "aktif edildi"}.`); load();
  }
  const total = (groups ?? []).reduce((n, g) => n + g.items.length, 0);

  return (
    <>
      <PageHead title="Donanım ve özellik listesi"
        sub="İlan formundaki Donanım adımında çıkan seçenekler buradan yönetilir. Kayıtlar silinmez, pasife alınır (eski ilanlar bozulmasın). Boş araç sınıfı = tüm sınıflarda görünür." />
      <div className="filters">
        <input type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Donanım ya da grup ara" aria-label="Ara" />
        <label className="chk"><input type="checkbox" checked={showPassive} onChange={(e) => setShowPassive(e.target.checked)} /> Pasifleri göster</label>
        <span className="mute">{groups ? `${groups.length} grup, ${total} madde` : ""}</span>
        <span style={{ flex: 1 }} />
        {canEdit && <button type="button" className="btn btn-p" onClick={() => setEdit({ kind: "group", group: null })}>+ Grup ekle</button>}
      </div>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!groups && !err && <Loading />}
      {groups && shown.length === 0 && <Empty>Kayıt yok.</Empty>}
      {shown.map(({ g, items }) => (
        <div key={g.id} className="tcard ltable" style={{ marginBottom: 14, opacity: g.is_active ? 1 : 0.7 }}>
          <table>
            <colgroup><col /><col style={{ width: 230 }} /><col style={{ width: 70 }} /><col style={{ width: 90 }} /><col style={{ width: 190 }} /></colgroup>
            <thead>
              <tr>
                <th colSpan={2}>{g.name} {!g.is_active && <Badge tone="gray">Pasif</Badge>}</th>
                <th>Sıra {g.sort_order}</th>
                <th></th>
                <th>
                  {canEdit && (
                    <div className="qacts">
                      <button type="button" className="qb qb-o" onClick={() => setEdit({ kind: "group", group: g })}>Grubu düzenle</button>
                      <button type="button" className={"qb " + (g.is_active ? "qb-r" : "qb-g")} onClick={() => toggleGroup(g)}>{g.is_active ? "Pasife al" : "Aktif et"}</button>
                    </div>
                  )}
                </th>
              </tr>
            </thead>
            <tbody>
              {items.map((i) => (
                <tr key={i.id} className="lmain" style={{ cursor: "default" }}>
                  <td><b>{i.name}</b></td>
                  <td className="mute" title={i.vehicle_types.map(typeLabel).join(", ")}>{i.vehicle_types.length ? i.vehicle_types.map(typeLabel).join(", ") : "Tüm sınıflar"}</td>
                  <td>{i.sort_order}</td>
                  <td className="c-st">{i.is_active ? <Badge tone="green">Aktif</Badge> : <Badge tone="gray">Pasif</Badge>}</td>
                  <td className="c-act">
                    {canEdit && (
                      <div className="qacts">
                        <button type="button" className="qb qb-o" onClick={() => setEdit({ kind: "item", group: g, item: i })}>Düzenle</button>
                        <button type="button" className={"qb " + (i.is_active ? "qb-r" : "qb-g")} onClick={() => toggleItem(g, i)}>{i.is_active ? "Pasife al" : "Aktif et"}</button>
                      </div>
                    )}
                  </td>
                </tr>
              ))}
              {items.length === 0 && <tr><td colSpan={5} className="mute">Bu grupta madde yok.</td></tr>}
              {canEdit && (
                <tr><td colSpan={5}><button type="button" className="qb qb-n" onClick={() => setEdit({ kind: "item", group: g, item: null })}>+ {g.name} grubuna donanım ekle</button></td></tr>
              )}
            </tbody>
          </table>
        </div>
      ))}
      {edit && <EditDialog edit={edit} types={types} onClose={() => setEdit(null)} onSaved={(m) => { setEdit(null); setOk(m); load(); }} />}
    </>
  );
}

function EditDialog({ edit, types, onClose, onSaved }: { edit: Edit; types: VType[]; onClose: () => void; onSaved: (m: string) => void }) {
  const { sb } = useAdmin();
  const g = edit.kind === "group" ? edit.group : null;
  const it = edit.kind === "item" ? edit.item : null;
  const cur = g ?? it;
  const [name, setName] = useState(cur?.name ?? "");
  const [sort, setSort] = useState(String(cur?.sort_order ?? 0));
  const [active, setActive] = useState(cur?.is_active ?? true);
  const [vts, setVts] = useState<string[]>(it?.vehicle_types ?? []);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  async function save() {
    setBusy(true); setErr(null);
    const s = Number.parseInt(sort, 10) || 0;
    const r = edit.kind === "group"
      ? await rpc(sb, "admin_save_feature_group", { p_id: g?.id ?? null, p_name: name, p_sort: s, p_active: active })
      : await rpc(sb, "admin_save_feature", { p_id: it?.id ?? null, p_group: edit.group.id, p_name: name, p_sort: s, p_active: active, p_vehicle_types: vts });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    onSaved(`${name.trim()} kaydedildi.`);
  }
  const title = (cur ? "Düzenle" : "Ekle") + " · " + (edit.kind === "group" ? "Grup" : `Donanım (${edit.group.name})`);
  return (
    <Modal title={title} onClose={onClose}
      footer={<><button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy || !name.trim()} onClick={save}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <label className="fld"><span>Ad</span><input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} autoFocus /></label>
        <label className="fld"><span>Sıra (küçük olan önce)</span><input type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></label>
        {edit.kind === "item" && (
          <div className="fld"><span>Hangi araç sınıflarında görünsün? (hiçbiri seçilmezse hepsinde)</span>
            {types.map((t) => (
              <label key={t.code} className="chk"><input type="checkbox" checked={vts.includes(t.code)}
                onChange={(e) => setVts(e.target.checked ? [...vts, t.code] : vts.filter((x) => x !== t.code))} /> {t.label}</label>
            ))}
          </div>
        )}
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Aktif (ilan formunda görünür)</label>
      </div>
    </Modal>
  );
}
