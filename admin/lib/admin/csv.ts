// Küçük CSV yardımcıları: ayraç ";" (Türkçe Excel), UTF-8 BOM ile. Dosya tarayıcıda hazırlanır.
export function toCsv(head: string[], rows: (string | number | null | undefined)[][]): string {
  const esc = (v: string | number | null | undefined) => {
    const s = v == null ? "" : String(v);
    // formül enjeksiyonuna karşı: = + - @ ile başlayan metni tek tırnakla başlat (sayılar hariç)
    const safe = typeof v === "string" && /^[=+\-@]/.test(s) ? `'${s}` : s;
    return /[";\n\r]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
  };
  return "\uFEFF" + [head, ...rows].map((r) => r.map(esc).join(";")).join("\r\n");
}
export function downloadCsv(name: string, csv: string) {
  const url = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url; a.download = name; document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
}
