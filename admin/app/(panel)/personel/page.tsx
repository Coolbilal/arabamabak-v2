"use client";
import { useCallback, useEffect, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { rpc } from "@/lib/admin/api";
import { generatePassword } from "@/lib/admin/password";
import { Msg, PageHead, fmtDate } from "@/components/ui";

type St = { profile_id: string; username: string; title: string | null; full_name: string | null; role_id: string; role_name: string; is_super: boolean; status: "active" | "suspended"; must_change_password: boolean; last_login_at: string | null };
type Role = { id: string; name: string; is_super: boolean };

export default function Staff() {
  const { sb, me } = useAdmin();
  const [rows, setRows] = useState<St[] | null>(null);
  const [roles, setRoles] = useState<Role[]>([]);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const [secret, setSecret] = useState<{ username: string; password: string } | null>(null);
  const [form, setForm] = useState({ username: "", full_name: "", title: "", role: "", password: generatePassword() });
  const [edit, setEdit] = useState<St | null>(null);

  const load = useCallback(async () => {
    const [a, b] = await Promise.all([rpc<St[]>(sb, "admin_list_staff"), rpc<Role[]>(sb, "admin_list_roles")]);
    if (a.error) return setMsg({ kind: "err", text: a.error });
    setRows(a.data ?? []); setRoles(b.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  if (!me.is_super) return <Msg kind="err">Bu sayfa yalnızca süper yönetici içindir.</Msg>;

  async function create() {
    setMsg(null);
    const r = await rpc(sb, "admin_create_staff", { p_username: form.username, p_full_name: form.full_name, p_title: form.title, p_role: form.role, p_temp_password: form.password });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setSecret({ username: form.username.trim().toLowerCase(), password: form.password });
    setForm({ username: "", full_name: "", title: "", role: "", password: generatePassword() });
    await load();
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
      <div className="card"><table><thead><tr><th>Kullanıcı</th><th>Rol</th><th>Durum</th><th>Son giriş</th><th /></tr></thead><tbody>
        {(rows ?? []).map((s) => (
          <tr key={s.profile_id}>
            <td><strong>{s.full_name}</strong><br /><small className="mute">{s.username}{s.title ? ` · ${s.title}` : ""}</small></td>
            <td>{s.role_name}{s.is_super && <span className="tag on">süper</span>}</td>
            <td><span className={"tag " + (s.status === "active" ? "on" : "off")}>{s.status === "active" ? "Aktif" : "Pasif"}</span>{s.must_change_password && <span className="tag">şifre bekliyor</span>}</td>
            <td>{fmtDate(s.last_login_at)}</td>
            <td>{s.username !== me.username && (
              <div className="row">
                <button type="button" className="btn btn-o" onClick={() => setEdit(s)}>Düzenle</button>
                <button type="button" className="btn btn-o" onClick={() => resetPw(s)}>Şifre sıfırla</button>
                <button type="button" className="btn btn-o" onClick={() => resetMfa(s)}>2FA sıfırla</button>
              </div>)}</td>
          </tr>
        ))}
      </tbody></table></div>
    </>
  );
}
