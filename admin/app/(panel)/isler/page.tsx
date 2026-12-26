"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Badge, Msg, PageHead, fmtDate } from "@/components/ui";
import { ChangeTable, DateChips, KV, dayEndExclusive, dayStart, downloadCsv } from "@/components/RecordParts";
import { JOBS, ago, detailRows, jobLabel, jobSummary } from "@/lib/admin/recordlabels";

type J = { id: number; job: string; at: string; ok: boolean; detail: unknown };
type O = { job: string; last_at: string; last_ok: boolean; last_ok_at: string | null; last_fail_at: string | null; runs_24h: number; fail_24h: number; fail_7d: number };
const PAGE = 100;

// Zamanlanmış işler: üstte her işin son durumu (kart), altında süzülebilir tek satırlık kayıt tablosu.
// 0043 uygulanmadan da çalışır (eski işlevle son 200 kayıt, süzgeçler tarayıcıda).
export default function Jobs() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<J[]>([]);
  const [over, setOver] = useState<O[]>([]);
  const [job, setJob] = useState("");
  const [onlyFailed, setOnlyFailed] = useState(false);
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [done, setDone] = useState(false);
  const [busy, setBusy] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const [legacy, setLegacy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [open, setOpen] = useState<number | null>(null);
  const [tick, setTick] = useState(0);
  const seq = useRef(0);

  const load = useCallback(async (more: boolean, before: number | null) => {
    const my = ++seq.current;
    setBusy(true);
    let list: J[] | null = null;
    let old = false;
    const r = await rpc<J[]>(sb, "admin_job_search", { p_job: job || null, p_only_failed: onlyFailed, p_from: dayStart(from), p_to: dayEndExclusive(to), p_before: more ? before : null, p_limit: PAGE });
    if (!r.error) { list = r.data ?? []; setLegacy(false); }
    else {
      // 0043 henüz uygulanmadı: eski işlev, süzgeçler tarayıcıda
      const o = await rpc<J[]>(sb, "admin_job_log", { p_limit: 200, p_only_failed: onlyFailed });
      if (o.error) { if (my === seq.current) { setBusy(false); setErr(o.error); } return; }
      const f = dayStart(from) ? new Date(dayStart(from)!).getTime() : null; const t = dayEndExclusive(to) ? new Date(dayEndExclusive(to)!).getTime() : null;
      list = (o.data ?? []).filter((x) => (!job || x.job === job) && (f == null || new Date(x.at).getTime() >= f) && (t == null || new Date(x.at).getTime() < t));
      setLegacy(true); old = true;
    }
    if (my !== seq.current) return;
    setBusy(false); setErr(null);
    setRows((cur) => (more ? [...cur, ...list!] : list!));
    setDone(old || list.length < PAGE);
    setLoaded(true);
    if (!more) setOpen(null);
  }, [sb, job, onlyFailed, from, to]);
  useEffect(() => { void load(false, null); }, [load, tick]);

  const loadOver = useCallback(async () => {
    const r = await rpc<O[]>(sb, "admin_job_overview");
    if (!r.error) setOver(r.data ?? []);
  }, [sb]);
  useEffect(() => { void loadOver(); }, [loadOver, tick]);
  // Açık sayfa 30 saniyede bir kendini yeniler (süzgeç ve açık satır korunur)
  useEffect(() => { const t = setInterval(() => setTick((n) => n + 1), 30000); return () => clearInterval(t); }, []);

  // Özet kartları: sunucu özeti varsa o; yoksa yüklü satırlardan çıkarılır. Bilinen işler her zaman görünür.
  const cards = useMemo(() => {
    const by = new Map<string, O>(over.map((o) => [o.job, o]));
    if (over.length === 0) for (const j of rows) { if (!by.has(j.job)) by.set(j.job, { job: j.job, last_at: j.at, last_ok: j.ok, last_ok_at: j.ok ? j.at : null, last_fail_at: j.ok ? null : j.at, runs_24h: 0, fail_24h: 0, fail_7d: 0 }); }
    const names = Array.from(new Set([...Object.keys(JOBS), ...by.keys()]));
    return names.map((n) => by.get(n) ?? ({ job: n, last_at: "", last_ok: true, last_ok_at: null, last_fail_at: null, runs_24h: 0, fail_24h: 0, fail_7d: 0 } as O));
  }, [over, rows]);
  const failing = cards.filter((c) => c.last_at && !c.last_ok).length;

  const active = [job, onlyFailed, from || to].filter(Boolean).length;
  const clear = () => { setJob(""); setOnlyFailed(false); setFrom(""); setTo(""); };
  const exportCsv = () => downloadCsv(`zamanlanmis-isler-${new Date().toISOString().slice(0, 10)}.csv`, ["Tarih", "İş", "İş kodu", "Sonuç", "Özet"],
    rows.map((j) => [fmtDate(j.at), jobLabel(j.job), j.job, j.ok ? "Başarılı" : "Hata", jobSummary(j.ok, j.detail)]));

  return (
    <>
      <PageHead title="Zamanlanmış işler" sub="Sistemin kendi kendine yaptığı işler: açık artırma başlatma/bitirme, ilan süresi, para tutarlılık kontrolü, bildirimler. Hata olursa kırmızı görünür; sayfa 30 saniyede bir kendini yeniler." />
      {err && <Msg kind="err">{err}</Msg>}
      {legacy && <Msg kind="info">Gelişmiş özet ve süzgeçler için 0043 veritabanı güncellemesi gerekir. Şimdilik son 200 kayıt gösteriliyor; iş ve tarih süzgeçleri bu 200 kayıt içinde çalışır.</Msg>}
      {failing > 0 && <Msg kind="err">{failing} işin son kaydı HATA. Aşağıdaki kırmızı kartlara bak.</Msg>}

      <div className="rec-cards">
        {cards.map((c) => {
          const meta = JOBS[c.job];
          const never = !c.last_at;
          const bad = !never && !c.last_ok;
          return (
            <button key={c.job} type="button" className={"rec-card" + (bad ? " bad" : "") + (job === c.job ? " sel" : "")}
              onClick={() => setJob(job === c.job ? "" : c.job)} title={meta?.what ?? c.job}>
              <span className="rec-card-h"><b>{jobLabel(c.job)}</b>{never ? <Badge tone="gray">Kayıt yok</Badge> : bad ? <Badge tone="red">Hata</Badge> : <Badge tone="green">Sağlam</Badge>}</span>
              <span className="mute">{meta?.when ?? "Zamanlanmış iş"}</span>
              <span className="rec-card-n">{never ? "Henüz kayıt yazmadı" : <>Son kayıt: <b>{ago(c.last_at)}</b></>}</span>
              <span className="rec-card-n">{c.runs_24h > 0 || c.fail_24h > 0 ? <>Son 24 saat: <b>{c.runs_24h}</b> kayıt{c.fail_24h > 0 ? <>, <b className="rec-bad">{c.fail_24h} hata</b></> : ""}</> : never ? "" : "Son 24 saatte kayıt yok"}</span>
            </button>
          );
        })}
      </div>

      <div className="card rec-filters">
        <div className="rec-row">
          <label className="fld"><span>İş</span>
            <select value={job} onChange={(e) => setJob(e.target.value)}>
              <option value="">Tüm işler</option>
              {cards.map((c) => <option key={c.job} value={c.job}>{jobLabel(c.job)}</option>)}
            </select></label>
          <label className="chk rec-chk"><input type="checkbox" checked={onlyFailed} onChange={(e) => setOnlyFailed(e.target.checked)} /> Yalnızca hatalılar</label>
          <DateChips from={from} to={to} onChange={(f, t) => { setFrom(f); setTo(t); }} />
        </div>
        <div className="rec-foot">
          <span className="mute">{busy ? "Yükleniyor…" : loaded ? `${rows.length} kayıt gösteriliyor${done ? "" : " (daha eskileri var)"}` : ""}{active > 0 && !busy ? ` · ${active} süzgeç açık` : ""}</span>
          <span className="row">
            {active > 0 && <button type="button" className="btn btn-o" onClick={clear}>Süzgeçleri temizle</button>}
            <button type="button" className="btn btn-o" onClick={() => setTick((n) => n + 1)}>Yenile</button>
            <button type="button" className="btn btn-o" disabled={rows.length === 0} onClick={exportCsv}>CSV indir</button>
          </span>
        </div>
      </div>

      <div className="card ltable rec-table">
        <table>
          <colgroup><col style={{ width: 34 }} /><col style={{ width: 165 }} /><col style={{ width: 240 }} /><col style={{ width: 100 }} /><col /></colgroup>
          <thead><tr><th></th><th>Tarih</th><th>İş</th><th>Sonuç</th><th>Özet</th></tr></thead>
          {rows.map((j) => {
            const isOpen = open === j.id;
            const sum = jobSummary(j.ok, j.detail);
            return (
              <tbody key={j.id} className={"lrow" + (isOpen ? " open" : "")}>
                <tr className={"lmain" + (j.ok ? "" : " st-bad")} onClick={() => setOpen(isOpen ? null : j.id)}>
                  <td className="c-x"><button type="button" className="xbtn" aria-expanded={isOpen} aria-label={isOpen ? "Ayrıntıyı kapat" : "Ayrıntıyı aç"}
                    onClick={(e) => { e.stopPropagation(); setOpen(isOpen ? null : j.id); }}>{isOpen ? "▾" : "▸"}</button></td>
                  <td title={fmtDate(j.at)}>{fmtDate(j.at)}</td>
                  <td title={`${jobLabel(j.job)} (${j.job})`}>{jobLabel(j.job)}</td>
                  <td><Badge tone={j.ok ? "green" : "red"}>{j.ok ? "Başarılı" : "Hata"}</Badge></td>
                  <td className={j.ok ? "mute" : "rec-bad"} title={sum}>{sum}</td>
                </tr>
                {isOpen && (
                  <tr className="ldetail"><td colSpan={5}>
                    <div className="rec-detail">
                      <KV items={[["Tarih", fmtDate(j.at)], ["İş", jobLabel(j.job)], ["İş kodu", <code key="c">{j.job}</code>], ["Sonuç", j.ok ? "Başarılı" : "Hata"], ["Ne yapar", JOBS[j.job]?.what ?? null], ["Kayıt no", String(j.id)]]} />
                      <h3>Ayrıntı</h3>
                      <JobDetail detail={j.detail} />
                    </div>
                  </td></tr>
                )}
              </tbody>
            );
          })}
        </table>
        {loaded && rows.length === 0 && <p className="sub rec-none">Bu süzgece uyan kayıt yok. {job === "lifecycle" || job === "expire_listings" ? "Bu iş yalnızca iş yaptığında ya da hata verdiğinde kayıt yazar." : ""}</p>}
      </div>
      {!done && rows.length > 0 && !legacy && <div className="rec-more"><button type="button" className="btn btn-o" disabled={busy} onClick={() => load(true, rows[rows.length - 1].id)}>Daha eski {PAGE} kayıt</button></div>}
    </>
  );
}

// Tutarlılık kontrolünde sorun listesi ayrı satırlar halinde; diğer kayıtlarda alan tablosu
function JobDetail({ detail }: { detail: unknown }) {
  const d = detail as { problems?: { problem?: unknown; detail?: unknown }[] } | null;
  if (d && Array.isArray(d.problems)) {
    if (d.problems.length === 0) return <p className="mute rec-none">Sorun bulunmadı.</p>;
    return (
      <table className="rec-chg">
        <thead><tr><th>Sorun</th><th>Ayrıntı</th></tr></thead>
        <tbody>{d.problems.map((p, i) => (<tr key={i}><td className="rec-bad">{String(p.problem ?? "-")}</td><td>{typeof p.detail === "string" ? p.detail : JSON.stringify(p.detail ?? "")}</td></tr>))}</tbody>
      </table>
    );
  }
  return <ChangeTable rows={detailRows(null, detail)} twoCols />;
}
