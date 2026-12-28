"use client";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { fmtDateTime, type Tone } from "@/lib/admin/format";
import CityManagersDialog from "@/components/CityManagersDialog";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Pager, Tabs } from "@/components/ui";

// Vale ve bayi ekranları aynı düzeni kullanır: başvurular (onay, hesap açma) + hesaplar (liste, iş takibi, şifre).
export type Kind = "valet" | "dealer";

type App = {
  id: string; status: string; created_at: string; decided_at: string | null; decision_note: string | null; user_id: string | null; username: string | null;
  city: string; city_id?: number; district: string | null; phone: string; email: string | null;
  full_name?: string; license_class?: string; experience: string; recent_jobs?: string | null; has_files?: boolean;
  company_name?: string; tax_office?: string; tax_no?: string; contact_name?: string; address?: string; doc_count?: number;
};
type Acc = {
  user_id: string | null; id?: string; full_name?: string; name?: string; phone: string | null; status?: string; is_active?: boolean; kind?: string;
  city: string; city_id?: number; district: string | null; username: string | null; must_change_password: boolean | null; contact_name?: string | null; address?: string | null;
  open_jobs: number; jobs_month: number; jobs_total: number; rejects_month?: number; avg_rating?: number | null; open_complaints?: number; license_class?: string | null;
};
type Res<T> = { total: number; counts: Record<string, number>; items: T[] };
type Job = { id: string; code: string; status: string; package_name: string; car_city: string; created_at: string; updated_at: string; dealer?: string; valet?: string | null; rating?: number | null; rejected?: boolean; delivery_mode?: string; appointment_at?: string | null };

const APP_ST: Record<string, { label: string; tone: Tone }> = {
  pending: { label: "Onay bekliyor", tone: "orange" }, approved: { label: "Onaylı, hesap açılmadı", tone: "yellow" },
  rejected: { label: "Reddedildi", tone: "red" }, activated: { label: "Hesap açıldı", tone: "green" },
};
const REQ_ST: Record<string, string> = {
  pending_approval: "Onay bekliyor", approved: "Atama bekliyor", assigned: "Vale atandı", accepted: "Vale kabul etti", picked_up: "Teslim alındı",
  inspecting: "Ekspertizde", report_uploaded: "Rapor yüklendi", valet_done: "Teslim edildi", completed: "Tamamlandı", cancelled: "İptal",
};
const LIMIT = 25;

// Karıştırılan harfler (0/O, 1/l/I) olmayan 14 karakterlik geçici şifre
function genPassword(): string {
  const a = "ABCDEFGHJKMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
  const b = new Uint32Array(14); crypto.getRandomValues(b);
  return Array.from(b, (n) => a[n % a.length]).join("");
}
function slug(s: string): string {
  const tr: Record<string, string> = { ç: "c", ğ: "g", ı: "i", ö: "o", ş: "s", ü: "u" };
  return s.toLocaleLowerCase("tr").replace(/[çğıöşü]/g, (c) => tr[c]).replace(/[^a-z0-9]+/g, ".").replace(/^\.+|\.+$/g, "").slice(0, 24);
}

export default function PartnerBoard({ kind }: { kind: Kind }) {
  const { sb, act: actOk, hasAct } = useAdmin();
  // Düğme düğme yetki: kutucuk varsa düğme görünür, kayıt kişinin illerinde değilse pasif olur (asıl denetim sunucuda).
  const kApp = kind === "valet" ? "expertise.valet.application" : "dealer.application";
  const kMan = kind === "valet" ? "expertise.valet.manage" : "dealer.manage";
  const noCity = (k: string, c?: number) => !actOk(k, c ?? null);
  const isV = kind === "valet";
  const [tab, setTab] = useState("app:pending");
  const [qInput, setQInput] = useState(""); const [q, setQ] = useState("");
  const [city, setCity] = useState<number | "">("");
  const [dKind, setDKind] = useState<string>("");
  const [cities, setCities] = useState<{ id: number; name: string }[]>([]);
  const [offset, setOffset] = useState(0);
  const [appsRes, setAppsRes] = useState<Res<App> | null>(null);
  const [accRes, setAccRes] = useState<Res<Acc> | null>(null);
  const [counts, setCounts] = useState<{ app: Record<string, number>; acc: Record<string, number> }>({ app: {}, acc: {} });
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [open, setOpen] = useState<string | null>(null);
  const [act, setAct] = useState<{ t: "activate" | "reject"; a: App } | { t: "reset"; x: Acc } | { t: "toggle"; x: Acc } | { t: "managers"; city: string | null } | null>(null);
  const [cred, setCred] = useState<{ username: string; password: string; name: string } | null>(null);
  const seq = useRef(0);

  const isApp = tab.startsWith("app:");
  const sub = tab.slice(tab.indexOf(":") + 1);
  const apps = isV ? "admin_list_valet_applications" : "admin_list_dealer_applications";
  const list = isV ? "admin_list_valets" : "admin_list_dealers";

  useEffect(() => { void rpc<{ id: number; name: string }[]>(sb, "list_cities").then((r) => setCities(r.data ?? [])); }, [sb]);

  const load = useCallback(async () => {
    const my = ++seq.current;
    setBusy(true);
    const p_city = city === "" ? null : city;
    // Sekme sayaçları için iki listenin de sayacı gerekir: açık olmayan 1 kayıtlık istekle alınır
    const a = isApp
      ? await rpc<Res<App>>(sb, apps, { p_status: sub, p_city, p_q: q || null, p_limit: LIMIT, p_offset: offset })
      : await rpc<Res<App>>(sb, apps, { p_limit: 1, p_offset: 0 });
    const l = !isApp
      ? await rpc<Res<Acc>>(sb, list, isV
        ? { p_q: q || null, p_status: sub, p_city, p_limit: LIMIT, p_offset: offset }
        : { p_q: q || null, p_kind: dKind || null, p_active: sub === "active", p_city, p_limit: LIMIT, p_offset: offset })
      : await rpc<Res<Acc>>(sb, list, { p_limit: 1, p_offset: 0 });
    if (my !== seq.current) return;
    setBusy(false);
    const e = a.error ?? l.error;
    if (e) return setErr(e);
    setErr(null);
    if (isApp) setAppsRes(a.data);
    else setAccRes(l.data);
    setCounts({ app: a.data?.counts ?? {}, acc: l.data?.counts ?? {} });
  }, [sb, isApp, sub, q, city, dKind, offset, apps, list, isV]);
  useEffect(() => { void load(); }, [load]);

  const done = async (t: string) => { setOk(t); await load(); };
  const word = isV ? "Vale" : "Bayi";
  const tabs = [
    { key: "app:pending", label: "Bekleyen başvurular", count: counts.app.pending ?? 0, warn: true },
    { key: "app:approved", label: "Onaylı, hesap açılacak", count: counts.app.approved ?? 0, warn: true },
    { key: "app:activated", label: "Hesabı açılanlar", count: counts.app.activated ?? 0 },
    { key: "app:rejected", label: "Reddedilenler", count: counts.app.rejected ?? 0 },
    isV ? { key: "acc:active", label: "Aktif valeler", count: counts.acc.active ?? 0 } : { key: "acc:active", label: "Aktif bayiler", count: counts.acc.active ?? 0 },
    isV ? { key: "acc:suspended", label: "Askıdaki valeler", count: counts.acc.suspended ?? 0 } : { key: "acc:inactive", label: "Pasif bayiler", count: counts.acc.inactive ?? 0 },
  ];

  return (
    <>
      <PageHead title={isV ? "Valeler" : "Bayiler"}
        sub={isV ? "Vale başvurularını onayla, panel hesabı aç (kullanıcı adı + geçici şifre), valelerin işlerini ve performansını izle."
                 : "Bayi başvurularını onayla, panel hesabı aç (kullanıcı adı + geçici şifre), bayilerin işlerini izle. Anlaşmalı firmalar elle eklenir."}
        right={<button type="button" className="btn btn-o" onClick={() => setAct({ t: "managers", city: null })}>Şehir yöneticileri</button>} />
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOffset(0); setOpen(null); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)}
          placeholder={isV ? "Ad, telefon ya da kullanıcı adı" : "Firma, yetkili, telefon, kullanıcı adı ya da vergi no"} aria-label="Ara" />
        <select value={city} onChange={(e) => { setCity(e.target.value === "" ? "" : Number(e.target.value)); setOffset(0); }} aria-label="İl">
          <option value="">Tüm iller</option>{cities.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
        </select>
        {!isV && !isApp && (
          <select value={dKind} onChange={(e) => { setDKind(e.target.value); setOffset(0); }} aria-label="Tür">
            <option value="">Tüm türler</option><option value="franchise">Kendi bayimiz</option><option value="contracted">Anlaşmalı firma</option>
          </select>)}
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Temizle</button>}
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      {busy && !(isApp ? appsRes : accRes) && <Loading />}

      {isApp && appsRes && (appsRes.items.length === 0 ? <Empty>Bu durumda başvuru yok.</Empty> : (
        <div className="tcard ltable ltable-auto" style={{ opacity: busy ? 0.7 : 1 }}>
          <table>
            <thead><tr><th>{isV ? "Başvuran" : "Firma"}</th><th>İl</th><th>İletişim</th><th>Durum</th><th>Tarih</th><th></th></tr></thead>
            <tbody>{appsRes.items.map((a) => {
              const s = APP_ST[a.status]; const isOpen = open === a.id;
              return (
                <Fragment key={a.id}>
                  <tr className={"lmain" + (a.status === "pending" ? " st-pend" : "")} onClick={() => setOpen(isOpen ? null : a.id)}>
                    <td><b>{isV ? a.full_name : a.company_name}</b>{!isV && <><br /><small className="mute">{a.contact_name}</small></>}</td>
                    <td>{a.city}{a.district ? ` / ${a.district}` : ""}</td>
                    <td>{a.phone}{a.email && <><br /><small className="mute">{a.email}</small></>}</td>
                    <td><Badge tone={s?.tone ?? "gray"}>{s?.label ?? a.status}</Badge>{a.username && <><br /><small className="mute">Kullanıcı adı: {a.username}</small></>}</td>
                    <td>{fmtDateTime(a.created_at)}</td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts">
                        {hasAct(kApp) && (a.status === "pending" || a.status === "approved") && <button type="button" className="qb qb-g" disabled={noCity(kApp, a.city_id)} title={noCity(kApp, a.city_id) ? "Bu il için yetkin yok" : undefined} onClick={() => setAct({ t: "activate", a })}>{a.status === "pending" ? "Onayla ve hesap aç" : "Hesap aç"}</button>}
                        {hasAct(kApp) && a.status === "pending" && <button type="button" className="qb qb-r" disabled={noCity(kApp, a.city_id)} title={noCity(kApp, a.city_id) ? "Bu il için yetkin yok" : undefined} onClick={() => setAct({ t: "reject", a })}>Reddet</button>}
                        <button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : a.id)}>{isOpen ? "▴" : "▾ Ayrıntı"}</button>
                      </div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={6} style={{ background: "#F7F9FF" }}><AppDetail a={a} isV={isV} /></td></tr>}
                </Fragment>
              );
            })}</tbody>
          </table>
        </div>
      ))}
      {isApp && appsRes && <Pager total={appsRes.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {!isApp && accRes && (accRes.items.length === 0 ? <Empty>Kayıt yok.</Empty> : (
        <div className="tcard ltable ltable-auto" style={{ opacity: busy ? 0.7 : 1 }}>
          <table>
            <thead><tr><th>{word}</th><th>İl</th><th>Panel hesabı</th><th className="num">Açık iş</th><th className="num">Bu ay</th><th className="num">Toplam</th>{isV && <th className="num">Puan</th>}<th></th></tr></thead>
            <tbody>{accRes.items.map((x) => {
              const key = (isV ? x.user_id : x.id) as string; const isOpen = open === key;
              const name = isV ? x.full_name : x.name;
              const inactive = isV ? x.status === "suspended" : x.is_active === false;
              return (
                <Fragment key={key}>
                  <tr className="lmain" onClick={() => setOpen(isOpen ? null : key)}>
                    <td><b>{name}</b>{!isV && <> <Badge tone={x.kind === "franchise" ? "navy" : "gray"}>{x.kind === "franchise" ? "Kendi bayimiz" : "Anlaşmalı"}</Badge></>}
                      <br /><small className="mute">{x.phone ?? "-"}{!isV && x.contact_name ? ` · ${x.contact_name}` : ""}</small></td>
                    <td>{x.city}{x.district ? ` / ${x.district}` : ""}</td>
                    <td>{x.username ? <><code>{x.username}</code>{x.must_change_password && <><br /><small className="mute">ilk girişte şifre değişecek</small></>}</> : <span className="mute">{!isV && x.kind === "contracted" ? "Hesap gerekmez" : "Yok"}</span>}
                      {inactive && <><br /><Badge tone="red">{isV ? "Askıda" : "Pasif"}</Badge></>}</td>
                    <td className="num">{x.open_jobs}</td><td className="num">{x.jobs_month}</td><td className="num">{x.jobs_total}</td>
                    {isV && <td className="num">{x.avg_rating ?? "-"}{(x.open_complaints ?? 0) > 0 && <><br /><Badge tone="red">{x.open_complaints} şikayet</Badge></>}</td>}
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts">
                        {hasAct(kMan) && <button type="button" className={"qb " + (inactive ? "qb-g" : "qb-r")} disabled={noCity(kMan, x.city_id)} title={noCity(kMan, x.city_id) ? "Bu il için yetkin yok" : undefined} onClick={() => setAct({ t: "toggle", x })}>{inactive ? "Aktif et" : isV ? "Askıya al" : "Pasife al"}</button>}
                        {hasAct(kMan) && x.username && x.user_id && <button type="button" className="qb qb-o" disabled={noCity(kMan, x.city_id)} title={noCity(kMan, x.city_id) ? "Bu il için yetkin yok" : undefined} onClick={() => setAct({ t: "reset", x })}>Şifre sıfırla</button>}
                        {x.city && <button type="button" className="qb qb-o" onClick={() => setAct({ t: "managers", city: x.city })}>Yönetici</button>}
                        <button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : key)}>{isOpen ? "▴" : "▾ İşler"}</button>
                      </div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={isV ? 8 : 7} style={{ background: "#F7F9FF" }}><Jobs kind={kind} id={key} x={x} /></td></tr>}
                </Fragment>
              );
            })}</tbody>
          </table>
        </div>
      ))}
      {!isApp && accRes && <Pager total={accRes.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {act?.t === "activate" && <ActivateDialog kind={kind} a={act.a} onClose={() => setAct(null)} onDone={(c) => { setAct(null); setCred(c); void done(`${c.name} için hesap açıldı.`); }} />}
      {act?.t === "reject" && (
        <ConfirmDialog title={`${isV ? act.a.full_name : act.a.company_name} başvurusunu reddet`} confirmLabel="Reddet" danger reasonLabel="Ret nedeni" minReason={5} onClose={() => setAct(null)}
          text={<p>Yüklenen belgeler silinmek üzere işaretlenir. Ret nedeni kayda geçer.</p>}
          onConfirm={async (reason) => {
            const r = await rpc(sb, isV ? "admin_decide_valet_application" : "admin_decide_dealer_application", { p_id: act.a.id, p_approve: false, p_note: reason });
            if (r.error) return r.error; await done("Başvuru reddedildi."); return null;
          }} />)}
      {act?.t === "toggle" && (() => {
        const x = act.x; const inactive = isV ? x.status === "suspended" : x.is_active === false;
        return (
          <ConfirmDialog title={`${isV ? x.full_name : x.name}: ${inactive ? "aktif et" : isV ? "askıya al" : "pasife al"}`} confirmLabel="Evet" danger={!inactive} onClose={() => setAct(null)}
            text={<p>{inactive ? "Yeniden iş alabilir." : `Yeni iş ataması yapılamaz${isV ? "" : " ve bayi talep formunda görünmez"}. Mevcut açık işler (${x.open_jobs}) sürer; gerekirse Ekspertiz talepleri ekranından başka ${isV ? "vale" : "bayi"} atayabilirsin.`}</p>}
            onConfirm={async () => {
              const r = isV
                ? await rpc(sb, "admin_set_valet_status", { p_user: x.user_id, p_status: inactive ? "active" : "suspended" })
                : await rpc(sb, "admin_set_dealer_active", { p_id: x.id, p_active: inactive });
              if (r.error) return r.error; await done("Kaydedildi."); return null;
            }} />);
      })()}
      {act?.t === "reset" && <ResetDialog x={act.x} onClose={() => setAct(null)} onDone={(c) => { setAct(null); setCred(c); void done("Şifre sıfırlandı."); }} />}
      {act?.t === "managers" && <CityManagersDialog cities={cities} startCity={act.city} onClose={() => setAct(null)} />}
      {cred && <CredDialog c={cred} onClose={() => setCred(null)} />}
    </>
  );
}

function AppFiles({ a, isV }: { a: App; isV: boolean }) {
  const { sb } = useAdmin();
  const [files, setFiles] = useState<{ label: string; path: string | null }[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function load() {
    setBusy(true); setErr(null);
    const r = await rpc<{ label: string; path: string | null }[]>(sb, "admin_application_files", { p_kind: isV ? "valet" : "dealer", p_id: a.id });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setFiles(r.data ?? []);
  }
  async function openFile(path: string) {
    const u = await sb.storage.from("partner-applications").createSignedUrl(path, 120);
    if (u.error || !u.data) return setErr("Belge açılamadı: " + (u.error?.message ?? ""));
    window.open(u.data.signedUrl, "_blank", "noopener,noreferrer");
  }
  return (
    <div style={{ gridColumn: "1 / -1" }}>
      {!files && <button type="button" className="btn btn-n" disabled={busy} onClick={load}>{busy ? "Yükleniyor…" : "Belgeleri göster"}</button>}
      {files && (files.length === 0 ? <span>Yüklenen belge yok.</span> : files.filter((f) => f.path).map((f) => (
        <button key={f.path} type="button" className="btn btn-o" style={{ marginRight: 8 }} onClick={() => openFile(f.path!)}>{f.label}</button>
      )))}
      {err && <p className="alert alert-err" style={{ marginTop: 8 }}>{err}</p>}
    </div>
  );
}

function AppDetail({ a, isV }: { a: App; isV: boolean }) {
  return (
    <div className="grid2" style={{ margin: "8px 0" }}>
      <AppFiles a={a} isV={isV} />
      <p style={{ margin: 0 }}>
        {isV ? <><b>Ehliyet sınıfı:</b> {a.license_class}<br /><b>Adres:</b> {a.address ?? "-"}<br /></> : <><b>Vergi dairesi / no:</b> {a.tax_office} / {a.tax_no}<br /><b>Adres:</b> {a.address}<br /></>}
        <b>Deneyim:</b> {a.experience}<br />
        {isV && a.recent_jobs && <><b>Son işler:</b> {a.recent_jobs}<br /></>}
        {isV ? <><b>Belgeler:</b> {a.has_files ? "Fotoğraf, sicil, ikametgah ve CV yüklü" : "Yüklenen belge yok"}</> : <><b>Belge sayısı:</b> {a.doc_count}</>}
      </p>
      <p style={{ margin: 0 }}>
        {a.decided_at && <><b>Karar:</b> {fmtDateTime(a.decided_at)}<br /></>}
        {a.decision_note && <><b>Not:</b> {a.decision_note}</>}
      </p>
    </div>
  );
}

function Jobs({ kind, id, x }: { kind: Kind; id: string; x: Acc }) {
  const { sb } = useAdmin();
  const [jobs, setJobs] = useState<Job[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    void rpc<Job[]>(sb, kind === "valet" ? "admin_valet_jobs" : "admin_dealer_jobs", kind === "valet" ? { p_user: id } : { p_dealer: id }).then((r) => r.error ? setErr(r.error) : setJobs(r.data ?? []));
  }, [sb, kind, id]);
  if (err) return <Msg kind="err">{err}</Msg>;
  if (!jobs) return <Loading />;
  return (
    <div style={{ margin: "8px 0" }}>
      {kind === "valet" && <p className="mute" style={{ margin: "0 0 6px" }}>Bu ay ret: {x.rejects_month ?? 0} · Açık şikayet: {x.open_complaints ?? 0}{x.license_class ? ` · Ehliyet: ${x.license_class}` : ""}</p>}
      {jobs.length === 0 ? <p className="mute">Henüz iş yok.</p> : (
        <table>
          <thead><tr><th>Talep</th><th>Durum</th><th>Paket</th><th>Araç ili</th><th>{kind === "valet" ? "Bayi" : "Vale / teslim"}</th><th>Tarih</th>{kind === "valet" && <th>Puan</th>}</tr></thead>
          <tbody>{jobs.map((j) => (
            <tr key={j.id}>
              <td><b>{j.code}</b></td><td>{REQ_ST[j.status] ?? j.status}{j.rejected && <> <Badge tone="red">Reddetti</Badge></>}</td><td>{j.package_name}</td><td>{j.car_city}</td>
              <td>{kind === "valet" ? j.dealer : (j.delivery_mode === "self" ? `Kendi getirdi ${fmtDateTime(j.appointment_at)}` : (j.valet ?? "Vale atanmadı"))}</td>
              <td>{fmtDateTime(j.created_at)}</td>{kind === "valet" && <td>{j.rating ?? "-"}</td>}
            </tr>))}</tbody>
        </table>
      )}
    </div>
  );
}

function ActivateDialog({ kind, a, onClose, onDone }: { kind: Kind; a: App; onClose: () => void; onDone: (c: { username: string; password: string; name: string }) => void }) {
  const { sb } = useAdmin();
  const isV = kind === "valet";
  const name = (isV ? a.full_name : a.contact_name) ?? "";
  const [username, setUsername] = useState(slug(name));
  const [password, setPassword] = useState(genPassword());
  const [note, setNote] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const bad = !/^[a-z0-9._-]{3,32}$/.test(username) || password.length < 12;
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, isV ? "admin_activate_valet" : "admin_activate_dealer", { p_application: a.id, p_username: username, p_temp_password: password, p_note: note.trim() || null });
    setBusy(false);
    if (r.error) return setErr(r.error);
    onDone({ username, password, name: (isV ? a.full_name : a.company_name) ?? name });
  }
  return (
    <Modal title={`${isV ? a.full_name : a.company_name}: hesap aç`} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={bad || busy} onClick={go}>{busy ? "Açılıyor…" : a.status === "pending" ? "Onayla ve hesabı aç" : "Hesabı aç"}</button></>}>
      <p className="mute">Başvuru {a.status === "pending" ? "onaylanır ve " : ""}panel girişi için bir hesap açılır. Kullanıcı adı ve geçici şifreyi başvurana sen iletirsin; ilk girişte şifresini değiştirmesi istenir.</p>
      <div className="grid2">
        <label className="fld"><span>Kullanıcı adı (küçük harf, rakam, . _ -)</span>
          <input value={username} onChange={(e) => setUsername(e.target.value.toLowerCase().trim())} autoFocus /></label>
        <label className="fld"><span>Geçici şifre (en az 12 karakter)</span>
          <div className="row"><input style={{ flex: 1 }} value={password} onChange={(e) => setPassword(e.target.value)} />
            <button type="button" className="btn btn-o" onClick={() => setPassword(genPassword())}>Yenile</button></div></label>
      </div>
      {a.status === "pending" && <label className="fld"><span>Onay notu (isteğe bağlı)</span><input value={note} onChange={(e) => setNote(e.target.value)} /></label>}
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

function ResetDialog({ x, onClose, onDone }: { x: Acc; onClose: () => void; onDone: (c: { username: string; password: string; name: string }) => void }) {
  const { sb } = useAdmin();
  const [password, setPassword] = useState(genPassword());
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function go() {
    setBusy(true); setErr(null);
    const r = await rpc(sb, "admin_reset_partner_password", { p_user: x.user_id, p_temp_password: password });
    setBusy(false);
    if (r.error) return setErr(r.error);
    onDone({ username: x.username ?? "", password, name: (x.full_name ?? x.name) ?? "" });
  }
  return (
    <Modal title={`${x.full_name ?? x.name}: şifre sıfırla`} onClose={busy ? () => {} : onClose} footer={<>
      <button type="button" className="btn btn-o" disabled={busy} onClick={onClose}>Vazgeç</button>
      <button type="button" className="btn btn-p" disabled={password.length < 12 || busy} onClick={go}>{busy ? "Kaydediliyor…" : "Şifreyi sıfırla"}</button></>}>
      <p className="mute">Açık oturumlar kapanır; kişi yeni geçici şifreyle girip şifresini değiştirir. Kullanıcı adı: <code>{x.username}</code></p>
      <label className="fld"><span>Yeni geçici şifre (en az 12 karakter)</span>
        <div className="row"><input style={{ flex: 1 }} value={password} onChange={(e) => setPassword(e.target.value)} />
          <button type="button" className="btn btn-o" onClick={() => setPassword(genPassword())}>Yenile</button></div></label>
      {err && <Msg kind="err">{err}</Msg>}
    </Modal>
  );
}

// Geçici şifre yalnızca bu pencerede gösterilir; kapatınca bir daha görülemez (sıfırlama gerekir).
function CredDialog({ c, onClose }: { c: { username: string; password: string; name: string }; onClose: () => void }) {
  const [copied, setCopied] = useState(false);
  const text = `Kullanıcı adı: ${c.username}\nGeçici şifre: ${c.password}`;
  return (
    <Modal title="Giriş bilgileri" onClose={onClose} footer={<button type="button" className="btn btn-p" onClick={onClose}>Tamam, ilettim</button>}>
      <Msg kind="info">Bu şifre bir daha gösterilmez. Bilgileri {c.name} adlı kişiye ilet; ilk girişte şifresini değiştirecek.</Msg>
      <pre style={{ background: "#F7F8FB", padding: 12, borderRadius: 8, userSelect: "all" }}>{text}</pre>
      <button type="button" className="btn btn-o" onClick={() => { void navigator.clipboard?.writeText(text).then(() => setCopied(true)); }}>{copied ? "Kopyalandı ✓" : "Kopyala"}</button>
    </Modal>
  );
}

