import { createAnonClient } from "@/lib/supabase/anon";

// Bağlantı denetimi: sitenin veritabanına (api şeması) ulaşıp ulaşamadığını söyler. Gizli bilgi vermez.
export const dynamic = "force-dynamic";

export async function GET() {
  try {
    const { data, error } = await createAnonClient().rpc("get_theme");
    if (error) return Response.json({ ok: false, hata: error.message, kod: error.code }, { status: 503 });
    return Response.json({ ok: true, tema_ayar_sayisi: data ? Object.keys(data).length : 0 });
  } catch (e) {
    return Response.json({ ok: false, hata: e instanceof Error ? e.message : "bilinmeyen" }, { status: 503 });
  }
}
