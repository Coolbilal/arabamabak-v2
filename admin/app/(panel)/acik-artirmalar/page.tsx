"use client";
import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { AUCTION_STATUS, fmtDateTime, fmtMoney, fmtTime } from "@/lib/admin/format";
import { Badge, Empty, Loading, Msg, PageHead, Pager, Tabs } from "@/components/ui";

type Row = {
  id: string; listing_id: string; listing_no: number; public_code: string; title: string | null; status: string;
  starts_at: string; ends_at: string; opening_price: number; current_price: number; bid_count: number;
  last_bidder: string | null; owner_name: string | null; seat_count: number; confirm_deadline: string | null; decided_by_system: boolean | null;
};
type Res = { total: number; counts: Record<string, number>; items: Row[] };
const LIMIT = 25;

export default function AuctionsPage() {
  const { sb } = useAdmin();
  const [tab, setTab] = useState("live");
  const [qInput, setQInput] = useState("");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [res, setRes] = useState<Res | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const seq = useRef(0);

  useEffect(() => {
    const my = ++seq.current;
    setBusy(true);
    const load = () => rpc<Res>(sb, "admin_list_auctions", { p_status: tab === "all" ? null : tab, p_q: q || null, p_limit: LIMIT, p_offset: offset }).then((r) => {
      if (my !== seq.current) return;
      setBusy(false);
      if (r.error) { setErr(r.error); return; }
      setErr(null); setRes(r.data);
    });
    void load();
    // Canlı ve yaklaşan listeleri kendiliğinden tazelenir
    const t = (tab === "live" || tab === "scheduled" || tab === "awaiting_owner") ? setInterval(load, 5000) : null;
    return () => { if (t) clearInterval(t); };
  }, [sb, tab, q, offset]);

  const c = res?.counts ?? {};
  const tabs = [
    { key: "live", label: "Canlı", count: c.live ?? 0 },
    { key: "scheduled", label: "Yaklaşan", count: c.scheduled ?? 0 },
    { key: "awaiting_owner", label: "Satıcı onayı bekleyen", count: c.awaiting_owner ?? 0, warn: true },
    { key: "sold", label: "Satıldı", count: c.sold ?? 0 },
    { key: "owner_rejected", label: "Satıcı reddetti", count: c.owner_rejected ?? 0 },
    { key: "no_bids", label: "Teklifsiz bitti", count: c.no_bids ?? 0 },
    { key: "cancelled", label: "İptal", count: c.cancelled ?? 0 },
    { key: "all", label: "Tümü" },
  ];

  return (
    <>
      <PageHead title="Açık artırmalar" sub="Canlı, yaklaşan ve sonuçlanmış açık artırmalar. Canlı listeler 5 saniyede bir tazelenir." />
      <Tabs items={tabs} value={tab} onChange={(k) => { setTab(k); setOffset(0); }} />
      <form className="filters" onSubmit={(e) => { e.preventDefault(); setQ(qInput.trim()); setOffset(0); }}>
        <input type="search" value={qInput} onChange={(e) => setQInput(e.target.value)} placeholder="İlan no, ILN kodu ya da başlık" aria-label="Açık artırma ara" />
        <button type="submit" className="btn btn-o">Ara</button>
        {q && <button type="button" className="btn btn-o" onClick={() => { setQInput(""); setQ(""); setOffset(0); }}>Temizle</button>}
      </form>
      {err && <Msg kind="err">{err}</Msg>}
      {!res && busy && <Loading />}
      {res && res.items.length === 0 && <Empty>Bu durumda açık artırma yok.</Empty>}
      {res && res.items.length > 0 && (
        <div className="tcard"><table>
          <thead><tr><th>İlan</th><th>Durum</th><th>Zaman</th><th className="num">Açılış</th><th className="num">Güncel</th><th className="num">Teklif</th><th>Son teklif veren</th><th className="num">Masada</th></tr></thead>
          <tbody>{res.items.map((a) => {
            const s = AUCTION_STATUS[a.status] ?? { label: a.status, tone: "gray" as const };
            return (
              <tr key={a.id}>
                <td><div className="cell2"><Link className="rowlink" href={`/ilanlar/${a.listing_id}`}>{a.title || "(başlıksız)"}</Link><small>{a.public_code} · {a.owner_name ?? "-"}</small></div></td>
                <td><div className="cell2"><span><Badge tone={s.tone}>{s.label}</Badge></span>
                  {a.status === "awaiting_owner" && a.confirm_deadline && <small>Süre: {fmtTime(a.confirm_deadline)}</small>}
                  {a.status === "sold" && <small>{a.decided_by_system ? "Sistem onayladı" : "Satıcı onayladı"}</small>}</div></td>
                <td><small>{fmtDateTime(a.starts_at)}<br />– {fmtTime(a.ends_at)}</small></td>
                <td className="num">{fmtMoney(a.opening_price)}</td>
                <td className="num"><strong>{fmtMoney(a.current_price)}</strong></td>
                <td className="num">{a.bid_count}</td>
                <td>{a.last_bidder ?? "-"}</td>
                <td className="num">{a.seat_count}</td>
              </tr>
            );
          })}</tbody>
        </table></div>
      )}
      {res && <Pager total={res.total} limit={LIMIT} offset={offset} onChange={setOffset} />}
    </>
  );
}
