import type { Metadata } from "next";
import Link from "next/link";
import PageShell from "@/components/PageShell";

export const metadata: Metadata = {
  title: "Bayi ve vale başvurusu | arabamabak.com",
  description: "arabamabak.com ekspertiz hizmetinde bayi ya da vale olarak çalışmak için başvur.",
};

export default function Page() {
  return (
    <PageShell wide>
      <div className="card card-wide">
        <h1>İş ortağı olmak ister misin?</h1>
        <p className="sub" style={{ marginTop: 0 }}>Ekspertiz hizmetimizde iki şekilde yer alabilirsin. Başvurular incelenir; uygun bulunanlara panel hesabı açılır. Üyelik gerekmez.</p>
        <div className="grid2" style={{ marginTop: 16 }}>
          <div className="card" style={{ padding: 20 }}>
            <h2 style={{ marginTop: 0, fontSize: 18 }}>Bayi</h2>
            <p className="sub">Ekspertiz hizmetini kendi işletmende verirsin. Araçlar sana gelir, raporu sen hazırlarsın.</p>
            <Link href="/is-ortagi/bayi" className="btn btn-p">Bayi başvurusu yap</Link>
          </div>
          <div className="card" style={{ padding: 20 }}>
            <h2 style={{ marginTop: 0, fontSize: 18 }}>Vale</h2>
            <p className="sub">Müşterinin aracını alıp bayiye götürür, ekspertizden sonra geri teslim edersin.</p>
            <Link href="/is-ortagi/vale" className="btn btn-p">Vale başvurusu yap</Link>
          </div>
        </div>
        <p className="sub">Hizmetin nasıl işlediğini <Link href="/ekspertiz-bilgi" className="lnk">ekspertiz bilgi sayfasında</Link> okuyabilirsin.</p>
      </div>
    </PageShell>
  );
}
