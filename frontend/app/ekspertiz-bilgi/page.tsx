import type { Metadata } from "next";
import Link from "next/link";
import PageShell from "@/components/PageShell";

export const metadata: Metadata = {
  title: "Ekspertiz süreci nasıl işliyor? | arabamabak.com",
  description: "arabamabak.com ekspertiz süreci: talep, araç sahibi güvence bedeli, Araç Durum Formu, ekspertiz sonucu ve ücret kuralları.",
};

export default function Page() {
  return (
    <PageShell>
      <div className="stack">
        <h1>Ekspertiz süreci nasıl işliyor?</h1>
        <p>İkinci el araç alırken en sık yaşanan sorun, araç sahibinin söylediği bilgilerle ekspertiz sonucunun uyuşmamasıdır. arabamabak.com ekspertizi, <strong>iki tarafı da koruyacak</strong> şekilde yürütür.</p>

        <section className="card card-wide">
          <h2>1. Talep</h2>
          <p style={{ margin: 0 }}>Alıcı adayı (talep eden), aracı ve ekspertiz bayisini seçip talebi oluşturur ve <strong>ekspertiz ücretini</strong> cüzdanından öder. Hizmet bedelinin içinde ekspertiz, vale (araç alımı ve teslimi) ve rapor vardır.</p>
        </section>

        <section className="card card-wide">
          <h2>2. Araç sahibinin güvence bedeli</h2>
          <p>Talep eden, araç sahibine bir <strong>güvence bağlantısı</strong> gönderir. Araç sahibi üye olmak zorunda değildir. Bağlantıdaki sayfada şirket hesabı (IBAN) ve açıklama yazar; araç sahibi ekspertiz ücreti kadar bir <strong>güvence bedeli</strong> yatırır.</p>
          <p style={{ margin: 0 }}>Güvence bedeli yatırıldığı şirketimiz tarafından kontrol edilmeden talep onaylanmaz ve vale/bayi atanmaz. Plaka bu sayfalarda tamamı yazılmaz; talep kodu ve maskeli plaka (örn. <code>34 *** 89</code>) kullanılır.</p>
        </section>

        <section className="card card-wide">
          <h2>3. Araç Durum Formu (ıslak imzalı)</h2>
          <p style={{ margin: 0 }}>Araç alınmadan önce <strong>vale</strong> (adresten alınıyorsa) ya da <strong>bayi</strong> (araç sahibi aracı bayiye kendisi getiriyorsa), araç sahibine kaza, hasar, boya, arıza gibi maddeleri içeren <strong>Araç Durum Formu</strong>'nu doldurtur ve <strong>ıslak imza</strong> ile imzalatır. İmzalı form sisteme yüklenmeden araç teslim alınmaz. Boş formu <Link href="/ekspertiz-formu" className="lnk">buradan yazdırabilirsin</Link>.</p>
        </section>

        <section className="card card-wide">
          <h2>4. Ekspertiz ve sonuç</h2>
          <p style={{ margin: 0 }}>Ekspertiz yapılır. Bayi, sonucun araç sahibinin beyanıyla <strong>uyumlu mu yoksa farklı mı</strong> olduğunu sistemde işaretler; farklı çıkan maddeleri, ekspertiz raporunu ve uzman görüşünü ekler. Rapor PDF olarak Hesabım'da talep edene açılır.</p>
        </section>

        <section className="card card-wide">
          <h2>5. Para kuralları</h2>
          <table className="xp-table" style={{ width: "100%", borderCollapse: "collapse" }}>
            <thead><tr><th align="left">Sonuç</th><th align="left">Talep edenin ücreti</th><th align="left">Araç sahibinin güvencesi</th></tr></thead>
            <tbody>
              <tr><td>Beyanla uyumlu</td><td>Talep edende kalır (hizmet bedeli)</td><td>Araç sahibine iade edilir</td></tr>
              <tr><td>Farklı çıktı, talep eden <em>anlaştı</em></td><td>Talep edende kalır</td><td>Araç sahibine iade edilir</td></tr>
              <tr><td>Farklı çıktı, talep eden <em>almak istemiyor</em></td><td>Cüzdanına iade edilir</td><td>Ekspertiz bedeline sayılır (iade edilmez)</td></tr>
            </tbody>
          </table>
          <p className="sub">Sonuç beyandan farklı çıktığında müşteri temsilcimiz talep edeni arayabilir. Talep eden kararını Hesabım &gt; Ekspertiz taleplerim sayfasından bildirir; süre içinde karar verilmezse ya da araç sahibi itiraz ederse kararı yönetici verir.</p>
        </section>

        <section className="card card-wide">
          <h2>Sık sorulanlar</h2>
          <p><strong>Araç sahibi güvence bedelini yatırmazsa?</strong> Talep onaylanmaz. Talep eden dilerse talebi iptal eder, ücreti iade edilir.</p>
          <p><strong>Güvence bedeli ne zaman iade edilir?</strong> Sonuç belli olunca finans ekibimiz araç sahibinin bıraktığı IBAN'a iade yapar.</p>
          <p style={{ margin: 0 }}><strong>Araç sahibi sonuca itiraz edebilir mi?</strong> Evet. Güvence sayfasındaki "İtiraz et" düğmesiyle; yönetici inceleyene kadar para hareketi yapılmaz.</p>
        </section>

        <p><Link href="/ekspertiz" className="btn btn-p">Ekspertiz talebi oluştur</Link></p>
      </div>
    </PageShell>
  );
}
