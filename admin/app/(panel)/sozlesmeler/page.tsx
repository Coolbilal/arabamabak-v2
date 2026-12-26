"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Empty, Loading, Modal, Msg, PageHead, Tabs, fmtDate } from "@/components/ui";
import { RichEditor, RichView } from "@/components/RichEditor";
import { isEmptyHtml } from "@/lib/admin/richtext";

type Doc = {
  code: string; title: string; places: string[]; required: boolean; active: boolean; sort: number;
  version: number | null; versions: number; has_body: boolean; pdf_path: string | null; published_at: string | null;
  accepted_current: number; accepted_total: number;
};
type Ver = { version: number; note: string | null; published_at: string; published_by: string | null; body: string | null; pdf_path: string | null; accepted: number };
type Txt = { key: string; value: string; description: string };

// Sunucudaki izinli yerlerle aynı (legal.documents.places)
const PLACES: { key: string; label: string; hint?: string }[] = [
  { key: "signup", label: "Üye olma", hint: "Şimdilik yalnızca Üyelik sözleşmesi ve KVKK metni üye olma formunda kullanılır." },
  { key: "listing", label: "İlan verme (ilk adım)" },
  { key: "sit_down", label: "Masaya oturma" },
  { key: "expertise", label: "Ekspertiz talebi" },
  { key: "topup", label: "Cüzdana para yükleme" },
  { key: "partner_apply", label: "Vale / bayi başvurusu", hint: "Üyelik gerekmediği için kabul yalnızca formda işaretlenir, sunucuya kayıt yazılmaz." },
];
const placeLabel = (k: string) => PLACES.find((p) => p.key === k)?.label ?? k;
const pdfUrl = (path: string) => `${process.env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/legal-docs/${path}`;

export default function Sozlesmeler() {
  const { sb, hasAct } = useAdmin();
  const canDoc = hasAct("general.legal.document"); const canPub = hasAct("general.legal.publish"); const canTexts = hasAct("general.legal.texts");
  const [tab, setTab] = useState("docs");
  const [docs, setDocs] = useState<Doc[] | null>(null);
  const [texts, setTexts] = useState<Txt[] | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [edit, setEdit] = useState<Doc | "new" | null>(null);
  const [pub, setPub] = useState<Doc | null>(null);
  const [vers, setVers] = useState<{ doc: Doc; rows: Ver[] } | null>(null);

  const load = useCallback(async () => {
    const [d, t] = await Promise.all([rpc<Doc[]>(sb, "admin_legal_documents"), rpc<Txt[]>(sb, "admin_legal_texts")]);
    if (d.error) setMsg({ kind: "err", text: d.error });
    setDocs(d.data ?? []); setTexts(t.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  async function showVersions(doc: Doc) {
    const r = await rpc<Ver[]>(sb, "admin_legal_versions", { p_code: doc.code });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setVers({ doc, rows: r.data ?? [] });
  }

  return (
    <>
      <PageHead title="Metinler ve sözleşmeler" sub="Sözleşmeleri yazı ya da PDF olarak yükle. İlgili adımda kullanıcı kutucuğu işaretlerken metin pencerede açılır; sonuna kadar okuyunca kabul edebilir. İçeriği olmayan sözleşme hiçbir yerde istenmez. Yeni sürüm yayınlayınca eski sürüm silinmez; kim hangi sürümü ne zaman kabul etti kayıtlı kalır." right={canDoc ? <button type="button" className="btn btn-p" onClick={() => setEdit("new")}>Yeni sözleşme</button> : undefined} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      <Tabs items={[{ key: "docs", label: "Sözleşmeler", count: docs?.length }, { key: "texts", label: "Kısa metinler", count: texts?.length }]} value={tab} onChange={setTab} />

      {tab === "docs" && (docs === null ? <Loading /> : docs.length === 0 ? <Empty>Kayıt yok.</Empty> : (
        <section className="card">
          <table className="ltable ltable-auto">
            <thead><tr><th>Sözleşme</th><th>Nerede istenir</th><th>Durum</th><th>Kabul (güncel / toplam)</th><th></th></tr></thead>
            <tbody>
              {docs.map((d) => (
                <tr key={d.code}>
                  <td><strong>{d.title}</strong><br /><small className="mute"><code>{d.code}</code></small></td>
                  <td>{d.places.length ? d.places.map(placeLabel).join(", ") : <span className="mute">{d.code === "listing_contact" ? "İlan verirken iletişim kutucuğunun yanında bağlantı" : "Hiçbir yerde"}</span>}
                    {" "}{d.required ? <Badge tone="gray">zorunlu</Badge> : <Badge tone="gray">isteğe bağlı</Badge>}</td>
                  <td>
                    {!d.active ? <Badge tone="gray">Kapalı</Badge>
                      : d.version == null ? <Badge tone="red">İçerik yok (istenmez)</Badge>
                      : <Badge tone="green">Yayında · sürüm {d.version}</Badge>}
                    {d.published_at && <><br /><small className="mute">{fmtDate(d.published_at)}{d.pdf_path ? " · PDF var" : ""}{d.has_body ? " · yazı var" : ""}</small></>}
                  </td>
                  <td>{d.accepted_current} / {d.accepted_total}</td>
                  <td>
                    <div className="row" style={{ flexWrap: "wrap", gap: 6 }}>
                      {canPub && <button type="button" className="btn btn-p btn-s" onClick={() => setPub(d)}>{d.version == null ? "İçerik yaz" : "Yeni sürüm yaz"}</button>}
                      {canDoc && <button type="button" className="btn btn-o btn-s" onClick={() => setEdit(d)}>Ayarlar</button>}
                      {d.versions > 0 && <button type="button" className="btn btn-o btn-s" onClick={() => showVersions(d)}>Sürümler ({d.versions})</button>}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      ))}

      {tab === "texts" && (texts === null ? <Loading /> : (
        <TextsTab rows={texts} canEdit={canTexts} onSave={async (key, value) => {
          const r = await rpc(sb, "admin_set_legal_text", { p_key: key, p_value: value });
          if (r.error) return r.error;
          setMsg({ kind: "ok", text: "Metin kaydedildi; sitede hemen görünür." });
          await load();
          return null;
        }} />
      ))}

      {edit && <EditDoc doc={edit === "new" ? null : edit} onClose={() => setEdit(null)} onSaved={async (t) => { setEdit(null); setMsg({ kind: "ok", text: t }); await load(); }} />}
      {pub && <PublishDoc doc={pub} onClose={() => setPub(null)} onDone={async (t) => { setPub(null); setMsg({ kind: "ok", text: t }); await load(); }} />}
      {vers && (
        <Modal title={`${vers.doc.title}: sürümler`} wide onClose={() => setVers(null)}>
          {vers.rows.map((v) => (
            <details key={v.version} style={{ marginBottom: 8 }} open={v.version === vers.doc.version}>
              <summary><strong>Sürüm {v.version}</strong> · {fmtDate(v.published_at)} · {v.published_by ?? "—"} · {v.accepted} kabul{v.note ? ` · ${v.note}` : ""}</summary>
              {v.pdf_path && <p><a className="btn btn-o btn-s" href={pdfUrl(v.pdf_path)} target="_blank" rel="noopener noreferrer">PDF'i aç</a></p>}
              {v.body && <RichView body={v.body} style={{ background: "#F7F7F5", padding: 10, borderRadius: 8, maxHeight: 260, overflow: "auto" }} />}
            </details>
          ))}
        </Modal>
      )}
    </>
  );
}

function TextsTab({ rows, canEdit, onSave }: { rows: Txt[]; canEdit: boolean; onSave: (key: string, value: string) => Promise<string | null> }) {
  const [draft, setDraft] = useState<Record<string, string>>({});
  const [err, setErr] = useState<{ key: string; text: string } | null>(null);
  const [busy, setBusy] = useState("");
  return (
    <section className="card">
      <p className="sub" style={{ marginTop: 0 }}>Sitede görünen kısa yazılar. Kaydedince hemen değişir; her değişiklik geçmişe ve denetim kaydına yazılır.</p>
      <div className="stack">
        {rows.map((r) => {
          const v = r.key in draft ? draft[r.key] : r.value;
          const changed = v.trim() !== r.value;
          return (
            <div key={r.key} className="fld">
              <label htmlFor={r.key}>{r.description || r.key}</label>
              <textarea id={r.key} rows={3} value={v} maxLength={600} disabled={!canEdit} onChange={(e) => setDraft((d) => ({ ...d, [r.key]: e.target.value }))} />
              <div className="row" style={{ justifyContent: "space-between" }}>
                <small className="mute">{v.length} / 600 karakter</small>
                {canEdit && (
                  <button type="button" className="btn btn-p btn-s" disabled={!changed || busy === r.key} onClick={async () => {
                    setErr(null); setBusy(r.key);
                    const e = await onSave(r.key, v);
                    setBusy("");
                    if (e) setErr({ key: r.key, text: e }); else setDraft((d) => { const n = { ...d }; delete n[r.key]; return n; });
                  }}>{busy === r.key ? "Kaydediliyor…" : "Kaydet"}</button>
                )}
              </div>
              {err?.key === r.key && <small style={{ color: "#b3261e" }}>{err.text}</small>}
            </div>
          );
        })}
      </div>
    </section>
  );
}

function EditDoc({ doc, onClose, onSaved }: { doc: Doc | null; onClose: () => void; onSaved: (text: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [code, setCode] = useState(doc?.code ?? "");
  const [title, setTitle] = useState(doc?.title ?? "");
  const [places, setPlaces] = useState<string[]>(doc?.places ?? []);
  const [required, setRequired] = useState(doc?.required ?? true);
  const [active, setActive] = useState(doc?.active ?? true);
  const [sort, setSort] = useState(String(doc?.sort ?? 100));
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const toggle = (k: string) => setPlaces((p) => (p.includes(k) ? p.filter((x) => x !== k) : [...p, k]));

  async function save() {
    setErr(null);
    if (!/^[a-z][a-z0-9_]{1,39}$/.test(code)) return setErr("Kod küçük harf, rakam ve alt çizgiden oluşmalı (en az 2 karakter), harfle başlamalı.");
    if (title.trim().length < 3) return setErr("Ad en az 3 karakter olmalı.");
    setBusy(true);
    const r = await rpc(sb, "admin_save_legal_document", { p_code: code, p_title: title.trim(), p_places: places, p_required: required, p_active: active, p_sort: Number(sort) || 100 });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onSaved(doc ? "Sözleşme ayarları kaydedildi." : "Sözleşme eklendi. İçeriğini yükleyince kullanıcıya gösterilir.");
  }
  return (
    <Modal title={doc ? "Sözleşme ayarları" : "Yeni sözleşme"} onClose={onClose}
      footer={<><button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button><button type="button" className="btn btn-p" disabled={busy} onClick={save}>{busy ? "Kaydediliyor…" : "Kaydet"}</button></>}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <div className="fld"><label htmlFor="dc">Kod (sitede adres olur: /yasal/kod)</label>
          <input id="dc" value={code} disabled={!!doc} onChange={(e) => setCode(e.target.value.toLowerCase())} placeholder="ornek_sozlesme" /></div>
        <div className="fld"><label htmlFor="dt">Ad</label><input id="dt" value={title} maxLength={120} onChange={(e) => setTitle(e.target.value)} /></div>
        <fieldset className="fld"><legend>Nerede istensin?</legend>
          {PLACES.map((p) => (
            <label key={p.key} className="chk"><input type="checkbox" checked={places.includes(p.key)} onChange={() => toggle(p.key)} />
              <span>{p.label}{p.hint && <small className="mute"> — {p.hint}</small>}</span></label>
          ))}
        </fieldset>
        <label className="chk"><input type="checkbox" checked={required} onChange={(e) => setRequired(e.target.checked)} /><span>Zorunlu (işaretlenmeden devam edilmez)</span></label>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /><span>Açık (kapalıysa hiçbir yerde istenmez ve sayfası görünmez)</span></label>
        <div className="fld"><label htmlFor="ds">Sıra (küçük olan önce)</label><input id="ds" type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></div>
      </div>
    </Modal>
  );
}

function PublishDoc({ doc, onClose, onDone }: { doc: Doc; onClose: () => void; onDone: (text: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [body, setBody] = useState("");
  const [loaded, setLoaded] = useState(doc.version == null);
  const [rk, setRk] = useState(0);
  const [file, setFile] = useState<File | null>(null);
  const [keepPdf, setKeepPdf] = useState(true);
  const [note, setNote] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  // Yeni sürüm, mevcut metnin üzerinden düzenlenir
  useEffect(() => {
    if (doc.version == null) return;
    rpc<Ver[]>(sb, "admin_legal_versions", { p_code: doc.code }).then((r) => { setBody(r.data?.[0]?.body ?? ""); setRk((n) => n + 1); setLoaded(true); });
  }, [sb, doc]);

  async function publish() {
    setErr(null);
    if (file && (file.type !== "application/pdf" || file.size > 5 * 1024 * 1024)) return setErr("PDF dosyası en çok 5 MB olabilir.");
    let pdf: string | null = !file && keepPdf ? doc.pdf_path : null;
    if (isEmptyHtml(body) && !file && !pdf) return setErr("Metin yaz ya da PDF yükle.");
    setBusy(true);
    if (file) {
      const name = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}.pdf`;
      const up = await sb.storage.from("legal-docs").upload(`${doc.code}/${name}`, file, { contentType: "application/pdf", upsert: false });
      if (up.error) { setBusy(false); return setErr("PDF yüklenemedi: " + up.error.message); }
      pdf = `${doc.code}/${name}`;
    }
    const r = await rpc<number>(sb, "admin_publish_legal_version", { p_code: doc.code, p_body: isEmptyHtml(body) ? null : body, p_pdf_path: pdf, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) return setErr(r.error);
    const reconsent = doc.code === "terms" || doc.code === "kvkk" ? " Üyelerden yeniden onay istenecek." : "";
    await onDone(`Sürüm ${r.data} yayınlandı.${reconsent}`);
  }

  return (
    <Modal title={`${doc.title}: ${doc.version == null ? "içerik yaz" : "yeni sürüm yaz"}`} wide onClose={onClose}
      footer={<><button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button><button type="button" className="btn btn-p" disabled={busy || !loaded} onClick={publish}>{busy ? "Yayınlanıyor…" : "Yayınla"}</button></>}>
      {err && <Msg kind="err">{err}</Msg>}
      {doc.version != null && <Msg kind="info">Yayınladığında sürüm {doc.version + 1} olur. Bu metni daha önce kabul etmiş olanlardan, bu metnin istendiği yerde yeniden kabul istenir.{doc.code === "terms" || doc.code === "kvkk" ? " Üyelik sözleşmesi ve KVKK için tüm üyelerden bir sonraki girişte yeniden onay alınır." : ""}</Msg>}
      <div className="stack">
        <div className="fld"><label>Metin (başlık, kalın, renk, vurgu, liste, önemli kutu kullanabilirsin; site ve pencerede aynen böyle görünür)</label>
          {loaded ? <RichEditor value={body} onChange={setBody} resetKey={rk} /> : <Loading />}</div>
        <div className="fld"><label htmlFor="pf">PDF (isteğe bağlı, en çok 5 MB)</label>
          <input id="pf" type="file" accept="application/pdf" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
          {doc.pdf_path && !file && <label className="chk"><input type="checkbox" checked={keepPdf} onChange={(e) => setKeepPdf(e.target.checked)} /><span>Mevcut PDF yeni sürümde de kalsın</span></label>}</div>
        <div className="fld"><label htmlFor="pn">Not (yalnızca yöneticiler görür; örn. ne değişti)</label>
          <input id="pn" value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} /></div>
      </div>
    </Modal>
  );
}
