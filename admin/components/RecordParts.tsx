"use client";
import { useEffect, useState } from "react";
import type { ReactNode } from "react";
import { addDaysStr, istDate } from "@/lib/admin/format";

// Kayıt ekranlarının ortak parçaları: hızlı tarih düğmeleri, gecikmeli arama değeri, ayrıntı tablosu, CSV indirme.

export function useDebounced<T>(value: T, ms = 400): T {
  const [v, setV] = useState(value);
  useEffect(() => { const t = setTimeout(() => setV(value), ms); return () => clearTimeout(t); }, [value, ms]);
  return v;
}

// İstanbul gününe göre aralık: "YYYY-MM-DD" (başlangıç) ve "YYYY-MM-DD" (bitiş, o gün dahil)
export function DateChips({ from, to, onChange }: { from: string; to: string; onChange: (from: string, to: string) => void }) {
  const today = istDate();
  const presets: { label: string; f: string; t: string }[] = [
    { label: "Bugün", f: today, t: today },
    { label: "Dün", f: addDaysStr(today, -1), t: addDaysStr(today, -1) },
    { label: "Son 7 gün", f: addDaysStr(today, -6), t: today },
    { label: "Son 30 gün", f: addDaysStr(today, -29), t: today },
    { label: "Tümü", f: "", t: "" },
  ];
  return (
    <div className="rec-dates">
      <div className="rec-chips" role="group" aria-label="Hızlı tarih">
        {presets.map((p) => (
          <button key={p.label} type="button" className={"rec-chip" + (from === p.f && to === p.t ? " on" : "")} onClick={() => onChange(p.f, p.t)}>{p.label}</button>
        ))}
      </div>
      <label className="rec-date"><span>Başlangıç</span><input type="date" value={from} max={to || undefined} onChange={(e) => onChange(e.target.value, to)} /></label>
      <label className="rec-date"><span>Bitiş</span><input type="date" value={to} min={from || undefined} onChange={(e) => onChange(from, e.target.value)} /></label>
    </div>
  );
}

// İstanbul günlerini sunucuya gidecek zaman aralığına çevirir (bitiş günü dahil)
export const dayStart = (d: string) => (d ? `${d}T00:00:00+03:00` : null);
export const dayEndExclusive = (d: string) => (d ? new Date(new Date(`${d}T00:00:00+03:00`).getTime() + 86400000).toISOString() : null);

// Satır açılınca görünen "alan / önce / sonra" tablosu ve üst bilgiler
export function KV({ items }: { items: [string, ReactNode][] }) {
  return (
    <dl className="rec-kv">
      {items.filter(([, v]) => v !== null && v !== undefined && v !== "").map(([k, v]) => (<div key={k}><dt>{k}</dt><dd>{v}</dd></div>))}
    </dl>
  );
}
export function ChangeTable({ rows, twoCols }: { rows: [string, string, string][]; twoCols?: boolean }) {
  if (rows.length === 0) return <p className="mute rec-none">Bu kayıtta değer bilgisi yok.</p>;
  return (
    <table className="rec-chg">
      <thead><tr><th>Alan</th>{!twoCols && <th>Önce</th>}<th>{twoCols ? "Değer" : "Sonra"}</th></tr></thead>
      <tbody>{rows.map(([k, a, b]) => (<tr key={k}><td>{k}</td>{!twoCols && <td className="rec-old">{a || <span className="mute">-</span>}</td>}<td className="rec-new">{b || <span className="mute">-</span>}</td></tr>))}</tbody>
    </table>
  );
}

// Excel'in Türkçe karakterleri doğru açması için başına BOM, ayraç noktalı virgül
export function downloadCsv(name: string, header: string[], rows: string[][]) {
  const esc = (s: string) => `"${s.replace(/"/g, '""').replace(/\r?\n/g, " ")}"`;
  const body = [header, ...rows].map((r) => r.map(esc).join(";")).join("\r\n");
  const blob = new Blob(["\uFEFF" + body], { type: "text/csv;charset=utf-8" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob); a.download = name; document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
