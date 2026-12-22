"use client";
import { Suspense, useEffect, useRef, useState } from "react";
import { useSearchParams } from "next/navigation";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { LISTING_STATUS, fmtDateTime, fmtMoney, fmtNum, photoUrl } from "@/lib/admin/format";
import { Badge, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";
import ListingExpand from "@/components/ListingExpand";
import { ListingDialogs, RowActions, type DlgKind } from "@/components/listing-shared";

type Item = {
  id: string; listing_no: number; public_code: string; kind: string; status: string; title: string | null; price: number | null;
  submitted_at: string | null; created_at: string; needs_slot: boolean; owner_name: string | null; owner_type: string;
  city: string | null; brand: string | null; model: string | null; sub_model_name: string | null; model_year: number | null; km: number | null;
  thumb: string | null; photo_count: number; votes: number; converted: boolean; auction_status: string | null; auction_starts_at: string | null;
};
type Res = { total: number; counts: Record<string, number>; items: Item[] };
const LIMIT = 25;

export default function ListingsBoard({ kind }: { kind: "auction" | "free" }) {
  return <Suspense fallback={<Loading />}><Inner kind={kind} /></Suspense>;
}

function Inner({ kind }: { kind: "auction" | "free" }) {
  const { sb } = useAdmin();
  const sp = useSearchParams();
  const first = sp?.get("durum");
  const [tab, setTab] = useState(first && first.length > 0 ? first : "pending_approval");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [slotWait, setSlotWait] = useState<number | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [open, setOpen] = useState<string | null>(null);
  const [ver, setVer] = useState(0);
  const [act, setAct] = useState<{ item: Item; dlg: DlgKind } | null>(null);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current;
    setBusy(true);
    rpc<Res>(sb, "admin_list_listings", { p_status: tab === "all" ? null : tab, p_kind: kind, p_q: q || null, p_limit: LIMIT, p_offset: offset })
      .then((r) => {
        if (my !== seq.current) return;
        setBusy(false);
        if (r.error) { setErr(r.error); return; }
        setErr(null); setRes(r.data);
      });
  }, [sb, tab, kind, q, offset, ver]);
  useEffect(() => {
    if (kind !== "auction") return;
    rpc<Res>(sb, "admin_list_listings", { p_status: "needs_slot", p_kind: "auction", p_limit: 1, p_offset: 0 }).then((r) => { if (r.data) setSlotWait(r.data.total); });
  }, [sb, res, kind]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "pending_approval", label: "Onay bekleyen", count: c.pending_approval ?? 0, warn: true },
    ...(kind === "auction" ? [{ key: "needs_slot", label: "Slot bekleyen", count: slotWait, warn: true }] : []),
    { key: "live", label: "Yayında", count: c.live ?? 0 },
    { key: "passive", label: "Pasif", count: c.passive ?? 0 },
    { key: "sold", label: "Satıldı", count: c.sold ?? 0 },
    { key: "rejected", label: "Reddedilen", count: c.rejected ?? 0 },
    { key: "removed", label: "Kaldırılan", count: c.removed ?? 0 },
    { key: "all", label: "Tümü" },
  ];
  const change = (fn: () => void) => { fn(); setOffset(0); setOpen(null); setOk(null); };
  const toggle = (id: string) => setOpen((o) => (o === id ? null : id));

  return (
    <>
      <PageHead title={kind === "auction" ? "Açık artırma ilan başvuru onay" : "Ücretsiz ilanlar"}
        sub={kind === "auction" ? "İlanı satırdan açıp inceleyin; onay, ret ve slot atama işlemlerini doğrudan satırdan yapın."
                                : "İlanı satırdan açıp inceleyin; onay, ret ve kaldırma işlemlerini doğrudan satırdan yapın. Oy toplayan ilanlar için \"Açık artırmaya çıkar oyları\" ekranına bakın."} />
      <Tabs items={tabs} value={tab} onChange={(k) => change(() => setTab(k))} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); change(() => setQ(qInput.trim())); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="İlan no, ILN kodu, başlık, satıcı adı, e-posta, telefon ya da plaka" aria-label="İlan ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); change(() => setQ("")); }}>Aramayı temizle</button>}
      </form>
      {ok && <Msg kind="ok">{ok}</Msg>}
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>{q ? "Aramaya uyan ilan yok." : "Bu durumda ilan yok."}</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard ltable" style={{ opacity: busy ? 0.6 : 1 }}>
          <table>
            <colgroup>
              <col style={{ width: 34 }} /><col style={{ width: 56 }} /><col style={{ width: 122 }} /><col />
              <col style={{ width: 136 }} /><col className="c-city" style={{ width: 78 }} /><col className="c-own" style={{ width: 112 }} />
              <col style={{ width: 94 }} /><col style={{ width: 112 }} /><col style={{ width: 226 }} />
            </colgroup>
            <thead>
              <tr>
                <th></th><th></th><th>İlan</th><th>Araç</th><th>Yıl · Km</th><th className="c-city">İl</th><th className="c-own">Satıcı</th>
                <th className="num">Fiyat</th><th>Durum</th><th>İşlemler</th>
              </tr>
            </thead>
            {res.items.map((i) => {
              const url = photoUrl(i.thumb);
              const st = LISTING_STATUS[i.status] ?? { label: i.status, tone: "gray" as const };
              const isOpen = open === i.id;
              const car = [i.brand, i.model].filter(Boolean).join(" ");
              const stripe = i.status === "pending_approval" ? " st-pend" : i.needs_slot ? " st-slot" : "";
              const waited = fmtDateTime(i.submitted_at ?? i.created_at);
              return (
                <tbody key={i.id} className={"lrow" + (isOpen ? " open" : "")}>
                  <tr className={"lmain" + stripe} onClick={() => toggle(i.id)}>
                    <td className="c-x">
                      <button type="button" className="xbtn" aria-expanded={isOpen} aria-label={isOpen ? "Ayrıntıyı kapat" : "Ayrıntıyı aç"}
                        onClick={(e) => { e.stopPropagation(); toggle(i.id); }}>{isOpen ? "▾" : "▸"}</button>
                    </td>
                    <td>{url ? <img className="lthumb" src={url} alt="" loading="lazy" /> : <span className="lthumb none">—</span>}</td>
                    <td className="c-no" title={`${i.title || "(başlıksız)"} · İlan no ${i.listing_no} · ${i.photo_count} fotoğraf`}>
                      <span className={"kchip " + (i.kind === "auction" ? "k-auc" : "k-free")}>{i.kind === "auction" ? "AA" : "Ü"}</span>
                      <b>{i.public_code}</b>
                    </td>
                    <td className="c-car" title={i.title || ""}>
                      <b>{car || i.title || "(başlıksız)"}</b>{i.sub_model_name && <span className="mute"> {i.sub_model_name}</span>}
                    </td>
                    <td className="c-ykm">{i.model_year ?? "-"} · {i.km != null ? `${fmtNum(i.km)} km` : "-"}</td>
                    <td className="c-city">{i.city ?? "-"}</td>
                    <td className="c-own" title={i.owner_name ?? ""}>{i.owner_name ?? "-"}{i.owner_type === "corporate" && <span className="kchip k-corp" title="Kurumsal üye">K</span>}</td>
                    <td className="num">{fmtMoney(i.price)}</td>
                    <td className="c-st" title={`Gönderilme: ${waited}`}>
                      <Badge tone={st.tone}>{st.label}</Badge>
                      {i.needs_slot && <Badge tone="orange">Slot</Badge>}
                      {i.kind === "free" && i.votes > 0 && <Badge tone="blue">{i.votes} oy</Badge>}
                      {i.converted && <Badge tone="navy">Oyla dönüştü</Badge>}
                    </td>
                    <td className="c-act" onClick={(e) => e.stopPropagation()}>
                      <RowActions it={i} onAct={(dlg) => setAct({ item: i, dlg })} />
                    </td>
                  </tr>
                  {isOpen && (
                    <tr className="ldetail">
                      <td colSpan={10}>
                        <ListingExpand id={i.id} ver={ver} item={i} onAct={(dlg) => setAct({ item: i, dlg })} />
                      </td>
                    </tr>
                  )}
                </tbody>
              );
            })}
          </table>
        </div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={(o) => { setOffset(o); setOpen(null); }} />}

      {act && (
        <ListingDialogs dlg={act.dlg} id={act.item.id} kind={act.item.kind} onClose={() => setAct(null)}
          onDone={(m) => { setOk(m); setVer((v) => v + 1); }} />
      )}
    </>
  );
}
