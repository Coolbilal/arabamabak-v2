"use client";
/* eslint-disable @typescript-eslint/no-explicit-any */
import { useEffect, useRef, useState } from "react";
import "leaflet/dist/leaflet.css";

// Harita: OpenStreetMap (Leaflet). Adres arama: OpenStreetMap Nominatim (yalnızca düğmeye basınca, saniyede en çok 1 istek).
// Konum tarayıcıdan (GPS) alınmaz; kullanıcı adresi yazar, pini kendisi işaretler.

let leafletP: Promise<any> | null = null;
function loadLeaflet(): Promise<any> {
  if (!leafletP) leafletP = import("leaflet").then((m: any) => m.default ?? m);
  return leafletP;
}

const TR_CENTER: [number, number] = [39.0, 35.2];
const round6 = (n: number) => Math.round(n * 1e6) / 1e6;

function pinIcon(L: any) {
  return L.divIcon({ className: "pl-pin", html: "<span></span>", iconSize: [30, 38], iconAnchor: [15, 38] });
}
function addTiles(L: any, map: any) {
  L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    maxZoom: 19,
    attribution: '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">OpenStreetMap</a> katkıda bulunanlar',
  }).addTo(map);
}

// Türkiye sınır kutusu (sunucudaki denetimin aynısı)
export const inTurkey = (lat: number, lng: number) => lat >= 35.5 && lat <= 42.5 && lng >= 25.5 && lng <= 45.0;

let lastSearch = 0;
async function geocode(q: string): Promise<{ lat: number; lng: number } | null> {
  const wait = lastSearch + 1100 - Date.now();
  if (wait > 0) await new Promise((r) => setTimeout(r, wait));
  lastSearch = Date.now();
  try {
    const url = "https://nominatim.openstreetmap.org/search?" + new URLSearchParams({
      format: "jsonv2", limit: "1", countrycodes: "tr", "accept-language": "tr", q,
    }).toString();
    const res = await fetch(url, { headers: { Accept: "application/json" } });
    if (!res.ok) return null;
    const arr = (await res.json()) as { lat: string; lon: string }[];
    const f = arr?.[0];
    if (!f) return null;
    const lat = Number(f.lat), lng = Number(f.lon);
    return Number.isFinite(lat) && Number.isFinite(lng) && inTurkey(lat, lng) ? { lat, lng } : null;
  } catch {
    return null;
  }
}

export const osmLink = (lat: number, lng: number) => `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=16/${lat}/${lng}`;

// ---------- Yalnızca gösterim: ilan sayfası ----------
export function PlaceMap({ lat, lng, height = 260 }: { lat: number; lng: number; height?: number }) {
  const el = useRef<HTMLDivElement>(null);
  useEffect(() => {
    let dead = false;
    let map: any = null;
    loadLeaflet().then((L) => {
      if (dead || !el.current) return;
      map = L.map(el.current, { scrollWheelZoom: false }).setView([lat, lng], 15);
      addTiles(L, map);
      L.marker([lat, lng], { icon: pinIcon(L), keyboard: false }).addTo(map);
    });
    return () => { dead = true; if (map) map.remove(); };
  }, [lat, lng]);
  return (
    <div>
      <div ref={el} className="pl-map" style={{ height }} role="img" aria-label="Harita konumu" />
      <p className="pl-note"><a href={osmLink(lat, lng)} target="_blank" rel="noopener noreferrer">Büyük haritada aç</a></p>
    </div>
  );
}

// ---------- Düzenleme: adres yaz + pin işaretle ----------
type PickerProps = {
  address: string; onAddress: (v: string) => void;
  lat: number | null; lng: number | null; onPoint: (lat: number, lng: number) => void;
  hint?: string;                    // "İlçe, İl": aramaya eklenir ve harita önce buraya gider
  addressLabel?: string; addressHelp?: string; id?: string;
  addressReadOnly?: boolean;        // kayıtlı adres seçiliyken yazı değiştirilemez, yalnızca pin işaretlenir
};

export function PlacePicker({ address, onAddress, lat, lng, onPoint, hint = "", addressLabel = "Açık adres", addressHelp, id = "adres", addressReadOnly = false }: PickerProps) {
  const el = useRef<HTMLDivElement>(null);
  const mapRef = useRef<any>(null);
  const markerRef = useRef<any>(null);
  const LRef = useRef<any>(null);
  const onPointRef = useRef(onPoint);
  const [ready, setReady] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);

  useEffect(() => { onPointRef.current = onPoint; }, [onPoint]);

  // Haritayı kur
  useEffect(() => {
    let dead = false;
    let map: any = null;
    loadLeaflet().then((L) => {
      if (dead || !el.current) return;
      LRef.current = L;
      map = L.map(el.current, { scrollWheelZoom: false }).setView(lat != null && lng != null ? [lat, lng] : TR_CENTER, lat != null ? 16 : 5);
      addTiles(L, map);
      map.on("click", (e: any) => onPointRef.current(round6(e.latlng.lat), round6(e.latlng.lng)));
      mapRef.current = map;
      setReady(true);
    });
    return () => {
      dead = true;
      if (map) map.remove();
      mapRef.current = null; markerRef.current = null;
    };
    // harita yalnızca bir kez kurulur; sonraki konum değişiklikleri aşağıdaki efektlerle işlenir
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Pin
  useEffect(() => {
    if (!ready) return;
    const L = LRef.current, map = mapRef.current;
    if (!L || !map) return;
    if (lat == null || lng == null) {
      if (markerRef.current) { markerRef.current.remove(); markerRef.current = null; }
      return;
    }
    if (!markerRef.current) {
      const m = L.marker([lat, lng], { icon: pinIcon(L), draggable: true, keyboard: false }).addTo(map);
      m.on("dragend", () => { const p = m.getLatLng(); onPointRef.current(round6(p.lat), round6(p.lng)); });
      markerRef.current = m;
    } else {
      markerRef.current.setLatLng([lat, lng]);
    }
  }, [ready, lat, lng]);

  // Pin yokken il/ilçe seçilince harita oraya gider (pin koymaz)
  useEffect(() => {
    if (!ready || lat != null || !hint) return;
    let off = false;
    const t = setTimeout(async () => {
      const r = await geocode(hint);
      if (!off && r && mapRef.current) mapRef.current.setView([r.lat, r.lng], 12);
    }, 900);
    return () => { off = true; clearTimeout(t); };
  }, [ready, hint, lat]);

  async function find() {
    setMsg(null);
    const a = address.trim();
    if (a.length < 5 && !hint) return setMsg("Önce adresi yaz.");
    setBusy(true);
    let r = await geocode([a, hint].filter(Boolean).join(", "));
    let exact = true;
    if (!r && hint) { r = await geocode(hint); exact = false; }
    setBusy(false);
    if (!r) return setMsg("Konum bulunamadı. Haritaya dokunarak pini kendin işaretle.");
    onPointRef.current(round6(r.lat), round6(r.lng));
    if (mapRef.current) mapRef.current.setView([r.lat, r.lng], exact ? 17 : 13);
    setMsg(exact ? "Pin yerleştirildi. Doğru yerde değilse sürükle ya da haritaya dokun." : "Tam adres bulunamadı, ilçe merkezi işaretlendi. Pini doğru yere sürükle ya da haritaya dokun.");
  }

  return (
    <div className="pl">
      <div className="fld">
        <label htmlFor={id}>{addressLabel}</label>
        <textarea id={id} rows={3} maxLength={300} value={address} readOnly={addressReadOnly} onChange={(e) => onAddress(e.target.value)}
          placeholder="Mahalle, cadde/sokak, bina no, daire" />
        {addressHelp && <small>{addressHelp}</small>}
      </div>
      <div className="pl-bar">
        <button type="button" className="btn btn-n" onClick={find} disabled={busy}>{busy ? "Aranıyor…" : "Adresi haritada bul"}</button>
        <span className="pl-coord">{lat != null && lng != null ? `Pin: ${lat.toFixed(5)}, ${lng.toFixed(5)}` : "Pin henüz işaretlenmedi"}</span>
      </div>
      {msg && <p className="pl-msg" role="status">{msg}</p>}
      <div ref={el} className="pl-map" style={{ height: 300 }} aria-label="Konum haritası" />
      <p className="pl-note">Pini sürükleyerek ya da haritaya dokunarak tam yere taşıyabilirsin.</p>
    </div>
  );
}
