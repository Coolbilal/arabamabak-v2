import { createClient } from "@supabase/supabase-js";

// Bildirim kuyruğunu boşaltan sunucu işi (yalnızca sunucuda çalışır; service_role anahtarı tarayıcıya ASLA gitmez).
// Sağlayıcı anahtarları veritabanında şifreli durur, buraya yalnızca api.outbox_config ile (service_role) gelir.

type Channel = "email" | "sms";
type Row = { id: number; channel: Channel; to_address: string; kind: string; subject: string; body: string | null; link: string | null };
type Config = {
  provider: string; enabled: boolean; secrets?: Record<string, string>;
  email_from?: string; email_from_name?: string; sms_sender?: string; site_url?: string;
};
type Result = { ref: string; duplicate?: boolean };
type Adapter = {
  need: (c: Config) => string | null;                        // eksik ayar varsa Türkçe açıklama
  send: (c: Config, r: Row) => Promise<Result>;
};
export type RunSummary = Record<Channel, { sent: number; failed: number }> & { errors: string[] };

const TIMEOUT_MS = 10_000;
const BATCH = 10;
const DEADLINE_MS = 40_000;

const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const cut = (s: string, n: number) => (s.length > n ? s.slice(0, n - 1) + "…" : s);

// Bağlantı göreceli ise (/hesabim/...) site adresiyle birleştirilir; site adresi yoksa bağlantı eklenmez.
function fullLink(c: Config, link: string | null): string | null {
  if (!link) return null;
  if (/^https:\/\//i.test(link)) return link;
  if (link.startsWith("/") && !link.startsWith("//") && c.site_url) return c.site_url + link;
  return null;
}

async function readJson(res: Response): Promise<Record<string, unknown> | null> {
  try { return (await res.json()) as Record<string, unknown>; } catch { return null; }
}

const resend: Adapter = {
  need: (c) => {
    if (!c.secrets?.["resend.api_key"]) return "Resend API anahtarı tanımlı değil";
    if (!c.email_from) return "Gönderici e-posta adresi (outbox.email_from) boş";
    return null;
  },
  send: async (c, r) => {
    const link = fullLink(c, r.link);
    const text = [r.body ?? "", link ?? ""].filter(Boolean).join("\n\n");
    const html =
      `<div style="font-family:Arial,Helvetica,sans-serif;font-size:15px;color:#14295A;max-width:560px">` +
      `<h2 style="margin:0 0 12px">${esc(r.subject)}</h2>` +
      (r.body ? `<p style="white-space:pre-line;margin:0 0 16px">${esc(r.body)}</p>` : "") +
      (link ? `<p><a href="${esc(link)}" style="background:#FFE600;color:#14295A;padding:10px 18px;border-radius:6px;text-decoration:none;font-weight:bold">Ayrıntıyı aç</a></p>` : "") +
      `<p style="color:#5B5F66;font-size:12px;margin-top:24px">Bu e-posta arabamabak.com hesabınızla ilgili bir bildirimdir.</p></div>`;
    const name = (c.email_from_name || "").trim();
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${c.secrets!["resend.api_key"]}`,
        "Content-Type": "application/json",
        "Idempotency-Key": `outbox-${r.id}`,                 // aynı kayıt iki kez gitmesin
      },
      body: JSON.stringify({ from: name ? `${name} <${c.email_from}>` : c.email_from, to: [r.to_address], subject: cut(r.subject, 200), html, text: text || r.subject }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const j = await readJson(res);
    if (res.ok && typeof j?.id === "string") return { ref: j.id };
    const msg = typeof j?.message === "string" ? j.message : `HTTP ${res.status}`;
    throw new Error(`Resend ${res.status}: ${cut(msg, 160)}`);
  },
};

const SMS_ERR: Record<number, string> = {
  401: "kimlik bilgisi geçersiz ya da API erişimi panelde kapalı", 452: "alıcı listesi geçersiz", 466: "telefon numarası geçersiz",
};

const iletimerkezi: Adapter = {
  need: (c) => {
    if (!c.secrets?.["iletimerkezi.key"] || !c.secrets?.["iletimerkezi.hash"]) return "İleti Merkezi anahtarı ya da gizli anahtarı (hash) tanımlı değil";
    if (!c.sms_sender) return "SMS başlığı (outbox.sms_sender) boş";
    return null;
  },
  send: async (c, r) => {
    const link = fullLink(c, r.link);
    const text = cut([r.subject, r.body ?? "", link ?? ""].filter(Boolean).join("\n"), 450);
    const res = await fetch("https://api.iletimerkezi.com/v1/send-sms/json", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        request: {
          authentication: { key: c.secrets!["iletimerkezi.key"], hash: c.secrets!["iletimerkezi.hash"] },
          // iys "0": bildirim (işlemsel) mesajı; ticari ileti DEĞİL. Ticari mesaj gönderilecekse İYS onayı ayrıca kurulmalı.
          order: { sender: c.sms_sender, iys: "0", message: { text, receipents: { number: [r.to_address.replace(/^\+/, "")] } } },
        },
      }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const j = await readJson(res) as { response?: { status?: { code?: number; message?: string }; order?: { id?: string } } } | null;
    const code = j?.response?.status?.code ?? res.status;
    if (code === 200) return { ref: String(j?.response?.order?.id ?? "") };
    // 451: aynı gönderici, alıcı ve metin kısa süre önce gönderilmiş: mesaj zaten gitmiş sayılır (yeniden denemede çift SMS olmasın)
    if (code === 451) return { ref: "tekrar-451", duplicate: true };
    const why = SMS_ERR[code] ?? cut(j?.response?.status?.message ?? "", 120);
    throw new Error(`İleti Merkezi ${code}${why ? `: ${why}` : ""}`);
  },
};

const ADAPTERS: Record<Channel, Record<string, Adapter>> = { email: { resend }, sms: { iletimerkezi } };

export async function runOutbox(): Promise<RunSummary> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) throw new Error("SUPABASE_SERVICE_ROLE_KEY ya da NEXT_PUBLIC_SUPABASE_URL ortam değişkeni tanımlı değil");
  const sb = createClient(url, key, { db: { schema: "api" }, auth: { persistSession: false, autoRefreshToken: false } });

  const summary: RunSummary = { email: { sent: 0, failed: 0 }, sms: { sent: 0, failed: 0 }, errors: [] };
  const started = Date.now();

  for (const channel of ["email", "sms"] as Channel[]) {
    const cfgRes = await sb.rpc("outbox_config", { p_channel: channel });
    if (cfgRes.error) { summary.errors.push(`Ayarlar okunamadı (${channel}): ${cut(cfgRes.error.message, 120)}`); continue; }
    const cfg = cfgRes.data as Config;
    if (!cfg || cfg.provider === "none") continue;                    // kapalı ya da sağlayıcı bağlı değil
    const adapter = ADAPTERS[channel][cfg.provider];
    if (!adapter) { summary.errors.push(`Desteklenmeyen ${channel === "email" ? "e-posta" : "SMS"} sağlayıcısı: ${cut(cfg.provider, 40)}`); continue; }
    const missing = adapter.need(cfg);
    if (missing) { summary.errors.push(missing); continue; }           // eksik ayarla mesaj ALINMAZ, kuyrukta bekler

    while (Date.now() - started < DEADLINE_MS) {
      const claim = await sb.rpc("outbox_claim", { p_channel: channel, p_limit: BATCH });
      if (claim.error) { summary.errors.push(`Kuyruk okunamadı (${channel}): ${cut(claim.error.message, 120)}`); break; }
      const rows = (claim.data ?? []) as Row[];
      if (rows.length === 0) break;
      await Promise.all(rows.map(async (row) => {
        let ok = false; let ref: string | null = null; let err: string | null = null;
        try { const r = await adapter.send(cfg, row); ok = true; ref = r.ref; }
        catch (e) { err = e instanceof Error ? cut(e.message, 300) : "Bilinmeyen hata"; }
        const mark = await sb.rpc("outbox_mark", { p_id: row.id, p_ok: ok, p_error: err, p_ref: ref });
        if (mark.error) summary.errors.push(`Sonuç yazılamadı (#${row.id}): ${cut(mark.error.message, 100)}`);
        if (ok) summary[channel].sent++;
        else { summary[channel].failed++; if (err && !summary.errors.includes(err)) summary.errors.push(err); }
      }));
      if (rows.length < BATCH) break;
    }
  }

  // Durum bildirimi: hata varsa iş panelinde kırmızı uyarı çıkar (aynı hata saatte bir kez yazılır, düzelince "düzeldi" yazılır)
  const bad = summary.errors.length > 0;
  await sb.rpc("outbox_report", { p_ok: !bad, p_detail: bad ? { error: summary.errors[0], count: summary.errors.length } : null });
  return summary;
}
