"use client";
import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { fmtDateTime } from "@/lib/admin/format";
import { Badge, ConfirmDialog, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";

// İlan şikayetleri ve hesap silme istekleri (0059). Şikayet edilen ilan kendiliğinden gizlenmez; karar çalışandadır.
type Report = {
  id: string; status: string; reason: string; note: string | null; created_at: string;
  listing_id: string; code: string | null; title: string | null; kind: string | null; listing_status: string | null;
  owner_id: string | null; owner_name: string | null; reporter_id: string | null; reporter_name: string | null; report_count: number;
  decision_note: string | null; decided_at: string | null; decided_by_name: string | null;
};
type ReportRes = { counts: Record<string, number>; total: number; items: Report[] };
type Blocker = { code: string; label: string };
type Deletion = {
  id: string; code: string; user_id: string; name: string | null; email: string | null; status: string;
  requested_at: string; scheduled_at: string; cancelled_at: string | null; cancel_source: string | null; cancel_note: string | null;
  completed_at: string | null; blockers_now: Blocker[] | null;
};
type DelRes = { counts: Record<string, number>; items: Deletion[] };

const REASON: Record<string, string> = {
  wrong_info: "Yanlış ya da eksik bilgi", fake_listing: "Sahte ilan", inappropriate: "Uygunsuz içerik", fraud: "Dolandırıcılık şüphesi", other: "Diğer",
};
const LIMIT = 25;

export default function ComplaintsPage() {
  const { hasAct } = useAdmin();
  const [section, setSection] = useState<"reports" | "deletions">("reports");
  return (
    <>
      <PageHead title="İlan şikayetleri ve hesap silme"
        sub="Üyelerin ilan şikayetlerini inceleyin ve hesap silme isteklerini izleyin. Şikayet edilen ilan kendiliğinden gizlenmez; ilanı kaldırmak için ilgili ilan ekranını kullanın." />
      <Tabs items={[{ key: "reports", label: "İlan şikayetleri" }, { key: "deletions", label: "Hesap silme istekleri" }]} value={section} onChange={(k) => setSection(k as "reports" | "deletions")} />
      {section === "reports" ? <Reports canDecide={hasAct("users.report.decide")} /> : <Deletions canCancel={hasAct("users.deletion.cancel")} />}
    </>
  );
}

function Reports({ canDecide }: { canDecide: boolean }) {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("open");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<ReportRes | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [ver, setVer] = useState(0);
  const [act, setAct] = useState<{ item: Report; decision: "resolved" | "dismissed" } | null>(null);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current;
    setBusy(true);
    rpc<ReportRes>(sb, "admin_list_listing_reports", { p_status: tab, p_q: q || null, p_limit: LIMIT, p_offset: offset }).then((r) => {
      if (my !== seq.current) return;
      setBusy(false);
      if (r.error) { setErr(r.error); return; }
      setErr(null); setRes(r.data);
    });
  }, [sb, tab, q, offset, ver]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "open", label: "Açık", count: c.open ?? 0, warn: true },
    { key: "resolved", label: "Çözüldü", count: c.resolved ?? 0 },
    { key: "dismissed", label: "Reddedildi", count: c.dismissed ?? 0 },
  ];
  const change = (fn: () => void) => { fn(); setOffset(0); setOk(null); };

  return (
    <>
      <Tabs items={tabs} value={tab} onChange={(k) => change(() => setTab(k))} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); change(() => setQ(qInput.trim())); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="İlan kodu, başlık, ilan sahibi ya da şikayetçi adı" aria-label="Ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); change(() => setQ("")); }}>Aramayı temizle</button>}
      </form>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>{q ? "Aramaya uyan kayıt yok." : "Bu sekmede şikayet yok."}</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard ltable" style={{ opacity: busy ? 0.6 : 1 }}>
          <table>
            <colgroup><col style={{ width: 120 }} /><col /><col style={{ width: 170 }} /><col style={{ width: 150 }} /><col style={{ width: 150 }} /><col style={{ width: 220 }} /></colgroup>
            <thead><tr><th>İlan</th><th>Şikayet</th><th>İlan sahibi</th><th>Şikayetçi</th><th>Tarih</th><th>İşlemler</th></tr></thead>
            <tbody>
              {res.items.map((i) => (
                <tr key={i.id} className="lmain">
                  <td title={i.title ?? ""}>
                    <span className={"kchip " + (i.kind === "auction" ? "k-auc" : "k-free")}>{i.kind === "auction" ? "AA" : "Ü"}</span><b>{i.code ?? "-"}</b>
                    {i.report_count > 1 && <div><Badge tone="orange">{i.report_count} şikayet</Badge></div>}
                  </td>
                  <td>
                    <b>{REASON[i.reason] ?? i.reason}</b>
                    {i.note && <div className="mute" title={i.note}>{i.note.length > 120 ? i.note.slice(0, 120) + "…" : i.note}</div>}
                    {i.status !== "open" && (
                      <div className="mute">
                        {i.status === "resolved" ? "Çözüldü" : "Reddedildi"}: {i.decision_note} {i.decided_by_name && `· ${i.decided_by_name}`} {i.decided_at && `· ${fmtDateTime(i.decided_at)}`}
                      </div>
                    )}
                  </td>
                  <td title={i.owner_name ?? ""}>{i.owner_name ?? "-"}</td>
                  <td title={i.reporter_name ?? ""}>{i.reporter_name ?? "-"}</td>
                  <td>{fmtDateTime(i.created_at)}</td>
                  <td className="c-act">
                    <div className="qacts">
                      {i.status === "open" && (canDecide
                        ? <>
                            <button type="button" className="qb qb-g" onClick={() => setAct({ item: i, decision: "resolved" })}>✓ Çözüldü</button>
                            <button type="button" className="qb qb-r" onClick={() => setAct({ item: i, decision: "dismissed" })}>Reddet</button>
                          </>
                        : <button type="button" className="qb qb-o" disabled title="Bu işlem için yetkin yok">Yetkin yok</button>)}
                      <Link className="qb qb-o qb-open" href={`/ilanlar/${i.listing_id}`} aria-label="İlanı aç">Aç ↗</Link>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}

      {act && (
        <ConfirmDialog
          title={act.decision === "resolved" ? "Şikayeti çözüldü say" : "Şikayeti reddet"}
          confirmLabel={act.decision === "resolved" ? "Çözüldü olarak kaydet" : "Reddet"}
          danger={act.decision === "dismissed"}
          reasonLabel="Karar notu (şikayetçiye de gösterilir)" minReason={5}
          text={<p>{act.decision === "resolved"
            ? "Şikayet haklı bulundu ve gerekli işlem yapıldı demektir. Şikayetçiye bildirim gider."
            : "Şikayet yerinde bulunmadı demektir. Şikayetçiye bildirim gider."} İlan bu karardan dolayı kendiliğinden kaldırılmaz.</p>}
          onClose={() => setAct(null)}
          onConfirm={async (note) => {
            const r = await rpc(sb, "admin_decide_listing_report", { p_id: act.item.id, p_decision: act.decision, p_note: note });
            if (r.error) return r.error;
            setOk("Karar kaydedildi."); setVer((v) => v + 1); return null;
          }} />
      )}
    </>
  );
}

function Deletions({ canCancel }: { canCancel: boolean }) {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("pending");
  const [res, setRes] = useState<DelRes | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [ver, setVer] = useState(0);
  const [act, setAct] = useState<Deletion | null>(null);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current;
    setBusy(true);
    rpc<DelRes>(sb, "admin_account_deletions", { p_status: tab, p_limit: 100, p_offset: 0 }).then((r) => {
      if (my !== seq.current) return;
      setBusy(false);
      if (r.error) { setErr(r.error); return; }
      setErr(null); setRes(r.data);
    });
  }, [sb, tab, ver]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "pending", label: "Bekleyen", count: c.pending ?? 0 },
    { key: "cancelled", label: "İptal edilen", count: c.cancelled ?? 0 },
    { key: "completed", label: "Tamamlanan", count: c.completed ?? 0 },
  ];
  const srcLabel = (s: string | null) => s === "member" ? "Üye vazgeçti" : s === "system" ? "Açık iş çıktığı için sistem iptal etti" : s === "admin" ? "Yönetici iptal etti" : s ?? "";

  return (
    <>
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOk(null); }} />
      <p className="mute">Süre dolunca sistem saatlik işle (iş adı “Hesap silme”) hesabı kapatır. Süre dolduğunda açık iş varsa istek kendiliğinden iptal edilir. Silinen hesapta kişisel bilgiler temizlenir; defter, teklif ve satış kayıtları “Silinmiş üye” adıyla kalır.</p>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>Bu sekmede kayıt yok.</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard ltable" style={{ opacity: busy ? 0.6 : 1 }}>
          <table>
            <colgroup><col style={{ width: 110 }} /><col /><col style={{ width: 160 }} /><col style={{ width: 160 }} /><col /><col style={{ width: 130 }} /></colgroup>
            <thead><tr><th>Kod</th><th>Üye</th><th>İstek</th><th>{tab === "pending" ? "Silinecek" : "Sonuç"}</th><th>Durum</th><th>İşlem</th></tr></thead>
            <tbody>
              {res.items.map((d) => (
                <tr key={d.id} className="lmain">
                  <td><b>{d.code}</b></td>
                  <td>{d.name ?? "-"}<div className="mute">{d.email ?? ""}</div></td>
                  <td>{fmtDateTime(d.requested_at)}</td>
                  <td>{d.status === "pending" ? fmtDateTime(d.scheduled_at) : fmtDateTime(d.completed_at ?? d.cancelled_at)}</td>
                  <td>
                    {d.status === "pending" && (d.blockers_now && d.blockers_now.length > 0
                      ? <><Badge tone="orange">Şu an açık iş var</Badge><div className="mute">{d.blockers_now.map((b) => b.label).join(" · ")}</div></>
                      : <Badge tone="green">Açık iş yok</Badge>)}
                    {d.status === "cancelled" && <><Badge tone="gray">İptal</Badge><div className="mute">{srcLabel(d.cancel_source)}{d.cancel_note ? ` · ${d.cancel_note}` : ""}</div></>}
                    {d.status === "completed" && <Badge tone="gray">Silindi</Badge>}
                  </td>
                  <td className="c-act">
                    {d.status === "pending" && (canCancel
                      ? <button type="button" className="qb qb-r" onClick={() => setAct(d)}>İsteği iptal et</button>
                      : <button type="button" className="qb qb-o" disabled title="Bu işlem için yetkin yok">Yetkin yok</button>)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {act && (
        <ConfirmDialog title={`Silme isteğini iptal et · ${act.code}`} danger confirmLabel="İsteği iptal et" reasonLabel="İptal gerekçesi (üyeye bildirilir)" minReason={5}
          text={<p>Üyenin hesabı silinmez ve üyeye bildirim gider. Gerekçe kayda geçer.</p>}
          onClose={() => setAct(null)}
          onConfirm={async (note) => {
            const r = await rpc(sb, "admin_cancel_account_deletion", { p_id: act.id, p_note: note });
            if (r.error) return r.error;
            setOk("Silme isteği iptal edildi."); setVer((v) => v + 1); return null;
          }} />
      )}
    </>
  );
}
