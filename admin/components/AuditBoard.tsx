"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Msg, PageHead, fmtDate } from "@/components/ui";
import { ChangeTable, DateChips, KV, dayEndExclusive, dayStart, downloadCsv, useDebounced } from "@/components/RecordParts";
import { ACTION_FILTERS, actionInfo, detailRows, summarize } from "@/lib/admin/recordlabels";

type A = { id: number; at: string; action: string; entity: string | null; entity_id: string | null; old: unknown; new: unknown; actor: string; actor_id: string | null; code: string | null };
type Actor = { id: string; name: string };
const PAGE = 100;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Nesne sütunu: talep kodu varsa o; uzun kimlikler kısaltılır (tamamı ayrıntıda ve fare üstünde)
function objectOf(a: A): { text: string; title: string } {
  if (a.code) return { text: a.code, title: a.entity_id ?? a.code };
  const id = a.entity_id ?? "";
  const text = UUID.test(id) ? `${id.slice(0, 8)}…` : id;
  return { text: [a.entity && !id ? a.entity : "", text].filter(Boolean).join(" ") || "-", title: id };
}

// Denetim kaydı: her işlem tek satır. Süzgeçler yazdıkça/seçtikçe çalışır; satıra tıklayınca tam ayrıntı açılır.
// Sunucu, yalnızca finans denetimi yetkisi olan kişiye finans kayıtlarını verir.
export default function AuditBoard({ title, sub, financeOnly }: { title: string; sub: string; financeOnly?: boolean }) {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<A[]>([]);
  const [actors, setActors] = useState<Actor[]>([]);
  const [prefix, setPrefix] = useState("");
  const [actor, setActor] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [q, setQ] = useState("");
  const dq = useDebounced(q, 400);
  const [done, setDone] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const [open, setOpen] = useState<number | null>(null);
  const seq = useRef(0);

  const load = useCallback(async (more: boolean, before: number | null) => {
    const my = ++seq.current;
    setBusy(true);
    const r = await rpc<A[]>(sb, "admin_audit_search", {
      p_limit: PAGE, p_before: more ? before : null, p_action: prefix || null, p_actor: actor || null,
      p_from: dayStart(from), p_to: dayEndExclusive(to), p_q: dq.trim() || null,
    });
    if (my !== seq.current) return; // daha yeni bir arama başladı
    setBusy(false);
    if (r.error) return setErr(r.error);
    setErr(null);
    const list = r.data ?? [];
    setRows((cur) => (more ? [...cur, ...list] : list));
    setDone(list.length < PAGE);
    setLoaded(true);
    if (!more) setOpen(null);
  }, [sb, prefix, actor, from, to, dq]);
  useEffect(() => { void load(false, null); }, [load]);
  useEffect(() => { void rpc<Actor[]>(sb, "admin_audit_actors").then((r) => setActors(r.data ?? [])); }, [sb]);

  const filters = ACTION_FILTERS.filter((g) => !financeOnly || g.finance);
  const active = [prefix, actor, from || to, q.trim()].filter(Boolean).length;
  const clear = () => { setPrefix(""); setActor(""); setFrom(""); setTo(""); setQ(""); };
  const exportCsv = () => downloadCsv(`denetim-kaydi-${new Date().toISOString().slice(0, 10)}.csv`,
    ["Tarih", "Kişi", "İşlem", "İşlem kodu", "Nesne", "Özet"],
    rows.map((a) => [fmtDate(a.at), a.actor, actionInfo(a.action).label, a.action, objectOf(a).text, summarize(a.entity_id, a.old, a.new, 400)]));

  return (
    <>
      <PageHead title={title} sub={sub} />
      {err && <Msg kind="err">{err}</Msg>}
      <div className="card rec-filters">
        <div className="rec-search">
          <input type="search" value={q} onChange={(e) => setQ(e.target.value)} autoFocus
            placeholder="Ara: talep kodu (EKS-AB12CD), ilan no, ayar adı, kişi adı, işlem, eski/yeni değer…" aria-label="Kayıtlarda ara" />
        </div>
        <div className="rec-row">
          <label className="fld"><span>İşlem grubu</span>
            <select value={prefix} onChange={(e) => setPrefix(e.target.value)}>
              {filters.map((g) => <option key={g.prefix} value={g.prefix}>{g.label}</option>)}
            </select></label>
          <label className="fld"><span>Kişi</span>
            <select value={actor} onChange={(e) => setActor(e.target.value)}>
              <option value="">Herkes</option>
              {actors.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select></label>
          <DateChips from={from} to={to} onChange={(f, t) => { setFrom(f); setTo(t); }} />
        </div>
        <div className="rec-foot">
          <span className="mute">{busy ? "Aranıyor…" : loaded ? `${rows.length} kayıt gösteriliyor${done ? "" : " (daha eskileri var)"}` : ""}{active > 0 && !busy ? ` · ${active} süzgeç açık` : ""}</span>
          <span className="row">
            {active > 0 && <button type="button" className="btn btn-o" onClick={clear}>Süzgeçleri temizle</button>}
            <button type="button" className="btn btn-o" onClick={() => load(false, null)}>Yenile</button>
            <button type="button" className="btn btn-o" disabled={rows.length === 0} onClick={exportCsv}>CSV indir</button>
          </span>
        </div>
      </div>

      <div className="card ltable rec-table">
        <table>
          <colgroup><col style={{ width: 34 }} /><col style={{ width: 150 }} /><col style={{ width: 150 }} /><col style={{ width: 250 }} /><col style={{ width: 140 }} /><col /></colgroup>
          <thead><tr><th></th><th>Tarih</th><th>Kim</th><th>İşlem</th><th>Nesne</th><th>Özet</th></tr></thead>
          {rows.map((a) => {
            const info = actionInfo(a.action);
            const obj = objectOf(a);
            const isOpen = open === a.id;
            const chg = detailRows(a.old, a.new);
            return (
              <tbody key={a.id} className={"lrow" + (isOpen ? " open" : "")}>
                <tr className="lmain" onClick={() => setOpen(isOpen ? null : a.id)}>
                  <td className="c-x"><button type="button" className="xbtn" aria-expanded={isOpen} aria-label={isOpen ? "Ayrıntıyı kapat" : "Ayrıntıyı aç"}
                    onClick={(e) => { e.stopPropagation(); setOpen(isOpen ? null : a.id); }}>{isOpen ? "▾" : "▸"}</button></td>
                  <td title={fmtDate(a.at)}>{fmtDate(a.at)}</td>
                  <td title={a.actor}>{a.actor}</td>
                  <td title={`${info.label} (${a.action})`}><Badge tone={info.group.tone}>{info.label}</Badge></td>
                  <td title={obj.title}>{a.code ? <b>{obj.text}</b> : obj.text}</td>
                  <td className="mute" title={summarize(a.entity_id, a.old, a.new, 600)}>{summarize(a.entity_id, a.old, a.new)}</td>
                </tr>
                {isOpen && (
                  <tr className="ldetail"><td colSpan={6}>
                    <div className="rec-detail">
                      <KV items={[["Tarih", fmtDate(a.at)], ["Kim", a.actor], ["İşlem", info.label], ["Grup", info.group.label],
                        ["Talep kodu", a.code], ["Nesne türü", a.entity], ["Nesne kimliği", a.entity_id], ["İşlem kodu", <code key="c">{a.action}</code>], ["Kayıt no", String(a.id)]]} />
                      <h3>Ne değişti</h3>
                      <ChangeTable rows={chg} twoCols={chg.every(([, o]) => !o)} />
                    </div>
                  </td></tr>
                )}
              </tbody>
            );
          })}
        </table>
        {loaded && rows.length === 0 && <p className="sub rec-none">Bu süzgece uyan kayıt yok. Tarihi genişletmeyi ya da süzgeçleri temizlemeyi dene.</p>}
      </div>
      {!done && rows.length > 0 && <div className="rec-more"><button type="button" className="btn btn-o" disabled={busy} onClick={() => load(true, rows[rows.length - 1].id)}>Daha eski {PAGE} kayıt</button></div>}
    </>
  );
}
