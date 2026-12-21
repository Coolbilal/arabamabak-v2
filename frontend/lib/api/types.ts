// api şemasındaki liste işlevlerinin döndürdüğü satırlar (veritabanıyla birebir).
export type Theme = {
  header_bg: string; header_text: string; navy: string; live_btn: string; accent: string;
  hero_bg: string; table_head: string; table_head_text: string; page_bg: string; footer_bg: string;
  timer_glow: string; live_color: string; start_color: string; logo_url: string;
};

export type AuctionRow = {
  listing_id: string; auction_id: string; listing_no: number; title: string;
  status: "scheduled" | "live" | string; current_price: number; bid_count: number;
  starts_at: string; ends_at: string; city: string | null; brand: string | null; model: string | null;
  model_year: number | null; km: number | null; cover_photo: string | null;
  // Liste işlevleri henüz döndürmüyor (0011 ile eklenecek); yoksa "-" gösterilir.
  opening_price?: number; public_code?: string;
};

export type ListingRow = {
  id: string; listing_no: number; kind: "free" | "auction"; title: string; price: number;
  city: string | null; district: string | null; brand: string | null; model: string | null;
  model_year: number | null; km: number | null; fuel: string | null; gear: string | null;
  vehicle_type: string | null; cover_photo: string | null; photo_count: number;
  has_expertise_report: boolean; published_at: string; is_premium?: boolean;
  public_code?: string; // 0011 ile eklenecek
};
