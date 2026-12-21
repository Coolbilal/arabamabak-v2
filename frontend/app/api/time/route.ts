// Sunucu saati (ms). Sayaçların tarayıcı saatine güvenmemesi için; önbelleğe alınmaz.
export const dynamic = "force-dynamic";

export function GET() {
  return Response.json({ now: Date.now() }, { headers: { "Cache-Control": "no-store" } });
}
