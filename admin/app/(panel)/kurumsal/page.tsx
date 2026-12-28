"use client";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { fmtDateTime, type Tone } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Link = { user_id: string; company_name: string; status: string };
type Item = {
  user_id: string; company_name: string; short_name: string; tax_office: string; tax_no: string; rep_name: string; status: string;
  decision_note: string | null; decided_at: string | null; created_at: string; email: string | null; phone: string | null; phone_verified: boolean;
  account_name: string | null; account_status: string; city?: string | null; district?: string | null; address?: string | null; same_tax: Link[]; same_rep: Link[];
};
type Res = { counts: Record<string, number>; total: number; items: Item[] };

const LIMIT = 25;
const ST: Record<string, { label: string; tone: Tone }> = {
  pending: { label: "Onay bekliyor", tone: "orange" }, approved: { label: "Onaylı", tone: "green" },
  rejected: { label: "Reddedildi", tone: "red" }, suspended: { label: "Askıda", tone: "red" },
};
const ST_TR: Record<string, string> = { pending: "bekliyor", approved: "onaylı", rejected: "reddedilmiş", suspended: "askıda" };

export default function CorporatePage() {
  const { sb, hasAct } = useAdmin();
  const canApprove = hasAct("users.corporate.approve"); const canReject = hasAct("users.corporate.reject");
  const canSuspend = hasAct("users.corporate.suspend"); const canTc = hasAct("users.corporate.reveal_tc"); const canFiles = hasAct("users.corporate.files");
  const [tab, setTab] = useState("pending");
  const [qInput, setQInput] = useState(""); const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [open, setOpen] = useState<string | null>(null);
  const [dlg, setDlg] = useState<{ t: "approve" | "reject" | "suspend" | "tc"; it: Item } | null>(null);
  const [tc, setTc] = useState<{ name: string; value: string } | null>(null);
  const seq = useRef(0);

  const load = useCallback(async () => {
    const my = ++seq.current;
    setBusy(true);
    const r = await rpc<Res>(sb, "admin_list_corporate", { p_status: tab, p_q: q || null, p_limit: LIMIT, p_offset: offset });
    if (my !== seq.current) return;
    setBusy(false);
    if (r.error) return setErr(r.error);
    setErr(null); setRes(r.data);
  }, [sb, tab, q, offset]);
  useEffect(() => { void load(); }, [load]);
  const done = async (t: string) => { setOk(t); setOpen(null); await load(); };

  const c = res?.counts ?? {};
  const tabs = [
    { key: "pending", label: "Bekleyen", count: c.pending ?? 0, warn: true }, { key: "approved", label: "Onaylı", count: c.approved ?? 0 },
    { key: "rejected", label: "Reddedilen", count: c.rejected ?? 0 }, { key: "suspended", label: "Askıda", count: c.suspended ?? 0 },
  ];

  return (
    <>
      <PageHead title="Kurumsal başvurular" sub="Firma bilgilerini ve belgeleri incele, onayla ya da gerekçeyle reddet. Onaylanan üye kurumsal hesaba geçer; askıya alınırsa bireysele döner. EİDS yetki doğrulaması EİDS aşamasında eklenecek." />
      {ok && <Msg kind="ok">{ok}</Msg>}
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOffset(0); setOpen(null); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="Firma, yetkili, e-posta, telefon ya da vergi no" aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Temizle</button>}
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      {busy && !res && <Loading />}
      {res && (res.items.length === 0 ? <Empty>Bu durumda başvuru yok.</Empty> : (
        <div className="tcard ltable ltable-auto" style={{ opacity: busy ? 0.7 : 1 }}>
          <table>
            <thead><tr><th>Firma</th><th>Yetkili</th><th>İletişim</th><th>Durum</th><th>Başvuru</th><th></th></tr></thead>
            <tbody>{res.items.map((a) => {
              const isOpen = open === a.user_id; const s = ST[a.status];
              const warn = a.same_tax.length + a.same_rep.length;
              return (
                <Fragment key={a.user_id}>
                  <tr className={"lmain" + (a.status === "pending" ? " st-pend" : "")} onClick={() => setOpen(isOpen ? null : a.user_id)}>
                    <td><b>{a.company_name}</b><br /><small className="mute">{a.short_name} · VN {a.tax_no}</small>{warn > 0 && <> <Badge tone="orange">⚠ {warn} benzer kayıt</Badge></>}</td>
                    <td>{a.rep_name}</td>
                    <td>{a.email ?? "-"}<br /><small className="mute">{a.phone ?? "-"}{a.phone && (a.phone_verified ? " ✓" : " (doğrulanmadı)")}</small></td>
                    <td><Badge tone={s?.tone ?? "gray"}>{s?.label ?? a.status}</Badge></td>
                    <td>{fmtDateTime(a.created_at)}</td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <div className="qacts">
                        {canApprove && a.status === "pending" && <button type="button" className="qb qb-g" onClick={() => setDlg({ t: "approve", it: a })}>Onayla</button>}
                        {canReject && a.status === "pending" && <button type="button" className="qb qb-r" onClick={() => setDlg({ t: "reject", it: a })}>Reddet</button>}
                        {canSuspend && a.status === "approved" && <button type="button" className="qb qb-r" onClick={() => setDlg({ t: "suspend", it: a })}>Askıya al</button>}
                        <button type="button" className="qb qb-o" aria-expanded={isOpen} onClick={() => setOpen(isOpen ? null : a.user_id)}>{isOpen ? "▴" : "▾ Ayrıntı"}</button>
                      </div>
                    </td>
                  </tr>
                  {isOpen && <tr className="ldetail-row"><td colSpan={6} style={{ background: "#F7F9FF" }}>
                    <Detail a={a} canTc={canTc} canFiles={canFiles} onTc={() => setDlg({ t: "tc", it: a })} />
                  </td></tr>}
                </Fragment>
              );
            })}</tbody>
          </table>
        </div>
      ))}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {dlg?.t === "approve" && (
        <ConfirmDialog title={`${dlg.it.company_name} başvurusunu onayla`} confirmLabel="Onayla" onClose={() => setDlg(null)}
          reasonLabel="Not (isteğe bağlı)"
          text={<>
            <p>Onaylanınca üye kurumsal hesaba geçer; paket satın alabilir ve teklif listesinde firma kısa adıyla (<b>{dlg.it.short_name}</b>) görünür.</p>
            {(dlg.it.same_tax.length > 0 || dlg.it.same_rep.length > 0) && <Msg kind="info">Bu başvuruda benzer kayıt uyarısı var. Ayrıntıyı açıp kontrol ettiğinden emin ol.</Msg>}
          </>}
          onConfirm={async (note) => {
            const r = await rpc(sb, "admin_decide_corporate", { p_user: dlg.it.user_id, p_approve: true, p_note: note || null });
            if (r.error) return r.error; await done("Başvuru onaylandı."); return null;
          }} />)}
      {dlg?.t === "reject" && (
        <ConfirmDialog title={`${dlg.it.company_name} başvurusunu reddet`} confirmLabel="Reddet" danger reasonLabel="Ret nedeni (üyeye gösterilir)" minReason={5} onClose={() => setDlg(null)}
          text={<p>Üye aynı bilgilerle yeniden başvurabilir. Ret nedeni kayda geçer.</p>}
          onConfirm={async (reason) => {
            const r = await rpc(sb, "admin_decide_corporate", { p_user: dlg.it.user_id, p_approve: false, p_note: reason });
            if (r.error) return r.error; await done("Başvuru reddedildi."); return null;
          }} />)}
      {dlg?.t === "suspend" && (
        <ConfirmDialog title={`${dlg.it.company_name}: kurumsal hesabı askıya al`} confirmLabel="Askıya al" danger reasonLabel="Gerekçe" minReason={5} onClose={() => setDlg(null)}
          text={<p>Üye bireysel hesaba döner. Yayındaki ilanlar ve paket hakları için ayrıca kontrol gerekebilir. Gerekçe kayda geçer.</p>}
          onConfirm={async (reason) => {
            const r = await rpc(sb, "admin_suspend_corporate", { p_user: dlg.it.user_id, p_note: reason });
            if (r.error) return r.error; await done("Kurumsal hesap askıya alındı."); return null;
          }} />)}
      {dlg?.t === "tc" && (
        <ConfirmDialog title={`${dlg.it.rep_name}: T.C. kimlik no göster`} confirmLabel="Göster" reasonLabel="Görüntüleme gerekçesi" minReason={5} onClose={() => setDlg(null)}
          text={<p>T.C. numarası şifreli saklanır. Her görüntüleme gerekçesiyle birlikte kayda geçer.</p>}
          onConfirm={async (reason) => {
            const r = await rpc<string>(sb, "admin_reveal_rep_tc", { p_user: dlg.it.user_id, p_reason: reason });
            if (r.error) return r.error;
            setTc({ name: dlg.it.rep_name, value: r.data ?? "" }); setDlg(null); return null;
          }} />)}
      {tc && (
        <ConfirmDialog title={`${tc.name}: T.C. kimlik no`} confirmLabel="Kapat" onClose={() => setTc(null)}
          text={<p style={{ fontSize: 22, letterSpacing: 2 }}><b>{tc.value}</b></p>} onConfirm={async () => { setTc(null); return null; }} />)}
    </>
  );
}

function Detail({ a, canTc, canFiles, onTc }: { a: Item; canTc: boolean; canFiles: boolean; onTc: () => void }) {
  const { sb } = useAdmin();
  const [files, setFiles] = useState<{ label: string; path: string | null }[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  async function loadFiles() {
    setBusy(true); setErr(null);
    const r = await rpc<{ label: string; path: string | null }[]>(sb, "admin_corporate_files", { p_user: a.user_id });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setFiles(r.data ?? []);
  }
  async function openFile(path: string) {
    const u = await sb.storage.from("corporate-docs").createSignedUrl(path, 120);
    if (u.error || !u.data) return setErr("Belge açılamadı: " + (u.error?.message ?? ""));
    window.open(u.data.signedUrl, "_blank", "noopener,noreferrer");
  }
  return (
    <div className="grid2" style={{ margin: "8px 0" }}>
      <p style={{ margin: 0 }}>
        <b>Firma:</b> {a.company_name} ({a.short_name})<br />
        <b>Vergi dairesi / no:</b> {a.tax_office} / {a.tax_no}<br />
        <b>Firma adresi:</b> {[a.city, a.district].filter(Boolean).join(" / ") || "-"}{a.address ? ` · ${a.address}` : ""}<br />
        <b>Yetkili:</b> {a.rep_name} <small className="mute">(T.C. şifreli)</small> {canTc && <button type="button" className="qb qb-o" onClick={onTc}>T.C. göster</button>}<br />
        <b>Hesap sahibi:</b> {a.account_name || "-"} · {a.email ?? "-"} · {a.phone ?? "-"}{a.phone && (a.phone_verified ? " (telefon doğrulandı)" : " (telefon doğrulanmadı)")}<br />
        {a.decided_at && <><b>Karar:</b> {fmtDateTime(a.decided_at)}<br /></>}
        {a.decision_note && <><b>Not:</b> {a.decision_note}</>}
      </p>
      <div>
        {!files && canFiles && <button type="button" className="btn btn-n" disabled={busy} onClick={loadFiles}>{busy ? "Yükleniyor…" : "Belgeleri göster"}</button>}
        {!canFiles && <p className="mute" style={{ margin: 0 }}>Belgeleri görme yetkin yok.</p>}
        {files && files.filter((f) => f.path).map((f) => (
          <button key={f.path} type="button" className="btn btn-o" style={{ marginRight: 8 }} onClick={() => openFile(f.path!)}>{f.label}</button>))}
        {err && <p className="alert alert-err" style={{ marginTop: 8 }}>{err}</p>}
        <p className="mute" style={{ margin: "8px 0 0" }}>Belge açmak denetim kaydına yazılır. Bağlantı 2 dakika geçerlidir.</p>
      </div>
      {(a.same_tax.length > 0 || a.same_rep.length > 0) && (
        <div style={{ gridColumn: "1 / -1" }}>
          <Msg kind="info">
            <b>Kontrol uyarıları:</b>
            {a.same_tax.map((x) => <span key={"t" + x.user_id}><br />Aynı vergi numarası başka kayıtta: {x.company_name} ({ST_TR[x.status] ?? x.status})</span>)}
            {a.same_rep.map((x) => <span key={"r" + x.user_id}><br />Aynı yetkili T.C. numarası başka kayıtta: {x.company_name} ({ST_TR[x.status] ?? x.status}). Bu hesaplar birbirinin masasına oturamaz.</span>)}
          </Msg>
        </div>)}
    </div>
  );
}
