// Boya ve değişen şeması. Çizim buradan okunur; admin panelinden yeni çizim yüklenince
// aynı biçimdeki (PaintSchema) veri bu varsayılanın yerine geçer. Parça adları veritabanıyla aynıdır.
export const PART_IDS = [
  "front_bumper", "hood", "roof", "trunk", "rear_bumper",
  "front_left_fender", "front_right_fender", "rear_left_fender", "rear_right_fender",
  "front_left_door", "front_right_door", "rear_left_door", "rear_right_door",
] as const;
export type PartId = (typeof PART_IDS)[number];

export const STATUS_IDS = ["original", "local_paint", "painted", "replaced"] as const;
export type PartStatus = (typeof STATUS_IDS)[number];

export const STATUS_LABEL: Record<PartStatus, string> = {
  original: "Orijinal", local_paint: "Lokal boyalı", painted: "Boyalı", replaced: "Değişen",
};
export const STATUS_COLOR: Record<PartStatus, string> = {
  original: "#c9ced6", local_paint: "#facc15", painted: "#3b82f6", replaced: "#ef4444",
};
export const PART_LABEL: Record<PartId, string> = {
  front_bumper: "Ön tampon", hood: "Kaput", roof: "Tavan", trunk: "Bagaj", rear_bumper: "Arka tampon",
  front_left_fender: "Sol ön çamurluk", front_right_fender: "Sağ ön çamurluk",
  rear_left_fender: "Sol arka çamurluk", rear_right_fender: "Sağ arka çamurluk",
  front_left_door: "Sol ön kapı", front_right_door: "Sağ ön kapı",
  rear_left_door: "Sol arka kapı", rear_right_door: "Sağ arka kapı",
};

export type PaintSchema = {
  viewBox: string;
  parts: Record<PartId, string>;           // parça adı → SVG yol verisi
  decor: { d: string; fill: string; stroke?: string }[]; // tıklanmayan süs: cam, tekerlek
  watermark: string;                       // çizimin üstüne binen yazı
};

export const DEFAULT_PAINT_SCHEMA: PaintSchema = {
  viewBox: "0 0 240 500",
  watermark: "arabamabak.com",
  parts: {
    front_bumper: "M56 30 Q120 8 184 30 L184 52 L56 52 Z",
    hood: "M60 56 L180 56 L174 150 L66 150 Z",
    front_left_fender: "M32 60 L56 56 L62 150 L32 150 Z",
    front_right_fender: "M208 60 L184 56 L178 150 L208 150 Z",
    front_left_door: "M32 154 L62 154 L62 252 L32 252 Z",
    front_right_door: "M208 154 L178 154 L178 252 L208 252 Z",
    rear_left_door: "M32 256 L62 256 L62 352 L32 352 Z",
    rear_right_door: "M208 256 L178 256 L178 352 L208 352 Z",
    roof: "M66 154 L174 154 L174 340 L66 340 Z",
    rear_left_fender: "M32 356 L62 356 L60 438 L36 440 Z",
    rear_right_fender: "M208 356 L178 356 L180 438 L204 440 Z",
    trunk: "M66 344 L174 344 L178 438 L62 438 Z",
    rear_bumper: "M58 442 L182 442 L184 466 Q120 488 56 466 Z",
  },
  decor: [
    { d: "M22 85 h14 v48 h-14 z", fill: "#2b2b2b", stroke: "none" },
    { d: "M204 85 h14 v48 h-14 z", fill: "#2b2b2b", stroke: "none" },
    { d: "M22 365 h14 v48 h-14 z", fill: "#2b2b2b", stroke: "none" },
    { d: "M204 365 h14 v48 h-14 z", fill: "#2b2b2b", stroke: "none" },
    { d: "M72 160 L168 160 L164 190 L76 190 Z", fill: "#9fb4c9" },
    { d: "M76 318 L164 318 L168 336 L72 336 Z", fill: "#9fb4c9" },
  ],
};

export function emptyParts(): Record<PartId, PartStatus> {
  return Object.fromEntries(PART_IDS.map((p) => [p, "original"])) as Record<PartId, PartStatus>;
}
