"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { fmtMoney } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs, fmtDate } from "@/components/ui";

type Pkg = { id: string; name: string; description: string; price: number; is_default: boolean; is_active: boolean; sort_order: number; used: number; item_ids?: string[] };
type ItemGroup = { id: string; name: string; sort_order: number; is_active: boolean; items: { id: string; name: string; sort_order: number; is_active: boolean; packages?: number }[] };
type Setting = { key: string; value: unknown; value_type: string; description: string; updated_at: string; editable: boolean };
type City = { city_id: number; city: string; enabled: boolean; valets: number; dealers: number };
type Dist = { a: number; a_name: string; b: number; b_name: string; km: number; updated_at: string };
type Firm = { id: string; kind: string; name: string; city_id: number; city: string; district: string | null; address: string | null; phone: string | null; contact_name: string | null; is_active: boolean; open_jobs: number; jobs_total: number };

export default function EkspertizAyarlari() {
  const { hasAct } = useAdmin();
  const [tab, setTab] = useState("pkg");
  return (
    <>
      <PageHead title="Ekspertiz ayarları" sub="Paketler ve fiyatlar, paket içerikleri, fiyat yöntemi ve randevu ayarları, il anahtarları, mesafe tablosu ve anlaşmalı firmalar." />
      <Tabs value={tab} onChange={setTab} items={[
        { key: "pkg", label: "Paketler ve fiyat" }, { key: "items", label: "Paket içerikleri" }, { key: "form", label: "Araç Durum Formu" }, { key: "set", label: "Fiyat yöntemi ve ayarlar" }, { key: "city", label: "İl anahtarları" },
        { key: "dist", label: "Mesafe tablosu" }, { key: "firm", label: "Anlaşmalı firmalar" }]} />
      {tab === "pkg" && <Packages edit={hasAct("expertise.settings.package")} />}
      {tab === "items" && <Items edit={hasAct("expertise.settings.items")} />}
      {tab === "form" && <Items edit={hasAct("expertise.settings.items")} form />}
      {tab === "set" && <Settings />}
      {tab === "city" && <Cities edit={hasAct("expertise.settings.city_service")} />}
      {tab === "dist" && <Distances edit={hasAct("expertise.settings.distance")} />}
      {tab === "firm" && <Firms edit={hasAct("dealer.firm_save")} />}
    </>
  );
}

/* ---------- Paketler ---------- */
function Packages({ edit }: { edit: boolean }) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Pkg[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Partial<Pkg> | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<Pkg[]>(sb, "admin_expertise_packages");
    if (r.error) return setErr(r.error); setErr(null); setRows(r.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  async function quickToggle(p: Pkg) {
    setErr(null); setOk(null); setBusyId(p.id);
    const r = await rpc(sb, "admin_save_expertise_package", { p_id: p.id, p_name: p.name, p_description: p.description ?? "", p_price: p.price, p_active: !p.is_active, p_sort: p.sort_order, p_make_default: false });
    setBusyId(null);
    if (r.error) return setErr(r.error);
    setOk(`${p.name} paketi ${p.is_active ? "kapatıldı" : "açıldı"}.`); await load();
  }
  return (
    <>
      {err && <Msg kind="err">{err}</Msg>}{ok && <Msg kind="ok">{ok}</Msg>}
      <p className="mute">Kullanıcı tek bir "hizmet bedeli" görür; vale ve bayi kalemleri görünmez. Standart paket her zaman vardır, seçim yapılmazsa o uygulanır. Paketler silinmez, kapatılır.</p>
      {edit && <p><button type="button" className="btn btn-p" onClick={() => setDlg({ is_active: true, price: 0, sort_order: 100 })}>+ Yeni paket</button></p>}
      {!rows ? <Loading /> : rows.length === 0 ? <Empty>Paket yok.</Empty> : (
        <div className="tcard ltable ltable-auto"><table>
          <thead><tr><th>Paket</th><th>Açıklama</th><th>İçerik</th><th className="num">Fiyat</th><th>Durum</th><th className="num">Kullanım</th><th></th></tr></thead>
          <tbody>{rows.map((p) => (
            <tr key={p.id} className="lmain">
              <td><b>{p.name}</b> {p.is_default && <Badge tone="navy">Standart</Badge>}<br /><small className="mute">Sıra {p.sort_order}</small></td>
              <td>{p.description || <span className="mute">-</span>}</td>
              <td>{(p.item_ids?.length ?? 0) > 0 ? `${p.item_ids!.length} madde` : <span className="mute">Seçilmedi</span>}</td>
              <td className="num">{fmtMoney(p.price)}</td>
              <td>{p.is_active ? <Badge tone="green">Açık</Badge> : <Badge tone="gray">Kapalı</Badge>}</td>
              <td className="num">{p.used}</td>
              <td className="c-act">{edit && <div className="qacts">
                {!p.is_default && <button type="button" className={`qb ${p.is_active ? "qb-r" : "qb-g"}`} disabled={busyId === p.id} onClick={() => quickToggle(p)}>{p.is_active ? "Kapat" : "Aç"}</button>}
                <button type="button" className="qb qb-o" onClick={() => setDlg(p)}>Düzenle</button></div>}</td>
            </tr>))}</tbody></table></div>)}
      {dlg && <PkgDialog p={dlg} onClose={() => setDlg(null)} onDone={async (t) => { setDlg(null); setOk(t); await load(); }} />}
    </>
  );
}
function PkgDialog({ p, onClose, onDone }: { p: Partial<Pkg>; onClose: () => void; onDone: (t: string) => void }) {
  const { sb } = useAdmin();
  const [name, setName] = useState(p.name ?? ""); const [desc, setDesc] = useState(p.description ?? "");
  const [price, setPrice] = useState(String(p.price ?? 0)); const [sort, setSort] = useState(String(p.sort_order ?? 100));
  const [active, setActive] = useState(p.is_active ?? true); const [def, setDef] = useState(false);
  const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  const [groups, setGroups] = useState<ItemGroup[] | null>(null);
  const [sel, setSel] = useState<Set<string>>(new Set(p.item_ids ?? []));
  useEffect(() => {
    rpc<ItemGroup[]>(sb, "admin_expertise_items").then((r) => { if (r.error) setErr(r.error); else setGroups((r.data ?? []).filter((g) => g.is_active)); });
  }, [sb]);
  const bad = name.trim().length < 2 || !(Number(price) >= 0) || price === "";
  function toggle(id: string) { setSel((o) => { const n = new Set(o); if (n.has(id)) n.delete(id); else n.add(id); return n; }); }
  function toggleGroup(g: ItemGroup, on: boolean) {
    setSel((o) => { const n = new Set(o); g.items.filter((i) => i.is_active).forEach((i) => (on ? n.add(i.id) : n.delete(i.id))); return n; });
  }
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc<string>(sb, "admin_save_expertise_package", { p_id: p.id ?? null, p_name: name, p_description: desc, p_price: Number(price), p_active: active, p_sort: Number(sort) || 100, p_make_default: def });
    if (r.error) { setBusy(false); return setErr(r.error); }
    if (groups) {
      // Listede görünmeyen (pasif) maddeler pakette kalır; yalnızca görünenler kutucuğa göre belirlenir
      const visible = new Set(groups.flatMap((g) => g.items.filter((i) => i.is_active).map((i) => i.id)));
      const keep = (p.item_ids ?? []).filter((id) => !visible.has(id));
      const r2 = await rpc(sb, "admin_set_package_items", { p_package: (r.data as string) ?? p.id, p_item_ids: [...keep, ...[...sel].filter((id) => visible.has(id))] });
      if (r2.error) { setBusy(false); return setErr("Paket kaydedildi ama içerik kaydedilemedi: " + r2.error); }
    }
    setBusy(false); onDone("Paket kaydedildi.");
  }
  return (
    <Modal title={p.id ? "Paketi düzenle" : "Yeni paket"} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={bad || busy} onClick={go}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      <div className="stack">
        <label className="fld"><span>Paket adı</span><input value={name} onChange={(e) => setName(e.target.value)} autoFocus /></label>
        <label className="fld"><span>Açıklama (kullanıcı görür)</span><textarea rows={3} value={desc} onChange={(e) => setDesc(e.target.value)} /></label>
        <div className="grid2">
          <label className="fld"><span>Fiyat (₺)</span><input type="number" min={0} step="0.01" value={price} onChange={(e) => setPrice(e.target.value)} /></label>
          <label className="fld"><span>Sıra</span><input type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></label>
        </div>
        <label className="chk"><input type="checkbox" checked={active} disabled={p.is_default} onChange={(e) => setActive(e.target.checked)} /> Açık (kullanıcı seçebilir)</label>
        {!p.is_default && <label className="chk"><input type="checkbox" checked={def} onChange={(e) => setDef(e.target.checked)} /> Standart paket yap</label>}
        <div className="fld"><span>Paket içeriği (kullanıcı pakette bunları görür)</span>
          {!groups ? <Loading /> : groups.length === 0 ? <p className="mute" style={{ margin: 0 }}>Henüz içerik maddesi yok. Önce "Paket içerikleri" sekmesinden ekle.</p> : (
            <div className="stack" style={{ maxHeight: 280, overflow: "auto", border: "1px solid #CFCABB", borderRadius: 8, padding: 10 }}>
              {groups.map((g) => { const act = g.items.filter((i) => i.is_active); if (!act.length) return null; const all = act.every((i) => sel.has(i.id));
                return (<div key={g.id}>
                  <label className="chk"><input type="checkbox" checked={all} onChange={(e) => toggleGroup(g, e.target.checked)} /> <b>{g.name}</b> <small className="mute">({act.filter((i) => sel.has(i.id)).length}/{act.length})</small></label>
                  <div style={{ paddingLeft: 24 }}>{act.map((i) => (
                    <label key={i.id} className="chk" style={{ display: "flex" }}><input type="checkbox" checked={sel.has(i.id)} onChange={() => toggle(i.id)} /> {i.name}</label>))}</div>
                </div>); })}
            </div>)}
          <small className="mute">{sel.size} madde seçili</small>
        </div>
        {err && <Msg kind="err">{err}</Msg>}
      </div>
    </Modal>
  );
}

/* ---------- Paket içerikleri ---------- */
function Items({ edit, form }: { edit: boolean; form?: boolean }) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<ItemGroup[] | null>(null);
  const [err, setErr] = useState<string | null>(null); const [ok, setOk] = useState<string | null>(null);
  const [gd, setGd] = useState<Partial<ItemGroup> | null>(null);
  const [idlg, setIdlg] = useState<{ group: ItemGroup; item?: ItemGroup["items"][number] } | null>(null);
  const [showOff, setShowOff] = useState(false);
  const load = useCallback(async () => {
    const r = await rpc<ItemGroup[]>(sb, form ? "admin_form_items" : "admin_expertise_items");
    if (r.error) return setErr(r.error); setErr(null); setRows(r.data ?? []);
  }, [sb, form]);
  useEffect(() => { void load(); }, [load]);
  async function setItemActive(g: ItemGroup, i: ItemGroup["items"][number], a: boolean) {
    const r = await rpc(sb, form ? "admin_save_form_item" : "admin_save_expertise_item", { p_id: i.id, p_group: g.id, p_name: i.name, p_sort: i.sort_order, p_active: a });
    if (r.error) return setErr(r.error); setOk(a ? "Madde açıldı." : "Madde kapatıldı."); await load();
  }
  return (
    <>
      {err && <Msg kind="err">{err}</Msg>}{ok && <Msg kind="ok">{ok}</Msg>}
      {form ? <p className="mute">Araç Durum Formu: araç alınmadan önce araç sahibine (ya da vale/bayi aracılığıyla) doldurulup <b>ıslak imzayla</b> imzalatılan beyan formundaki maddeler. Vale ve bayi panelinde bu maddeler işaretlenir; ekspertiz sonucunda beyandan farklı çıkanlar bu maddelerle eşleştirilir. Boş formu yazdırmak için sitedeki /ekspertiz-formu sayfası kullanılır. Maddeler silinmez, kapatılır.</p> :
      <p className="mute">Burada ekspertizde bakılan maddeleri grup grup tanımlarsın. Paketi eklerken ya da düzenlerken bu listeden kutucukla seçersin; kullanıcı paket kartında seçili maddeleri görür. Maddeler silinmez, kapatılır (kapalı madde kullanıcıya görünmez).</p>}
      <div className="filters">
        {edit && <button type="button" className="btn btn-p" onClick={() => setGd({ is_active: true, sort_order: 100 })}>+ Yeni grup</button>}
        <label className="chk"><input type="checkbox" checked={showOff} onChange={(e) => setShowOff(e.target.checked)} /> Kapalıları göster</label>
      </div>
      {!rows ? <Loading /> : rows.length === 0 ? <Empty>Henüz grup yok. "Yeni grup" ile başla (örn. Motor ve mekanik).</Empty> : rows.filter((g) => showOff || g.is_active).map((g) => (
        <div key={g.id} className="tcard" style={{ marginBottom: 14 }}>
          <div className="row" style={{ justifyContent: "space-between", padding: "10px 12px" }}>
            <span><b>{g.name}</b> {!g.is_active && <Badge tone="gray">Kapalı</Badge>} <small className="mute">Sıra {g.sort_order} · {g.items.length} madde</small></span>
            {edit && <span className="qacts">
              <button type="button" className="qb qb-o" onClick={() => setGd(g)}>Grubu düzenle</button>
              <button type="button" className="qb qb-g" onClick={() => setIdlg({ group: g })}>+ Madde ekle</button></span>}
          </div>
          <div className="ltable ltable-auto"><table><tbody>
            {g.items.filter((i) => showOff || i.is_active).map((i) => (
              <tr key={i.id} className="lmain">
                <td>{i.name} {!i.is_active && <Badge tone="gray">Kapalı</Badge>}</td>
                <td className="num">{!form && <small className="mute">{i.packages ?? 0} pakette</small>}</td>
                <td className="num"><small className="mute">Sıra {i.sort_order}</small></td>
                <td className="c-act">{edit && <div className="qacts">
                  <button type="button" className="qb qb-o" onClick={() => setIdlg({ group: g, item: i })}>Düzenle</button>
                  <button type="button" className="qb qb-n" onClick={() => setItemActive(g, i, !i.is_active)}>{i.is_active ? "Kapat" : "Aç"}</button></div>}</td>
              </tr>))}
            {g.items.length === 0 && <tr><td className="mute">Bu grupta madde yok.</td></tr>}
          </tbody></table></div>
        </div>))}
      {gd && <GroupDialog form={form} g={gd} onClose={() => setGd(null)} onDone={async (t) => { setGd(null); setOk(t); await load(); }} />}
      {idlg && <ItemDialog form={form} groups={rows ?? []} start={idlg} onClose={() => setIdlg(null)} onDone={async (t) => { setIdlg(null); setOk(t); await load(); }} />}
    </>
  );
}
function GroupDialog({ g, form, onClose, onDone }: { g: Partial<ItemGroup>; form?: boolean; onClose: () => void; onDone: (t: string) => void }) {
  const { sb } = useAdmin();
  const [name, setName] = useState(g.name ?? ""); const [sort, setSort] = useState(String(g.sort_order ?? 100)); const [active, setActive] = useState(g.is_active ?? true);
  const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, form ? "admin_save_form_group" : "admin_save_expertise_item_group", { p_id: g.id ?? null, p_name: name, p_sort: Number(sort) || 100, p_active: active });
    setBusy(false); if (r.error) return setErr(r.error); onDone("Grup kaydedildi.");
  }
  return (
    <Modal title={g.id ? "Grubu düzenle" : "Yeni grup"} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={busy || name.trim().length < 2} onClick={go}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      <div className="stack">
        <label className="fld"><span>Grup adı</span><input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} autoFocus /></label>
        <label className="fld"><span>Sıra</span><input type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></label>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Açık</label>
        {err && <Msg kind="err">{err}</Msg>}
      </div>
    </Modal>
  );
}
function ItemDialog({ groups, start, form, onClose, onDone }: { groups: ItemGroup[]; form?: boolean; start: { group: ItemGroup; item?: ItemGroup["items"][number] }; onClose: () => void; onDone: (t: string) => void }) {
  const { sb } = useAdmin();
  const it = start.item;
  const [group, setGroup] = useState(start.group.id); const [name, setName] = useState(it?.name ?? "");
  const [sort, setSort] = useState(String(it?.sort_order ?? 100)); const [active, setActive] = useState(it?.is_active ?? true);
  const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, form ? "admin_save_form_item" : "admin_save_expertise_item", { p_id: it?.id ?? null, p_group: group, p_name: name, p_sort: Number(sort) || 100, p_active: active });
    setBusy(false); if (r.error) return setErr(r.error); onDone("Madde kaydedildi.");
  }
  return (
    <Modal title={it ? "Maddeyi düzenle" : "Yeni madde"} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={busy || name.trim().length < 2} onClick={go}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      <div className="stack">
        <label className="fld"><span>Grup</span><select value={group} onChange={(e) => setGroup(e.target.value)}>
          {groups.filter((g) => g.is_active || g.id === group).map((g) => <option key={g.id} value={g.id}>{g.name}</option>)}</select></label>
        <label className="fld"><span>Madde adı</span><input value={name} maxLength={120} onChange={(e) => setName(e.target.value)} autoFocus placeholder="Örn. Fren diski ve balata kontrolü" /></label>
        <label className="fld"><span>Sıra</span><input type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></label>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Açık</label>
        {err && <Msg kind="err">{err}</Msg>}
      </div>
    </Modal>
  );
}

/* ---------- Fiyat yöntemi ve ayarlar ---------- */
function Settings() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Setting[] | null>(null);
  const [draft, setDraft] = useState<Record<string, string>>({});
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const load = useCallback(async () => {
    const r = await rpc<Setting[]>(sb, "admin_list_settings");
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setRows((r.data ?? []).filter((s) => s.key.startsWith("expertise."))); setDraft({});
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  const str = (s: Setting) => (typeof s.value === "string" ? s.value : JSON.stringify(s.value));
  const cur = (s: Setting) => draft[s.key] ?? str(s);
  const changed = (rows ?? []).filter((s) => s.editable && draft[s.key] !== undefined && draft[s.key] !== str(s));
  async function save() {
    setBusy(true); setMsg(null); let n = 0;
    for (const s of changed) {
      const v = draft[s.key];
      let r;
      if (s.key === "expertise.pricing_mode") r = await rpc(sb, "admin_set_pricing_mode", { p_mode: v });
      else {
        const val = s.value_type === "boolean" ? v === "true" : s.value_type === "number" ? Number(v) : v;
        if (s.value_type === "number" && (v === "" || Number.isNaN(val))) { setMsg({ kind: "err", text: `${s.key}: sayı gerekli` }); setBusy(false); return; }
        r = await rpc(sb, "admin_set_setting", { p_key: s.key, p_value: val });
      }
      if (r.error) { setMsg({ kind: "err", text: `${s.key}: ${r.error}` }); setBusy(false); await load(); return; }
      n++;
    }
    setBusy(false); setMsg({ kind: "ok", text: `${n} ayar kaydedildi.` }); await load();
  }
  if (!rows) return msg ? <Msg kind="err">{msg.text}</Msg> : <Loading />;
  return (
    <>
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      <p className="mute">Fiyat yöntemi "Yalnızca paket fiyatı" ise mesafe ücreti alınmaz. "Mesafe ile" seçilirse: paket fiyatı + yukarı yuvarlanmış (km ÷ bant uzunluğu) × bant ücreti. Mesafe = aracın ili ile bayinin ili.</p>
      <div className="tcard ltable ltable-auto"><table>
        <thead><tr><th>Ayar</th><th style={{ width: 220 }}>Değer</th></tr></thead>
        <tbody>{rows.map((s) => (
          <tr key={s.key}>
            <td><b>{s.description}</b><br /><small className="mute"><code>{s.key}</code></small></td>
            <td>{s.key === "expertise.pricing_mode" ? (
              <select value={cur(s)} disabled={!s.editable} onChange={(e) => setDraft({ ...draft, [s.key]: e.target.value })}>
                <option value="flat">Yalnızca paket fiyatı</option><option value="distance">Paket fiyatı + mesafe ücreti</option></select>
            ) : s.value_type === "boolean" ? (
              <select value={cur(s)} disabled={!s.editable} onChange={(e) => setDraft({ ...draft, [s.key]: e.target.value })}>
                <option value="true">Evet</option><option value="false">Hayır</option></select>
            ) : (
              <input type={s.value_type === "number" ? "number" : "text"} value={cur(s)} disabled={!s.editable} onChange={(e) => setDraft({ ...draft, [s.key]: e.target.value })} />)}</td>
          </tr>))}</tbody></table></div>
      <p><button type="button" className="btn btn-p" disabled={busy || changed.length === 0} onClick={save}>{busy ? "Kaydediliyor…" : `Kaydet${changed.length ? ` (${changed.length})` : ""}`}</button></p>
    </>
  );
}

/* ---------- İl anahtarları ---------- */
function Cities({ edit }: { edit: boolean }) {
  const { sb, act: actOk } = useAdmin();
  const [rows, setRows] = useState<City[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [q, setQ] = useState(""); const [only, setOnly] = useState("all");
  const [ask, setAsk] = useState<City | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<City[]>(sb, "admin_city_services");
    if (r.error) return setErr(r.error); setErr(null); setRows(r.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  const list = useMemo(() => (rows ?? []).filter((c) => c.city.toLocaleLowerCase("tr").includes(q.toLocaleLowerCase("tr")) &&
    (only === "all" || (only === "on" ? c.enabled : only === "off" ? !c.enabled : !c.enabled && c.valets > 0 && c.dealers > 0))), [rows, q, only]);
  return (
    <>
      {err && <Msg kind="err">{err}</Msg>}{ok && <Msg kind="ok">{ok}</Msg>}
      <p className="mute">Ekspertiz bir ilde ancak o ilde en az bir aktif vale ve bir aktif bayi (ya da anlaşmalı firma) varsa açılır. Kapalı ilde kullanıcı ekspertiz talebi oluşturamaz.</p>
      <div className="filters">
        <input type="search" placeholder="İl ara" value={q} onChange={(e) => setQ(e.target.value)} />
        <select value={only} onChange={(e) => setOnly(e.target.value)}>
          <option value="all">Tüm iller</option><option value="on">Açık iller</option><option value="off">Kapalı iller</option><option value="ready">Açılmaya hazır (kapalı, vale ve bayi var)</option></select>
      </div>
      {!rows ? <Loading /> : list.length === 0 ? <Empty>İl bulunamadı.</Empty> : (
        <div className="tcard ltable ltable-auto"><table>
          <thead><tr><th>İl</th><th>Durum</th><th className="num">Aktif vale</th><th className="num">Aktif bayi</th><th></th></tr></thead>
          <tbody>{list.map((c) => (
            <tr key={c.city_id} className="lmain">
              <td><b>{c.city}</b></td>
              <td>{c.enabled ? <Badge tone="green">Açık</Badge> : <Badge tone="gray">Kapalı</Badge>}</td>
              <td className="num">{c.valets}</td><td className="num">{c.dealers}</td>
              <td className="c-act">{edit && <div className="qacts"><button type="button" className={"qb " + (c.enabled ? "qb-r" : "qb-g")} disabled={!actOk("expertise.settings.city_service", c.city_id)} title={!actOk("expertise.settings.city_service", c.city_id) ? "Bu il için yetkin yok" : undefined} onClick={() => setAsk(c)}>{c.enabled ? "Kapat" : "Aç"}</button></div>}</td>
            </tr>))}</tbody></table></div>)}
      {ask && <ConfirmDialog title={`${ask.city}: ekspertiz ${ask.enabled ? "kapat" : "aç"}`} confirmLabel={ask.enabled ? "Kapat" : "Aç"} danger={ask.enabled} onClose={() => setAsk(null)}
        text={<p>{ask.enabled ? "Bu ilde yeni ekspertiz talebi alınmaz. Açık talepler sürer." : "Bu ilde kullanıcılar ekspertiz talebi oluşturabilir."}</p>}
        onConfirm={async () => { const r = await rpc(sb, "admin_set_city_service", { p_city: ask.city_id, p_enabled: !ask.enabled }); if (r.error) return r.error; setOk(`${ask.city}: kaydedildi.`); await load(); return null; }} />}
    </>
  );
}

/* ---------- Mesafe tablosu ---------- */
const LIMIT = 100;
function Distances({ edit }: { edit: boolean }) {
  const { sb } = useAdmin();
  const [cities, setCities] = useState<{ id: number; name: string }[]>([]);
  const [city, setCity] = useState<number | "">("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<{ total: number; items: Dist[] } | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [one, setOne] = useState<Dist | null>(null);
  const [imp, setImp] = useState(false);
  useEffect(() => { void rpc<{ id: number; name: string }[]>(sb, "list_cities").then((r) => setCities(r.data ?? [])); }, [sb]);
  const load = useCallback(async () => {
    const r = await rpc<{ total: number; items: Dist[] }>(sb, "admin_expertise_distances", { p_city: city === "" ? null : city, p_limit: LIMIT, p_offset: offset });
    if (r.error) return setErr(r.error); setErr(null); setRes(r.data);
  }, [sb, city, offset]);
  useEffect(() => { void load(); }, [load]);
  async function download() {
    const r = await rpc<{ items: Dist[] }>(sb, "admin_expertise_distances", { p_city: null, p_limit: 5000, p_offset: 0 });
    if (r.error || !r.data) return setErr(r.error ?? "Okunamadı");
    const csv = "il 1;il 2;km\n" + r.data.items.map((d) => `${d.a_name};${d.b_name};${d.km}`).join("\n");
    const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob(["\ufeff" + csv], { type: "text/csv;charset=utf-8" })); a.download = "ekspertiz-mesafe-tablosu.csv"; a.click();
  }
  return (
    <>
      {err && <Msg kind="err">{err}</Msg>}{ok && <Msg kind="ok">{ok}</Msg>}
      <p className="mute">İki il arasındaki yol mesafesi (km). Ilk değerler yaklaşıktır. Fiyat yöntemi "mesafe ile" iken kullanılır. Tek tek düzenleyebilir ya da CSV ile toplu yükleyebilirsin.</p>
      <div className="filters">
        <select value={city} onChange={(e) => { setCity(e.target.value === "" ? "" : Number(e.target.value)); setOffset(0); }}>
          <option value="">Tüm iller</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select>
        <button type="button" className="btn btn-o" onClick={download}>CSV indir</button>
        {edit && <button type="button" className="btn btn-o" onClick={() => setImp(true)}>CSV yükle</button>}
      </div>
      {!res ? <Loading /> : res.items.length === 0 ? <Empty>Kayıt yok.</Empty> : (
        <div className="tcard ltable ltable-auto"><table>
          <thead><tr><th>İl</th><th>İl</th><th className="num">Mesafe (km)</th><th>Güncelleme</th><th></th></tr></thead>
          <tbody>{res.items.map((d) => (
            <tr key={`${d.a}-${d.b}`} className="lmain">
              <td>{d.a_name}</td><td>{d.b_name}</td><td className="num"><b>{d.km}</b></td><td>{fmtDate(d.updated_at)}</td>
              <td className="c-act">{edit && <div className="qacts"><button type="button" className="qb qb-o" onClick={() => setOne(d)}>Düzenle</button></div>}</td>
            </tr>))}</tbody></table></div>)}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
      {one && <DistDialog d={one} onClose={() => setOne(null)} onDone={async () => { setOne(null); setOk("Mesafe kaydedildi."); await load(); }} />}
      {imp && <ImportDialog onClose={() => setImp(false)} onDone={async (t) => { setImp(false); setOk(t); await load(); }} />}
    </>
  );
}
function DistDialog({ d, onClose, onDone }: { d: Dist; onClose: () => void; onDone: () => void }) {
  const { sb } = useAdmin();
  const [km, setKm] = useState(String(d.km)); const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  const n = Number(km); const bad = km === "" || !Number.isInteger(n) || n < 0 || n > 5000;
  async function go() { setBusy(true); const r = await rpc(sb, "admin_set_distance", { p_a: d.a, p_b: d.b, p_km: n }); setBusy(false); if (r.error) return setErr(r.error); onDone(); }
  return (
    <Modal title={`${d.a_name} – ${d.b_name}`} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={bad || busy} onClick={go}>Kaydet</button></>}>
      <label className="fld"><span>Mesafe (km, 0-5000)</span><input type="number" value={km} onChange={(e) => setKm(e.target.value)} autoFocus /></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}
function ImportDialog({ onClose, onDone }: { onClose: () => void; onDone: (t: string) => void }) {
  const { sb } = useAdmin();
  const [text, setText] = useState(""); const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  const [rep, setRep] = useState<{ ok: number; rows: number; errors: { row: number; error: string }[] } | null>(null);
  const rows = useMemo(() => text.split(/\r?\n/).map((l) => l.trim()).filter(Boolean).map((l) => l.split(/[;\t]/).map((x) => x.trim()))
    .filter((c) => !(c.length >= 3 && /^[^\d]+$/.test(c[2]))).map((c) => ({ a: c[0], b: c[1], km: Number(c[2]) })), [text]);
  async function pick(f: File | undefined) { if (f) setText(await f.text()); }
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc<{ ok: number; rows: number; errors: { row: number; error: string }[] }>(sb, "admin_import_distances", { p_rows: rows });
    setBusy(false); if (r.error) return setErr(r.error);
    if (r.data && r.data.errors.length === 0) return onDone(`${r.data.ok} mesafe yüklendi.`);
    setRep(r.data);
  }
  return (
    <Modal wide title="Mesafe tablosu: CSV yükle" onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" onClick={() => (rep && rep.ok > 0 ? onDone(`${rep.ok} mesafe yüklendi.`) : onClose())}>{rep ? "Kapat" : "Vazgeç"}</button>
      {!rep && <button type="button" className="btn btn-p" disabled={busy || rows.length === 0 || rows.length > 4000} onClick={go}>{busy ? "Yükleniyor…" : `Yükle (${rows.length} satır)`}</button>}</>}>
      <p className="mute">Her satır: il 1;il 2;km (il adı ya da plaka kodu). Başlık satırı varsa atlanır. Aynı çift varsa mesafe güncellenir. En çok 4000 satır.</p>
      <input type="file" accept=".csv,.txt" onChange={(e) => void pick(e.target.files?.[0])} />
      <textarea rows={8} placeholder={"İstanbul;Ankara;450\n34;35;480"} value={text} onChange={(e) => setText(e.target.value)} style={{ width: "100%", marginTop: 8 }} />
      {rows.length > 4000 && <Msg kind="err">En çok 4000 satır yüklenebilir.</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {rep && <><Msg kind={rep.ok > 0 ? "info" : "err"}>{rep.ok} / {rep.rows} satır yüklendi, {rep.errors.length} satır hatalı.</Msg>
        <ul>{rep.errors.map((e) => <li key={e.row}>Satır {e.row}: {e.error}</li>)}</ul></>}
    </Modal>
  );
}

/* ---------- Anlaşmalı firmalar ---------- */
function Firms({ edit }: { edit: boolean }) {
  const { sb, act: actOk } = useAdmin();
  const [rows, setRows] = useState<Firm[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [dlg, setDlg] = useState<Partial<Firm> | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<{ items: Firm[] }>(sb, "admin_list_dealers", { p_kind: "contracted", p_limit: 200, p_offset: 0 });
    if (r.error) return setErr(r.error); setErr(null); setRows(r.data?.items ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  return (
    <>
      {err && <Msg kind="err">{err}</Msg>}{ok && <Msg kind="ok">{ok}</Msg>}
      <p className="mute">Anlaşmalı firmalar elle eklenir ve panel hesabı gerekmez; ekspertizde vale ile araç alınır. Kendi bayilerimiz (franchise) başvuru onayıyla Bayiler ekranından oluşur.</p>
      {edit && <p><button type="button" className="btn btn-p" onClick={() => setDlg({ is_active: true })}>+ Anlaşmalı firma ekle</button></p>}
      {!rows ? <Loading /> : rows.length === 0 ? <Empty>Anlaşmalı firma yok.</Empty> : (
        <div className="tcard ltable ltable-auto"><table>
          <thead><tr><th>Firma</th><th>İl / ilçe</th><th>İletişim</th><th>Durum</th><th className="num">Açık iş</th><th className="num">Toplam</th><th></th></tr></thead>
          <tbody>{rows.map((f) => (
            <tr key={f.id} className="lmain">
              <td><b>{f.name}</b><br /><small className="mute">{f.address ?? ""}</small></td>
              <td>{f.city}{f.district ? ` / ${f.district}` : ""}</td>
              <td>{f.contact_name ?? "-"}<br /><small className="mute">{f.phone ?? ""}</small></td>
              <td>{f.is_active ? <Badge tone="green">Aktif</Badge> : <Badge tone="gray">Pasif</Badge>}</td>
              <td className="num">{f.open_jobs}</td><td className="num">{f.jobs_total}</td>
              <td className="c-act">{edit && <div className="qacts"><button type="button" className="qb qb-o" disabled={!actOk("dealer.firm_save", f.city_id)} title={!actOk("dealer.firm_save", f.city_id) ? "Bu il için yetkin yok" : undefined} onClick={() => setDlg(f)}>Düzenle</button></div>}</td>
            </tr>))}</tbody></table></div>)}
      {dlg && <FirmDialog f={dlg} onClose={() => setDlg(null)} onDone={async () => { setDlg(null); setOk("Firma kaydedildi."); await load(); }} />}
    </>
  );
}
function FirmDialog({ f, onClose, onDone }: { f: Partial<Firm>; onClose: () => void; onDone: () => void }) {
  const { sb } = useAdmin();
  const [cities, setCities] = useState<{ id: number; name: string }[]>([]);
  const [districts, setDistricts] = useState<{ id: number; name: string }[]>([]);
  const [name, setName] = useState(f.name ?? ""); const [city, setCity] = useState<number | "">(f.city_id ?? "");
  const [district, setDistrict] = useState<number | "">("");
  const [address, setAddress] = useState(f.address ?? ""); const [phone, setPhone] = useState(f.phone ?? ""); const [contact, setContact] = useState(f.contact_name ?? "");
  const [active, setActive] = useState(f.is_active ?? true);
  const [err, setErr] = useState<string | null>(null); const [busy, setBusy] = useState(false);
  useEffect(() => { void rpc<{ id: number; name: string }[]>(sb, "list_cities").then((r) => setCities(r.data ?? [])); }, [sb]);
  useEffect(() => {
    if (city === "") return setDistricts([]);
    void rpc<{ id: number; name: string }[]>(sb, "list_districts", { p_city: city }).then((r) => {
      setDistricts(r.data ?? []);
      if (f.district && f.city_id === city) { const m = (r.data ?? []).find((d) => d.name === f.district); if (m) setDistrict(m.id); }
    });
  }, [sb, city, f.district, f.city_id]);
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_save_dealer", { p_id: f.id ?? null, p_kind: "contracted", p_name: name, p_city: city, p_district: district === "" ? null : district, p_address: address, p_phone: phone, p_contact: contact, p_active: active });
    setBusy(false); if (r.error) return setErr(r.error); onDone();
  }
  return (
    <Modal title={f.id ? "Firmayı düzenle" : "Anlaşmalı firma ekle"} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={busy || name.trim().length < 2 || city === ""} onClick={go}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      <div className="stack">
        <label className="fld"><span>Firma adı</span><input value={name} onChange={(e) => setName(e.target.value)} autoFocus /></label>
        <div className="grid2">
          <label className="fld"><span>İl</span><select value={city} onChange={(e) => { setCity(e.target.value === "" ? "" : Number(e.target.value)); setDistrict(""); }}>
            <option value="">Seç</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
          <label className="fld"><span>İlçe</span><select value={district} onChange={(e) => setDistrict(e.target.value === "" ? "" : Number(e.target.value))}>
            <option value="">Seçilmedi</option>{districts.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}</select></label>
        </div>
        <label className="fld"><span>Adres</span><input value={address} onChange={(e) => setAddress(e.target.value)} /></label>
        <div className="grid2">
          <label className="fld"><span>Yetkili</span><input value={contact} onChange={(e) => setContact(e.target.value)} /></label>
          <label className="fld"><span>Telefon</span><input value={phone} onChange={(e) => setPhone(e.target.value)} /></label>
        </div>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Aktif</label>
        {err && <Msg kind="err">{err}</Msg>}
      </div>
    </Modal>
  );
}
