"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager } from "@/components/ui";

type Tpl = { id: number; brand: string; model: string; vehicle_type: string; sub_model: string; year_from: number | null; year_to: number | null; feature_count: number; features: string[]; updated_at: string };
type ListRes = { total: number; items: Tpl[] };
type Group = { id: number; name: string; is_active: boolean; items: { id: number; name: string; is_active: boolean }[] };
type Brand = { id: number; name: string; is_active: boolean };
type Model = { id: number; name: string; vehicle_type: string; is_active: boolean };
type Sub = { id: number; name: string; is_active: boolean };
type Row = { brand: string; model: string; sub_model: string; year_from: string; year_to: string; features: string[]; vehicle_type?: string };
type ImportRes = { rows: number; inserted: number; updated: number; errors: { row: number; message: string }[] };
const LIMIT = 25;

const years = (t: { year_from: number | null; year_to: number | null }) =>
  t.year_from == null && t.year_to == null ? "Tüm yıllar" : t.year_from != null && t.year_to != null ? (t.year_from === t.year_to ? `${t.year_from}` : `${t.year_from} – ${t.year_to}`)
  : t.year_from != null ? `${t.year_from} ve sonrası` : `${t.year_to} ve öncesi`;

// CSV sütunları: marka ; model ; alt model ; yıl başlangıç ; yıl bitiş ; donanımlar (| ile ayrılır) ; [araç sınıfı kodu]
function parseCsv(text: string): { rows: Row[]; lineNos: number[] } {
  const lines = text.replace(/^\uFEFF/, "").split(/\r?\n/);
  const first = lines.find((l) => l.trim()) ?? "";
  const sep = [";", "\t", ","].map((s) => [s, first.split(s).length] as const).sort((a, b) => b[1] - a[1])[0][0];
  const firstIdx = lines.findIndex((l) => l.trim());
  const rows: Row[] = []; const lineNos: number[] = [];
  lines.forEach((line, idx) => {
    if (!line.trim()) return;
    const c = line.split(sep).map((x) => x.trim().replace(/^"|"$/g, "").trim());
    if (idx === firstIdx && ["marka", "brand"].includes(c[0].toLocaleLowerCase("tr"))) return;
    rows.push({ brand: c[0] ?? "", model: c[1] ?? "", sub_model: c[2] ?? "", year_from: c[3] ?? "", year_to: c[4] ?? "",
      features: (c[5] ?? "").split("|").map((x) => x.trim()).filter(Boolean), ...(c[6] ? { vehicle_type: c[6] } : {}) });
    lineNos.push(idx + 1);
  });
  return { rows, lineNos };
}
function download(name: string, text: string) {
  const url = URL.createObjectURL(new Blob(["\uFEFF" + text], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a"); a.href = url; a.download = name; a.click(); URL.revokeObjectURL(url);
}

export default function FeatureTemplatesPage() {
  const { sb, hasAct } = useAdmin();
  const canEdit = hasAct("catalog.template.save"); const canImport = hasAct("catalog.template.import");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<ListRes | null>(null);
  const [busy, setBusy] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [ver, setVer] = useState(0);
  const [edit, setEdit] = useState<{ id: number | null } | null>(null);
  const [del, setDel] = useState<Tpl | null>(null);
  const [csvOpen, setCsvOpen] = useState(false);
  const [open, setOpen] = useState<number | null>(null);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current; setBusy(true);
    rpc<ListRes>(sb, "admin_feature_templates", { p_q: q || null, p_limit: LIMIT, p_offset: offset }).then((r) => {
      if (my !== seq.current) return;
      setBusy(false);
      if (r.error) { setErr(r.error); return; }
      setErr(null); setRes(r.data);
    });
  }, [sb, q, offset, ver]);

  async function exportCsv() {
    setErr(null);
    const r = await rpc<ListRes>(sb, "admin_feature_templates", { p_q: q || null, p_limit: 5000, p_offset: 0 });
    if (r.error || !r.data) { setErr(r.error ?? "Liste alınamadı"); return; }
    const head = "marka;model;alt model;yıl başlangıç;yıl bitiş;donanımlar (| ile ayır);araç sınıfı";
    const lines = r.data.items.map((t) => [t.brand, t.model, t.sub_model, t.year_from ?? "", t.year_to ?? "", t.features.join("|"), t.vehicle_type].join(";"));
    download("donanim-sablonlari.csv", [head, ...lines].join("\r\n"));
  }
  function sampleCsv() {
    download("donanim-sablonu-ornek.csv", ["marka;model;alt model;yıl başlangıç;yıl bitiş;donanımlar (| ile ayır);araç sınıfı",
      "Renault;Clio;1.5 dCi Joy;2013;2019;ABS|ESP / çekiş kontrolü|Klima|Bluetooth|Merkezi kilit;otomobil",
      "Renault;Clio;1.5 dCi Joy;2020;;ABS|ESP / çekiş kontrolü|Otomatik klima|Apple CarPlay|Geri görüş kamerası;otomobil"].join("\r\n"));
  }

  return (
    <>
      <PageHead title="Donanım şablonları"
        sub="Bir alt model (ve model yılı aralığı) için standart donanımı tanımla. İlan verenler Donanım adımında 'Donanımı otomatik işaretle' düğmesine basınca bu maddeler işaretlenir, sonra kendileri düzeltir. Şablonu olmayan araçta düğme çıkmaz." />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="Marka, model ya da alt model ara" aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Aramayı temizle</button>}
        <span style={{ flex: 1 }} />
        <button type="button" className="btn btn-o" onClick={exportCsv}>CSV indir</button>
        {canImport && <button type="button" className="btn btn-o" onClick={() => setCsvOpen(true)}>CSV yükle</button>}
        {canEdit && <button type="button" className="btn btn-p" onClick={() => setEdit({ id: null })}>+ Şablon ekle</button>}
      </form>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>{q ? "Aramaya uyan şablon yok." : "Henüz şablon yok. \"+ Şablon ekle\" ya da \"CSV yükle\" ile başlayabilirsin."}</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard ltable" style={{ opacity: busy ? 0.6 : 1 }}>
          <table>
            <colgroup><col style={{ width: 200 }} /><col /><col style={{ width: 150 }} /><col style={{ width: 110 }} /><col style={{ width: 230 }} /></colgroup>
            <thead><tr><th>Marka · Model</th><th>Alt model</th><th>Model yılı</th><th>Donanım</th><th>İşlemler</th></tr></thead>
            {res.items.map((t) => (
              <tbody key={t.id} className={open === t.id ? "open" : ""}>
                <tr className="lmain" onClick={() => setOpen(open === t.id ? null : t.id)}>
                  <td title={`${t.brand} ${t.model}`}><b>{t.brand}</b> {t.model}</td>
                  <td title={t.sub_model}>{t.sub_model}</td>
                  <td>{years(t)}</td>
                  <td><Badge tone="green">{t.feature_count} madde</Badge></td>
                  <td className="c-act" onClick={(e) => e.stopPropagation()}>
                    <div className="qacts">
                      <button type="button" className="qb qb-o" onClick={() => setOpen(open === t.id ? null : t.id)}>{open === t.id ? "Gizle" : "Maddeler"}</button>
                      {canEdit && <button type="button" className="qb qb-n" onClick={() => setEdit({ id: t.id })}>Düzenle</button>}
                      {canEdit && <button type="button" className="qb qb-r" onClick={() => setDel(t)}>Sil</button>}
                    </div>
                  </td>
                </tr>
                {open === t.id && <tr><td colSpan={5} style={{ whiteSpace: "normal" }}>{t.features.join(" · ") || "-"}</td></tr>}
              </tbody>
            ))}
          </table>
        </div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {edit && <EditDialog id={edit.id} onClose={() => setEdit(null)} onSaved={(m) => { setEdit(null); setOk(m); setVer((v) => v + 1); }} />}
      {del && (
        <ConfirmDialog title="Şablonu sil" danger confirmLabel="Sil"
          text={<p><b>{del.brand} {del.model} · {del.sub_model}</b> ({years(del)}) şablonu silinir. Daha önce verilmiş ilanlar etkilenmez; yalnızca yeni ilanlarda otomatik işaretleme olmaz.</p>}
          onClose={() => setDel(null)}
          onConfirm={async () => {
            const r = await rpc(sb, "admin_delete_feature_template", { p_id: del.id });
            if (r.error) return r.error;
            setOk("Şablon silindi."); setVer((v) => v + 1); return null;
          }} />
      )}
      {csvOpen && <CsvDialog sample={sampleCsv} onClose={() => setCsvOpen(false)} onDone={() => setVer((v) => v + 1)} />}
    </>
  );
}

function EditDialog({ id, onClose, onSaved }: { id: number | null; onClose: () => void; onSaved: (m: string) => void }) {
  const { sb } = useAdmin();
  const [groups, setGroups] = useState<Group[] | null>(null);
  const [brands, setBrands] = useState<Brand[]>([]);
  const [models, setModels] = useState<Model[]>([]);
  const [subs, setSubs] = useState<Sub[]>([]);
  const [brandId, setBrandId] = useState<number | "">("");
  const [modelId, setModelId] = useState<number | "">("");
  const [subId, setSubId] = useState<number | "">("");
  const [label, setLabel] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [sel, setSel] = useState<Set<number>>(new Set());
  const [loadErr, setLoadErr] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    rpc<Group[]>(sb, "admin_features").then((r) => { if (r.error) setLoadErr(r.error); else setGroups(r.data ?? []); });
    if (id == null) rpc<Brand[]>(sb, "admin_catalog_brands").then((r) => setBrands((r.data ?? []).filter((b) => b.is_active)));
    else rpc<{ brand: string; model: string; sub_model: string; sub_model_id: number; year_from: number | null; year_to: number | null; feature_ids: number[] }>(sb, "admin_get_feature_template", { p_id: id }).then((r) => {
      if (r.error || !r.data) { setLoadErr(r.error ?? "Şablon bulunamadı"); return; }
      setLabel(`${r.data.brand} ${r.data.model} · ${r.data.sub_model}`); setSubId(r.data.sub_model_id);
      setFrom(r.data.year_from?.toString() ?? ""); setTo(r.data.year_to?.toString() ?? ""); setSel(new Set(r.data.feature_ids));
    });
  }, [sb, id]);
  useEffect(() => {
    setModelId(""); setSubId(""); setModels([]); setSubs([]);
    if (id == null && brandId) rpc<Model[]>(sb, "admin_catalog_models", { p_brand: brandId }).then((r) => setModels((r.data ?? []).filter((m) => m.is_active)));
  }, [sb, id, brandId]);
  useEffect(() => {
    setSubId(""); setSubs([]);
    if (id == null && modelId) rpc<Sub[]>(sb, "admin_catalog_sub_models", { p_model: modelId }).then((r) => setSubs((r.data ?? []).filter((s) => s.is_active)));
  }, [sb, id, modelId]);

  const toggle = (fid: number) => setSel((o) => { const n = new Set(o); if (n.has(fid)) n.delete(fid); else n.add(fid); return n; });
  const setGroup = (g: Group, on: boolean) => setSel((o) => { const n = new Set(o); g.items.filter((i) => i.is_active).forEach((i) => (on ? n.add(i.id) : n.delete(i.id))); return n; });

  async function save() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_save_feature_template", {
      p_id: id, p_sub_model: subId === "" ? null : subId, p_from: from.trim() ? Number(from) : null, p_to: to.trim() ? Number(to) : null, p_features: Array.from(sel) });
    setBusy(false);
    if (r.error) { setErr(r.error); return; }
    onSaved("Şablon kaydedildi.");
  }
  const invalid = subId === "" || sel.size === 0 || (from.trim() !== "" && !/^\d{4}$/.test(from.trim())) || (to.trim() !== "" && !/^\d{4}$/.test(to.trim()));
  return (
    <Modal title={id == null ? "Şablon ekle" : "Şablonu düzenle"} wide onClose={onClose}
      footer={<><button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button>
        <button type="button" className="btn btn-p" disabled={busy || invalid} onClick={save}>{busy ? "Kaydediliyor…" : `Kaydet (${sel.size} madde)`}</button></>}>
      {loadErr && <Msg kind="err">{loadErr}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        {id == null ? (
          <div className="grid2" style={{ gridTemplateColumns: "repeat(3,minmax(0,1fr))" }}>
            <label className="fld"><span>Marka</span>
              <select value={brandId} onChange={(e) => setBrandId(e.target.value ? Number(e.target.value) : "")}>
                <option value="">Seç…</option>{brands.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></label>
            <label className="fld"><span>Model</span>
              <select value={modelId} disabled={!brandId} onChange={(e) => setModelId(e.target.value ? Number(e.target.value) : "")}>
                <option value="">Seç…</option>{models.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</select></label>
            <label className="fld"><span>Alt model</span>
              <select value={subId} disabled={!modelId} onChange={(e) => setSubId(e.target.value ? Number(e.target.value) : "")}>
                <option value="">Seç…</option>{subs.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
          </div>
        ) : <p><b>{label || "…"}</b> <span className="mute">(alt model sonradan değişmez)</span></p>}
        {id == null && modelId && subs.length === 0 && <p className="mute">Bu modelde aktif alt model yok. Önce Katalog ekranından alt model ekle.</p>}
        <div className="grid2">
          <label className="fld"><span>Model yılı başlangıç (boş = sınır yok)</span><input inputMode="numeric" maxLength={4} value={from} onChange={(e) => setFrom(e.target.value)} placeholder="örn. 2013" /></label>
          <label className="fld"><span>Model yılı bitiş (boş = sınır yok)</span><input inputMode="numeric" maxLength={4} value={to} onChange={(e) => setTo(e.target.value)} placeholder="örn. 2019" /></label>
        </div>
        <p className="mute">Aynı alt model için yıl aralıkları çakışamaz. Örnek: 2013-2019 ve 2020 ve sonrası.</p>
        {!groups && !loadErr && <Loading />}
        {groups?.filter((g) => g.is_active).map((g) => {
          const act = g.items.filter((i) => i.is_active);
          const n = act.filter((i) => sel.has(i.id)).length;
          return (
            <details key={g.id} className="feat-grp" open>
              <summary><b>{g.name}</b> <span className="mute">{n} / {act.length} seçili</span></summary>
              <div className="row" style={{ margin: "6px 0" }}>
                <button type="button" className="qb qb-o" onClick={() => setGroup(g, true)}>Hepsini seç</button>
                <button type="button" className="qb qb-o" onClick={() => setGroup(g, false)}>Temizle</button>
              </div>
              <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill,minmax(230px,1fr))", gap: "4px 14px" }}>
                {act.map((i) => <label key={i.id} className="chk"><input type="checkbox" checked={sel.has(i.id)} onChange={() => toggle(i.id)} /> {i.name}</label>)}
              </div>
            </details>
          );
        })}
      </div>
    </Modal>
  );
}

function CsvDialog({ sample, onClose, onDone }: { sample: () => void; onClose: () => void; onDone: () => void }) {
  const { sb } = useAdmin();
  const [text, setText] = useState("");
  const [fileName, setFileName] = useState("");
  const [busy, setBusy] = useState(false);
  const [progress, setProgress] = useState("");
  const [names, setNames] = useState<Set<string> | null>(null);
  const [brandNames, setBrandNames] = useState<Set<string> | null>(null);
  const [result, setResult] = useState<{ ins: number; upd: number; errs: { line: number; message: string }[]; fail: string | null } | null>(null);

  const load = useCallback(async () => {
    const [g, b] = await Promise.all([rpc<Group[]>(sb, "admin_features"), rpc<Brand[]>(sb, "admin_catalog_brands")]);
    setNames(new Set((g.data ?? []).flatMap((x) => x.items.map((i) => i.name.toLocaleLowerCase("tr")))));
    setBrandNames(new Set((b.data ?? []).map((x) => x.name.toLocaleLowerCase("tr"))));
  }, [sb]);
  useEffect(() => { load(); }, [load]);

  const parsed = useMemo(() => parseCsv(text), [text]);
  // Tarayıcıda ön kontrol: eksik alan, tanımsız marka, bilinmeyen donanım adı, dosyada aynı alt model + yıl aralığı tekrarı
  const check = useMemo(() => {
    const bad: { line: number; message: string }[] = []; const good: { row: Row; line: number }[] = []; const seen = new Set<string>();
    parsed.rows.forEach((r, i) => {
      const line = parsed.lineNos[i];
      if (!r.brand || !r.model || !r.sub_model) { bad.push({ line, message: "Marka, model ve alt model dolu olmalı" }); return; }
      if (r.features.length === 0) { bad.push({ line, message: "Donanım listesi boş" }); return; }
      if ((r.year_from && !/^\d{4}$/.test(r.year_from)) || (r.year_to && !/^\d{4}$/.test(r.year_to))) { bad.push({ line, message: "Yıl 4 haneli sayı olmalı" }); return; }
      if (brandNames && !brandNames.has(r.brand.toLocaleLowerCase("tr"))) { bad.push({ line, message: `Marka listede yok: ${r.brand}` }); return; }
      if (names) {
        const unknown = r.features.filter((f) => !names.has(f.toLocaleLowerCase("tr")));
        if (unknown.length) { bad.push({ line, message: `Bilinmeyen donanım: ${unknown.slice(0, 3).join(", ")}${unknown.length > 3 ? "…" : ""}` }); return; }
      }
      const key = [r.brand, r.model, r.vehicle_type ?? "", r.sub_model, r.year_from, r.year_to].join("|").toLocaleLowerCase("tr");
      if (seen.has(key)) { bad.push({ line, message: "Aynı alt model ve yıl aralığı dosyada tekrar ediyor" }); return; }
      seen.add(key); good.push({ row: r, line });
    });
    return { bad, good };
  }, [parsed, names, brandNames]);

  async function upload() {
    setBusy(true); setResult(null);
    const CH = 500; let ins = 0, upd = 0; const errs: { line: number; message: string }[] = []; let fail: string | null = null;
    for (let i = 0; i < check.good.length; i += CH) {
      const part = check.good.slice(i, i + CH);
      setProgress(`${Math.min(i + CH, check.good.length)} / ${check.good.length}`);
      const r = await rpc<ImportRes>(sb, "admin_import_feature_templates", { p_rows: part.map((p) => ({
        brand: p.row.brand, model: p.row.model, sub_model: p.row.sub_model, year_from: p.row.year_from, year_to: p.row.year_to,
        features: p.row.features, ...(p.row.vehicle_type ? { vehicle_type: p.row.vehicle_type } : {}) })) });
      if (r.error || !r.data) { fail = r.error ?? "Yükleme başarısız"; break; }
      ins += r.data.inserted; upd += r.data.updated;
      for (const e of r.data.errors) errs.push({ line: part[e.row - 1]?.line ?? e.row, message: e.message });
    }
    setBusy(false); setProgress(""); setResult({ ins, upd, errs, fail }); onDone();
  }

  return (
    <Modal title="Donanım şablonlarını CSV ile yükle" wide onClose={busy ? () => {} : onClose}
      footer={<><button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Kapat</button>
        {!result && <button type="button" className="btn btn-p" disabled={busy || check.good.length === 0 || !names} onClick={upload}>
          {busy ? `Yükleniyor… ${progress}` : `${check.good.length} satırı yükle`}</button>}</>}>
      <div className="stack">
        <p>Her satır bir şablondur. Sütunlar sırayla: <b>marka ; model ; alt model ; yıl başlangıç ; yıl bitiş ; donanımlar ; (isteğe bağlı) araç sınıfı kodu</b>.
          Donanımlar <code>|</code> ile ayrılır ve adları donanım listesindeki gibi yazılmalıdır. Yıllar boş bırakılabilir (sınır yok).
          Alt model önceden Katalog&apos;da olmalıdır (otomatik açılmaz). Aynı alt model ve aynı yıl aralığı varsa maddeleri <b>yenilenir</b>, yani dosyayı tekrar yüklemek güvenlidir.
          Tek seferde en çok 2000 satır; fazlası parça parça yüklenir. Excel&apos;den &quot;CSV UTF-8&quot; olarak kaydet.</p>
        <div className="row"><button type="button" className="btn btn-o" onClick={sample}>Örnek CSV indir</button></div>
        <label className="fld"><span>CSV dosyası</span>
          <input type="file" accept=".csv,.txt,text/csv,text/plain" onChange={(e) => { const f = e.target.files?.[0]; if (!f) return; setFileName(f.name); setResult(null); f.text().then(setText); }} /></label>
        <label className="fld"><span>ya da buraya yapıştır</span>
          <textarea rows={4} value={text} onChange={(e) => { setText(e.target.value); setFileName(""); setResult(null); }}
            placeholder={"Renault;Clio;1.5 dCi Joy;2013;2019;ABS|Klima|Bluetooth"} /></label>
        {text.trim() && !result && (
          <div className="card">
            <p><b>Ön kontrol</b>{fileName ? ` · ${fileName}` : ""}</p>
            {!names && <p className="mute">Donanım ve marka listesi alınıyor…</p>}
            <p><Badge tone="green">{check.good.length} satır yüklenebilir</Badge>{" "}{check.bad.length > 0 && <Badge tone="red">{check.bad.length} hatalı satır</Badge>}</p>
            <p className="mute">Biçim, marka ve donanım adları burada denetlendi. Model ve alt modelin varlığı ile yıl çakışması yükleme sırasında sunucuda denetlenir; sorunlu satırlar yükleme sonunda listelenir, diğerleri yine de işlenir.</p>
            {check.bad.length > 0 && (
              <details open><summary>Hatalı satırlar (yüklenmez)</summary>
                <ul>{check.bad.slice(0, 50).map((b, i) => <li key={i}>Satır {b.line}: {b.message}</li>)}</ul>
                {check.bad.length > 50 && <p className="mute">…ve {check.bad.length - 50} satır daha.</p>}
              </details>
            )}
          </div>
        )}
        {result && (
          <div className="card">
            {result.fail && <Msg kind="err">Yükleme yarıda kesildi: {result.fail}. Dosyayı tekrar yüklemek güvenlidir.</Msg>}
            <p><Badge tone="green">{result.ins} yeni</Badge> <Badge tone="blue">{result.upd} güncellendi</Badge> {result.errs.length > 0 && <Badge tone="red">{result.errs.length} satır işlenemedi</Badge>}</p>
            {result.errs.length > 0 && (
              <details open><summary>İşlenemeyen satırlar (dosyadaki satır numarası)</summary>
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
