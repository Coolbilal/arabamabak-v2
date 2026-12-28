// Denetim kaydı ve zamanlanmış iş kayıtlarını insan diline çevirir.
// Kod adları (setting.update, lifecycle ...) tabloda görünmez; Türkçe ad görünür, kod ayrıntıda durur.
import type { Tone } from "./format";

export type ActionGroup = { key: string; label: string; tone: Tone };
const G = {
  security: { key: "security", label: "Giriş ve güvenlik", tone: "navy" },
  staff: { key: "staff", label: "Personel ve roller", tone: "navy" },
  setting: { key: "setting", label: "Ayarlar", tone: "blue" },
  listing: { key: "listing", label: "İlan ve açık artırma", tone: "green" },
  expertise: { key: "expertise", label: "Ekspertiz", tone: "yellow" },
  finance: { key: "finance", label: "Finans", tone: "orange" },
  catalog: { key: "catalog", label: "Katalog", tone: "gray" },
  content: { key: "content", label: "İçerik ve sözleşme", tone: "gray" },
  member: { key: "member", label: "Üye ve kurumsal", tone: "blue" },
} satisfies Record<string, ActionGroup>;

// [Türkçe ad, grup]
const A: Record<string, [string, ActionGroup]> = {
  "admin.login": ["Yönetici girişi", G.security],
  "admin.password_changed": ["Yönetici şifresini değiştirdi", G.security],
  "staff.create": ["Personel hesabı açıldı", G.staff],
  "staff.update": ["Personel bilgisi/rolü değişti", G.staff],
  "staff.reset_password": ["Personel şifresi sıfırlandı", G.staff],
  "staff.reset_mfa": ["Personel 2FA sıfırlandı", G.staff],
  "staff.scope": ["Personel il yetkisi değişti", G.staff],
  "role.save": ["Rol kaydedildi", G.staff],
  "role.actions": ["Rol düğme yetkileri değişti", G.staff],
  "role.delete": ["Rol silindi", G.staff],
  "setting.update": ["Ayar değişti", G.setting],
  "module.toggle": ["Modül açıldı/kapatıldı", G.setting],
  "city_service.toggle": ["Ekspertiz il anahtarı değişti", G.setting],
  "vehicle_type.flags": ["Araç sınıfı izni değişti", G.setting],
  "package.save": ["Kurumsal paket kaydedildi", G.setting],
  "slot.create": ["Slot eklendi", G.listing],
  "slot.update": ["Slot değişti", G.listing],
  "slot_rule.save": ["Slot kuralı kaydedildi", G.listing],
  "slot_rule.delete": ["Slot kuralı silindi", G.listing],
  "auction.assign_slot": ["Slot atandı", G.listing],
  "auction.change_slot": ["Slot değiştirildi", G.listing],
  "listing.approve": ["İlan onaylandı", G.listing],
  "listing.reject": ["İlan reddedildi", G.listing],
  "listing.remove": ["İlan kaldırıldı", G.listing],
  "listing.view_plate": ["İlan plakası görüntülendi", G.listing],
  "listing.convert_to_auction": ["İlan açık artırmaya dönüştü", G.listing],
  "vote.cancel": ["Oy teklifi iptal edildi", G.listing],
  "vote.remind": ["Oy teklifi hatırlatıldı", G.listing],
  "vote.send_offer": ["Açık artırma teklifi gönderildi", G.listing],
  "vote.view_voters": ["Oy verenler görüntülendi", G.listing],
  "seller_contact.view": ["Satıcı iletişimi görüntülendi", G.listing],
  "corporate.decide": ["Kurumsal başvuru karara bağlandı", G.member],
  "corporate.suspend": ["Kurumsal hesap askıya alındı", G.member],
  "corporate.files_view": ["Kurumsal başvuru belgeleri açıldı", G.member],
  "member.suspend": ["Üye hesabı askıya alındı", G.member],
  "member.release": ["Üye hesabının askısı kaldırıldı", G.member],
  "member.suspension_note": ["Askı inceleme notu güncellendi", G.member],
  "member.account_deleted": ["Üye hesabı silindi (kişisel bilgiler temizlendi)", G.member],
  "member.deletion_requested": ["Üye hesap silme isteği açtı", G.member],
  "member.deletion_cancelled": ["Hesap silme isteği iptal edildi", G.member],
  "listing_report.decide": ["İlan şikayetine karar verildi", G.listing],
  "auction.held_sale_decide": ["Bekleyen satışa karar verildi", G.member],
  "auction.suspension_cancel": ["Askıdaki satıcının açık artırması iptal edildi", G.member],
  "eids.secret_set": ["EİDS gizli anahtarı girildi", G.security],
  "eids.secret_clear": ["EİDS gizli anahtarı silindi", G.security],
  "expertise.approve": ["Ekspertiz talebi onaylandı", G.expertise],
  "expertise.assign_valet": ["Vale atandı", G.expertise],
  "expertise.assign_dealer": ["Bayi atandı/değişti", G.expertise],
  "expertise.complete": ["Ekspertiz talebi tamamlandı", G.expertise],
  "expertise.admin_cancel": ["Ekspertiz talebi iptal edildi", G.expertise],
  "expertise.admin_settle": ["Ekspertiz anlaşmazlığına karar verildi", G.expertise],
  "expertise.requester_decision": ["Talep eden sonucu işaretledi", G.expertise],
  "expertise.complaint_close": ["Şikayet kapatıldı", G.expertise],
  "expertise.guarantee_received": ["Güvence yatırıldı işareti", G.finance],
  "expertise.guarantee_refunded": ["Güvence iadesi işaretlendi", G.finance],
  "expertise.iban_set": ["Güvence IBAN'ı girildi", G.finance],
  "expertise.valet_application": ["Vale başvurusu karara bağlandı", G.expertise],
  "expertise.dealer_application": ["Bayi başvurusu karara bağlandı", G.expertise],
  "expertise.valet_activate": ["Vale hesabı açıldı", G.expertise],
  "expertise.dealer_activate": ["Bayi hesabı açıldı", G.expertise],
  "expertise.valet_status": ["Vale durumu değişti", G.expertise],
  "expertise.dealer_active": ["Bayi aktif/pasif yapıldı", G.expertise],
  "expertise.dealer_save": ["Anlaşmalı firma kaydedildi", G.expertise],
  "expertise.dealer_schedule": ["Bayi randevu saatleri değişti", G.expertise],
  "expertise.partner_reset_password": ["Vale/bayi şifresi sıfırlandı", G.expertise],
  "expertise.city_manager": ["Şehir yöneticisi değişti", G.expertise],
  "expertise.package_save": ["Ekspertiz paketi kaydedildi", G.expertise],
  "expertise.package_items": ["Paket içeriği değişti", G.expertise],
  "expertise.item_group_save": ["Paket içerik grubu kaydedildi", G.expertise],
  "expertise.item_save": ["Paket içerik maddesi kaydedildi", G.expertise],
  "expertise.form_group_save": ["Araç durum formu grubu kaydedildi", G.expertise],
  "expertise.form_item_save": ["Araç durum formu maddesi kaydedildi", G.expertise],
  "expertise.distance_set": ["Mesafe değişti", G.expertise],
  "expertise.distance_import": ["Mesafe tablosu yüklendi", G.expertise],
  "expertise.application_files_view": ["Başvuru belgeleri görüntülendi", G.expertise],
  "partner.profile_update": ["Vale/bayi profili güncellendi", G.expertise],
  "finance.report.view": ["Finans raporu görüntülendi", G.finance],
  "finance.report.exported": ["Finans raporu CSV indirildi", G.finance],
  "finance.expertise_report.view": ["Ekspertiz ücret raporu görüntülendi", G.finance],
  "finance.guarantee.iban_viewed": ["Güvence IBAN'ı görüntülendi", G.finance],
  "finance.receipt.requested": ["Dekont istendi", G.finance],
  "finance.receipt.uploaded": ["Dekont yüklendi", G.finance],
  "finance.receipt.declined": ["Dekont isteği reddedildi", G.finance],
  "finance.receipt.downloaded": ["Dekont indirildi", G.finance],
  "wallet.adjust": ["Cüzdan düzeltmesi", G.finance],
  "finance.wallet.viewed": ["Üye cüzdanı görüntülendi", G.finance],
  "finance.system_account.viewed": ["Sistem hesabı hareketleri görüntülendi", G.finance],
  "finance.wallet.exported": ["Cüzdan verisi CSV indirildi", G.finance],
  "outbox.retry": ["Bildirim mesajı yeniden denendi", G.setting],
  "outbox.cancel": ["Bildirim mesajı iptal edildi", G.setting],
  "staff.notify_set": ["Personel bildirim adresi değişti", G.setting],
  "payment.fee_rule": ["Ödeme komisyon kuralı değişti", G.finance],
  "payment.installment_add": ["Taksit kuralı eklendi", G.finance],
  "payment.installment_edit": ["Taksit kuralı değişti", G.finance],
  "payment.installment_delete": ["Taksit kuralı silindi", G.finance],
  "payment.secret_set": ["Ödeme sağlayıcı anahtarı girildi", G.finance],
  "payment.secret_clear": ["Ödeme sağlayıcı anahtarı silindi", G.finance],
  "payment.event_reviewed": ["Ödeme bildirimi incelendi", G.finance],
  "finance.withdraw.requested": ["Para iadesi talebi açıldı", G.finance],
  "finance.invoice.retry": ["Fatura yeniden gönderime alındı", G.finance],
  "finance.invoice.cancel": ["Fatura kalemi iptal edildi", G.finance],
  "finance.invoice.setting": ["Fatura ayarı değişti", G.finance],
  "finance.withdraw.cancelled": ["Para iadesi talebinden vazgeçildi", G.finance],
  "finance.withdraw.paid": ["Para iadesi ödendi", G.finance],
  "finance.withdraw.card_refunded": ["Para iadesi karta yapıldı", G.finance],
  "finance.chargeback.opened": ["Kart itirazı kaydı açıldı", G.finance],
  "finance.chargeback.decided": ["Kart itirazı sonuçlandı", G.finance],
  "finance.withdraw.rejected": ["Para iadesi reddedildi", G.finance],
  "finance.withdraw.iban_viewed": ["İade IBAN'ı görüntülendi", G.finance],
  "finance.withdraw.receipt_viewed": ["İade dekontu açıldı", G.finance],
  "catalog.brand.save": ["Marka kaydedildi", G.catalog],
  "catalog.model.save": ["Model kaydedildi", G.catalog],
  "catalog.sub_model.save": ["Alt model kaydedildi", G.catalog],
  "catalog.sub_model.delete": ["Alt model silindi", G.catalog],
  "catalog.sub_model.import": ["Alt modeller toplu yüklendi", G.catalog],
  "catalog.feature_group.save": ["Donanım grubu kaydedildi", G.catalog],
  "catalog.feature.save": ["Donanım maddesi kaydedildi", G.catalog],
  "catalog.feature_template.save": ["Donanım şablonu kaydedildi", G.catalog],
  "catalog.feature_template.delete": ["Donanım şablonu silindi", G.catalog],
  "catalog.feature_template.import": ["Donanım şablonları toplu yüklendi", G.catalog],
  "legal.document_create": ["Sözleşme eklendi", G.content],
  "legal.document_update": ["Sözleşme ayarı değişti", G.content],
  "legal.version_publish": ["Sözleşme sürümü yayınlandı", G.content],
  "info.page_create": ["Bilgi sayfası eklendi", G.content],
  "info.page_update": ["Bilgi sayfası değişti", G.content],
  "info.page_delete": ["Bilgi sayfası silindi", G.content],
  "info.section_create": ["Alt başlık eklendi", G.content],
  "info.section_update": ["Alt başlık değişti", G.content],
  "info.section_delete": ["Alt başlık silindi", G.content],
  "info.footer_group_save": ["Alt bilgi grubu kaydedildi", G.content],
  "info.footer_link_save": ["Alt bilgi bağlantısı kaydedildi", G.content],
  "info.footer_link_delete": ["Alt bilgi bağlantısı silindi", G.content],
};

const FALLBACK: Record<string, ActionGroup> = {
  finance: G.finance, wallet: G.finance, expertise: G.expertise, listing: G.listing, auction: G.listing, slot: G.listing,
  vote: G.listing, setting: G.setting, staff: G.staff, role: G.staff, catalog: G.catalog, legal: G.content, info: G.content,
};

export function actionInfo(code: string): { label: string; group: ActionGroup } {
  const hit = A[code];
  if (hit) return { label: hit[0], group: hit[1] };
  // Bilinmeyen yeni işlem: kodu olduğu gibi göster, grubu ilk parçadan tahmin et
  const g = FALLBACK[code.split(".")[0]] ?? { key: "other", label: "Diğer", tone: "gray" as Tone };
  return { label: code, group: g };
}

// Sunucu süzgeci işlem adının başına bakar (prefix). Gruplar bu önek listesidir.
export const ACTION_FILTERS: { prefix: string; label: string; finance: boolean }[] = [
  { prefix: "", label: "Tüm işlemler", finance: true },
  { prefix: "finance.receipt", label: "Dekont (istek, yükleme, indirme, ret)", finance: true },
  { prefix: "finance.report", label: "Finans raporu (görme, CSV indirme)", finance: true },
  { prefix: "finance.expertise_report", label: "CEO ekspertiz ücret raporu", finance: true },
  { prefix: "expertise.guarantee", label: "Güvence bedeli (yatırıldı, iade)", finance: true },
  { prefix: "finance.guarantee", label: "IBAN görüntüleme", finance: true },
  { prefix: "wallet.", label: "Cüzdan düzeltmeleri", finance: true },
  { prefix: "admin.", label: "Yönetici girişi ve şifre", finance: false },
  { prefix: "setting", label: "Ayar değişiklikleri", finance: false },
  { prefix: "module.", label: "Modül aç/kapat", finance: false },
  { prefix: "staff", label: "Personel", finance: false },
  { prefix: "role", label: "Roller", finance: false },
  { prefix: "listing", label: "İlanlar", finance: false },
  { prefix: "vote", label: "Açık artırmaya çıkar oyları", finance: false },
  { prefix: "expertise.", label: "Ekspertiz (talep, vale, bayi, ayar)", finance: false },
  { prefix: "catalog", label: "Marka, model, donanım", finance: false },
  { prefix: "legal", label: "Sözleşmeler", finance: false },
  { prefix: "info", label: "Bilgi sayfaları ve alt bilgi", finance: false },
];

// ---------- Değer biçimleme ----------
const KEY_TR: Record<string, string> = {
  value: "Değer", enabled: "Açık", is_active: "Aktif", name: "Ad", title: "Başlık", status: "Durum", reason: "Gerekçe", note: "Not",
  city: "İl", price: "Fiyat", amount: "Tutar", username: "Kullanıcı adı", role: "Rol", level: "Seviye", code: "Kod",
  error: "Hata", state: "Hata kodu", problems: "Sorunlar", problem: "Sorun", detail: "Ayrıntı", started: "Başlayan",
  ended_with_bids: "Tekliflerle biten", ended_no_bids: "Teklifsiz biten", auto_confirmed: "Kendiliğinden onaylanan",
  passivated: "Pasife alınan", slug: "Adres", sort: "Sıra", sort_order: "Sıra", kind: "Tür", count: "Adet", rows: "Satır",
  inserted: "Eklenen", updated: "Güncellenen", skipped: "Atlanan", failed: "Hata alan",
};
const keyLabel = (k: string) => KEY_TR[k] ?? k.replace(/_/g, " ");

export function fmtVal(v: unknown): string {
  if (v === null || v === undefined || v === "") return "-";
  if (typeof v === "boolean") return v ? "Evet" : "Hayır";
  if (typeof v === "number") return new Intl.NumberFormat("tr-TR").format(v);
  if (typeof v === "string") return v;
  try { return JSON.stringify(v); } catch { return String(v); }
}
const short = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1) + "…" : s);
const isObj = (v: unknown): v is Record<string, unknown> => !!v && typeof v === "object" && !Array.isArray(v);

// Tek satırlık özet: değişen alanlar "alan: önce → sonra", yoksa "alan: değer"
export function summarize(entityId: string | null, oldV: unknown, newV: unknown, max = 110): string {
  const parts: string[] = [];
  if (isObj(newV) || isObj(oldV)) {
    const o = isObj(oldV) ? oldV : {}; const n = isObj(newV) ? newV : {};
    const keys = Array.from(new Set([...Object.keys(o), ...Object.keys(n)]));
    for (const k of keys) {
      const a = o[k]; const b = n[k];
      if (JSON.stringify(a) === JSON.stringify(b) && Object.keys(o).length > 0) continue;
      parts.push(a !== undefined && Object.keys(o).length > 0 ? `${keyLabel(k)}: ${fmtVal(a)} → ${fmtVal(b)}` : `${keyLabel(k)}: ${fmtVal(b)}`);
      if (parts.join(", ").length > max) break;
    }
  } else if (oldV !== null && oldV !== undefined || newV !== null && newV !== undefined) {
    const lead = entityId ? `${entityId}: ` : "";
    parts.push(`${lead}${oldV !== null && oldV !== undefined ? fmtVal(oldV) + " → " : ""}${fmtVal(newV)}`);
  }
  return short(parts.join(", "), max);
}

// Ayrıntı tablosu satırları: [alan, önce, sonra]
export function detailRows(oldV: unknown, newV: unknown): [string, string, string][] {
  const out: [string, string, string][] = [];
  if (isObj(newV) || isObj(oldV)) {
    const o = isObj(oldV) ? oldV : {}; const n = isObj(newV) ? newV : {};
    for (const k of Array.from(new Set([...Object.keys(o), ...Object.keys(n)]))) out.push([keyLabel(k), k in o ? fmtVal(o[k]) : "", k in n ? fmtVal(n[k]) : ""]);
  } else if ((oldV ?? null) !== null || (newV ?? null) !== null) {
    out.push(["Değer", (oldV ?? null) === null ? "" : fmtVal(oldV), (newV ?? null) === null ? "" : fmtVal(newV)]);
  }
  return out;
}

// ---------- Zamanlanmış işler ----------
export const JOBS: Record<string, { label: string; when: string; what: string }> = {
  lifecycle: { label: "Açık artırma yaşam döngüsü", when: "Her dakika", what: "Açık artırmaları başlatır, süresi dolanları bitirir, satıcı onay süresi dolanları onaylar. Yalnızca iş olduğunda ya da hata verdiğinde kayıt yazar." },
  expire_listings: { label: "İlan süresi kontrolü", when: "5 dakikada bir", what: "Yayın süresi dolan ilanları pasife alır. Yalnızca iş olduğunda ya da hata verdiğinde kayıt yazar." },
  reconcile: { label: "Para tutarlılık kontrolü", when: "Her gün 03:00", what: "Cüzdan, defter ve bloke kayıtlarının birbirini tutup tutmadığını denetler. Her gün bir kayıt yazar; sorun varsa hata görünür." },
  notify_soon: { label: "Açık artırma yaklaşıyor bildirimi", when: "Her dakika", what: "Favori ilanın açık artırması başlamadan önce bildirim gönderir. Yalnızca hata olursa kayıt yazar." },
  alert_scan: { label: "Yönetici uyarı taraması", when: "5 dakikada bir", what: "Hatalı işleri ve yeni iade taleplerini yöneticilere bildirim kuyruğuna yazar. Yalnızca hata olursa kayıt yazar." },
  outbox_send: { label: "E-posta ve SMS gönderimi", when: "Her dakika (Vercel)", what: "Bildirim kuyruğundaki mesajları e-posta ve SMS sağlayıcısına yollar. Yalnızca hata olunca ve hata düzelince kayıt yazar." },
  account_deletion: { label: "Hesap silme", when: "Her saat", what: "Süresi dolan hesap silme isteklerini işler: açık iş çıktıysa isteği iptal eder, yoksa kişisel bilgileri siler. Yalnızca iş olduğunda ya da hata verdiğinde kayıt yazar." },
  invoice_item: { label: "Fatura kalemi açma", when: "Ücret alındığında", what: "Ücret cüzdandan alınınca fatura kalemini açar. Kalem açılamazsa ücret yine alınır; hata burada görünür." },
  payment_expire: { label: "Yarım kalan ödemeler", when: "10 dakikada bir", what: "Kart ödemesi başlatılıp tamamlanmayanları ayardaki süre sonunda \"süresi doldu\" yapar. Yalnızca hata olursa kayıt yazar." },
  payment_review: { label: "Ödeme bildirimi incelemesi", when: "Sağlayıcı bildirimi gelince", what: "Tutarı uyuşmayan ya da bulunamayan ödeme bildirimi olduğunda hata kaydı yazar; yönetici \"İncelendi\" işaretleyince düzelir." },
  outbox_cleanup: { label: "Bildirim kuyruğu temizliği", when: "Her gün", what: "Süresi dolan bekleyen mesajları işaretler, eski kayıtları siler. Yalnızca hata olursa kayıt yazar." },
  outbox_enqueue: { label: "Bildirim kuyruğuna yazma", when: "Bildirim oluşunca", what: "Bildirimi e-posta/SMS kuyruğuna yazar. Yalnızca hata olursa kayıt yazar; zil bildirimi bundan etkilenmez." },
  notify_cleanup: { label: "Eski bildirim temizliği", when: "Her gün", what: "Okunmuş eski bildirimleri siler. Yalnızca hata olursa kayıt yazar." },
};
export const jobLabel = (j: string) => JOBS[j]?.label ?? j;

export function jobSummary(ok: boolean, detail: unknown): string {
  if (isObj(detail)) {
    if (detail.recovered === true && Object.keys(detail).length === 1) return "Düzeldi: sorun giderildi, iş yine çalışıyor";
    if (typeof detail.error === "string") return short(`Hata: ${detail.error}${typeof detail.state === "string" ? ` (${detail.state})` : ""}`, 140);
    if (Array.isArray(detail.problems)) {
      const n = detail.problems.length;
      if (n === 0) return "Sorun yok";
      const first = detail.problems[0];
      return short(`${n} sorun: ${isObj(first) ? fmtVal(first.problem) : fmtVal(first)}`, 140);
    }
    const bits = Object.entries(detail).filter(([, v]) => typeof v === "number" ? v > 0 : v != null).map(([k, v]) => `${keyLabel(k)}: ${fmtVal(v)}`);
    if (bits.length) return short(bits.join(", "), 140);
  }
  return ok ? "Başarılı" : "Hata";
}

// "3 dk önce" gibi göreli zaman
export function ago(s: string | null | undefined, now = Date.now()): string {
  if (!s) return "-";
  const d = Math.max(0, Math.round((now - new Date(s).getTime()) / 1000));
  if (d < 60) return `${d} sn önce`;
  if (d < 3600) return `${Math.floor(d / 60)} dk önce`;
  if (d < 86400) return `${Math.floor(d / 3600)} sa önce`;
  return `${Math.floor(d / 86400)} gün önce`;
}
export const fmtShort = (s: string | null | undefined) =>
  s ? new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit" }).format(new Date(s)) : "-";
