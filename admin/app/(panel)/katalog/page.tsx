"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Tabs } from "@/components/ui";

type VType = { code: string; label: string };
type Brand = { id: number; name: string; is_active: boolean; vehicle_types: string[]; model_count: number };
type Model = { id: number; name: string; vehicle_type: string; is_active: boolean; sub_count: number };
type Sub = { id: number; name: string; is_active: boolean };
type Row = { brand: string; model: string; name: string; vehicle_type?: string };
type ImportRes = { rows: number; inserted: number; existing: number; errors: { row: number; message: string }[] };

// CSV: ayraç ; , ya da sekme olabilir. Sütunlar: marka, model, alt model, (isteğe bağlı) araç sınıfı kodu.
function parseCsv(text: string): { rows: Row[]; lineNos: number[]; skipped: number } {
  const clean = text.replace(/^\uFEFF/, "");
  const lines = clean.split(/\r?\n/);
  const first = lines.find((l) => l.trim()) ?? "";
  const sep = [";", "\t", ","].map((s) => [s, first.split(s).length] as const).sort((a, b) => b[1] - a[1])[0][0];
  const rows: Row[] = []; const lineNos: number[] = []; let skipped = 0;
  lines.forEach((line, idx) => {
    if (!line.trim()) return;
    const cells = line.split(sep).map((c) => c.trim().replace(/^"|"$/g, "").trim());
    const head = cells[0].toLocaleLowerCase("tr");
    if (idx === lines.findIndex((l) => l.trim()) && (head === "marka" || head === "brand")) { skipped++; return; }
    rows.push({ brand: cells[0] ?? "", model: cells[1] ?? "", name: cells[2] ?? "", ...(cells[3] ? { vehicle_type: cells[3] } : {}) });
    lineNos.push(idx + 1);
  });
  return { rows, lineNos, skipped };
}

export default function CatalogPage() {
  const { sb, hasAct } = useAdmin();
  const canBrand = hasAct("catalog.brand.save"); const canModel = hasAct("catalog.model.save"); const canSub = hasAct("catalog.sub_model.save"); const canSubImport = hasAct("catalog.sub_model.import");
  const [tab, setTab] = useState<"brands" | "models" | "subs">("brands");
  const [types, setTypes] = useState<VType[]>([]);
  const [brands, setBrands] = useState<Brand[] | null>(null);
  const [brandId, setBrandId] = useState<number | null>(null);
  const [models, setModels] = useState<Model[] | null>(null);
  const [modelId, setModelId] = useState<number | null>(null);
  const [subs, setSubs] = useState<Sub[] | null>(null);
  const [q, setQ] = useState("");
  const [showPassive, setShowPassive] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [edit, setEdit] = useState<{ kind: "brand" | "model" | "sub"; item: Brand | Model | Sub | null } | null>(null);
  const [del, setDel] = useState<Sub | null>(null);
  const [csvOpen, setCsvOpen] = useState(false);
  const seqM = useRef(0); const seqS = useRef(0);

  const loadBrands = useCallback(async () => {
    const r = await rpc<Brand[]>(sb, "admin_catalog_brands");
    if (r.error) setErr(r.error); else setBrands(r.data ?? []);
  }, [sb]);
  const loadModels = useCallback(async (b: number) => {
    const my = ++seqM.current;
    const r = await rpc<Model[]>(sb, "admin_catalog_models", { p_brand: b });
    if (my !== seqM.current) return;
    if (r.error) setErr(r.error); else setModels(r.data ?? []);
  }, [sb]);
  const loadSubs = useCallback(async (m: number) => {
    const my = ++seqS.current;
    const r = await rpc<Sub[]>(sb, "admin_catalog_sub_models", { p_model: m });
    if (my !== seqS.current) return;
    if (r.error) setErr(r.error); else setSubs(r.data ?? []);
  }, [sb]);

  useEffect(() => {
    loadBrands();
    rpc<VType[]>(sb, "list_vehicle_types").then((r) => { if (r.data) setTypes(r.data); });
  }, [sb, loadBrands]);
  useEffect(() => { setModels(null); setModelId(null); setSubs(null); if (brandId) loadModels(brandId); }, [brandId, loadModels]);
  useEffect(() => { setSubs(null); if (modelId) loadSubs(modelId); }, [modelId, loadSubs]);

  const typeLabel = (c: string) => types.find((t) => t.code === c)?.label ?? c;
  const brand = brands?.find((b) => b.id === brandId) ?? null;
  const model = models?.find((m) => m.id === modelId) ?? null;
  const norm = (s: string) => s.toLocaleLowerCase("tr");
  const match = (name: string, active: boolean) => (showPassive || active) && (!q.trim() || norm(name).includes(norm(q.trim())));

  const brandList = useMemo(() => (brands ?? []).filter((b) => match(b.name, b.is_active)), [brands, q, showPassive]); // eslint-disable-line react-hooks/exhaustive-deps
  const modelList = useMemo(() => (models ?? []).filter((m) => match(m.name, m.is_active)), [models, q, showPassive]); // eslint-disable-line react-hooks/exhaustive-deps
  const subList = useMemo(() => (subs ?? []).filter((s) => match(s.name, s.is_active)), [subs, q, showPassive]); // eslint-disable-line react-hooks/exhaustive-deps

  async function toggleBrand(b: Brand) {
    setErr(null); setOk(null);
    const r = await rpc(sb, "admin_save_brand", { p_id: b.id, p_name: b.name, p_vehicle_types: b.vehicle_types, p_active: !b.is_active });
    if (r.error) { setErr(r.error); return; }
    setOk(`${b.name} ${b.is_active ? "pasife alındı" : "aktif edildi"}.`); loadBrands();
  }
  async function toggleModel(m: Model) {
    setErr(null); setOk(null);
    const r = await rpc(sb, "admin_save_model", { p_id: m.id, p_brand: null, p_vehicle_type: null, p_name: m.name, p_active: !m.is_active });
    if (r.error) { setErr(r.error); return; }
    setOk(`${m.name} ${m.is_active ? "pasife alındı" : "aktif edildi"}.`); if (brandId) loadModels(brandId); loadBrands();
  }
  async function toggleSub(s: Sub) {
    setErr(null); setOk(null);
    const r = await rpc(sb, "admin_save_sub_model", { p_id: s.id, p_model: null, p_name: s.name, p_active: !s.is_active });
    if (r.error) { setErr(r.error); return; }
    setOk(`${s.name} ${s.is_active ? "pasife alındı" : "aktif edildi"}.`); if (modelId) loadSubs(modelId);
  }

  const tabs = [
    { key: "brands", label: "Markalar", count: brands?.length ?? 0 },
    { key: "models", label: "Modeller", count: models?.length ?? 0 },
    { key: "subs", label: "Alt modeller", count: subs?.length ?? 0 },
  ];

  return (
    <>
      <PageHead title="Marka, model, alt model"
        sub="Sitedeki ilan formunda çıkan araç listeleri buradan yönetilir. Kayıtlar silinmez, pasife alınır (eski ilanlar bozulmasın); yalnızca alt model silinebilir." />
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k as typeof tab); setOk(null); setErr(null); }} />

      <div className="filters">
        <input type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Ada göre ara" aria-label="Ara" />
        <label className="chk"><input type="checkbox" checked={showPassive} onChange={(e) => setShowPassive(e.target.checked)} /> Pasifleri göster</label>
        {tab !== "brands" && (
          <select value={brandId ?? ""} onChange={(e) => setBrandId(e.target.value ? Number(e.target.value) : null)} aria-label="Marka">
            <option value="">Marka seç…</option>
            {(brands ?? []).map((b) => <option key={b.id} value={b.id}>{b.name}{b.is_active ? "" : " (pasif)"}</option>)}
          </select>
        )}
        {tab === "subs" && brandId && (
          <select value={modelId ?? ""} onChange={(e) => setModelId(e.target.value ? Number(e.target.value) : null)} aria-label="Model">
            <option value="">Model seç…</option>
            {(models ?? []).map((m) => <option key={m.id} value={m.id}>{m.name} · {typeLabel(m.vehicle_type)}{m.is_active ? "" : " (pasif)"}</option>)}
          </select>
        )}
        <span style={{ flex: 1 }} />
        {canBrand && tab === "brands" && <button type="button" className="btn btn-p" onClick={() => setEdit({ kind: "brand", item: null })}>+ Marka ekle</button>}
        {canModel && tab === "models" && brandId && <button type="button" className="btn btn-p" onClick={() => setEdit({ kind: "model", item: null })}>+ Model ekle</button>}
        {canSub && tab === "subs" && modelId && <button type="button" className="btn btn-p" onClick={() => setEdit({ kind: "sub", item: null })}>+ Alt model ekle</button>}
        {canSubImport && tab === "subs" && <button type="button" className="btn btn-o" onClick={() => setCsvOpen(true)}>CSV yükle</button>}
      </div>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}

      {tab === "brands" && (
        <>
          {!brands && <Loading />}
          {brands && brandList.length === 0 && <Empty>Kayıt yok.</Empty>}
          {brands && brandList.length > 0 && (
            <div className="tcard ltable">
              <table>
                <colgroup><col style={{ width: 220 }} /><col /><col style={{ width: 90 }} /><col style={{ width: 90 }} /><col style={{ width: 250 }} /></colgroup>
                <thead><tr><th>Marka</th><th>Araç sınıfları</th><th>Model</th><th>Durum</th><th>İşlemler</th></tr></thead>
                <tbody>
                  {brandList.map((b) => (
                    <tr key={b.id} className="lmain" style={{ cursor: "default" }}>
                      <td><b>{b.name}</b></td>
                      <td title={b.vehicle_types.map(typeLabel).join(", ")}>{b.vehicle_types.map(typeLabel).join(", ") || "-"}</td>
                      <td>{b.model_count}</td>
                      <td className="c-st">{b.is_active ? <Badge tone="green">Aktif</Badge> : <Badge tone="gray">Pasif</Badge>}</td>
                      <td className="c-act">
                        <div className="qacts">
                          <button type="button" className="qb qb-n" onClick={() => { setBrandId(b.id); setTab("models"); setQ(""); }}>Modeller</button>
                          {canBrand && <button type="button" className="qb qb-o" onClick={() => setEdit({ kind: "brand", item: b })}>Düzenle</button>}
                          {canBrand && <button type="button" className={"qb " + (b.is_active ? "qb-r" : "qb-g")} onClick={() => toggleBrand(b)}>{b.is_active ? "Pasife al" : "Aktif et"}</button>}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}

      {tab === "models" && (
        <>
          {!brandId && <Empty>Önce yukarıdan bir marka seç (ya da Markalar sekmesinde "Modeller" düğmesine bas).</Empty>}
          {brandId && !models && <Loading />}
          {brandId && models && modelList.length === 0 && <Empty>Kayıt yok.</Empty>}
          {brandId && models && modelList.length > 0 && (
            <div className="tcard ltable">
              <table>
                <colgroup><col style={{ width: 240 }} /><col /><col style={{ width: 100 }} /><col style={{ width: 90 }} /><col style={{ width: 260 }} /></colgroup>
                <thead><tr><th>Model</th><th>Araç sınıfı</th><th>Alt model</th><th>Durum</th><th>İşlemler</th></tr></thead>
                <tbody>
                  {modelList.map((m) => (
                    <tr key={m.id} className="lmain" style={{ cursor: "default" }}>
                      <td><b>{m.name}</b></td>
                      <td>{typeLabel(m.vehicle_type)}</td>
                      <td>{m.sub_count}</td>
                      <td className="c-st">{m.is_active ? <Badge tone="green">Aktif</Badge> : <Badge tone="gray">Pasif</Badge>}</td>
                      <td className="c-act">
                        <div className="qacts">
                          <button type="button" className="qb qb-n" onClick={() => { setModelId(m.id); setTab("subs"); setQ(""); }}>Alt modeller</button>
                          {canModel && <button type="button" className="qb qb-o" onClick={() => setEdit({ kind: "model", item: m })}>Düzenle</button>}
                          {canModel && <button type="button" className={"qb " + (m.is_active ? "qb-r" : "qb-g")} onClick={() => toggleModel(m)}>{m.is_active ? "Pasife al" : "Aktif et"}</button>}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}

      {tab === "subs" && (
        <>
          {!modelId && <Empty>Marka ve model seç. Birçok alt modeli bir seferde eklemek için "CSV yükle" düğmesini kullan.</Empty>}
          {modelId && !subs && <Loading />}
          {modelId && subs && subList.length === 0 && <Empty>Kayıt yok.</Empty>}
          {modelId && subs && subList.length > 0 && (
            <div className="tcard ltable">
              <table>
                <colgroup><col /><col style={{ width: 90 }} /><col style={{ width: 280 }} /></colgroup>
                <thead><tr><th>Alt model · {brand?.name} {model?.name}</th><th>Durum</th><th>İşlemler</th></tr></thead>
                <tbody>
                  {subList.map((s) => (
                    <tr key={s.id} className="lmain" style={{ cursor: "default" }}>
                      <td><b>{s.name}</b></td>
                      <td className="c-st">{s.is_active ? <Badge tone="green">Aktif</Badge> : <Badge tone="gray">Pasif</Badge>}</td>
                      <td className="c-act">
                        {canSub && (
                          <div className="qacts">
                            <button type="button" className="qb qb-o" onClick={() => setEdit({ kind: "sub", item: s })}>Düzenle</button>
                            <button type="button" className={"qb " + (s.is_active ? "qb-n" : "qb-g")} onClick={() => toggleSub(s)}>{s.is_active ? "Pasife al" : "Aktif et"}</button>
                            <button type="button" className="qb qb-r" onClick={() => setDel(s)}>Sil</button>
                          </div>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}

      {edit && (
        <EditDialog kind={edit.kind} item={edit.item} types={types} brand={brand} model={model}
          onClose={() => setEdit(null)}
          onSaved={(msg) => { setEdit(null); setOk(msg); loadBrands(); if (brandId) loadModels(brandId); if (modelId) loadSubs(modelId); }} />
      )}
      {del && (
        <ConfirmDialog title="Alt modeli sil" danger confirmLabel="Sil"
          text={<p><b>{del.name}</b> kalıcı olarak silinir. Eski ilanlarda alt model metin olarak saklandığı için onlar bozulmaz. Emin değilsen "Pasife al" kullan.</p>}
          onClose={() => setDel(null)}
          onConfirm={async () => {
            const r = await rpc(sb, "admin_delete_sub_model", { p_id: del.id });
            if (r.error) return r.error;
            setOk(`${del.name} silindi.`); if (modelId) loadSubs(modelId); loadBrands(); return null;
          }} />
      )}
      {csvOpen && (
        <CsvDialog brands={brands ?? []} onClose={() => setCsvOpen(false)}
          onDone={() => { loadBrands(); if (brandId) loadModels(brandId); if (modelId) loadSubs(modelId); }} />
      )}
    </>
  );
}

function EditDialog({ kind, item, types, brand, model, onClose, onSaved }: {
  kind: "brand" | "model" | "sub"; item: Brand | Model | Sub | null; types: VType[]; brand: Brand | null; model: Model | null;
  onClose: () => void; onSaved: (msg: string) => void;
}) {
  const { sb } = useAdmin();
  const [name, setName] = useState(item?.name ?? "");
  const [active, setActive] = useState(item?.is_active ?? true);
  const [vts, setVts] = useState<string[]>(kind === "brand" && item ? (item as Brand).vehicle_types : []);
  const [vt, setVt] = useState<string>(kind === "model" && item ? (item as Model).vehicle_type : brand?.vehicle_types[0] ?? "");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const title = (item ? "Düzenle" : "Ekle") + " · " + (kind === "brand" ? "Marka" : kind === "model" ? `Model (${brand?.name ?? ""})` : `Alt model (${brand?.name ?? ""} ${model?.name ?? ""})`);
  async function save() {
    setBusy(true); setErr(null);
    let r;
    if (kind === "brand") r = await rpc(sb, "admin_save_brand", { p_id: item?.id ?? null, p_name: name, p_vehicle_types: vts, p_active: active });
    else if (kind === "model") r = await rpc(sb, "admin_save_model", { p_id: item?.id ?? null, p_brand: item ? null : brand?.id, p_vehicle_type: item ? null : vt, p_name: name, p_active: active });
    else r = await rpc(sb, "admin_save_sub_model", { p_id: item?.id ?? null, p_model: item ? null : model?.id, p_name: name, p_active: active });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    onSaved(`${name.trim()} kaydedildi.`);
  }
  const invalid = !name.trim() || (kind === "brand" && vts.length === 0) || (kind === "model" && !item && !vt);
  return (
    <Modal title={title} onClose={onClose}
      footer={<><button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy || invalid} onClick={save}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <label className="fld"><span>Ad</span><input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} autoFocus /></label>
        {kind === "brand" && (
          <div className="fld"><span>Araç sınıfları (en az biri)</span>
            {types.map((t) => (
              <label key={t.code} className="chk"><input type="checkbox" checked={vts.includes(t.code)}
                onChange={(e) => setVts(e.target.checked ? [...vts, t.code] : vts.filter((x) => x !== t.code))} /> {t.label}</label>
            ))}
          </div>
        )}
        {kind === "model" && !item && (
          <label className="fld"><span>Araç sınıfı</span>
            <select value={vt} onChange={(e) => setVt(e.target.value)}>
              {(brand?.vehicle_types ?? []).map((c) => <option key={c} value={c}>{types.find((t) => t.code === c)?.label ?? c}</option>)}
            </select>
            <small className="mute">Markada tanımlı olmayan sınıf seçilemez; önce markayı düzenleyip sınıfı ekle. Model eklendikten sonra sınıfı değişmez.</small>
          </label>
        )}
        {kind === "model" && item && <p className="mute">Marka ve araç sınıfı sonradan değişmez.</p>}
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Aktif (sitedeki listelerde görünür)</label>
      </div>
    </Modal>
  );
}

function CsvDialog({ brands, onClose, onDone }: { brands: Brand[]; onClose: () => void; onDone: () => void }) {
  const { sb } = useAdmin();
  const [text, setText] = useState("");
  const [fileName, setFileName] = useState("");
  const [busy, setBusy] = useState(false);
  const [progress, setProgress] = useState("");
  const [result, setResult] = useState<{ ins: number; ex: number; errs: { line: number; message: string }[]; fail: string | null } | null>(null);

  const parsed = useMemo(() => parseCsv(text), [text]);
  const brandNames = useMemo(() => new Set(brands.map((b) => b.name.toLocaleLowerCase("tr"))), [brands]);
  // Tarayıcıda yapılan ön kontrol: eksik sütun, uzun ad, tanımsız marka, dosya içinde tekrar. Model denetimi sunucuda yapılır.
  const check = useMemo(() => {
    const bad: { line: number; message: string }[] = []; const seen = new Set<string>(); let dup = 0;
    const good: { row: Row; line: number }[] = [];
    parsed.rows.forEach((r, i) => {
      const line = parsed.lineNos[i];
      if (!r.brand || !r.model || !r.name) { bad.push({ line, message: "Marka, model ve alt model üçü de dolu olmalı" }); return; }
      if (r.name.length > 80) { bad.push({ line, message: "Alt model adı 80 karakterden uzun" }); return; }
      if (!brandNames.has(r.brand.toLocaleLowerCase("tr"))) { bad.push({ line, message: `Marka listede yok: ${r.brand}` }); return; }
      const key = [r.brand, r.model, r.vehicle_type ?? "", r.name].join("|").toLocaleLowerCase("tr");
      if (seen.has(key)) { dup++; return; }
      seen.add(key); good.push({ row: r, line });
    });
    return { bad, good, dup };
  }, [parsed, brandNames]);

  function onFile(f: File | undefined) {
    if (!f) return;
    setFileName(f.name); setResult(null);
    f.text().then(setText);
  }
  async function upload() {
    setBusy(true); setResult(null);
    const CH = 1000; let ins = 0, ex = 0; const errs: { line: number; message: string }[] = []; let fail: string | null = null;
    for (let i = 0; i < check.good.length; i += CH) {
      const part = check.good.slice(i, i + CH);
      setProgress(`${Math.min(i + CH, check.good.length)} / ${check.good.length}`);
      const r = await rpc<ImportRes>(sb, "admin_import_sub_models", { p_rows: part.map((p) => p.row) });
      if (r.error || !r.data) { fail = r.error ?? "Yükleme başarısız"; break; }
      ins += r.data.inserted; ex += r.data.existing;
      for (const e of r.data.errors) errs.push({ line: part[e.row - 1]?.line ?? e.row, message: e.message });
    }
    setBusy(false); setProgress(""); setResult({ ins, ex, errs, fail }); onDone();
  }

  return (
    <Modal title="Alt modelleri CSV ile yükle" wide onClose={busy ? () => {} : onClose}
      footer={<><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Kapat</button>
        {!result && <button type="button" className="btn btn-p" disabled={busy || check.good.length === 0} onClick={upload}>
          {busy ? `Yükleniyor… ${progress}` : `${check.good.length} satırı yükle`}</button>}</>}>
      <div className="stack">
        <p>Her satır bir alt modeldir. Sütunlar sırayla: <b>marka ; model ; alt model</b> (isteğe bağlı 4. sütun: araç sınıfı kodu, örn. <code>otomobil</code>; aynı model adı birden fazla sınıfta varsa gerekir).
          Ayraç <code>;</code> <code>,</code> ya da sekme olabilir, ilk satır başlıksa (<code>marka</code>) atlanır. Aynı ad varsa atlanır, yani dosyayı tekrar yüklemek güvenlidir. Tek seferde en çok 5000 satır önerilir; fazlası parça parça yüklenir.
          Excel'den "CSV UTF-8" olarak kaydet.</p>
        <label className="fld"><span>CSV dosyası</span><input type="file" accept=".csv,.txt,text/csv,text/plain" onChange={(e) => onFile(e.target.files?.[0])} /></label>
        <label className="fld"><span>ya da buraya yapıştır</span>
          <textarea rows={5} value={text} onChange={(e) => { setText(e.target.value); setFileName(""); setResult(null); }}
            placeholder={"Renault;Clio;1.5 dCi Joy\nRenault;Clio;1.0 TCe Touch\nFiat;Egea;1.4 Fire Easy"} /></label>
        {text.trim() && !result && (
          <div className="card">
            <p><b>Ön kontrol</b>{fileName ? ` · ${fileName}` : ""}</p>
            <p>
              <Badge tone="green">{check.good.length} satır yüklenebilir</Badge>{" "}
              {check.bad.length > 0 && <Badge tone="red">{check.bad.length} hatalı satır</Badge>}{" "}
              {check.dup > 0 && <Badge tone="gray">{check.dup} dosyada tekrar</Badge>}
            </p>
            <p className="mute">Marka ve biçim burada denetlendi. Modelin o markada olup olmadığı yükleme sırasında sunucuda denetlenir; bulunamayan satırlar yükleme sonunda listelenir, diğerleri yine de eklenir.</p>
            {check.bad.length > 0 && (
              <details open><summary>Hatalı satırlar (bunlar yüklenmez)</summary>
                <ul>{check.bad.slice(0, 50).map((b, i) => <li key={i}>Satır {b.line}: {b.message}</li>)}</ul>
                {check.bad.length > 50 && <p className="mute">…ve {check.bad.length - 50} satır daha.</p>}
              </details>
            )}
            {check.good.length > 0 && (
              <details><summary>İlk satırlar</summary>
                <ul>{check.good.slice(0, 8).map((g, i) => <li key={i}>{g.row.brand} · {g.row.model} · {g.row.name}</li>)}</ul>
              </details>
            )}
          </div>
        )}
        {result && (
          <div className="card">
            {result.fail && <Msg kind="err">Yükleme yarıda kesildi: {result.fail}. Dosyayı tekrar yüklemek güvenlidir, var olanlar atlanır.</Msg>}
            <p><Badge tone="green">{result.ins} eklendi</Badge> <Badge tone="gray">{result.ex} zaten vardı</Badge> {result.errs.length > 0 && <Badge tone="red">{result.errs.length} satır eklenemedi</Badge>}</p>
            {result.errs.length > 0 && (
              <details open><summary>Eklenemeyen satırlar (dosyadaki satır numarası)</summary>
                <ul>{result.errs.slice(0, 100).map((e, i) => <li key={i}>Satır {e.line}: {e.message}</li>)}</ul>
                {result.errs.length > 100 && <p className="mute">…ve {result.errs.length - 100} satır daha.</p>}
              </details>
            )}
          </div>
        )}
      </div>
    </Modal>
  );
}
