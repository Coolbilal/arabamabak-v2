"use client";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";
import { formatPrice } from "@/lib/format";

type Profile = { exists: boolean; kind?: "individual" | "corporate"; name?: string; tc_last4?: string; tax_office?: string; tax_no?: string; address?: string };
type Inv = {
  id: string; code: string; kind: string; credit_note: boolean; description: string; total: number; net: number; vat: number;
  vat_rate: number; status: string; invoice_no: string | null; pdf_url: string | null; created_at: string; issued_at: string | null;
};
type List = { needs_info: boolean; items: Inv[] };

const KIND: Record<string, string> = { listing: "İlan ücreti", premium: "Premium ilan", package: "Kurumsal paket", expertise: "Ekspertiz hizmet bedeli", module: "Aracılık hizmet bedeli" };
const ST: Record<string, string> = { pending: "Hazırlanıyor", info_needed: "Bilgi bekliyor", sent: "Gönderiliyor", issued: "Kesildi", failed: "Hazırlanıyor", cancelled: "İptal" };
const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", dateStyle: "medium" });

export default function Invoices() {
  const [sb] = useState(() => createBrowserSupabase());
  const [prof, setProf] = useState<Profile | null>(null);
  const [list, setList] = useState<List | null>(null);
  const [err, setErr] = useState("");
  const [msg, setMsg] = useState("");
  const [busy, setBusy] = useState(false);
  const [edit, setEdit] = useState(false);
  const [kind, setKind] = useState<"individual" | "corporate">("individual");
  const [name, setName] = useState(""); const [tc, setTc] = useState("");
  const [taxOffice, setTaxOffice] = useState(""); const [taxNo, setTaxNo] = useState(""); const [address, setAddress] = useState("");

  const load = useCallback(async () => {
    const [p, l] = await Promise.all([rpc<Profile>(sb, "my_invoice_profile"), rpc<List>(sb, "my_invoices", { p_limit: 50, p_offset: 0 })]);
    if (p.error) { setErr(p.error); return; }
    setErr("");
    setProf(p.data); setList(l.data ?? { needs_info: false, items: [] });
    if (p.data?.exists) {
      setKind(p.data.kind ?? "individual"); setName(p.data.name ?? ""); setTaxOffice(p.data.tax_office ?? "");
      setTaxNo(p.data.tax_no ?? ""); setAddress(p.data.address ?? "");
    }
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  async function save(e: FormEvent) {
    e.preventDefault();
    setBusy(true); setErr(""); setMsg("");
    const r = await rpc<{ queued: number }>(sb, "save_invoice_profile", {
      p_kind: kind, p_name: name, p_tc: kind === "individual" ? tc : null,
      p_tax_office: kind === "corporate" ? taxOffice : null, p_tax_no: kind === "corporate" ? taxNo : null, p_address: address });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setTc(""); setEdit(false);
    setMsg(r.data && r.data.queued > 0 ? `Fatura bilgilerin kaydedildi. Bekleyen ${r.data.queued} fatura hazırlanacak.` : "Fatura bilgilerin kaydedildi.");
    await load();
  }

  const showForm = edit || (prof !== null && !prof.exists);
  return (
    <div className="stack">
      <h1>Faturalarım</h1>
      <p className="sub" style={{ marginTop: 0 }}>
        Ödediğin hizmet bedelleri için fatura bu bilgilere göre düzenlenir. Bilgin yoksa hizmetin yine de devam eder; bilgiyi girince faturan hazırlanır.
        Cüzdana para yükleme için fatura düzenlenmez.
      </p>
      {err && <p className="alert alert-err" role="alert">{err}</p>}
      {msg && <p className="alert alert-ok" role="status">{msg}</p>}
      {list?.needs_info && !showForm && <p className="alert alert-err">Faturanın kesilebilmesi için fatura bilgilerini gir.</p>}

      {prof === null ? <p>Yükleniyor…</p> : showForm ? (
        <form className="card card-wide stack" onSubmit={save}>
          <h2 style={{ margin: 0 }}>Fatura bilgilerim</h2>
          <div className="fld">
            <label htmlFor="ik">Fatura türü</label>
            <select id="ik" value={kind} onChange={(e) => setKind(e.target.value as "individual" | "corporate")}>
              <option value="individual">Bireysel (T.C. kimlik no ile)</option>
              <option value="corporate">Kurumsal (vergi no ile)</option>
            </select>
          </div>
          <div className="fld">
            <label htmlFor="in">{kind === "corporate" ? "Unvan" : "Ad soyad"}</label>
            <input id="in" value={name} maxLength={200} onChange={(e) => setName(e.target.value)} required />
          </div>
          {kind === "individual" ? (
            <div className="fld">
              <label htmlFor="itc">T.C. kimlik no {prof.exists && prof.tc_last4 ? `(kayıtlı: …${prof.tc_last4}; değiştirmeyeceksen boş bırak)` : ""}</label>
              <input id="itc" inputMode="numeric" autoComplete="off" maxLength={11} value={tc} onChange={(e) => setTc(e.target.value.replace(/\D/g, ""))} required={!(prof.exists && prof.kind === "individual")} />
            </div>
          ) : (
            <>
              <div className="fld"><label htmlFor="ito">Vergi dairesi</label><input id="ito" value={taxOffice} maxLength={100} onChange={(e) => setTaxOffice(e.target.value)} required /></div>
              <div className="fld"><label htmlFor="itn">Vergi numarası (10 hane)</label><input id="itn" inputMode="numeric" maxLength={10} value={taxNo} onChange={(e) => setTaxNo(e.target.value.replace(/\D/g, ""))} required /></div>
            </>
          )}
          <div className="fld">
            <label htmlFor="ia">Adres</label>
            <textarea id="ia" rows={3} value={address} maxLength={500} onChange={(e) => setAddress(e.target.value)} required />
          </div>
          <p className="sub" style={{ margin: 0 }}>T.C. kimlik numaran şifreli saklanır ve yalnızca fatura düzenlenirken kullanılır.</p>
          <div className="row" style={{ gap: 8 }}>
            <button type="submit" className="btn btn-p" disabled={busy}>{busy ? "Kaydediliyor…" : "Kaydet"}</button>
            {prof.exists && <button type="button" className="btn btn-o" disabled={busy} onClick={() => { setEdit(false); setTc(""); }}>Vazgeç</button>}
          </div>
        </form>
      ) : (
        <section className="card card-wide">
          <h2 style={{ marginTop: 0 }}>Fatura bilgilerim</h2>
          <p style={{ margin: "0 0 4px" }}><b>{prof.name}</b> · {prof.kind === "corporate" ? `Vergi no ${prof.tax_no} (${prof.tax_office})` : `T.C. …${prof.tc_last4}`}</p>
          <p style={{ margin: "0 0 10px" }}>{prof.address}</p>
          <button type="button" className="btn btn-o" onClick={() => { setEdit(true); setMsg(""); }}>Düzenle</button>
        </section>
      )}

      <h2 style={{ marginBottom: 0 }}>Faturalar</h2>
      {list === null ? <p>Yükleniyor…</p> : list.items.length === 0 ? (
        <section className="card card-wide"><p style={{ margin: 0 }}>Henüz faturan yok.</p></section>
      ) : (
        <div className="acc-list">
          {list.items.map((i) => (
            <article key={i.id} className="acc-row">
              <div className="acc-row-main">
                <span className="acc-row-t">{i.credit_note ? "İade faturası · " : ""}{KIND[i.kind] ?? i.kind}</span>
                <div className="acc-row-s">
                  <span>{i.description}</span>
                  <span>{dt.format(new Date(i.issued_at ?? i.created_at))}</span>
                  <span>{i.invoice_no ? `Fatura no: ${i.invoice_no}` : ST[i.status] ?? i.status}</span>
                </div>
              </div>
              <div className="acc-row-r">
                <b>{i.credit_note ? "−" : ""}{formatPrice(i.total)}</b>
                <div className="acc-row-b">
                  {i.pdf_url && /^https:\/\//.test(i.pdf_url) && <a className="btn btn-o" href={i.pdf_url} target="_blank" rel="noopener noreferrer">PDF indir</a>}
                </div>
              </div>
            </article>
          ))}
        </div>
      )}
    </div>
  );
}
