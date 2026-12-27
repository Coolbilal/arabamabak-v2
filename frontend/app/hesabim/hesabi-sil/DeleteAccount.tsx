"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { createBrowserSupabase } from "@/lib/supabase/client";
import { rpc } from "@/lib/listing/api";

// Hesap silme (mağaza zorunluluğu). Açık iş varsa silinmez; neyin bitmesi gerektiği yazılır.
// İş yoksa silme isteği açılır; süre (ayardan, başlangıçta 7 gün) dolana kadar vazgeçilebilir. Tüm kurallar sunucuda (api.request_account_deletion).

type Blocker = { code: string; label: string; amount?: number; held?: number; count?: number };
type Status = {
  grace_days: number;
  blockers: Blocker[];
  can_request: boolean;
  pending: null | { id: string; code: string; requested_at: string; scheduled_at: string };
};

const dt = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", dateStyle: "long", timeStyle: "short" });
const LINKS: Record<string, { href: string; text: string }> = {
  wallet: { href: "/cuzdan", text: "Cüzdanıma git" },
  withdrawal: { href: "/cuzdan", text: "Cüzdanıma git" },
  listing: { href: "/hesabim/ilanlarim", text: "İlanlarıma git" },
  expertise: { href: "/hesabim/ekspertiz", text: "Ekspertiz taleplerime git" },
  package: { href: "/hesabim/ilanlarim", text: "İlanlarıma git" },
};

export default function DeleteAccount() {
  const [sb] = useState(() => createBrowserSupabase());
  const [st, setSt] = useState<Status | null | undefined>(undefined);
  const [loadErr, setLoadErr] = useState("");
  const [sure, setSure] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ kind: "ok" | "err"; text: string } | null>(null);

  const load = useCallback(async () => {
    const r = await rpc<Status>(sb, "my_deletion_status");
    if (r.error || !r.data) { setLoadErr(r.error ?? "Bilgi alınamadı."); setSt(null); return; }
    setLoadErr(""); setSt(r.data);
  }, [sb]);
  useEffect(() => { void load(); }, [load]);

  async function request() {
    setMsg(null); setBusy(true);
    const r = await rpc<{ ok: boolean; blockers?: Blocker[]; scheduled_at?: string }>(sb, "request_account_deletion");
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    if (r.data && r.data.ok === false) setMsg({ kind: "err", text: "Hesabın şu an silinemez. Aşağıdaki işlerin bitmesi gerekiyor." });
    else setMsg({ kind: "ok", text: "Silme isteğin alındı." });
    setSure(false);
    await load();
  }

  async function cancel() {
    setMsg(null); setBusy(true);
    const r = await rpc<{ ok: boolean; message?: string }>(sb, "cancel_account_deletion");
    setBusy(false);
    if (r.error) return setMsg({ kind: "err", text: r.error });
    setMsg({ kind: "ok", text: "Vazgeçtin, hesabın silinmeyecek." });
    await load();
  }

  return (
    <div className="stack">
      <h1>Hesabı sil</h1>
      {st === undefined && <p>Yükleniyor…</p>}
      {st === null && <section className="card card-wide"><p className="alert alert-err" role="alert" style={{ margin: 0 }}>{loadErr || "Bilgi alınamadı."}</p></section>}
      {msg && <p className={msg.kind === "ok" ? "alert alert-ok" : "alert alert-err"} role="status">{msg.text}</p>}

      {st && st.pending && (
        <section className="card card-wide">
          <h2>Silme isteğin alındı</h2>
          <p style={{ marginTop: 0 }}>
            Hesabın <strong>{dt.format(new Date(st.pending.scheduled_at))}</strong> tarihinde silinecek. O zamana kadar vazgeçebilirsin.
          </p>
          <p className="muted" style={{ fontSize: 13 }}>İstek kodu: {st.pending.code}</p>
          <p className="muted" style={{ fontSize: 13 }}>
            Bu süre içinde ilan, cüzdan ya da ekspertiz gibi yeni bir işin olursa silme isteğin kendiliğinden iptal edilir.
          </p>
          <button type="button" className="btn btn-p" onClick={cancel} disabled={busy}>{busy ? "Bekle…" : "Vazgeç, hesabımı silme"}</button>
        </section>
      )}

      {st && !st.pending && st.blockers.length > 0 && (
        <section className="card card-wide">
          <h2>Hesabını silmeden önce şunlar bitmeli</h2>
          <ul className="del-list">
            {st.blockers.map((b) => (
              <li key={b.code}>
                <span>{b.label}</span>
                {b.code === "wallet" && typeof b.amount === "number" && (
                  <small className="muted"> Bakiye: {new Intl.NumberFormat("tr-TR").format(b.amount)} ₺{b.held ? ` (bloke: ${new Intl.NumberFormat("tr-TR").format(b.held)} ₺)` : ""}</small>
                )}
                {LINKS[b.code] && <> <Link href={LINKS[b.code].href} className="lnk">{LINKS[b.code].text}</Link></>}
              </li>
            ))}
          </ul>
          <p className="sub">İşler bitince bu sayfaya dönüp silme isteği açabilirsin.</p>
        </section>
      )}

      {st && !st.pending && st.blockers.length === 0 && (
        <section className="card card-wide">
          <h2>Hesabını kalıcı olarak sil</h2>
          <p style={{ marginTop: 0 }}>Silme isteği açtıktan sonra <strong>{st.grace_days} gün</strong> içinde vazgeçebilirsin. Süre dolunca hesabın kapanır ve geri alınamaz.</p>
          <div className="del-cols">
            <div>
              <h3>Silinecekler</h3>
              <ul>
                <li>Ad, soyad, e-posta, telefon, il ve ilçe bilgilerin</li>
                <li>Kurumsal firma ve yetkili bilgilerin, yüklediğin belgeler</li>
                <li>Favori ilanların, kayıtlı aramaların, bildirimlerin</li>
                <li>Engellediklerin ve e-Devlet eşleşmen</li>
                <li>Giriş bilgilerin; tüm cihazlardaki oturumların kapanır</li>
              </ul>
            </div>
            <div>
              <h3>Kayıt olarak kalacaklar</h3>
              <ul>
                <li>Cüzdan, ödeme ve iade kayıtları (yasal saklama)</li>
                <li>Teklif ve satış kayıtları; bunlarda adın yerine “Silinmiş üye” görünür</li>
                <li>Verdiğin sözleşme ve onay kayıtları</li>
              </ul>
            </div>
          </div>
          <label className="chk" style={{ marginTop: 14 }}>
            <input type="checkbox" checked={sure} onChange={(e) => setSure(e.target.checked)} />
            <span>Hesabımın silineceğini ve bu işlemin süre dolunca geri alınamayacağını anladım.</span>
          </label>
          <button type="button" className="btn btn-n" onClick={request} disabled={!sure || busy}>{busy ? "Gönderiliyor…" : "Hesabımı silmek istiyorum"}</button>
        </section>
      )}
    </div>
  );
}
