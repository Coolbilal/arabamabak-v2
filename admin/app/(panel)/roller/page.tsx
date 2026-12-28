"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useAdmin } from "@/components/AdminShell";
import { AREAS, LEVELS, rpc } from "@/lib/admin/api";
import { Msg, PageHead } from "@/components/ui";

type R = { id: string; name: string; description: string | null; is_super: boolean; staff_count: number; permissions: Record<string, string>; actions: string[] };
type Act = { key: string; area: string; group: string; label: string; min_level: string; city_aware: boolean };
type Edit = { id: string | null; name: string; description: string; perms: Record<string, string>; actions: string[] };

// Bu alanlarda yetki düğme düğme (kutucuk) verilir; diğer alanlarda eski seviye seçimi sürer.
const ACTION_AREAS = ["expertise", "dealer", "finance", "auction", "free_listing", "settings", "users", "ads", "general"];

// Hazır şablonlar: yalnızca kutucukları doldurur, kaydetmeden önce değiştirilebilir.
const PRESETS: { name: string; desc: string; perms: Record<string, string>; actions: string[] }[] = [
  { name: "Açık artırma onay sorumlusu", desc: "Açık artırma ilan başvurularını onaylar/reddeder, plakayı görür (kayda geçer). Slot ve ayar yapmaz.",
    perms: { auction: "view" }, actions: ["auction.listing.approve", "auction.listing.reject", "auction.listing.view_plate"] },
  { name: "Slot yöneticisi", desc: "Slot oluşturur, kapasiteyi değiştirir, slot kuralı yönetir, ilana slot atar, açık artırmanın slotunu değiştirir.",
    perms: { auction: "view" }, actions: ["auction.slot.create", "auction.slot.edit", "auction.slot.rule", "auction.slot.assign", "auction.slot.change"] },
  { name: "Açık artırma askı ve satış kararı", desc: "Askıdaki üyelerin bekleyen satışına karar verir, askıdaki satıcının açık artırmasını iptal eder. Süper yöneticiye yakın güven gerektirir.",
    perms: { auction: "view" }, actions: ["auction.sale.decide", "auction.live.cancel"] },
  { name: "Ücretsiz ilan moderatörü", desc: "Ücretsiz ilanı onaylar, reddeder, kaldırır; oy teklifini gönderir, hatırlatır, iptal eder; oy verenleri görür.",
    perms: { free_listing: "view" },
    actions: ["free_listing.listing.approve", "free_listing.listing.reject", "free_listing.listing.remove", "free_listing.vote.send_offer", "free_listing.vote.remind", "free_listing.vote.cancel", "free_listing.vote.voters"] },
  { name: "Katalog editörü", desc: "Marka, model, alt model, donanım ve donanım şablonlarını yönetir; CSV ile toplu yükler.",
    perms: { settings: "view" },
    actions: ["catalog.brand.save", "catalog.model.save", "catalog.sub_model.save", "catalog.sub_model.import", "catalog.feature.save", "catalog.template.save", "catalog.template.import"] },
  { name: "Katalog editörü (toplu yüklemesiz)", desc: "Katalogu tek tek düzenler; CSV ile toplu yükleme yapamaz.",
    perms: { settings: "view" },
    actions: ["catalog.brand.save", "catalog.model.save", "catalog.sub_model.save", "catalog.feature.save", "catalog.template.save"] },
  { name: "Görünüm sorumlusu", desc: "Renk, logo, favicon ve menü simgesini değiştirir. Başka ayara dokunmaz.",
    perms: { settings: "view" }, actions: ["settings.theme.edit"] },
  { name: "Ayar ve modül yöneticisi", desc: "Modül anahtarları, paketler, genel ayarlar, açık artırma ve ücretsiz ilan ayarları. Gizli anahtar (EİDS, sağlayıcı) girmez.",
    perms: { settings: "view", auction: "view", free_listing: "view" },
    actions: ["settings.module.set", "settings.package.save", "settings.general.edit", "auction.settings.edit", "auction.vehicle_type.flags", "free_listing.settings.edit"] },
  { name: "Gizli anahtar sorumlusu", desc: "EİDS ve e-posta/SMS sağlayıcı anahtarlarını girer/siler. Yüksek güven gerektirir.",
    perms: { settings: "view" }, actions: ["settings.eids.secret", "settings.eids.message", "settings.provider.secret"] },
  { name: "Ekspertiz il yöneticisi", desc: "Talepleri onaylar, vale/bayi atar, başvuruları onaylar, mesajlaşır. Ayar yapmaz.",
    perms: { expertise: "view", dealer: "view" },
    actions: ["expertise.request.approve", "expertise.request.assign_valet", "expertise.request.assign_dealer", "expertise.request.complete", "expertise.request.cancel",
      "expertise.request.complaint", "expertise.request.message", "expertise.partner_chat.write", "expertise.city_manager.assign",
      "expertise.valet.application", "expertise.valet.manage", "dealer.application", "dealer.manage"] },
  { name: "Ekspertiz ayar sorumlusu", desc: "Paket, içerik, fiyat yöntemi, mesafe ve il anahtarlarını yönetir. Talep işlemi yapmaz.",
    perms: { expertise: "view" },
    actions: ["expertise.settings.package", "expertise.settings.items", "expertise.settings.distance", "expertise.settings.general", "expertise.settings.city_service"] },
  { name: "Finans elemanı", desc: "Günlük gelir raporunu görür, güvence yatırıldı/iade gönderildi işaretler, dekont yükler, IBAN'ı görür (kayda geçer), finans denetim kaydını izler.",
    perms: { finance: "view" },
    actions: ["finance.report.view", "finance.report.export", "finance.guarantee.list", "finance.guarantee.received", "finance.guarantee.refund_done",
      "finance.guarantee.reveal_iban", "finance.receipt.upload", "finance.audit.view"] },
  { name: "Finans elemanı: üye para iadeleri", desc: "Üyelerin cüzdan iade taleplerini görür, IBAN'ı görür (kayda geçer), dekontla öder ya da gerekçeyle reddeder. Mevcut finans rolüne eklemek için kutucukları elle işaretle.",
    perms: { finance: "approve" },
    actions: ["finance.withdraw.list", "finance.withdraw.pay", "finance.withdraw.reject", "finance.withdraw.reveal_iban"] },
  { name: "Finans elemanı: cüzdan ve hareketler (salt okuma)", desc: "Üye cüzdan bakiyelerini, blokeleri ve defter hareketlerini görür; sistem hesaplarına bakar. Bakiye değiştiremez. Mevcut finans rolüne eklemek için kutucuğu elle işaretle.",
    perms: { finance: "view" },
    actions: ["finance.wallet.list"] },
  { name: "Finans: faturalar (görür)", desc: "Fatura kalemlerini ve durumlarını görür. Değiştiremez.",
    perms: { finance: "view" },
    actions: ["finance.invoice.list"] },
  { name: "Finans: fatura sorumlusu", desc: "Faturaları görür, hatalı kalemi yeniden gönderir, kesilmemiş kalemi iptal eder. Fatura ayarlarını (açma, KDV, entegratör) değiştirme YOKTUR; ayrı kutucuktur.",
    perms: { finance: "edit" },
    actions: ["finance.invoice.list", "finance.invoice.retry", "finance.invoice.cancel"] },
  { name: "Finans: kart itirazları (görür)", desc: "Kart itirazlarını (chargeback) ve durumlarını görür. İtiraz açamaz, sonuçlandıramaz.",
    perms: { finance: "view" },
    actions: ["finance.chargeback.list"] },
  { name: "Finans: itiraz sorumlusu", desc: "Kart itirazlarını görür, itiraz kaydı açar ve sonuçlandırır (karta iade, kaybedildi, kazanıldı). Karta iade etmek için ayrıca 'Üye para iadeleri' yetkisi gerekmez; sağlayıcı panelinden iadeyi yapan kişi bu rolde olmalı.",
    perms: { finance: "edit" },
    actions: ["finance.chargeback.list", "finance.chargeback.open", "finance.chargeback.decide"] },
  { name: "Finans: karta iade (üye bakiyesi)", desc: "Üyelerin cüzdan bakiyesi iade taleplerini görür, sağlayıcı panelinden karta iade edip 'Karta iade yapıldı' işaretler ya da gerekçeyle reddeder. Karta iade kapalı değilse IBAN göstermez.",
    perms: { finance: "edit" },
    actions: ["finance.withdraw.list", "finance.withdraw.pay", "finance.withdraw.reject"] },
  { name: "Finans: ödeme ayarları (görür)", desc: "Kartla yapılan ödemeleri, taksit ve komisyon kurallarını görür; sağlayıcı bildirimlerine bakar. Değiştiremez. Mevcut finans rolüne eklemek için kutucuğu elle işaretle.",
    perms: { finance: "view" },
    actions: ["finance.payment.list"] },
  { name: "Finans: ödeme yöneticisi", desc: "Ödemeleri görür, komisyon ve taksit kurallarını ve ödeme ayarlarını değiştirir, sorunlu sağlayıcı bildirimlerini inceler. Sağlayıcı anahtarı girme ve canlıya geçme YOKTUR; bunlar ayrı kutucuklardır.",
    perms: { finance: "approve" },
    actions: ["finance.payment.list", "finance.payment.settings", "finance.payment.review"] },
  { name: "Finans yöneticisi (cüzdan düzeltmeli)", desc: "Finans elemanının tüm yetkileri + üye cüzdanını elle düzeltme. Süper yöneticiye yakın güven gerektirir.",
    perms: { finance: "approve" },
    actions: ["finance.report.view", "finance.report.export", "finance.guarantee.list", "finance.guarantee.received", "finance.guarantee.refund_done",
      "finance.guarantee.reveal_iban", "finance.receipt.upload", "finance.audit.view", "finance.wallet.adjust"] },
  { name: "Ekspertiz CEO'su için finans görünümü", desc: "Kendi illerindeki ekspertiz ücret ve güvence raporunu görür, dekont ister ve indirir. Mevcut CEO rolüne eklemek için kutucukları elle işaretle.",
    perms: { expertise: "view" },
    actions: ["expertise.finance.view", "expertise.receipt.request", "expertise.receipt.download"] },
  { name: "Vale ve bayi mesaj desteği", desc: "Vale/bayi ve talep mesajlarını okur ve yazar. Başka işlem yapmaz.",
    perms: { expertise: "view", dealer: "view" },
    actions: ["expertise.request.message", "expertise.partner_chat.write"] },
  { name: "Üye askı sorumlusu", desc: "Üyeyi askıya alır, askıyı kaldırır, inceleme notu yazar. Kurumsal başvuruya ve belgelere dokunmaz. Yüksek güven gerektirir.",
    perms: { users: "view" }, actions: ["users.suspend", "users.release", "users.suspension.note"] },
  { name: "Kurumsal başvuru sorumlusu", desc: "Kurumsal başvuruyu onaylar/reddeder, belgeleri görür (kayda geçer). T.C. numarasını görmez, hesabı askıya almaz.",
    perms: { users: "view" }, actions: ["users.corporate.approve", "users.corporate.reject", "users.corporate.files"] },
  { name: "Kurumsal hesap yöneticisi", desc: "Kurumsal başvuru sorumlusunun tüm yetkileri + onaylı kurumsal hesabı askıya alma + yetkilinin T.C. numarasını görme (gerekçeli, kayda geçer). Yüksek güven gerektirir.",
    perms: { users: "view" },
    actions: ["users.corporate.approve", "users.corporate.reject", "users.corporate.files", "users.corporate.suspend", "users.corporate.reveal_tc"] },
  { name: "Şikayet ve hesap silme sorumlusu", desc: "İlan şikayetlerine karar verir (çözüldü / reddedildi, şikayetçiye bildirim gider) ve süresi dolmamış hesap silme isteğini gerekçeyle iptal eder.",
    perms: { users: "view" }, actions: ["users.report.decide", "users.deletion.cancel"] },
  { name: "Reklam sorumlusu", desc: "Reklam ekler, düzenler, görsel yükler, reklamı ve alanı açıp kapatır; reklam ayarını değiştirir.",
    perms: { ads: "view" }, actions: ["ads.ad.save", "ads.ad.toggle", "ads.slot.toggle"] },
  { name: "SEO ve çerez sorumlusu", desc: "SEO ayarlarını, paylaşım görselini, çerez şeridini ve çerez listesini yönetir; sosyal medya adreslerini değiştirir. Çerez onayını herkese yeniden sormaz.",
    perms: { general: "view" }, actions: ["general.seo.edit", "general.cookie.edit", "general.social.edit"] },
  { name: "Sözleşme ve bilgi sayfası editörü", desc: "Sözleşme ekler ve yeni sürüm yayınlar (üyeler yeniden onay verir), kısa metinleri düzenler, bilgi sayfalarını ve alt bilgi menüsünü yönetir.",
    perms: { general: "view" },
    actions: ["general.legal.document", "general.legal.publish", "general.legal.texts", "general.info.page", "general.info.section", "general.info.footer"] },
  { name: "Bilgi sayfası yazarı (yayın yetkisiz)", desc: "Bilgi sayfalarının içeriğini yazar. Sayfa eklemez/silmez, alt bilgi menüsüne ve sözleşmelere dokunmaz.",
    perms: { general: "view" }, actions: ["general.info.section"] },
  { name: "Bildirim kuyruğu sorumlusu", desc: "Kuyruktaki mesajı yeniden dener/iptal eder, deneme mesajı gönderir, kuyruk ayarlarını değiştirir. Sağlayıcı anahtarı girmez (ayrı kutucuk).",
    perms: { general: "view" }, actions: ["general.outbox.queue", "general.outbox.test", "general.outbox.settings"] },
  { name: "Genel ayar sorumlusu", desc: "Favori sınırı, bildirim süreleri, askı hatırlatma süresi, iletişim onayı zorunluluğu gibi genel ayarları değiştirir.",
    perms: { general: "view" }, actions: ["general.settings.edit"] },
];

export default function Roles() {
  const { sb, me } = useAdmin();
  const [rows, setRows] = useState<R[] | null>(null);
  const [cat, setCat] = useState<Act[]>([]);
  const [edit, setEdit] = useState<Edit | null>(null);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);
  const load = useCallback(async () => {
    const [r, c] = await Promise.all([rpc<R[]>(sb, "admin_list_roles"), rpc<Act[]>(sb, "admin_permission_catalog")]);
    if (r.error) setMsg({ kind: "err", text: r.error }); else setRows(r.data ?? []);
    setCat(c.data ?? []);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);
  const byArea = useMemo(() => {
    const m: Record<string, Record<string, Act[]>> = {};
    for (const a of cat) { ((m[a.area] ??= {})[a.group] ??= []).push(a); }
    return m;
  }, [cat]);
  const label = useMemo(() => Object.fromEntries(cat.map((a) => [a.key, a.label])), [cat]);
  if (!me.is_super) return <Msg kind="err">Bu sayfa yalnızca süper yönetici içindir.</Msg>;

  async function save() {
    if (!edit) return;
    const r = await rpc(sb, "admin_save_role_v2", { p_id: edit.id, p_name: edit.name, p_description: edit.description, p_perms: edit.perms, p_actions: edit.actions });
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "Rol kaydedildi." }); setEdit(null); await load();
  }
  async function del(r: R) {
    if (!window.confirm(`"${r.name}" rolü silinsin mi?`)) return;
    const x = await rpc(sb, "admin_delete_role", { p_id: r.id });
    if (x.error) return setMsg({ kind: "err", text: x.error });
    setMsg({ kind: "ok", text: "Rol silindi." }); await load();
  }
  const toggle = (key: string, on: boolean) => edit && setEdit({ ...edit, actions: on ? [...new Set([...edit.actions, key])] : edit.actions.filter((k) => k !== key) });
  const toggleGroup = (items: Act[], on: boolean) => {
    if (!edit) return;
    const keys = new Set(items.map((i) => i.key));
    setEdit({ ...edit, actions: on ? [...new Set([...edit.actions, ...keys])] : edit.actions.filter((k) => !keys.has(k)) });
  };
  const copy = (r: R) => setEdit({ id: null, name: `${r.name} (kopya)`, description: r.description ?? "", perms: { ...r.permissions }, actions: [...r.actions] });

  return (
    <>
      <PageHead title="Roller ve yetkiler" sub="Rol, kişinin NE yapabileceğini belirler. Hangi illerde yapabileceği Personel ekranından kişiye verilir. Süper yönetici her şeyi yapar ve değiştirilemez."
        right={<button type="button" className="btn btn-p" onClick={() => setEdit({ id: null, name: "", description: "", perms: {}, actions: [] })}>Yeni rol</button>} />
      {msg && <Msg kind={msg.kind}>{msg.text}</Msg>}
      {edit && (
        <section className="card">
          <h2>{edit.id ? "Rolü düzenle" : "Yeni rol"}</h2>
          {!edit.id && (
            <div className="row" style={{ flexWrap: "wrap", marginBottom: 8 }}>
              <span className="mute">Hazır şablon:</span>
              {PRESETS.map((p) => (
                <button key={p.name} type="button" className="btn btn-o" title={p.desc}
                  onClick={() => setEdit({ ...edit, name: edit.name || p.name, description: edit.description || p.desc, perms: { ...edit.perms, ...p.perms }, actions: [...p.actions] })}>{p.name}</button>
              ))}
            </div>)}
          <label className="fld"><span>Rol adı</span><input value={edit.name} maxLength={60} onChange={(e) => setEdit({ ...edit, name: e.target.value })} /></label>
          <label className="fld"><span>Açıklama</span><input value={edit.description} onChange={(e) => setEdit({ ...edit, description: e.target.value })} /></label>
          {AREAS.map((a) => {
            const groups = byArea[a.key];
            if (!ACTION_AREAS.includes(a.key) || !groups) {
              return (
                <div key={a.key} className="card" style={{ marginTop: 8 }}>
                  <div className="row" style={{ justifyContent: "space-between", alignItems: "flex-start" }}>
                    <div><b>{a.label}</b><br /><small className="mute">{a.desc}</small></div>
                    <select value={edit.perms[a.key] ?? "none"} onChange={(e) => setEdit({ ...edit, perms: { ...edit.perms, [a.key]: e.target.value } })}>
                      {LEVELS.map((l) => <option key={l.key} value={l.key}>{l.label}</option>)}
                    </select>
                  </div>
                </div>);
          }
            const sees = ["view", "edit", "approve"].includes(edit.perms[a.key] ?? "none") || Object.values(groups).flat().some((x) => edit.actions.includes(x.key));
            return (
              <div key={a.key} className="card" style={{ marginTop: 8 }}>
                <div className="row" style={{ justifyContent: "space-between", alignItems: "flex-start" }}>
                  <div><b>{a.label}</b><br /><small className="mute">{a.desc}</small></div>
                  <div style={{ textAlign: "right" }}><label className="row" style={{ gap: 6 }}>
                    <input type="checkbox" checked={sees} disabled={Object.values(groups).flat().some((x) => edit.actions.includes(x.key))}
                      onChange={(e) => setEdit({ ...edit, perms: { ...edit.perms, [a.key]: e.target.checked ? "view" : "none" } })} />
                    <span>Sayfaları görür</span></label>
                  {Object.values(groups).flat().some((x) => edit.actions.includes(x.key)) && <small className="mute" style={{ display: "block" }}>Bu alanda kutucuk seçildiği için sayfaları görme kendiliğinden işaretlenir.</small>}</div>
                </div>
                {Object.entries(groups).map(([g, items]) => {
                  const all = items.every((i) => edit.actions.includes(i.key));
                  return (
                    <fieldset key={g} style={{ border: "1px solid #DCE3F1", borderRadius: 8, margin: "8px 0", padding: "6px 10px" }}>
                      <legend style={{ padding: "0 6px" }}><b>{g}</b>{" "}
                        <button type="button" className="qb qb-o" onClick={() => toggleGroup(items, !all)}>{all ? "Hepsini kaldır" : "Hepsini seç"}</button></legend>
                      {items.map((i) => (
                        <label key={i.key} className="row" style={{ gap: 6, padding: "2px 0" }}>
                          <input type="checkbox" checked={edit.actions.includes(i.key)} onChange={(e) => toggle(i.key, e.target.checked)} />
                          <span>{i.label}{i.city_aware ? <small className="mute"> · ile göre sınırlanır</small> : ["expertise", "dealer", "finance"].includes(a.key) ? <small className="mute"> · tüm iller</small> : null}</span>
                        </label>))}
                    </fieldset>);
                })}
              </div>);
          })}
          <div className="row" style={{ marginTop: 8 }}><button type="button" className="btn btn-p" onClick={save}>Kaydet</button><button type="button" className="btn btn-o" onClick={() => setEdit(null)}>Vazgeç</button></div>
        </section>
      )}
      <div className="card"><table><thead><tr><th>Rol</th><th>Yetkiler</th><th>Personel</th><th /></tr></thead><tbody>
        {(rows ?? []).map((r) => {
          const others = AREAS.filter((a) => !ACTION_AREAS.includes(a.key) && r.permissions[a.key]).map((a) => `${a.label}: ${LEVELS.find((l) => l.key === r.permissions[a.key])?.label}`);
          return (
            <tr key={r.id}>
              <td><strong>{r.name}</strong>{r.is_super && <span className="tag on">süper</span>}<br /><small className="mute">{r.description}</small></td>
              <td>{r.is_super ? "Tüm alanlarda tam yetki" : (others.length === 0 && r.actions.length === 0 && !ACTION_AREAS.some((a) => r.permissions[a])) ? "Yetki yok" : (
                <>{others.join(" · ")}
                  {r.actions.length > 0 && <details><summary>Ekspertiz / bayi / finans: {r.actions.length} kutucuk</summary><ul style={{ margin: "4px 0 0 16px" }}>{r.actions.map((k) => <li key={k}>{label[k] ?? k}</li>)}</ul></details>}
                  {r.actions.length === 0 && ACTION_AREAS.some((a) => r.permissions[a]) && <span> · Kutucuklu alanlar: yalnızca görür</span>}</>)}</td>
              <td>{r.staff_count}</td>
              <td>{!r.is_super && <div className="row">
                <button type="button" className="btn btn-o" onClick={() => setEdit({ id: r.id, name: r.name, description: r.description ?? "", perms: r.permissions, actions: r.actions })}>Düzenle</button>
                <button type="button" className="btn btn-o" onClick={() => copy(r)}>Kopyala</button>
                <button type="button" className="btn btn-o" onClick={() => del(r)}>Sil</button></div>}</td>
            </tr>);
        })}
      </tbody></table></div>
    </>
  );
}
