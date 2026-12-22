"use client";
import { Suspense, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { AUCTION_STATUS, KIND, LISTING_STATUS, fmtDateTime, fmtMoney, fmtNum, photoUrl } from "@/lib/admin/format";
import { Badge, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Item = {
  id: string; listing_no: number; public_code: string; kind: string; status: string; title: string | null; price: number | null;
  submitted_at: string | null; created_at: string; needs_slot: boolean; owner_name: string | null; owner_type: string;
  city: string | null; brand: string | null; model: string | null; sub_model_name: string | null; model_year: number | null; km: number | null;
  thumb: string | null; photo_count: number; auction_status: string | null; auction_starts_at: string | null;
};
type Res = { total: number; counts: Record<string, number>; items: Item[] };
const LIMIT = 25;

function Inner() {
  const { sb } = useAdmin();
  const router = useRouter();
  const sp = useSearchParams();
  const first = sp?.get("durum");
  const [tab, setTab] = useState(first && first.length > 0 ? first : "pending_approval");
  const [kind, setKind] = useState("");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [slotWait, setSlotWait] = useState<number | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current;
    setBusy(true);
    rpc<Res>(sb, "admin_list_listings", { p_status: tab === "all" ? null : tab, p_kind: kind || null, p_q: q || null, p_limit: LIMIT, p_offset: offset })
      .then((r) => {
        if (my !== seq.current) return;
        setBusy(false);
        if (r.error) { setErr(r.error); return; }
        setErr(null); setRes(r.data);
      });
  }, [sb, tab, kind, q, offset]);
  useEffect(() => {
    rpc<Res>(sb, "admin_list_listings", { p_status: "needs_slot", p_limit: 1, p_offset: 0 }).then((r) => { if (r.data) setSlotWait(r.data.total); });
  }, [sb, res]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "pending_approval", label: "Onay bekleyen", count: c.pending_approval ?? 0, warn: true },
    { key: "needs_slot", label: "Slot bekleyen", count: slotWait, warn: true },
    { key: "live", label: "Yayında", count: c.live ?? 0 },
    { key: "passive", label: "Pasif", count: c.passive ?? 0 },
    { key: "sold", label: "Satıldı", count: c.sold ?? 0 },
    { key: "rejected", label: "Reddedilen", count: c.rejected ?? 0 },
    { key: "removed", label: "Kaldırılan", count: c.removed ?? 0 },
    { key: "all", label: "Tümü" },
  ];
  const change = (fn: () => void) => { fn(); setOffset(0); };

  return (
    <>
      <PageHead title="İlan onayı ve yönetimi" sub="Üyelerin verdiği ilanları inceleyin, onaylayın ya da reddedin; açık artırma ilanlarına slot atayın." />
      <Tabs items={tabs} value={tab} onChange={(k) => change(() => setTab(k))} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); change(() => setQ(qInput.trim())); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="İlan no, ILN kodu, başlık, satıcı adı, e-posta, telefon ya da plaka" aria-label="İlan ara" />
        <select value={kind} onChange={(e) => change(() => setKind(e.target.value))} aria-label="İlan türü">
          <option value="">Tüm türler</option><option value="auction">Açık artırma</option><option value="free">Ücretsiz ilan</option>
        </select>
        <button type="submit" className="btn btn-o">Ara</button>
        {(q || kind) && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); change(() => { setQ(""); setKind(""); }); }}>Süzgeçleri temizle</button>}
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>{q || kind ? "Bu süzgece uyan ilan yok." : "Bu durumda ilan yok."}</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard" style={{ opacity: busy ? 0.6 : 1 }}>
          <table>
            <thead><tr><th></th><th>İlan</th><th>Araç</th><th>Satıcı</th><th className="num">Fiyat</th><th>Durum</th><th>Tarih</th></tr></thead>
            <tbody>
              {res.items.map((i) => {
                const url = photoUrl(i.thumb);
                const st = LISTING_STATUS[i.status] ?? { label: i.status, tone: "gray" as const };
                const au = i.auction_status ? AUCTION_STATUS[i.auction_status] : null;
                return (
                  <tr key={i.id} className="link" onClick={() => router.push(`/ilanlar/${i.id}`)}>
                    <td>{url ? <img className="thumb" src={url} alt="" loading="lazy" /> : <span className="thumb none">foto yok</span>}</td>
                    <td><div className="cell2">
                      <Link className="rowlink" href={`/ilanlar/${i.id}`} onClick={(e) => e.stopPropagation()}>{i.title || "(başlıksız)"}</Link>
                      <small>{i.public_code} · No {i.listing_no} · {i.photo_count} foto</small>
                      <span><Badge tone={i.kind === "auction" ? "navy" : "gray"}>{KIND[i.kind]}</Badge></span>
                    </div></td>
                    <td><div className="cell2"><span>{[i.brand, i.model].filter(Boolean).join(" ") || "-"}</span>
                      <small>{i.sub_model_name ?? ""}</small><small>{i.model_year ?? "-"} · {fmtNum(i.km)} km · {i.city ?? "-"}</small></div></td>
                    <td><div className="cell2"><span>{i.owner_name ?? "-"}</span><small>{i.owner_type === "corporate" ? "Kurumsal" : "Bireysel"}</small></div></td>
                    <td className="num">{fmtMoney(i.price)}</td>
                    <td><div className="cell2">
                      <span><Badge tone={st.tone}>{st.label}</Badge></span>
                      {i.needs_slot && <span><Badge tone="orange">Slot bekliyor</Badge></span>}
                      {au && <small>{au.label}{i.auction_starts_at ? ` · ${fmtDateTime(i.auction_starts_at)}` : ""}</small>}
                    </div></td>
                    <td><small>{fmtDateTime(i.submitted_at ?? i.created_at)}</small></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
    </>
  );
}

export default function ListingsPage() {
  return <Suspense fallback={<Loading />}><Inner /></Suspense>;
}
