"use client";
import { useState, type ReactNode } from "react";

// Satır / Tablo görünümü seçilebilen bölüm. Telefonda yalnızca satır görünümü gösterilir (CSS).
export default function ViewSection({
  title, dot, table, list, empty,
}: { title: string; dot?: boolean; table: ReactNode; list: ReactNode; empty?: boolean }) {
  const [view, setView] = useState<"table" | "list">("table");
  return (
    <section className={view === "table" ? "v-table" : "v-list"}>
      <div className="sh">
        <h2>{dot && <span className="dot" aria-hidden="true" />}{title}</h2>
        {!empty && (
          <div className="seg" role="group" aria-label="Görünüm seç">
            <button type="button" className="sg" aria-pressed={view === "list"} onClick={() => setView("list")}>Satır</button>
            <button type="button" className="sg" aria-pressed={view === "table"} onClick={() => setView("table")}>Tablo</button>
          </div>
        )}
      </div>
      {empty ? <p className="muted">Şu an listelenecek ilan yok.</p> : (
        <>
          <div className="tv tw">{table}</div>
          <div className="lv rows">{list}</div>
        </>
      )}
    </section>
  );
}
