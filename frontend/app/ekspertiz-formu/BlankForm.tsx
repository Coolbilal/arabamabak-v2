"use client";
import { useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";

type Group = { id: string; name: string; items: { id: string; name: string }[] };

// Boş Araç Durum Formu: yazdırılır, araç sahibi doldurup ıslak imza ile imzalar (vale ya da bayi imzalatır, fotoğrafı sisteme yükler)
export default function BlankForm() {
  const [groups, setGroups] = useState<Group[] | null>(null);
  useEffect(() => { rpc<Group[]>(createBrowserSupabase(), "list_form_items").then((r) => setGroups(r.data ?? [])); }, []);
  return (
    <div className="stack">
      <div className="no-print" style={{ display: "flex", justifyContent: "space-between", gap: 12, flexWrap: "wrap", alignItems: "center" }}>
        <h1 style={{ margin: 0 }}>Araç Durum Formu</h1>
        <button type="button" className="btn btn-p" onClick={() => window.print()}>Yazdır / PDF kaydet</button>
      </div>
      <section className="card card-wide xp-print">
        <h2 style={{ textAlign: "center" }}>ARAÇ DURUM FORMU</h2>
        <p style={{ textAlign: "center", marginTop: 0 }}>arabamabak.com ekspertiz hizmeti</p>
        <table style={{ width: "100%", borderCollapse: "collapse", marginBottom: 12 }}><tbody>
          {["Talep kodu (EKS-…)", "Araç plakası", "Marka / model / yıl", "Kilometre", "Araç sahibi adı soyadı", "Telefon"].map((l) => (
            <tr key={l}><td style={{ border: "1px solid #999", padding: 6, width: "35%" }}>{l}</td><td style={{ border: "1px solid #999", padding: 6 }}>&nbsp;</td></tr>))}
        </tbody></table>
        <p>Aşağıdaki maddelerden her biri için aracımda <strong>yok</strong> ya da <strong>var</strong> seçeneğini işaretledim. <em>"Var"</em> ise açıklamasını yazdım.</p>
        {!groups ? <p>Yükleniyor…</p> : groups.map((g) => (
          <div key={g.id} style={{ marginBottom: 12, breakInside: "avoid" }}>
            <h3 style={{ margin: "8px 0 4px" }}>{g.name}</h3>
            <table style={{ width: "100%", borderCollapse: "collapse" }}>
              <thead><tr><th align="left" style={{ border: "1px solid #999", padding: 4 }}>Madde</th><th style={{ border: "1px solid #999", padding: 4, width: 50 }}>Yok</th><th style={{ border: "1px solid #999", padding: 4, width: 50 }}>Var</th><th align="left" style={{ border: "1px solid #999", padding: 4, width: "28%" }}>Açıklama</th></tr></thead>
              <tbody>{g.items.map((i) => (
                <tr key={i.id}><td style={{ border: "1px solid #999", padding: 4 }}>{i.name}</td>
                  <td style={{ border: "1px solid #999", padding: 4, textAlign: "center" }}>☐</td><td style={{ border: "1px solid #999", padding: 4, textAlign: "center" }}>☐</td>
                  <td style={{ border: "1px solid #999", padding: 4 }}>&nbsp;</td></tr>))}</tbody>
            </table>
          </div>))}
        <p style={{ marginTop: 16 }}>Yukarıdaki bilgilerin doğru ve eksiksiz olduğunu, ekspertiz sonucu bu beyandan farklı çıkarsa arabamabak.com ekspertiz süreci kurallarının (güvence bedelinin ekspertiz ücretine sayılması dahil) uygulanacağını kabul ederim.</p>
        <table style={{ width: "100%", marginTop: 24 }}><tbody><tr>
          <td style={{ width: "50%", paddingTop: 40, borderTop: "1px solid #333" }}>Tarih: ____ / ____ / ________</td>
          <td style={{ paddingTop: 40, borderTop: "1px solid #333", paddingLeft: 24 }}>Araç sahibi ıslak imza</td></tr></tbody></table>
      </section>
      <style>{`@media print { header, footer, .no-print { display: none !important; } .xp-print { border: none !important; box-shadow: none !important; } }`}</style>
    </div>
  );
}
