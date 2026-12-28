// Menü tek yerde tanımlanır. `built: false` olan kalemler menüde GÖRÜNMEZ ("yakında" sayfası yok);
// yazıldıkça true yapılır. Yetki: alan + en az seviye. super: yalnızca süper yönetici.
export type MenuItem = { href: string; label: string; icon: string; built: boolean; area?: string; level?: "view" | "edit" | "approve"; super?: boolean; action?: string };
// action: düğme düğme yetki (rolde bu kutucuk işaretliyse menüde görünür); area ile birlikte verilmez.
export type MenuGroup = { title: string; items: MenuItem[] };

export const MENU: MenuGroup[] = [
  { title: "Genel", items: [
    { href: "/", label: "Panel özeti", icon: "🏠", built: true },
  ] },
  { title: "Açık artırma", items: [
    { href: "/ilanlar", label: "Açık artırma ilan başvuru onay", icon: "🚗", built: true, area: "auction" },
    { href: "/acik-artirmalar", label: "Açık artırma canlı takip", icon: "⏱️", built: true, area: "auction" },
    { href: "/slotlar", label: "Slot ve slot kuralları", icon: "🗓️", built: true, area: "auction" },
  ] },
  { title: "Ücretsiz ilanlar", items: [
    { href: "/ucretsiz-ilanlar", label: "Ücretsiz ilanlar", icon: "📋", built: true, area: "free_listing" },
    { href: "/oylar", label: "Açık artırmaya çıkar oyları", icon: "🗳️", built: true, area: "free_listing" },
  ] },
  { title: "Ekspertiz, vale, bayi", items: [
    { href: "/ekspertiz-talepleri", label: "Ekspertiz talepleri", icon: "🔧", built: true, area: "expertise" },
    { href: "/ekspertiz-ayarlari", label: "Ekspertiz ayarları", icon: "💲", built: true, area: "expertise" },
    { href: "/valeler", label: "Valeler (başvuru, hesap, işler)", icon: "🧑‍✈️", built: true, area: "expertise" },
    { href: "/is-ortagi-mesajlari", label: "Vale ve bayi mesajları", icon: "💬", built: true, area: "expertise" },
    { href: "/bayiler", label: "Bayiler (başvuru, hesap, işler)", icon: "🏢", built: true, area: "dealer" },
  ] },
  { title: "Üyeler", items: [
    { href: "/uyeler", label: "Üyeler", icon: "👥", built: true, area: "users" },
    { href: "/kurumsal", label: "Kurumsal başvurular", icon: "🏬", built: true, area: "users" },
    { href: "/sikayetler", label: "İlan şikayetleri ve hesap silme", icon: "⚠️", built: true, area: "users" },
  ] },
  { title: "Finans", items: [
    { href: "/finans", label: "Günlük gelir ve para trafiği", icon: "📊", built: true, action: "finance.report.view" },
    { href: "/finans/guvence", label: "Güvence bedelleri ve dekontlar", icon: "🧾", built: true, action: "finance.guarantee.list" },
    { href: "/finans/iade", label: "Üye para iadeleri", icon: "💸", built: true, action: "finance.withdraw.list" },
    { href: "/finans/itirazlar", label: "Kart itirazları (chargeback)", icon: "⚖️", built: true, action: "finance.chargeback.list" },
    { href: "/finans/faturalar", label: "Faturalar", icon: "📄", built: true, action: "finance.invoice.list" },
    { href: "/finans/ekspertiz", label: "Ekspertiz ücret ve güvence (kendi illerim)", icon: "💰", built: true, action: "expertise.finance.view" },
    { href: "/cuzdanlar", label: "Cüzdan ve hareketler", icon: "💳", built: true, action: "finance.wallet.list" },
    { href: "/odeme-ayarlari", label: "Ödeme ayarları (kart, komisyon, taksit)", icon: "🏦", built: true, action: "finance.payment.list" },
  ] },
  { title: "İçerik ve iletişim", items: [
    { href: "/mesajlar", label: "Mesajlar", icon: "✉️", built: false, area: "expertise" },
    { href: "/oneriler", label: "Öneriler", icon: "💡", built: false, area: "content" },
    { href: "/icerik", label: "Sayfalar ve duyurular", icon: "📰", built: false, area: "content" },
  ] },
  { title: "Katalog", items: [
    { href: "/katalog", label: "Marka, model, alt model", icon: "📚", built: true, area: "settings" },
    { href: "/donanim", label: "Donanım ve özellik listesi", icon: "🧰", built: true, area: "settings" },
    { href: "/donanim-sablonlari", label: "Donanım şablonları (otomatik işaretle)", icon: "✅", built: true, area: "settings" },
    { href: "/boya-semasi", label: "Boya şeması (SVG, filigran)", icon: "🎨", built: false, area: "settings" },
  ] },
  { title: "Site ayarları", items: [
    { href: "/ayarlar", label: "Ayarlar (ücret, süre, görünürlük)", icon: "⚙️", built: true, area: "settings" },
    { href: "/moduller", label: "Modül anahtarları", icon: "🔌", built: true, area: "settings" },
    { href: "/gorunum", label: "Görünüm ve logo", icon: "🖌️", built: true, area: "settings" },
    { href: "/reklamlar", label: "Reklam alanları", icon: "📢", built: true, area: "ads" },
    { href: "/sosyal", label: "Sosyal medya hesapları", icon: "🔗", built: true, area: "general" },
    { href: "/seo", label: "SEO ayarları (arama motoru)", icon: "🔍", built: true, area: "general" },
    { href: "/cerez", label: "Çerez ayarları (şerit, Analytics)", icon: "🍪", built: true, area: "general" },
    { href: "/sozlesmeler", label: "Metinler ve sözleşmeler", icon: "📜", built: true, area: "general" },
    { href: "/bilgi-sayfalari", label: "Bilgi sayfaları ve alt bilgi", icon: "ℹ️", built: true, area: "general" },
    { href: "/bildirim-kuyrugu", label: "Bildirim kuyruğu (e-posta, SMS)", icon: "📨", built: true, area: "general" },
    { href: "/eids", label: "EİDS", icon: "🪪", built: false, area: "settings" },
  ] },
  { title: "Yönetim", items: [
    { href: "/personel", label: "Personel", icon: "🧑‍💼", built: true, super: true },
    { href: "/roller", label: "Roller ve yetkiler", icon: "🔐", built: true, super: true },
    { href: "/denetim", label: "Denetim kaydı", icon: "🔎", built: true, area: "general" },
    { href: "/finans/denetim", label: "Finans denetim kaydı", icon: "🔎", built: true, action: "finance.audit.view" },
    { href: "/isler", label: "Zamanlanmış işler", icon: "🕒", built: true, area: "general" },
    { href: "/yayina-alma", label: "Yayına alma ve alan adı rehberi", icon: "🌐", built: true, area: "general" },
  ] },
  { title: "Hesabım", items: [
    { href: "/hesabim", label: "Şifre ve 2 adımlı doğrulama", icon: "🛡️", built: true },
  ] },
];
