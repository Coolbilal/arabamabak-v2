// api şemasındaki liste işlevlerinin döndürdüğü satırlar (veritabanıyla birebir).
export type Theme = {
  header_bg: string; header_text: string; navy: string; live_btn: string; accent: string;
  hero_bg: string; table_head: string; table_head_text: string; page_bg: string; footer_bg: string;
  timer_glow: string; live_color: string; start_color: string; logo_url: string;
  favicon_url?: string; // 0041 ile eklendi; yoksa tarayıcı varsayılanı
  footer_icon_url?: string; // 0042 ile eklendi; alt bilgideki küçük logo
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

// api.get_listing (ilan ayrıntısı) ve api.get_auction (masa bilgisi)
export type ListingDetailData = {
  id: string; listing_no: number; public_code: string | null; kind: "free" | "auction"; status: string;
  title: string; description: string | null; price: number | null;
  city: string | null; district: string | null; location?: { lat: number; lng: number } | null; published_at: string | null; expires_at: string | null;
  is_premium: boolean; is_owner?: boolean;
  vehicle: {
    vehicle_type: string; brand: string | null; model: string | null; sub_model_name: string | null;
    model_year: number | null; km: number | null; fuel: string | null; gear: string | null; body: string | null;
    drive: string | null; color: string | null; engine: string | null;
    tramer_status: "none" | "yes" | "unknown" | null; tramer_amount: number | null;
    warranty: boolean | null; swap_ok: boolean | null; first_owner: boolean | null;
  };
  paint_parts: Record<string, string>;
  photos: string[];
  features: { id: number; name: string; group_id: number; group: string }[];
};

export type AuctionInfo = {
  id: string; status: string; opening_price: number; min_increment: number; current_price: number;
  bid_count: number; next_min_bid: number; block_amount?: number; module_fee?: number; starts_at: string; ends_at: string; server_now: string; seat_count: number;
  last_bids: { id: number; amount: number; created_at: string; bidder: { first_name: string; from_city: string | null } | null }[];
};
