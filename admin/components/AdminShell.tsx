"use client";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from "react";
import type { ReactNode } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { createBrowserSupabase, type Sb } from "@/lib/supabase/client";
import { act, can, hasAct, type Me } from "@/lib/admin/api";
import { MENU } from "@/lib/admin/menu";
import { jobLabel } from "@/lib/admin/recordlabels";

type Ctx = { me: Me; sb: Sb; can: (area: string, level?: "view" | "edit" | "approve") => boolean; act: (key: string, city?: number | null) => boolean; hasAct: (key: string) => boolean; reload: () => Promise<void> };
const AdminCtx = createContext<Ctx | null>(null);
export function useAdmin(): Ctx {
  const c = useContext<Ctx | null>(AdminCtx);
  if (!c) throw new Error("AdminShell dışında kullanılamaz");
  return c;
}

const IDLE_MS = 30 * 60 * 1000; // 30 dakika işlem yapılmazsa oturum kapanır

// Panel çerçevesi: oturum + iki adımlı doğrulama + yönetici kontrolü. Her biri geçmeden hiçbir sayfa açılmaz.
// (Gerçek yetki denetimi veritabanındadır; burası yalnızca arayüzü yetkiye göre gösterir.)
export default function AdminShell({ children }: { children: ReactNode }) {
  const router = useRouter();
  const path = usePathname() ?? "/";
  const sb = useMemo(() => createBrowserSupabase(), []);
  const [me, setMe] = useState<Me | null>(null);
  const [open, setOpen] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const reload = useCallback(async () => {
    const { data: u } = await sb.auth.getUser();
    if (!u?.user) { router.replace("/giris"); return; }
    const r = await sb.rpc("admin_me");
    const m = r.data as Me | null;
    if (!m?.is_staff || m.aal !== "aal2" || m.must_change_password) { router.replace("/giris"); return; }
    setMe(m);
  }, [sb, router]);
  useEffect(() => { void reload(); }, [reload]);

  const signOut = useCallback(async () => {
    await sb.auth.signOut();
    window.location.assign("/giris");
  }, [sb]);

  useEffect(() => {
    const reset = () => {
      if (timer.current) clearTimeout(timer.current);
      timer.current = setTimeout(() => { void signOut(); }, IDLE_MS);
    };
    const evs = ["pointerdown", "keydown", "scroll"] as const;
    evs.forEach((e) => window.addEventListener(e, reset));
    reset();
    return () => { evs.forEach((e) => window.removeEventListener(e, reset)); if (timer.current) clearTimeout(timer.current); };
  }, [signOut]);
  useEffect(() => { setOpen(false); }, [path]);

  // Zamanlanmış işlerde sorun varsa üstte kırmızı uyarı (dakikada bir; yetkisiz ya da 0044 yoksa sessizce hiçbir şey göstermez)
  const [health, setHealth] = useState<{ n: number; names: string[] } | null>(null);
  useEffect(() => {
    if (!me) return;
    let stop = false;
    const check = async () => {
      const r = await sb.rpc("admin_health");
      if (stop) return;
      const h = r.data as { problem_count?: number; failed_jobs?: { job: string }[]; cron_failed?: { job: string }[]; cron_stale?: { job: string }[] } | null;
      if (r.error || !h || !h.problem_count) { setHealth(null); return; }
      const names = [...(h.failed_jobs ?? []), ...(h.cron_failed ?? []), ...(h.cron_stale ?? [])].map((x) => jobLabel(x.job.replace(/^ab_/, "")));
      setHealth({ n: h.problem_count, names: Array.from(new Set(names)) });
    };
    void check();
    const t = setInterval(() => { void check(); }, 60000);
    return () => { stop = true; clearInterval(t); };
  }, [me, sb]);

  if (!me) return <p className="boot">Yükleniyor…</p>;
  const ctx: Ctx = { me, sb, can: (a, l) => can(me, a, l), act: (k, c) => act(me, k, c), hasAct: (k) => hasAct(me, k), reload };

  const visible = MENU.map((g) => ({
    ...g,
    items: g.items.filter((i) => i.built && (!i.super || me.is_super) && (i.action ? hasAct(me, i.action) : (!i.area || can(me, i.area, i.level ?? "view")))),
  })).filter((g) => g.items.length > 0);

  return (
    <AdminCtx.Provider value={ctx}>
      <div className="shell">
        <button type="button" className="burger" aria-label="Menüyü aç" aria-expanded={open} onClick={() => setOpen(!open)}>☰</button>
        <aside className={"side" + (open ? " open" : "")}>
          <div className="brand">arabamabak<span>.com</span><small>Yönetim</small></div>
          <nav aria-label="Yönetim menüsü">
            {visible.map((g) => (
              <div key={g.title} className="grp">
                <div className="gt">{g.title}</div>
                {g.items.map((i) => {
                  const on = i.href === "/" ? path === "/" : path.startsWith(i.href);
                  return (
                    <Link key={i.href} href={i.href} className={"it" + (on ? " on" : "")} aria-current={on ? "page" : undefined}>
                      <span aria-hidden="true">{i.icon}</span>{i.label}
                    </Link>
                  );
                })}
              </div>
            ))}
          </nav>
          <div className="who">
            <strong>{me.full_name ?? me.username}</strong>
            <small>{me.title ? `${me.title} · ` : ""}{me.role_name}</small>
            <button type="button" className="btn btn-o" onClick={signOut}>Çıkış yap</button>
          </div>
        </aside>
        <main className="main">
          {health && (
            <Link href="/isler" className="health-bar" role="alert">
              <b>⚠ Zamanlanmış işlerde sorun var ({health.n}):</b> {health.names.join(", ")}. İncelemek için tıkla.
            </Link>
          )}
          {children}
        </main>
      </div>
    </AdminCtx.Provider>
  );
}
