"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Tabs, fmtDate } from "@/components/ui";
import { RichEditor } from "@/components/RichEditor";
import { isEmptyHtml } from "@/lib/admin/richtext";

type Page = { slug: string; title: string; active: boolean; sort: number; sections: number; active_sections: number; in_footer: number; updated_at: string };
type Sec = { id: number; title: string; body: string; sort: number; active: boolean; updated_at: string };
type Link = { id: number; label: string; kind: "page" | "legal" | "path"; ref: string; sort: number; active: boolean; visible: boolean };
type Group = { code: string; title: string; sort: number; active: boolean; links: Link[] };
type Msgs = { kind: "ok" | "err"; text: string } | null;

const KINDS = [
  { v: "page", l: "Bilgi sayfası (pencerede açılır)" },
  { v: "legal", l: "Sözleşme / yasal metin (pencerede açılır)" },
  { v: "path", l: "Sabit adres (site içi ya da https://)" },
];

export default function BilgiSayfalari() {
  const { sb, hasAct } = useAdmin();
  const canPage = hasAct("general.info.page"); const canSec = hasAct("general.info.section"); const canFooter = hasAct("general.info.footer");
  const [tab, setTab] = useState("pages");
  const [pages, setPages] = useState<Page[] | null>(null);
  const [groups, setGroups] = useState<Group[] | null>(null);
  const [msg, setMsg] = useState<Msgs>(null);
  const [editPage, setEditPage] = useState<Page | "new" | null>(null);
  const [secsOf, setSecsOf] = useState<{ page: Page; startNew: boolean } | null>(null);
  const [delPage, setDelPage] = useState<Page | null>(null);
  const [editLink, setEditLink] = useState<{ link: Link | null; group: string } | null>(null);
  const [editGroup, setEditGroup] = useState<Group | "new" | null>(null);

  const load = useCallback(async () => {
    const [p, f] = await Promise.all([rpc<Page[]>(sb, "admin_info_pages"), rpc<Group[]>(sb, "admin_footer")]);
    if (p.error) setMsg({ kind: "err", text: p.error });
    setPages(p.data ?? []); setGroups(f.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  const done = async (text: string) => { setMsg({ kind: "ok", text }); await load(); };

  return (
    <>
      <PageHead title="Bilgi sayfaları ve alt bilgi menüsü"
        sub="Sitenin alt bilgisindeki bilgilendirme sayfalarını yönet. Her sayfanın açılır alt başlıkları vardır; metinleri biçimlendirme editöründe yazarsın. Sitede pencerede açılır. İçeriği olmayan sayfa alt bilgide görünmez."
        right={canPage ? <button type="button" className="btn btn-p" onClick={() => setEditPage("new")}>Yeni sayfa</button> : undefined} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {tab === "pages" && canSec && (
        <Msg kind="info"><strong>Nasıl yazılır?</strong> Sayfanın yanındaki <strong>İçerik yaz</strong> düğmesine bas, açılan pencerede alt başlığı ve metni yaz, <strong>Kaydet</strong>. Kaydedince sayfa yayına girer; alt bilgide bağlantısı kendiliğinden çıkar. Daha fazla başlık için aynı düğme <strong>İçeriği düzenle</strong> olur.</Msg>
      )}
      <Tabs items={[{ key: "pages", label: "Sayfalar", count: pages?.length }, { key: "footer", label: "Alt bilgi menüsü", count: groups?.length }]} value={tab} onChange={setTab} />

      {tab === "pages" && (pages === null ? <Loading /> : pages.length === 0 ? <Empty>Sayfa yok.</Empty> : (
        <section className="card">
          <table className="ltable ltable-auto">
            <thead><tr><th>Sayfa</th><th>Alt başlık</th><th>Durum</th><th>Alt bilgide</th><th></th></tr></thead>
            <tbody>
              {pages.map((p) => (
                <tr key={p.slug}>
                  <td><strong>{p.title}</strong><br /><small className="mute"><code>/bilgi/{p.slug}</code></small></td>
                  <td>{p.active_sections} açık / {p.sections} <br /><small className="mute">{fmtDate(p.updated_at)}</small></td>
                  <td>{!p.active ? <Badge tone="gray">Kapalı</Badge> : p.active_sections === 0 ? <Badge tone="red">İçerik yok (görünmez)</Badge> : <Badge tone="green">Yayında</Badge>}</td>
                  <td>{p.in_footer > 0 ? `${p.in_footer} bağlantı` : <span className="mute">Menüde yok</span>}</td>
                  <td>
                    <div className="row" style={{ flexWrap: "wrap", gap: 6 }}>
                      <button type="button" className="btn btn-p btn-s" onClick={() => setSecsOf({ page: p, startNew: canSec && p.sections === 0 })}>{!canSec ? "Gör" : p.sections === 0 ? "İçerik yaz" : "İçeriği düzenle"}</button>
                      {canPage && <button type="button" className="btn btn-o btn-s" onClick={() => setEditPage(p)}>Ayarlar</button>}
                      {canPage && <button type="button" className="btn btn-o btn-s" onClick={() => setDelPage(p)}>Sil</button>}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      ))}

      {tab === "footer" && (groups === null ? <Loading /> : (
        <>
          {canFooter && <p><button type="button" className="btn btn-o" onClick={() => setEditGroup("new")}>Yeni başlık (grup)</button></p>}
          <div className="stack">
            {groups.map((g) => (
              <section className="card" key={g.code}>
                <div className="row" style={{ justifyContent: "space-between", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
                  <h3 style={{ margin: 0 }}>{g.title} {!g.active && <Badge tone="gray">Kapalı</Badge>} <small className="mute">sıra {g.sort}</small></h3>
                  {canFooter && <div className="row" style={{ gap: 6 }}>
                    <button type="button" className="btn btn-o btn-s" onClick={() => setEditGroup(g)}>Başlığı düzenle</button>
                    <button type="button" className="btn btn-p btn-s" onClick={() => setEditLink({ link: null, group: g.code })}>Bağlantı ekle</button>
                  </div>}
                </div>
                {g.links.length === 0 ? <p className="mute">Bağlantı yok (grup sitede görünmez).</p> : (
                  <table className="ltable ltable-auto">
                    <thead><tr><th>Görünen ad</th><th>Hedef</th><th>Sitede</th><th></th></tr></thead>
                    <tbody>
                      {g.links.map((l) => (
                        <tr key={l.id}>
                          <td>{l.label} <small className="mute">sıra {l.sort}</small></td>
                          <td><small>{KINDS.find((k) => k.v === l.kind)?.l.split(" (")[0]}: <code>{l.ref}</code></small></td>
                          <td>{!l.active ? <Badge tone="gray">Kapalı</Badge> : l.visible ? <Badge tone="green">Görünür</Badge> : <Badge tone="red">Gizli (içerik yok)</Badge>}</td>
                          <td>{canFooter && <button type="button" className="btn btn-o btn-s" onClick={() => setEditLink({ link: l, group: g.code })}>Düzenle</button>}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </section>
            ))}
          </div>
        </>
      ))}

      {editPage && <EditPage page={editPage === "new" ? null : editPage} onClose={() => setEditPage(null)} onSaved={async (t) => { setEditPage(null); await done(t); }} />}
      {secsOf && <Sections page={secsOf.page} startNew={secsOf.startNew} canEdit={canSec} onClose={() => { setSecsOf(null); void load(); }} />}
      {delPage && <ConfirmDialog title="Sayfayı sil" danger confirmLabel="Sil" text={<p>“{delPage.title}” sayfası ve tüm alt başlıkları silinir. Geri alınamaz. Alt bilgi menüsünde kullanılıyorsa önce oradan kaldır.</p>}
        onClose={() => setDelPage(null)} onConfirm={async () => {
          const r = await rpc(sb, "admin_delete_info_page", { p_slug: delPage.slug });
          if (r.error) return r.error;
          await done("Sayfa silindi."); return null;
        }} />}
      {editLink && <EditLink groups={groups ?? []} pages={pages ?? []} link={editLink.link} group={editLink.group} onClose={() => setEditLink(null)} onSaved={async (t) => { setEditLink(null); await done(t); }} />}
      {editGroup && <EditGroup group={editGroup === "new" ? null : editGroup} onClose={() => setEditGroup(null)} onSaved={async (t) => { setEditGroup(null); await done(t); }} />}
    </>
  );
}

function SaveBar({ busy, onClose, onSave, label = "Kaydet" }: { busy: boolean; onClose: () => void; onSave: () => void; label?: string }) {
  return <><button type="button" className="btn btn-o" onClick={onClose}>Vazgeç</button><button type="button" className="btn btn-p" disabled={busy} onClick={onSave}>{busy ? "Kaydediliyor…" : label}</button></>;
}

function EditPage({ page, onClose, onSaved }: { page: Page | null; onClose: () => void; onSaved: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [slug, setSlug] = useState(page?.slug ?? "");
  const [title, setTitle] = useState(page?.title ?? "");
  const [active, setActive] = useState(page?.active ?? true);
  const [sort, setSort] = useState(String(page?.sort ?? 100));
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function save() {
    setErr(null);
    if (!/^[a-z0-9][a-z0-9-]{1,59}$/.test(slug)) return setErr("Adres küçük harf, rakam ve tireden oluşmalı (en az 2 karakter).");
    if (title.trim().length < 2) return setErr("Başlık en az 2 karakter olmalı.");
    setBusy(true);
    const r = await rpc(sb, "admin_save_info_page", { p_slug: slug, p_title: title.trim(), p_active: active, p_sort: Number(sort) || 100, p_new: !page });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onSaved(page ? "Sayfa kaydedildi." : "Sayfa eklendi. Alt başlık ekleyince yayına girer; alt bilgide görünmesi için Alt bilgi menüsünden bağlantı ekle.");
  }
  return (
    <Modal title={page ? "Sayfa ayarları" : "Yeni sayfa"} onClose={onClose} footer={<SaveBar busy={busy} onClose={onClose} onSave={save} />}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <div className="fld"><label htmlFor="ps">Adres (sitede /bilgi/adres olur)</label>
          <input id="ps" value={slug} disabled={!!page} onChange={(e) => setSlug(e.target.value.toLowerCase())} placeholder="ornek-sayfa" /></div>
        <div className="fld"><label htmlFor="pt">Başlık</label><input id="pt" value={title} maxLength={120} onChange={(e) => setTitle(e.target.value)} /></div>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /><span>Açık (kapalıysa sitede görünmez)</span></label>
        <div className="fld"><label htmlFor="po">Sıra (küçük olan önce)</label><input id="po" type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></div>
      </div>
    </Modal>
  );
}

function Sections({ page, canEdit, startNew, onClose }: { page: Page; canEdit: boolean; startNew: boolean; onClose: () => void }) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Sec[] | null>(null);
  const [msg, setMsg] = useState<Msgs>(null);
  const [edit, setEdit] = useState<Sec | "new" | null>(startNew ? "new" : null);
  const [del, setDel] = useState<Sec | null>(null);
  const load = useCallback(async () => {
    const r = await rpc<Sec[]>(sb, "admin_info_sections", { p_slug: page.slug });
    if (r.error) setMsg({ kind: "err", text: r.error });
    setRows(r.data ?? []);
  }, [sb, page.slug]);
  useEffect(() => { void load(); }, [load]);

  async function move(s: Sec, dir: -1 | 1) {
    if (!rows) return;
    const i = rows.findIndex((x) => x.id === s.id), j = i + dir;
    if (j < 0 || j >= rows.length) return;
    // Sıra numaralarını 10'ar aralıkla yeniden yaz, ikisinin yerini değiştir
    const order = rows.map((x) => x.id);
    [order[i], order[j]] = [order[j], order[i]];
    for (let k = 0; k < order.length; k++) {
      const x = rows.find((y) => y.id === order[k])!;
      if (x.sort !== (k + 1) * 10) {
        const r = await rpc(sb, "admin_save_info_section", { p_id: x.id, p_slug: page.slug, p_title: x.title, p_body: x.body, p_sort: (k + 1) * 10, p_active: x.active });
        if (r.error) return setMsg({ kind: "err", text: r.error });
      }
    }
    await load();
  }
  async function toggle(s: Sec) {
    const r = await rpc(sb, "admin_save_info_section", { p_id: s.id, p_slug: page.slug, p_title: s.title, p_body: s.body, p_sort: s.sort, p_active: !s.active });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    await load();
  }

  return (
    <Modal title={`${page.title}: alt başlıklar`} wide onClose={onClose}
      footer={<>{canEdit && <button type="button" className="btn btn-p" onClick={() => setEdit("new")}>Alt başlık ekle</button>}<button type="button" className="btn btn-o" onClick={onClose}>Kapat</button></>}>
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      <Msg kind="info">Sitede her alt başlık tıklayınca açılır. Sıra yukarıdan aşağıya böyledir; okları kullanarak değiştir.</Msg>
      {canEdit && <p style={{ margin: 0 }}><button type="button" className="btn btn-p" onClick={() => setEdit("new")}>＋ Yeni alt başlık yaz</button></p>}
      {rows === null ? <Loading /> : rows.length === 0 ? <Empty>Henüz alt başlık yok. Yukarıdaki düğmeyle ilkini yaz; kaydedince sayfa yayına girer.</Empty> : (
        <div className="stack">
          {rows.map((s, i) => (
            <div key={s.id} className="card" style={{ padding: 10 }}>
              <div className="row" style={{ justifyContent: "space-between", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
                <div><strong>{i + 1}. {s.title} {!s.active && <Badge tone="gray">Kapalı</Badge>}</strong><br /><small className="mute">{s.body.replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim().slice(0, 110)}…</small></div>
                {canEdit && (
                  <div className="row" style={{ gap: 6 }}>
                    <button type="button" className="btn btn-o btn-s" disabled={i === 0} onClick={() => move(s, -1)} aria-label="Yukarı">↑</button>
                    <button type="button" className="btn btn-o btn-s" disabled={i === rows.length - 1} onClick={() => move(s, 1)} aria-label="Aşağı">↓</button>
                    <button type="button" className="btn btn-o btn-s" onClick={() => toggle(s)}>{s.active ? "Kapat" : "Aç"}</button>
                    <button type="button" className="btn btn-p btn-s" onClick={() => setEdit(s)}>Düzenle</button>
                    <button type="button" className="btn btn-o btn-s" onClick={() => setDel(s)}>Sil</button>
                  </div>
                )}
              </div>
            </div>
          ))}
        </div>
      )}
      {edit && <EditSection slug={page.slug} sec={edit === "new" ? null : edit} nextSort={((rows?.length ?? 0) + 1) * 10} onClose={() => setEdit(null)}
        onSaved={async () => { setEdit(null); setMsg({ kind: "ok", text: (rows?.length ?? 0) === 0 ? "Kaydedildi. Sayfa artık yayında; alt bilgideki bağlantısı sitede görünür." : "Kaydedildi." }); await load(); }} />}
      {del && <ConfirmDialog title="Alt başlığı sil" danger confirmLabel="Sil" text={<p>“{del.title}” silinir. Geri alınamaz.</p>} onClose={() => setDel(null)}
        onConfirm={async () => { const r = await rpc(sb, "admin_delete_info_section", { p_id: del.id }); if (r.error) return r.error; setMsg({ kind: "ok", text: "Silindi." }); await load(); return null; }} />}
    </Modal>
  );
}

function EditSection({ slug, sec, nextSort, onClose, onSaved }: { slug: string; sec: Sec | null; nextSort: number; onClose: () => void; onSaved: () => Promise<void> }) {
  const { sb } = useAdmin();
  const [title, setTitle] = useState(sec?.title ?? "");
  const [body, setBody] = useState(sec?.body ?? "");
  const [active, setActive] = useState(sec?.active ?? true);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function save() {
    setErr(null);
    if (title.trim().length < 2) return setErr("Alt başlık en az 2 karakter olmalı.");
    if (isEmptyHtml(body)) return setErr("Metin boş olamaz.");
    setBusy(true);
    const r = await rpc(sb, "admin_save_info_section", { p_id: sec?.id ?? null, p_slug: slug, p_title: title.trim(), p_body: body, p_sort: sec?.sort ?? nextSort, p_active: active });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onSaved();
  }
  return (
    <Modal title={sec ? "Alt başlığı düzenle" : "Yeni alt başlık"} wide onClose={onClose} footer={<SaveBar busy={busy} onClose={onClose} onSave={save} />}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <div className="fld"><label htmlFor="st">Alt başlık (sitede tıklanan satır)</label><input id="st" value={title} maxLength={160} onChange={(e) => setTitle(e.target.value)} /></div>
        <div className="fld"><label>Metin (açılınca görünen yazı)</label><RichEditor value={sec?.body ?? ""} onChange={setBody} minHeight={240} /></div>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /><span>Açık (kapalıysa sitede görünmez)</span></label>
      </div>
    </Modal>
  );
}

function EditLink({ groups, pages, link, group, onClose, onSaved }: { groups: Group[]; pages: Page[]; link: Link | null; group: string; onClose: () => void; onSaved: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [g, setG] = useState(group);
  const [label, setLabel] = useState(link?.label ?? "");
  const [kind, setKind] = useState<Link["kind"]>(link?.kind ?? "page");
  const [ref, setRef] = useState(link?.ref ?? pages[0]?.slug ?? "");
  const [sort, setSort] = useState(String(link?.sort ?? 100));
  const [active, setActive] = useState(link?.active ?? true);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirmDel, setConfirmDel] = useState(false);
  const [docs, setDocs] = useState<{ code: string; title: string }[]>([]);
  useEffect(() => { rpc<{ code: string; title: string }[]>(sb, "admin_legal_documents").then((r) => setDocs(r.data ?? [])); }, [sb]);

  function pick(k: Link["kind"]) {
    setKind(k);
    setRef(k === "page" ? pages[0]?.slug ?? "" : k === "legal" ? docs[0]?.code ?? "" : "/");
  }
  async function save() {
    setErr(null);
    if (label.trim().length < 2) return setErr("Görünen ad en az 2 karakter olmalı.");
    if (!ref.trim()) return setErr("Hedef seç ya da yaz.");
    setBusy(true);
    const r = await rpc(sb, "admin_save_footer_link", { p_id: link?.id ?? null, p_group: g, p_label: label.trim(), p_kind: kind, p_ref: ref.trim(), p_sort: Number(sort) || 100, p_active: active });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onSaved("Bağlantı kaydedildi.");
  }
  return (
    <Modal title={link ? "Bağlantıyı düzenle" : "Bağlantı ekle"} onClose={onClose}
      footer={<>{link && <button type="button" className="btn btn-o" onClick={() => setConfirmDel(true)}>Sil</button>}<SaveBar busy={busy} onClose={onClose} onSave={save} /></>}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <div className="fld"><label htmlFor="lg">Başlık (grup)</label>
          <select id="lg" value={g} onChange={(e) => setG(e.target.value)}>{groups.map((x) => <option key={x.code} value={x.code}>{x.title}</option>)}</select></div>
        <div className="fld"><label htmlFor="ll">Görünen ad</label><input id="ll" value={label} maxLength={80} onChange={(e) => setLabel(e.target.value)} /></div>
        <div className="fld"><label htmlFor="lk">Ne açılsın?</label>
          <select id="lk" value={kind} onChange={(e) => pick(e.target.value as Link["kind"])}>{KINDS.map((k) => <option key={k.v} value={k.v}>{k.l}</option>)}</select></div>
        {kind === "page" && <div className="fld"><label htmlFor="lr">Bilgi sayfası</label>
          <select id="lr" value={ref} onChange={(e) => setRef(e.target.value)}>{pages.map((p) => <option key={p.slug} value={p.slug}>{p.title}</option>)}</select></div>}
        {kind === "legal" && <div className="fld"><label htmlFor="lr">Sözleşme / yasal metin (içeriği “Metinler ve sözleşmeler” ekranından yönetilir)</label>
          <select id="lr" value={ref} onChange={(e) => setRef(e.target.value)}>{docs.map((p) => <option key={p.code} value={p.code}>{p.title}</option>)}</select></div>}
        {kind === "path" && <div className="fld"><label htmlFor="lr">Adres (örn. /ekspertiz ya da https://...)</label>
          <input id="lr" value={ref} onChange={(e) => setRef(e.target.value)} /></div>}
        <div className="fld"><label htmlFor="ls">Sıra (küçük olan önce)</label><input id="ls" type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></div>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /><span>Açık</span></label>
      </div>
      {confirmDel && link && <ConfirmDialog title="Bağlantıyı sil" danger confirmLabel="Sil" text={<p>“{link.label}” alt bilgiden kaldırılır.</p>} onClose={() => setConfirmDel(false)}
        onConfirm={async () => { const r = await rpc(sb, "admin_delete_footer_link", { p_id: link.id }); if (r.error) return r.error; await onSaved("Bağlantı silindi."); return null; }} />}
    </Modal>
  );
}

function EditGroup({ group, onClose, onSaved }: { group: Group | null; onClose: () => void; onSaved: (t: string) => Promise<void> }) {
  const { sb } = useAdmin();
  const [code, setCode] = useState(group?.code ?? "");
  const [title, setTitle] = useState(group?.title ?? "");
  const [sort, setSort] = useState(String(group?.sort ?? 100));
  const [active, setActive] = useState(group?.active ?? true);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function save() {
    setErr(null);
    if (!/^[a-z][a-z0-9_]{1,39}$/.test(code)) return setErr("Kod küçük harf, rakam ve alt çizgiden oluşmalı, harfle başlamalı.");
    if (title.trim().length < 2) return setErr("Başlık en az 2 karakter olmalı.");
    setBusy(true);
    const r = await rpc(sb, "admin_save_footer_group", { p_code: code, p_title: title.trim(), p_sort: Number(sort) || 100, p_active: active });
    setBusy(false);
    if (r.error) return setErr(r.error);
    await onSaved("Başlık kaydedildi.");
  }
  return (
    <Modal title={group ? "Başlığı düzenle" : "Yeni başlık"} onClose={onClose} footer={<SaveBar busy={busy} onClose={onClose} onSave={save} />}>
      {err && <Msg kind="err">{err}</Msg>}
      <div className="stack">
        <div className="fld"><label htmlFor="gc">Kod</label><input id="gc" value={code} disabled={!!group} onChange={(e) => setCode(e.target.value.toLowerCase())} placeholder="ornek_grup" /></div>
        <div className="fld"><label htmlFor="gt">Alt bilgide görünen başlık</label><input id="gt" value={title} maxLength={60} onChange={(e) => setTitle(e.target.value)} /></div>
        <div className="fld"><label htmlFor="gs">Sıra (küçük olan solda)</label><input id="gs" type="number" value={sort} onChange={(e) => setSort(e.target.value)} /></div>
        <label className="chk"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /><span>Açık</span></label>
      </div>
    </Modal>
  );
}
