"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { Empty, Loading, Modal, Msg } from "@/components/ui";

type Mgr = { city_id: number; city: string; staff_id: string; name: string; title: string | null; phone: string | null; contact_phone: string | null };
type Cand = { id: string; name: string; username: string; title: string | null; phone: string | null; recommended?: boolean };

// Şehir yöneticileri: vale ve bayiler panelinden kendi ilinin yöneticilerine yazar ve onların telefonunu görür.
// Bir ile birden çok yönetici atanabilir.
export default function CityManagersDialog({ cities, startCity, onClose }: { cities: { id: number; name: string }[]; startCity: string | null; onClose: () => void }) {
  const { sb, hasAct } = useAdmin();
  const canEdit = hasAct("expertise.city_manager.assign");
  const [list, setList] = useState<Mgr[] | null>(null);
  const [cands, setCands] = useState<Cand[]>([]);
  const [cityId, setCityId] = useState<number | "">(cities.find((c) => c.name === startCity)?.id ?? "");
  const [staff, setStaff] = useState(""); const [phone, setPhone] = useState("");
  const [err, setErr] = useState<string | null>(null); const [ok, setOk] = useState<string | null>(null); const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    const r = await rpc<Mgr[]>(sb, "admin_city_managers");
    if (r.error) return setErr(r.error);
    setList(r.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  // Adaylar seçili il için sıralanır: o ilde yetkili ve vale/bayi mesajı yazabilenler önde ("önerilen").
  useEffect(() => { if (canEdit && cityId !== "") void rpc<Cand[]>(sb, "admin_manager_candidates_for", { p_city: cityId }).then((r) => setCands(r.data ?? [])); }, [sb, canEdit, cityId]);

  async function set(city: number, st: string, on: boolean, ph?: string) {
    setBusy(true); setErr(null); setOk(null);
    const r = await rpc(sb, "admin_set_city_manager", { p_city: city, p_staff: st, p_phone: ph?.trim() || null, p_on: on });
    setBusy(false);
    if (r.error) return setErr(r.error);
    setOk(on ? "Yönetici atandı." : "Yönetici kaldırıldı."); setStaff(""); setPhone(""); await load();
  }
  const shown = (list ?? []).filter((m) => cityId === "" || m.city_id === cityId);
  const taken = new Set((list ?? []).filter((m) => m.city_id === cityId).map((m) => m.staff_id));

  return (
    <Modal title="Şehir yöneticileri" onClose={onClose} wide footer={<button type="button" className="btn btn-o" onClick={onClose}>Kapat</button>}>
      <p className="sub" style={{ marginTop: 0 }}>Seçtiğin ildeki vale ve bayiler, kendi panellerinde bu yöneticileri görür ve onlara yazar. Yönetici, kayıtlı personel arasından seçilir.</p>
      {err && <Msg kind="err">{err}</Msg>}{ok && <Msg kind="ok">{ok}</Msg>}
      <label className="fld"><span>İl</span>
        <select value={cityId} onChange={(e) => setCityId(e.target.value === "" ? "" : Number(e.target.value))}>
          <option value="">Tüm iller (yalnızca liste)</option>{cities.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
        </select></label>
      {!list ? <Loading /> : shown.length === 0 ? <Empty>{cityId === "" ? "Henüz şehir yöneticisi atanmamış." : "Bu ilde yönetici yok. Aşağıdan ekleyebilirsin."}</Empty> : (
        <div className="tcard"><table><thead><tr><th>İl</th><th>Yönetici</th><th>Telefon</th><th></th></tr></thead>
          <tbody>{shown.map((m) => (
            <tr key={m.city_id + m.staff_id}><td>{m.city}</td><td><b>{m.name}</b>{m.title && <><br /><small className="mute">{m.title}</small></>}</td><td>{m.phone ?? "-"}</td>
              <td>{canEdit && <button type="button" className="qb qb-r" disabled={busy} onClick={() => void set(m.city_id, m.staff_id, false)}>Kaldır</button>}</td></tr>
          ))}</tbody></table></div>)}
      {canEdit && cityId !== "" && (
        <div className="card" style={{ marginTop: 10 }}>
          <h3 style={{ margin: 0 }}>Yönetici ekle</h3>
          <label className="fld"><span>Personel</span>
            <select value={staff} onChange={(e) => setStaff(e.target.value)}><option value="">Seçiniz</option>
              {cands.filter((c) => !taken.has(c.id)).map((c) => <option key={c.id} value={c.id}>{c.recommended ? "★ " : ""}{c.name}{c.title ? ` · ${c.title}` : ""}</option>)}</select></label>
          <label className="fld"><span>İletişim telefonu (boşsa personelin kayıtlı telefonu gösterilir)</span>
            <input value={phone} onChange={(e) => setPhone(e.target.value)} inputMode="tel" placeholder="05XX XXX XX XX" /></label>
          <div><button type="button" className="btn btn-p" disabled={busy || !staff} onClick={() => void set(cityId, staff, true, phone)}>Yönetici olarak ata</button></div>
        </div>)}
    </Modal>
  );
}
