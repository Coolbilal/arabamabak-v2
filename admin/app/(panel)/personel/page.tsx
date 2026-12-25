"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { generatePassword } from "@/lib/admin/password";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type St = { profile_id: string; username: string; title: string | null; full_name: string | null; role_id: string; role_name: string; is_super: boolean; status: "active" | "suspended"; must_change_password: boolean; last_login_at: string | null;
  city_scope: "all" | "selected"; view_all_cities: boolean; cities: { id: number; name: string }[] };
type Eff = { username: string; status: string; role_name: string; is_super: boolean; city_scope: string; view_all_cities: boolean; cities: string[];
  areas: Record<string, string>; actions: { key: string; group: string; label: string; city_aware: boolean }[] };
type Role = { id: string; name: string; is_super: boolean };

export default function Staff() {
  const { sb, me } = useAdmin();
  const [rows, setRows] = useState<St[] | null>(null);
  const [roles, setRoles] = useState<Role[]>([]);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [secret, setSecret] = useState<{ username: string; password: string } | null>(null);
  const [form, setForm] = useState({ username: "", full_name: "", title: "", role: "", password: generatePassword() });
  const [edit, setEdit] = useState<St | null>(null);
  const [cityList, setCityList] = useState<{ id: number; name: string }[]>([]);
  const [scope, setScope] = useState<{ st: St; mode: "all" | "selected"; ids: number[]; viewAll: boolean; q: string } | null>(null);
  const [eff, setEff] = useState<{ st: St; d: Eff } | null>(null);

  const load = useCallback(async () => {
    const [a, b] = await Promise.all([rpc<St[]>(sb, "admin_list_staff"), rpc<Role[]>(sb, "admin_list_roles")]);
    if (a.error) return setMsg({ kind: "err", text: a.error });
    setRows(a.data ?? []); setRoles(b.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); void rpc<{ id: number; name: string }[]>(sb, "list_cities").then((r) => setCityList(r.data ?? [])); }, [load, sb]);
  if (!me.is_super) return <Msg kind="err">Bu sayfa yalnızca süper yönetici içindir.</Msg>;

  async function create() {
    setMsg(null);
    const r = await rpc(sb, "admin_create_staff", { p_username: form.username, p_full_name: form.full_name, p_title: form.title, p_role: form.role, p_temp_password: form.password });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setSecret({ username: form.username.trim().toLowerCase(), password: form.password });
    setForm({ username: "", full_name: "", title: "", role: "", password: generatePassword() });
    await load();
    setMsg({ kind: "ok", text: "Personel açıldı. İl yetkisi şimdilik Tüm iller; sınırlamak için satırdaki 'İl yetkisi' düğmesini kullan." });
  }
  async function saveScope() {
    if (!scope) return;
    const r = await rpc(sb, "admin_set_staff_scope", { p_staff: scope.st.profile_id, p_scope: scope.mode, p_cities: scope.mode === "selected" ? scope.ids : [], p_view_all: scope.viewAll });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: `${scope.st.username}: il yetkisi kaydedildi.` }); setScope(null); await load();
  }
  async function showEff(st: St) {
    const r = await rpc<Eff>(sb, "admin_effective_permissions", { p_staff: st.profile_id });
    if (r.error || !r.data) return setMsg({ kind: "err", text: r.error ?? "Okunamadı" });
    setEff({ st, d: r.data });
  }
  async function update() {
    if (!edit) return;
    const r = await rpc(sb, "admin_update_staff", { p_profile: edit.profile_id, p_title: edit.title ?? "", p_role: edit.role_id, p_status: edit.status });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "Personel güncellendi." }); setEdit(null); await load();
  }
  async function resetPw(s: St) {
    if (!window.confirm(`${s.username} için yeni geçici şifre üretilsin mi? Açık oturumları kapanır.`)) return;
    const pw = generatePassword();
    const r = await rpc(sb, "admin_reset_staff_password", { p_profile: s.profile_id, p_temp_password: pw });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setSecret({ username: s.username, password: pw }); await load();
  }
  async function resetMfa(s: St) {
    if (!window.confirm(`${s.username} kişisinin 2 adımlı doğrulama cihazı sıfırlansın mı? Bir sonraki girişte yeniden kuracak.`)) return;
    const r = await rpc(sb, "admin_reset_staff_mfa", { p_profile: s.profile_id });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: `${s.username}: 2 adımlı doğrulama sıfırlandı.` });
  }

  return (
    <>
      <PageHead title="Personel" sub="Yönetim paneline girebilen kişiler. Hesap geçici şifreyle açılır; kişi ilk girişte kendi şifresini belirler ve 2 adımlı doğrulamayı kurar." />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {secret && (
        <section className="card secretbox" role="alert">
          <h2>Geçici şifre (yalnızca şimdi görünür)</h2>
          <p>Kullanıcı adı: <code>{secret.username}</code> · Geçici şifre: <code>{secret.password}</code></p>
          <p className="sub">Bunu kişiye güvenli bir yolla ilet. Bu ekran kapanınca tekrar görülemez; gerekirse şifre yeniden sıfırlanır.</p>
          <button type="button" className="btn btn-o" onClick={() => setSecret(null)}>Not aldım, kapat</button>
        </section>
      )}
      <section className="card">
        <h2>Yeni personel</h2>
        <div className="grid2">
          <label className="fld"><span>Kullanıcı adı (küçük harf, rakam, . _ -)</span><input value={form.username} autoCapitalize="none" onChange={(e) => setForm({ ...form, username: e.target.value })} /></label>
          <label className="fld"><span>Ad soyad</span><input value={form.full_name} onChange={(e) => setForm({ ...form, full_name: e.target.value })} /></label>
          <label className="fld"><span>Ünvan (isteğe bağlı)</span><input value={form.title} onChange={(e) => setForm({ ...form, title: e.target.value })} /></label>
          <label className="fld"><span>Rol</span><select value={form.role} onChange={(e) => setForm({ ...form, role: e.target.value })}>
            <option value="">Seç…</option>{roles.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select></label>
          <label className="fld"><span>Geçici şifre</span><div className="row"><input value={form.password} readOnly /><button type="button" className="btn btn-o" onClick={() => setForm({ ...form, password: generatePassword() })}>Yeniden üret</button></div></label>
        </div>
        <button type="button" className="btn btn-p" disabled={!form.username || !form.full_name || !form.role} onClick={create}>Personeli oluştur</button>
      </section>
      {scope && (
        <section className="card">
          <h2>{scope.st.username} · İl yetkisi</h2>
          <p className="sub" style={{ marginTop: 0 }}>Ekspertiz, vale ve bayi işlemlerinde kişinin hangi illerde işlem yapabileceği. Rolündeki kutucuklar işlemin ne olduğunu, bu ekran nerede olduğunu belirler.</p>
          <label className="row" style={{ gap: 6 }}><input type="radio" checked={scope.mode === "all"} onChange={() => setScope({ ...scope, mode: "all" })} /><span><b>Tüm iller</b></span></label>
          <label className="row" style={{ gap: 6 }}><input type="radio" checked={scope.mode === "selected"} onChange={() => setScope({ ...scope, mode: "selected" })} /><span><b>Yalnızca seçtiğim iller</b></span></label>
          {scope.mode === "selected" && (<>
            <div className="row" style={{ margin: "6px 0" }}>
              <input placeholder="İl ara…" value={scope.q} onChange={(e) => setScope({ ...scope, q: e.target.value })} />
              <button type="button" className="btn btn-o" onClick={() => setScope({ ...scope, ids: [] })}>Seçimi temizle</button>
              <span className="mute">{scope.ids.length} il seçili</span>
            </div>
            <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill,minmax(150px,1fr))", gap: 2, maxHeight: 260, overflow: "auto", border: "1px solid #DCE3F1", borderRadius: 8, padding: 8 }}>
              {cityList.filter((c) => c.name.toLocaleLowerCase("tr").includes(scope.q.toLocaleLowerCase("tr"))).map((c) => (
                <label key={c.id} className="row" style={{ gap: 6 }}>
                  <input type="checkbox" checked={scope.ids.includes(c.id)} onChange={(e) => setScope({ ...scope, ids: e.target.checked ? [...scope.ids, c.id] : scope.ids.filter((x) => x !== c.id) })} />
                  <span>{c.name}</span></label>))}
            </div>
            <label className="row" style={{ gap: 6, marginTop: 8 }}>
              <input type="checkbox" checked={scope.viewAll} onChange={(e) => setScope({ ...scope, viewAll: e.target.checked })} />
              <span>Diğer illerin kayıtlarını <b>görebilsin</b> (işlem yapamaz). Kapalıysa yalnızca seçili illerin kayıtlarını görür.</span></label>
          </>)}
          <div className="row" style={{ marginTop: 8 }}><button type="button" className="btn btn-p" disabled={scope.mode === "selected" && scope.ids.length === 0} onClick={saveScope}>Kaydet</button><button type="button" className="btn btn-o" onClick={() => setScope(null)}>Vazgeç</button></div>
        </section>
      )}
      {eff && (
        <section className="card">
          <h2>{eff.st.username} · Yetki kontrolü</h2>
          <p><b>Rol:</b> {eff.d.role_name}{eff.d.is_super && " (süper yönetici: her şeyi yapar)"} · <b>Durum:</b> {eff.d.status === "active" ? "Aktif" : "Pasif"}</p>
          <p><b>İller:</b> {eff.d.city_scope === "all" ? "Tüm illerde işlem yapar" : `Yalnızca ${eff.d.cities.join(", ")} illerinde işlem yapar`}
            {eff.d.city_scope === "selected" && (eff.d.view_all_cities ? " · diğer illeri görebilir" : " · diğer illeri GÖREMEZ")}</p>
          {eff.d.actions.length === 0 ? <p className="mute">Ekspertiz/bayi işlem kutucuğu yok.</p> : (
            <ul style={{ margin: "0 0 8px 16px" }}>{eff.d.actions.map((a) => <li key={a.key}><small className="mute">{a.group} · </small>{a.label}{!a.city_aware && <small className="mute"> (tüm iller)</small>}</li>)}</ul>)}
          <button type="button" className="btn btn-o" onClick={() => setEff(null)}>Kapat</button>
        </section>
      )}
      {edit && (
        <section className="card">
          <h2>{edit.username} düzenle</h2>
          <div className="grid2">
            <label className="fld"><span>Ünvan</span><input value={edit.title ?? ""} onChange={(e) => setEdit({ ...edit, title: e.target.value })} /></label>
            <label className="fld"><span>Rol</span><select value={edit.role_id} onChange={(e) => setEdit({ ...edit, role_id: e.target.value })}>{roles.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select></label>
            <label className="fld"><span>Durum</span><select value={edit.status} onChange={(e) => setEdit({ ...edit, status: e.target.value as St["status"] })}><option value="active">Aktif</option><option value="suspended">Pasif (giremez)</option></select></label>
          </div>
          <div className="row"><button type="button" className="btn btn-p" onClick={update}>Kaydet</button><button type="button" className="btn btn-o" onClick={() => setEdit(null)}>Vazgeç</button></div>
        </section>
      )}
      <div className="card"><table><thead><tr><th>Kullanıcı</th><th>Rol</th><th>İller</th><th>Durum</th><th>Son giriş</th><th /></tr></thead><tbody>
        {(rows ?? []).map((s) => (
          <tr key={s.profile_id}>
            <td><strong>{s.full_name}</strong><br /><small className="mute">{s.username}{s.title ? ` · ${s.title}` : ""}</small></td>
            <td>{s.role_name}{s.is_super && <span className="tag on">süper</span>}</td>
            <td>{s.is_super ? "Tüm iller" : s.city_scope === "all" ? "Tüm iller" : s.cities.map((c) => c.name).join(", ") + (s.view_all_cities ? "" : " (yalnız bunları görür)")}</td>
            <td><span className={"tag " + (s.status === "active" ? "on" : "off")}>{s.status === "active" ? "Aktif" : "Pasif"}</span>{s.must_change_password && <span className="tag">şifre bekliyor</span>}</td>
            <td>{fmtDate(s.last_login_at)}</td>
            <td>{s.username !== me.username && (
              <div className="row">
                <button type="button" className="btn btn-o" onClick={() => setEdit(s)}>Düzenle</button>
                {!s.is_super && <button type="button" className="btn btn-o" onClick={() => setScope({ st: s, mode: s.city_scope, ids: s.cities.map((c) => c.id), viewAll: s.view_all_cities, q: "" })}>İl yetkisi</button>}
                <button type="button" className="btn btn-o" onClick={() => void showEff(s)}>Yetki kontrolü</button>
                <button type="button" className="btn btn-o" onClick={() => resetPw(s)}>Şifre sıfırla</button>
                <button type="button" className="btn btn-o" onClick={() => resetMfa(s)}>2FA sıfırla</button>
              </div>)}</td>
          </tr>
        ))}
      </tbody></table></div>
    </>
  );
}
