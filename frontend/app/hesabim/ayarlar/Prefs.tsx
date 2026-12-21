"use client";
import { useEffect, useState } from "react";

// Tercihler bu cihazın tarayıcısında saklanır (hesaba yazılmaz).
export default function Prefs() {
  const [sound, setSound] = useState(false);
  useEffect(() => {
    try { setSound(localStorage.getItem("ab.sound") === "1"); } catch { /* yok say */ }
  }, []);
  function set(on: boolean) {
    setSound(on);
    try { localStorage.setItem("ab.sound", on ? "1" : "0"); } catch { /* yok say */ }
  }
  return (
    <div className="stack">
      <h1>Uygulama ayarları</h1>
      <section className="card card-wide">
        <h2>Açık artırma</h2>
        <label className="chk">
          <input type="checkbox" checked={sound} onChange={(e) => set(e.target.checked)} />
          <span>Teklifim geçilince sesli uyarı ver.</span>
        </label>
        <p className="sub" style={{ marginTop: 0 }}>Bu tercih yalnızca bu cihazda ve bu tarayıcıda geçerlidir.</p>
      </section>
    </div>
  );
}
