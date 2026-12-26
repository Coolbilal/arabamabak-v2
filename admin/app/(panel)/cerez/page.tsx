"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { CookieGuide } from "@/components/CookieGuide";
import { Badge, ConfirmDialog, Empty, Loading, Modal, Msg, PageHead, Tabs, fmtDate } from "@/components/ui";

type S = { key: string; value: unknown; editable: boolean; updated_at: string };
type H = { old: unknown; new: unknown; at: string; by: string };
type Item = { name: string; purpose: string; duration: string; category: "necessary" | "statistics"; provider: string };
type Stats = {
  current_version: number; store_enabled: boolean; days: number;
  current: { accepted: number; rejected: number };
  by_day: { day: string; accepted: number; rejected: number }[];
  by_version: { version: number; accepted: number; rejected: number }[];
};
type LegalDoc = { code: string; version: number | null; has_body: boolean; pdf_path: string | null };

const K = (k: string) => `cookie.${k}`;
const TEXT_FIELDS: { k: string; label: string; max: number; area?: boolean; hint?: string }[] = [
  { k: "banner_text", label: "Şerit metni", max: 400, area: true },
  { k: "btn_reject", label: "Reddet düğmesi", max: 24 },
  { k: "btn_prefs", label: "Tercihler düğmesi", max: 24 },
  { k: "btn_accept", label: "Kabul et düğmesi", max: 24, hint: "Reddet ve Kabul et sitede aynı büyüklükte ve aynı belirginlikte görünür." },
  { k: "btn_save", label: "Tercih penceresi: Kaydet düğmesi", max: 24 },
  { k: "modal_title", label: "Tercih penceresi başlığı", max: 60 },
  { k: "policy_label", label: "Çerez politikası bağlantısının yazısı", max: 60 },
  { k: "necessary_desc", label: "Zorunlu çerezler açıklaması", max: 400, area: true },
  { k: "stats_desc", label: "İstatistik çerezleri açıklaması", max: 400, area: true },
];
const NAME_RE = /^[A-Za-z0-9_.*-]{1,60}$/;
const GA_RE = /^(G-[A-Z0-9]{4,20})?$/;
const EMPTY_ITEM: Item = { name: "", purpose: "", duration: "", category: "statistics", provider: "" };

function Count({ v, max }: { v: string; max: number }) {
  return <small className={v.length > max ? "" : "mute"} style={v.length > max ? { color: "#b3261e" } : undefined}>{v.length} / {max}</small>;
}

export default function Cerez() {
  const { sb } = useAdmin();
  const [rows, setRows] = useState<Record<string, S>>({});
  const [draft, setDraft] = useState<Record<string, string | boolean>>({});
  const [listDraft, setListDraft] = useState<Item[] | null>(null);
  const [tab, setTab] = useState("general");
  const [loaded, setLoaded] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err" | "info"; text: string } | null>(null);
  const [hist, setHist] = useState<{ title: string; rows: H[] } | null>(null);
  const [policy, setPolicy] = useState<boolean | null>(null);
  const [askOpen, setAskOpen] = useState(false);
  const [stats, setStats] = useState<Stats | null>(null);
  const [statsErr, setStatsErr] = useState<string | null>(null);
  const [days, setDays] = useState(30);

  const load = useCallback(async () => {
    const [r, d] = await Promise.all([rpc<S[]>(sb, "admin_list_settings"), rpc<LegalDoc[]>(sb, "admin_legal_documents")]);
    if (r.error) { setMsg({ kind: "err", text: r.error }); return; }
    const m: Record<string, S> = {};
    (r.data ?? []).forEach((s) => { if (s.key.startsWith("cookie.")) m[s.key] = s; });
    setRows(m);
    if (d.error || !d.data) setPolicy(null);
    else { const c = d.data.find((x) => x.code === "cookie"); setPolicy(!!c && c.version !== null && (c.has_body || !!c.pdf_path)); }
    setLoaded(true);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  const loadStats = useCallback(async (n: number) => {
    setStatsErr(null);
    const r = await rpc<Stats>(sb, "admin_cookie_stats", { p_days: n });
    if (r.error) { setStats(null); setStatsErr(r.error); return; }
    setStats(r.data);
  }, [sb]);
  useEffect(() => { if (tab === "stats") void loadStats(days); }, [tab, days, loadStats]);

  const missing = loaded && Object.keys(rows).length === 0;
  const saved = (k: string) => rows[K(k)]?.value;
  const cur = (k: string): string => (K(k) in draft ? String(draft[K(k)]) : String(saved(k) ?? ""));
  const curBool = (k: string): boolean => (K(k) in draft ? draft[K(k)] === true : saved(k) === true);
  const set = (k: string, v: string | boolean) => setDraft((d) => ({ ...d, [K(k)]: v }));
  const canEdit = Object.values(rows).some((r) => r.editable);

  const savedList: Item[] = useMemo(() => {
    const v = saved("list");
    return Array.isArray(v) ? (v as Item[]) : [];
  }, [rows]); // eslint-disable-line react-hooks/exhaustive-deps
  const list = listDraft ?? savedList;
  const setItem = (i: number, f: keyof Item, v: string) => setListDraft(list.map((x, j) => (j === i ? { ...x, [f]: v } as Item : x)));

  const changedKeys = Object.keys(draft).filter((k) => {
    const s = rows[k]?.value;
    return typeof draft[k] === "boolean" ? draft[k] !== s : String(draft[k]).trim() !== String(s ?? "");
  });
  const trimList = (a: Item[]) => a.map((x) => ({ name: x.name.trim(), purpose: x.purpose.trim(), duration: x.duration.trim(), category: x.category, provider: x.provider.trim() }));
  const listChanged = listDraft !== null && JSON.stringify(trimList(listDraft)) !== JSON.stringify(trimList(savedList));
  const total = changedKeys.length + (listChanged ? 1 : 0);

  const gaId = cur("ga_id").trim();
  const enabled = curBool("banner_enabled");
  const barVisible = enabled && /^G-[A-Z0-9]{4,20}$/.test(gaId);
  const savedBarVisible = saved("banner_enabled") === true && /^G-[A-Z0-9]{4,20}$/.test(String(saved("ga_id") ?? ""));

  function localCheck(): string | null {
    for (const k of changedKeys) {
      const v = draft[k];
      if (typeof v !== "string") continue;
      const t = v.trim();
      if (/[<>]/.test(t)) return "Metinlerde < ve > işaretleri kullanılamaz.";
      if (k === K("ga_id") && !GA_RE.test(t)) return "Ölçüm kimliği G- ile başlamalı (örnek G-ABC123XYZ4), yalnızca büyük harf ve rakam içermeli.";
      const f = TEXT_FIELDS.find((x) => K(x.k) === k);
      if (f && (t === "" || t.length > f.max)) return `${f.label}: boş olamaz ve en çok ${f.max} karakter olmalı.`;
    }
    if (listDraft) {
      if (listDraft.length > 50) return "Çerez listesi en çok 50 satır olabilir.";
      for (let i = 0; i < listDraft.length; i++) {
        const x = trimList([listDraft[i]])[0];
        const n = i + 1;
        if (!NAME_RE.test(x.name)) return `Satır ${n}: çerez adı yalnızca harf, rakam ve _ . * - içerebilir (en çok 60).`;
        if (x.purpose.length < 1 || x.purpose.length > 200) return `Satır ${n}: "Ne için" 1-200 karakter olmalı.`;
        if (x.duration.length < 1 || x.duration.length > 60) return `Satır ${n}: süre 1-60 karakter olmalı.`;
        if (x.provider.length < 1 || x.provider.length > 60) return `Satır ${n}: sağlayıcı 1-60 karakter olmalı.`;
        if (/[<>]/.test(x.purpose + x.duration + x.provider)) return `Satır ${n}: < ve > kullanılamaz.`;
      }
    }
    return null;
  }

  async function saveAll() {
    setMsg(null);
    const bad = localCheck();
    if (bad) return setMsg({ kind: "err", text: bad });
    setBusy(true);
    let done = 0;
    for (const k of changedKeys) {
      const v = typeof draft[k] === "boolean" ? draft[k] : String(draft[k]).trim();
      const r = await rpc(sb, "admin_set_setting", { p_key: k, p_value: v });
      if (r.error) { setBusy(false); await load(); return setMsg({ kind: "err", text: `${k.replace("cookie.", "")}: ${r.error}${done ? ` (kaydedilenler: ${done})` : ""}` }); }
      done++;
      setDraft((d) => { const n = { ...d }; delete n[k]; return n; });
    }
    if (listChanged) {
      const r = await rpc(sb, "admin_set_setting", { p_key: K("list"), p_value: trimList(listDraft as Item[]) });
      if (r.error) { setBusy(false); await load(); return setMsg({ kind: "err", text: `Çerez listesi: ${r.error}` }); }
      setListDraft(null);
    }
    setBusy(false);
    await load();
    setMsg({ kind: "ok", text: `Kaydedildi (${total} değişiklik). Sitede en geç birkaç dakika içinde görünür.` });
  }

  async function showHist(key: string, title: string) {
    const r = await rpc<H[]>(sb, "admin_setting_history", { p_key: key, p_limit: 20 });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setHist({ title, rows: r.data ?? [] });
  }

  async function askAgain(): Promise<string | null> {
    const r = await rpc<number>(sb, "admin_cookie_ask_again");
    if (r.error) return r.error;
    await load();
    setMsg({ kind: "ok", text: `Onay sürümü ${r.data} oldu. Tüm ziyaretçilere çerez şeridi yeniden gösterilecek.` });
    return null;
  }

  async function copyList() {
    const g = (c: Item["category"]) => list.filter((x) => x.category === c).map((x) => `- ${x.name} | ${x.purpose} | Süre: ${x.duration} | ${x.provider}`).join("\n");
    const text = `ZORUNLU ÇEREZLER\n${g("necessary") || "-"}\n\nİSTATİSTİK ÇEREZLERİ\n${g("statistics") || "-"}`;
    try { await navigator.clipboard.writeText(text); setMsg({ kind: "ok", text: "Liste panoya kopyalandı. Çerez politikası metnine yapıştırabilirsin." }); }
    catch { setMsg({ kind: "err", text: "Panoya yazılamadı." }); }
  }

  const statusLine = !loaded ? null : barVisible
    ? <Msg kind="ok">Şerit sitede GÖRÜNÜR. Ziyaretçiler çerez tercihini seçebilir; istatistik onayı verenlerde Analytics çalışır.</Msg>
    : !enabled
      ? <Msg kind="info">Şerit KAPALI. Sitede çerez şeridi görünmez ve Analytics yüklenmez.</Msg>
      : <Msg kind="info">Analytics ölçüm kimliği boş olduğu için şerit görünmez ve hiçbir takip kodu yüklenmez. Kimliği girip kaydedince şerit kendiliğinden başlar.</Msg>;

  const Preview = (
    <div className="ck-pv" aria-label="Önizleme">
      <p>{cur("banner_text")}{policy ? <> <u>{cur("policy_label")}</u></> : null}</p>
      <div className="ck-pv-b"><span>{cur("btn_reject")}</span><span>{cur("btn_prefs")}</span><span>{cur("btn_accept")}</span></div>
    </div>
  );

  const SaveBar = (
    <div className="row" style={{ justifyContent: "space-between", margin: "8px 0" }}>
      <span className="mute">{total ? `${total} kaydedilmemiş değişiklik` : "Değişiklik yok"}</span>
      <button type="button" className="btn btn-p" disabled={busy || total === 0 || !canEdit} onClick={saveAll}>{busy ? "Kaydediliyor…" : total ? `Kaydet (${total})` : "Kaydet"}</button>
    </div>
  );

  return (
    <>
      <PageHead title="Çerez ayarları" sub="Sitenin altındaki çerez şeridi, tercih penceresi ve Google Analytics bağlantısı. Her değişiklik geçmişe ve denetim kaydına yazılır." />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {!loaded ? <Loading /> : missing ? <Msg kind="err">Çerez ayarları bulunamadı (0051 uygulanmamış olabilir).</Msg> : (
        <>
          <Tabs value={tab} onChange={setTab} items={[
            { key: "general", label: "Genel" },
            { key: "texts", label: "Metinler" },
            { key: "list", label: "Çerez listesi", count: list.length },
            { key: "stats", label: "Onay kayıtları" },
            { key: "guide", label: "Rehber ve kontrol listesi" },
          ]} />

          {tab === "general" && (
            <section className="card">
              {statusLine}
              {savedBarVisible !== barVisible && <Msg kind="info">Henüz kaydedilmemiş bir değişiklik şeridin görünürlüğünü değiştirecek.</Msg>}
              <div className="stack">
                <label className="row" style={{ gap: 8 }}>
                  <input type="checkbox" checked={enabled} disabled={!canEdit} onChange={(e) => set("banner_enabled", e.target.checked)} />
                  <span><b>Çerez şeridi açık</b> <small className="mute">(şerit yalnızca ölçüm kimliği de girilmişse görünür)</small></span>
                  <button type="button" className="btn btn-o btn-s" onClick={() => showHist(K("banner_enabled"), "Şerit açık/kapalı")}>Geçmiş</button>
                </label>

                <div className="fld">
                  <label htmlFor="ga">Google Analytics ölçüm kimliği</label>
                  <div className="row">
                    <input id="ga" style={{ flex: 1, maxWidth: 320 }} value={cur("ga_id")} placeholder="G-XXXXXXXXXX" disabled={!canEdit}
                      onChange={(e) => set("ga_id", e.target.value.trim().toUpperCase())} aria-invalid={!GA_RE.test(gaId)} />
                    <button type="button" className="btn btn-o btn-s" onClick={() => showHist(K("ga_id"), "Analytics ölçüm kimliği")}>Geçmiş</button>
                  </div>
                  {!GA_RE.test(gaId) && <small style={{ color: "#b3261e" }}>G- ile başlamalı, yalnızca büyük harf ve rakam (örnek G-ABC123XYZ4).</small>}
                  <small className="mute">Boş bırakırsan şerit görünmez ve hiçbir takip kodu yüklenmez. Bu kimlik gizli değildir. Nasıl alınır: Rehber sekmesi.</small>
                </div>

                <label className="row" style={{ gap: 8 }}>
                  <input type="checkbox" checked={curBool("store_consent")} disabled={!canEdit} onChange={(e) => set("store_consent", e.target.checked)} />
                  <span><b>Ziyaretçi seçimlerini ispat için kaydet</b> <small className="mute">(rastgele kimlik, seçim, sürüm, zaman; kişi bilgisi yok)</small></span>
                </label>

                <div className="row" style={{ justifyContent: "space-between" }}>
                  <span>Onay sürümü: <Badge tone="blue">{String(saved("version") ?? "1")}</Badge> <button type="button" className="btn btn-o btn-s" onClick={() => showHist(K("version"), "Onay sürümü")}>Geçmiş</button></span>
                  <button type="button" className="btn btn-o" disabled={!canEdit || busy} onClick={() => setAskOpen(true)}>Herkese yeniden sor</button>
                </div>
                <small className="mute">Çerez türü ya da politika önemli ölçüde değişince kullanılır: sürümü 1 artırır, tüm ziyaretçilere şerit yeniden gösterilir. Geri alınamaz.</small>
              </div>
              {SaveBar}
              <h3>Şeridin görünümü</h3>
              {Preview}
              {!canEdit && <p className="mute">Bu ayarları değiştirme yetkin yok, yalnızca görüntüleyebilirsin.</p>}
            </section>
          )}

          {tab === "texts" && (
            <section className="card">
              <p className="sub">Şerit ve tercih penceresinde görünen yazılar. Boş bırakılamaz.</p>
              {Preview}
              <div className="stack" style={{ marginTop: 12 }}>
                {TEXT_FIELDS.map((f) => (
                  <div className="fld" key={f.k}>
                    <label htmlFor={f.k}>{f.label}</label>
                    {f.area
                      ? <textarea id={f.k} rows={3} value={cur(f.k)} disabled={!canEdit} onChange={(e) => set(f.k, e.target.value)} />
                      : <input id={f.k} value={cur(f.k)} disabled={!canEdit} onChange={(e) => set(f.k, e.target.value)} />}
                    <Count v={cur(f.k)} max={f.max} />
                    {f.hint && <small className="mute">{f.hint}</small>}
                  </div>
                ))}
              </div>
              {SaveBar}
              <p className="mute">Çerez politikası bağlantısı şeritte yalnızca politika metni yayınlandıysa görünür{policy === false ? " (şu an yayınlanmamış)" : policy === true ? " (şu an yayında)" : ""}. Metin: <a href="/sozlesmeler">Metinler ve sözleşmeler &gt; Çerez politikası</a>.</p>
            </section>
          )}

          {tab === "list" && (
            <section className="card">
              <p className="sub">Sitenin kullandığı çerezlerin listesi. Ziyaretçiye tercih penceresinde gösterilir; çerez politikası metnini yazarken de buradan yararlanırsın. Yeni bir çerez türü eklediysen ayrıca "Herkese yeniden sor" de.</p>
              {list.length === 0 ? <Empty>Listede çerez yok.</Empty> : (
                <div style={{ overflowX: "auto" }}>
                  <table>
                    <thead><tr><th>Ad</th><th>Ne için</th><th>Süre</th><th>Sağlayıcı</th><th>Tür</th><th /></tr></thead>
                    <tbody>
                      {list.map((x, i) => (
                        <tr key={i}>
                          <td><input value={x.name} disabled={!canEdit} onChange={(e) => setItem(i, "name", e.target.value)} style={{ width: 150 }} aria-label="Çerez adı" /></td>
                          <td><input value={x.purpose} disabled={!canEdit} onChange={(e) => setItem(i, "purpose", e.target.value)} style={{ width: "100%", minWidth: 220 }} aria-label="Ne için" /></td>
                          <td><input value={x.duration} disabled={!canEdit} onChange={(e) => setItem(i, "duration", e.target.value)} style={{ width: 120 }} aria-label="Süre" /></td>
                          <td><input value={x.provider} disabled={!canEdit} onChange={(e) => setItem(i, "provider", e.target.value)} style={{ width: 130 }} aria-label="Sağlayıcı" /></td>
                          <td>
                            <select value={x.category} disabled={!canEdit} onChange={(e) => setItem(i, "category", e.target.value)} aria-label="Tür">
                              <option value="necessary">Zorunlu</option>
                              <option value="statistics">İstatistik</option>
                            </select>
                          </td>
                          <td><button type="button" className="btn btn-o btn-s" disabled={!canEdit} onClick={() => setListDraft(list.filter((_, j) => j !== i))}>Sil</button></td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
              <div className="row" style={{ marginTop: 8 }}>
                <button type="button" className="btn btn-o" disabled={!canEdit || list.length >= 50} onClick={() => setListDraft([...list, { ...EMPTY_ITEM }])}>＋ Çerez ekle</button>
                <button type="button" className="btn btn-o" onClick={copyList} disabled={list.length === 0}>Listeyi metin olarak kopyala</button>
                <button type="button" className="btn btn-o btn-s" onClick={() => showHist(K("list"), "Çerez listesi")}>Geçmiş</button>
              </div>
              {SaveBar}
            </section>
          )}

          {tab === "stats" && (
            <section className="card">
              <div className="row" style={{ justifyContent: "space-between" }}>
                <p className="sub" style={{ margin: 0 }}>Ziyaretçilerin çerez şeridinde yaptığı seçimler. Bu sayılar ziyaret sayısı değil, seçim yapan ziyaretçi sayısıdır (her ziyaretçinin son seçimi sayılır).</p>
                <select value={days} onChange={(e) => setDays(Number(e.target.value))} aria-label="Gün sayısı">
                  <option value={7}>Son 7 gün</option><option value={30}>Son 30 gün</option><option value={90}>Son 90 gün</option><option value={365}>Son 1 yıl</option>
                </select>
              </div>
              {statsErr && <Msg kind="err">{statsErr}</Msg>}
              {!stats && !statsErr && <Loading />}
              {stats && (
                <>
                  {!stats.store_enabled && <Msg kind="info">Seçim kaydı şu an kapalı (Genel sekmesi); yeni seçimler kaydedilmiyor.</Msg>}
                  {(() => {
                    const a = stats.current.accepted, r = stats.current.rejected, t = a + r;
                    return (
                      <div className="row" style={{ gap: 12, margin: "10px 0" }}>
                        <div className="card" style={{ margin: 0, flex: "1 1 160px" }}><small className="mute">Güncel sürüm</small><h2 style={{ margin: 0 }}>{stats.current_version}</h2></div>
                        <div className="card" style={{ margin: 0, flex: "1 1 160px" }}><small className="mute">İstatistik kabul</small><h2 style={{ margin: 0 }}>{a}</h2></div>
                        <div className="card" style={{ margin: 0, flex: "1 1 160px" }}><small className="mute">Reddeden</small><h2 style={{ margin: 0 }}>{r}</h2></div>
                        <div className="card" style={{ margin: 0, flex: "1 1 160px" }}><small className="mute">Kabul oranı</small><h2 style={{ margin: 0 }}>{t ? `%${Math.round((a / t) * 100)}` : "-"}</h2></div>
                      </div>
                    );
                  })()}
                  <h3>Sürümlere göre</h3>
                  {stats.by_version.length === 0 ? <Empty>Henüz seçim kaydı yok.</Empty> : (
                    <table><thead><tr><th>Sürüm</th><th>Kabul</th><th>Red</th></tr></thead>
                      <tbody>{stats.by_version.map((v) => <tr key={v.version}><td>{v.version}{v.version === stats.current_version && <> <Badge tone="blue">güncel</Badge></>}</td><td>{v.accepted}</td><td>{v.rejected}</td></tr>)}</tbody></table>
                  )}
                  <h3>Günlere göre (son {stats.days} gün)</h3>
                  {stats.by_day.length === 0 ? <Empty>Bu aralıkta seçim yok.</Empty> : (
                    <table><thead><tr><th>Gün</th><th>Kabul</th><th>Red</th></tr></thead>
                      <tbody>{stats.by_day.map((d) => <tr key={d.day}><td>{fmtDate(d.day + "T12:00:00+03:00").slice(0, 10)}</td><td>{d.accepted}</td><td>{d.rejected}</td></tr>)}</tbody></table>
                  )}
                </>
              )}
            </section>
          )}

          {tab === "guide" && (
            <CookieGuide gaId={gaId} enabled={enabled} storeConsent={curBool("store_consent")} policyPublished={policy}
              statsRows={list.filter((x) => x.category === "statistics").length} go={setTab} />
          )}
        </>
      )}

      {askOpen && (
        <ConfirmDialog title="Herkese yeniden sor" confirmLabel="Evet, yeniden sor" danger
          text={<><p>Onay sürümü <b>{String(saved("version") ?? "1")}</b> → <b>{Number(saved("version") ?? 1) + 1}</b> olacak. Tüm ziyaretçilere çerez şeridi yeniden gösterilir ve eski seçimler geçersiz sayılır.</p><p>Bu işlem geri alınamaz. Yalnızca çerez türleri ya da politika önemli ölçüde değiştiyse yap.</p></>}
          onConfirm={askAgain} onClose={() => setAskOpen(false)} />
      )}

      {hist && (
        <Modal title={`${hist.title}: geçmiş`} onClose={() => setHist(null)}>
          {hist.rows.length === 0 ? <p className="sub">Henüz değişiklik yok.</p> : (
            <table><thead><tr><th>Tarih</th><th>Kim</th><th>Eski</th><th>Yeni</th></tr></thead><tbody>
              {hist.rows.map((h, i) => <tr key={i}><td>{fmtDate(h.at)}</td><td>{h.by}</td>
                <td><code>{typeof h.old === "string" ? h.old || "(boş)" : JSON.stringify(h.old).slice(0, 120)}</code></td>
                <td><code>{typeof h.new === "string" ? h.new || "(boş)" : JSON.stringify(h.new).slice(0, 120)}</code></td></tr>)}
            </tbody></table>
          )}
        </Modal>
      )}
    </>
  );
}
