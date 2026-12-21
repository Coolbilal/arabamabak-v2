"use client";
import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { formatPrice } from "@/lib/format";
import { rpc } from "@/lib/listing/api";

type Row = { id: string; code: string; status: string; package_name: string; total_price: number; dealer: string; created_at: string };
type Detail = {
  id: string; code: string; status: string; package_name: string; total_price: number; refunded_amount: number | null; cancel_reason: string | null; note: string | null;
  dealer: { name: string; kind: string; address: string | null; phone: string | null };
  car: { city_id: number; district_id: number | null; address: string; brand_id: number; model_id: number; year: number; km: number; plate_masked: string };
  owner: { name: string; phone: string }; contact: { name: string; phone: string; email: string | null };
  valet: { name: string; phone: string } | null; events: { status: string; at: string }[];
  delivery_mode: "valet" | "self"; appointment_at: string | null; dealer_id: string;
  reports: string[]; rating: { rating: number; comment: string | null } | null;
};
type Msg = { id: number; role: string; mine: boolean; name: string; body: string; at: string };

const stText: Record<string, string> = {
  pending_approval: "Onay bekliyor", approved: "Onaylandı", assigned: "Vale atandı", accepted: "Vale kabul etti",
  picked_up: "Araç teslim alındı", inspecting: "Ekspertizde", report_uploaded: "Rapor yüklendi",
  valet_done: "Araç teslim edildi", completed: "Tamamlandı", cancelled: "İptal edildi",
};
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

export default function Expertise() {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [open, setOpen] = useState<Detail | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [star, setStar] = useState(5);
  const [comment, setComment] = useState("");
  const [complaint, setComplaint] = useState("");
  const [target, setTarget] = useState("dealer");
  const [msgs, setMsgs] = useState<Msg[]>([]);
  const [text, setText] = useState("");
  const [place, setPlace] = useState("");
  const [carName, setCarName] = useState("");

  const load = useCallback(async () => {
    const r = await createBrowserSupabase().rpc("my_expertise_requests");
    setRows(Array.isArray(r.data) ? (r.data as Row[]) : []);
  }, []);
  useEffect(() => { void load(); }, [load]);

  // ?id=... ile doğrudan talep aç (bildirimden ya da talep oluşturduktan sonra)
  useEffect(() => {
    const id = new URLSearchParams(window.location.search).get("id");
    if (id) void show(id);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Açık talebin mesajları (5 sn'de bir yenilenir)
  useEffect(() => {
    if (!open) { setMsgs([]); return; }
    let alive = true;
    const pull = async () => {
      const r = await createBrowserSupabase().rpc("list_expertise_messages", { p_request: open.id });
      if (alive && Array.isArray(r.data)) setMsgs(r.data as Msg[]);
    };
    void pull();
    const t = setInterval(pull, 5000);
    return () => { alive = false; clearInterval(t); };
  }, [open]);

  async function show(id: string) {
    setMsg(null);
    const r = await createBrowserSupabase().rpc("get_my_expertise_request", { p_id: id });
    if (r.error || !r.data) return setMsg({ kind: "err", text: "Talep açılamadı." });
    const d = r.data as Detail;
    setOpen(d);
    setStar(5); setComment(""); setComplaint(""); setText("");
    // il, ilçe, marka, model adları
    const sb = createBrowserSupabase();
    const [cs, ds, bs, ms] = await Promise.all([
      sb.rpc("list_cities"), d.car.district_id ? sb.rpc("list_districts", { p_city: d.car.city_id }) : Promise.resolve({ data: [] }),
      sb.rpc("list_brands", { p_vehicle_type: null }), sb.rpc("list_models", { p_brand: d.car.brand_id, p_vehicle_type: null }),
    ]);
    const nm = (a: unknown, id: number | null) => (Array.isArray(a) ? (a as { id: number; name: string }[]).find((x) => x.id === id)?.name ?? "" : "");
    setPlace([nm(ds.data, d.car.district_id), nm(cs.data, d.car.city_id)].filter(Boolean).join(", "));
    setCarName([nm(bs.data, d.car.brand_id), nm(ms.data, d.car.model_id)].filter(Boolean).join(" "));
  }
  async function run(fn: string, args: Record<string, unknown>, ok: string) {
    if (!open) return;
    setBusy(true); setMsg(null);
    const r = await createBrowserSupabase().rpc(fn, args);
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error.message });
    setMsg({ kind: "ok", text: ok });
    await show(open.id);
    await load();
  }
  async function sendMsg() {
    if (!open || !text.trim()) return;
    setBusy(true); setMsg(null);
    const r = await createBrowserSupabase().rpc("send_expertise_message", { p_request: open.id, p_body: text.trim() });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error.message });
    setText("");
    const l = await createBrowserSupabase().rpc("list_expertise_messages", { p_request: open.id });
    if (Array.isArray(l.data)) setMsgs(l.data as Msg[]);
  }
  async function downloadReport(path: string) {
    setMsg(null);
    const { data, error } = await createBrowserSupabase().storage.from("expertise-reports").createSignedUrl(path, 120);
    if (error || !data?.signedUrl) return setMsg({ kind: "err", text: "Rapor açılamadı. Biraz sonra tekrar dene." });
    window.open(data.signedUrl, "_blank", "noopener");
  }
  const cancel = () => {
    if (!window.confirm("Talebi iptal etmek istediğine emin misin? Araç teslim alındıysa kesinti uygulanabilir.")) return;
    void run("cancel_expertise_request", { p_id: open!.id, p_reason: "Kullanıcı iptal etti" }, "Talep iptal edildi, iade yapıldı.");
  };

  if (open) {
    const canCancel = !["valet_done", "completed", "cancelled"].includes(open.status);
    const isNew = typeof window !== "undefined" && new URLSearchParams(window.location.search).get("yeni") === "1";
    return (
      <div className="stack">
        <button type="button" className="linkbtn lnk" onClick={() => setOpen(null)} style={{ alignSelf: "flex-start" }}>← Taleplerime dön</button>
        <h1>Talep {open.code}</h1>
        {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
        <section className="card card-wide">
          <p style={{ margin: 0 }}><strong>{stText[open.status] ?? open.status}</strong> · {open.package_name} · {formatPrice(open.total_price)}</p>
          {open.status === "cancelled" && <p className="sub">İade: {formatPrice(Number(open.refunded_amount ?? 0))}{open.cancel_reason ? ` · ${open.cancel_reason}` : ""}</p>}
          {isNew && <p className="alert alert-ok" style={{ marginTop: 12 }}>Talebin alındı. Onaylandığında ve süreç ilerledikçe burada ve bildirimlerinde göreceksin.</p>}
          <h2 style={{ marginTop: 20 }}>Talep bilgileri</h2>
          <dl className="xp-kv">
            <div><dt>Araç</dt><dd>{carName || "-"} · {open.car.year} · {open.car.km.toLocaleString("tr-TR")} km</dd></div>
            <div><dt>Plaka</dt><dd>{open.car.plate_masked}</dd></div>
            {open.delivery_mode === "self" ? (
              <div><dt>Teslim yöntemi</dt><dd>Araç sahibi aracı bayiye kendisi getirecek<br /><span style={{ fontWeight: 400 }}>Randevu: {open.appointment_at ? dt.format(new Date(open.appointment_at)) : "-"}</span></dd></div>
            ) : (
              <div><dt>Aracın bulunduğu yer</dt><dd>{place || "-"}<br /><span style={{ fontWeight: 400 }}>{open.car.address}</span></dd></div>
            )}
            <div><dt>Ekspertiz bayisi</dt><dd>{open.dealer.name}{open.dealer.address ? <><br /><span style={{ fontWeight: 400 }}>{open.dealer.address}{open.dealer.phone ? ` · ${open.dealer.phone}` : ""}</span></> : null}</dd></div>
            <div><dt>Araç sahibi</dt><dd>{open.owner.name} · {open.owner.phone}</dd></div>
            <div><dt>Talep eden</dt><dd>{open.contact.name} · {open.contact.phone}{open.contact.email ? ` · ${open.contact.email}` : ""}</dd></div>
            {open.note && <div><dt>Notun</dt><dd style={{ fontWeight: 400 }}>{open.note}</dd></div>}
          </dl>
          {open.delivery_mode === "self" && ["pending_approval", "approved"].includes(open.status) && (
            <Reschedule req={open} onDone={(t) => { setMsg({ kind: "ok", text: "Randevu güncellendi." }); setOpen({ ...open, appointment_at: t }); }} />
          )}
          {open.delivery_mode === "valet" && <h2 style={{ marginTop: 20 }}>Atanan vale</h2>}
          {open.delivery_mode === "self" ? null : open.valet ? (
            <p style={{ margin: 0 }}><strong>{open.valet.name}</strong>{open.valet.phone ? <> · <a href={`tel:${open.valet.phone}`} className="lnk">{open.valet.phone}</a></> : null}</p>
          ) : <p className="sub" style={{ margin: 0 }}>{open.status === "cancelled" ? "Talep iptal edildi." : "Talebin onaylandıktan sonra sana bir vale atanır; bilgileri burada görünür."}</p>}
          <h2 style={{ marginTop: 20 }}>Ekspertiz raporu</h2>
          {open.reports.length > 0 ? (
            <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
              {open.reports.map((p, i) => (
                <button key={p} type="button" className="btn btn-p" onClick={() => downloadReport(p)}>📄 Raporu aç (PDF){open.reports.length > 1 ? ` ${i + 1}` : ""}</button>
              ))}
            </div>
          ) : <p className="sub" style={{ margin: 0 }}>Rapor hazır olunca burada PDF olarak görünür.</p>}
          <h2 style={{ marginTop: 20 }}>Süreç</h2>
          <ol className="acc-tl">
            {open.events.map((e, i) => <li key={i}><strong>{stText[e.status] ?? e.status}</strong><span>{dt.format(new Date(e.at))}</span></li>)}
          </ol>
          {canCancel && <button type="button" className="btn btn-o" disabled={busy} onClick={cancel}>Talebi iptal et</button>}
        </section>

        <section className="card card-wide">
          <h2>Mesajlar</h2>
          <p className="sub" style={{ marginTop: 0 }}>Vale, bayi ve arabamabak.com ekibiyle bu talep üzerinden yazışabilir, soru sorabilirsin.</p>
          <div className="xp-chat" aria-live="polite">
            {msgs.length === 0 ? <p className="sub" style={{ margin: 0 }}>Henüz mesaj yok.</p> : msgs.map((m) => (
              <div key={m.id} className={"xp-m" + (m.mine ? " me" : "")}><small>{m.name} · {dt.format(new Date(m.at))}</small>{m.body}</div>
            ))}
          </div>
          {["completed", "cancelled"].includes(open.status) ? <p className="sub" style={{ margin: 0 }}>Bu talep kapandığı için yeni mesaj yazılamaz.</p> : (
            <div className="xp-send">
              <input value={text} maxLength={1000} onChange={(e) => setText(e.target.value)} placeholder="Mesajını yaz…" aria-label="Mesaj"
                onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); void sendMsg(); } }} />
              <button type="button" className="btn btn-p" disabled={busy || !text.trim()} onClick={sendMsg}>Gönder</button>
            </div>
          )}
        </section>

        {open.status === "completed" && open.delivery_mode === "valet" && (
          <section className="card card-wide">
            <h2>Valeyi oyla</h2>
            {open.rating ? (
              <p style={{ margin: 0 }}>Verdiğin puan: <strong>{"★".repeat(open.rating.rating)}{"☆".repeat(5 - open.rating.rating)}</strong>{open.rating.comment ? ` · ${open.rating.comment}` : ""}</p>
            ) : (
              <>
                <div className="acc-stars" role="radiogroup" aria-label="Puan">
                  {[1, 2, 3, 4, 5].map((n) => (
                    <button key={n} type="button" role="radio" aria-checked={star === n} className={n <= star ? "on" : ""} onClick={() => setStar(n)}>★<span style={{ position: "absolute", left: -9999 }}>{n}</span></button>
                  ))}
                </div>
                <div className="fld"><label htmlFor="rc">Yorumun (isteğe bağlı)</label><textarea id="rc" value={comment} onChange={(e) => setComment(e.target.value)} /></div>
                <button type="button" className="btn btn-p" disabled={busy} onClick={() => run("rate_expertise", { p_id: open.id, p_rating: star, p_comment: comment }, "Oylaman için teşekkürler.")}>Oyu gönder</button>
              </>
            )}
          </section>
        )}

        {open.status !== "cancelled" && (
          <section className="card card-wide">
            <h2>Şikayet bildir</h2>
            <div className="fld"><label htmlFor="ct">Kime ilişkin</label>
              <select id="ct" value={target} onChange={(e) => setTarget(e.target.value)}>{open.delivery_mode === "valet" && <option value="valet">Vale</option>}<option value="dealer">Ekspertiz bayisi</option><option value="other">Diğer</option></select></div>
            <div className="fld"><label htmlFor="cb">Şikayetin</label><textarea id="cb" value={complaint} onChange={(e) => setComplaint(e.target.value)} /></div>
            <button type="button" className="btn btn-o" disabled={busy || complaint.trim().length < 5} onClick={() => run("open_expertise_complaint", { p_id: open.id, p_target: target, p_body: complaint }, "Şikayetin alındı.")}>Şikayeti gönder</button>
          </section>
        )}
      </div>
    );
  }

  return (
    <div className="stack">
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 12, flexWrap: "wrap" }}>
        <h1 style={{ margin: 0 }}>Ekspertiz taleplerim</h1>
        <Link href="/ekspertiz" className="btn btn-p">+ Yeni ekspertiz talebi</Link>
      </div>
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}
      {rows === null ? <p>Yükleniyor…</p> : rows.length === 0 ? (
        <section className="card card-wide"><p style={{ margin: 0 }}>Henüz ekspertiz talebin yok. <Link href="/ekspertiz" className="lnk">Ekspertiz talebi oluştur →</Link></p></section>
      ) : (
        <div className="acc-list">
          {rows.map((r) => (
            <button key={r.id} type="button" className="acc-row acc-row-btn" onClick={() => show(r.id)}>
              <div className="acc-row-main">
                <span className="acc-row-t">{r.code} · {r.package_name}</span>
                <div className="acc-row-s"><span className={`acc-badge s-${r.status}`}>{stText[r.status] ?? r.status}</span><span>{r.dealer}</span><span>{dt.format(new Date(r.created_at))}</span></div>
              </div>
              <div className="acc-row-r"><strong className="num">{formatPrice(r.total_price)}</strong></div>
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

// Randevu değiştirme (kendi getirme talebi; araç teslim alınmadan önce)
function Reschedule({ req, onDone }: { req: Detail; onDone: (iso: string) => void }) {
  const [sb] = useState(() => createBrowserSupabase());
  const [show, setShow] = useState(false);
  const [day, setDay] = useState("");
  const [slots, setSlots] = useState<{ at: string; free: boolean }[] | null>(null);
  const [slot, setSlot] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const fmtDay = (d: Date) => d.toLocaleDateString("sv-SE", { timeZone: "Europe/Istanbul" });
  const hh = (iso: string) => new Date(iso).toLocaleTimeString("tr-TR", { timeZone: "Europe/Istanbul", hour: "2-digit", minute: "2-digit" });

  useEffect(() => {
    setSlot(""); setSlots(null);
    if (!show || !day) return;
    rpc<{ at: string; free: boolean }[]>(sb, "list_dealer_slots", { p_dealer: req.dealer_id, p_day: day }).then((r) => setSlots(r.data ?? []));
  }, [sb, show, day, req.dealer_id]);

  async function save() {
    setErr(null); setBusy(true);
    const r = await rpc<null>(sb, "reschedule_expertise_appointment", { p_id: req.id, p_at: slot });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setShow(false); onDone(slot);
  }

  if (!show) return <button type="button" className="btn btn-o" style={{ marginTop: 12 }} onClick={() => setShow(true)}>Randevuyu değiştir</button>;
  return (
    <div style={{ marginTop: 12 }}>
      <div className="fld" style={{ maxWidth: 240 }}><label htmlFor="rsd">Yeni randevu günü</label>
        <input id="rsd" type="date" value={day} min={fmtDay(new Date())} max={fmtDay(new Date(Date.now() + 30 * 86400000))} onChange={(e) => setDay(e.target.value)} /></div>
      {day && (slots === null ? <p className="sub">Saatler yükleniyor…</p> : (
        <div className="xp-slots" role="radiogroup" aria-label="Yeni randevu saati">
          {slots.map((t) => <button key={t.at} type="button" role="radio" aria-checked={slot === t.at} disabled={!t.free} className={"xp-slot" + (slot === t.at ? " on" : "")} onClick={() => setSlot(t.at)}>{hh(t.at)}</button>)}
        </div>
      ))}
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      <button type="button" className="btn btn-p" disabled={busy || !slot} onClick={save}>{busy ? "Kaydediliyor…" : "Randevuyu kaydet"}</button>{" "}
      <button type="button" className="btn btn-o" onClick={() => setShow(false)}>Vazgeç</button>
    </div>
  );
}
