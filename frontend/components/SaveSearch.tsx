"use client";
import { useState } from "react";
import { usePathname, useSearchParams } from "next/navigation";
import { createBrowserSupabase } from "@/lib/supabase/client";

const KEYS = ["tur", "sinif", "il", "marka", "model", "yil_min", "yil_max", "km_max", "fiyat_min", "fiyat_max", "sirala"];

// Geçerli süzgeçleri favori arama olarak kaydeder
export default function SaveSearch() {
  const sp = useSearchParams();
  const path = usePathname() ?? "/ilanlar";
  const [open, setOpen] = useState(false);
  const [name, setName] = useState("");
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [busy, setBusy] = useState(false);

  const filters: Record<string, string> = {};
  for (const k of KEYS) { const v = sp?.get(k); if (v && !(k === "sirala" && v === "yeni")) filters[k] = v; }
  if (Object.keys(filters).length === 0) return null;

  async function save() {
    setBusy(true); setMsg(null);
    const sb = createBrowserSupabase();
    const { data: sess } = await sb.auth.getSession();
    if (!sess.session) { window.location.assign(`/giris?next=${encodeURIComponent(path + (sp?.toString() ? `?${sp}` : ""))}`); return; }
    const r = await sb.rpc("save_search", { p_name: name.trim(), p_filters: filters });
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error.message });
    setMsg({ kind: "ok", text: "Arama kaydedildi. Hesabım > Favori aramalarım." });
    setOpen(false); setName("");
  }

  return (
    <div className="sv">
      {!open ? <button type="button" className="btn btn-o" onClick={() => { setOpen(true); setMsg(null); }}>☆ Bu aramayı kaydet</button> : (
        <span className="sv-f">
          <input value={name} onChange={(e) => setName(e.target.value)} maxLength={60} placeholder="Arama adı (örn. Ankara Corolla)" aria-label="Arama adı" />
          <button type="button" className="btn btn-p" disabled={busy || !name.trim()} onClick={save}>Kaydet</button>
          <button type="button" className="btn btn-o" onClick={() => setOpen(false)}>Vazgeç</button>
        </span>
      )}
      {msg && <small className={msg.kind === "ok" ? "sv-ok" : "fav-err"} role="status">{msg.text}</small>}
    </div>
  );
}
