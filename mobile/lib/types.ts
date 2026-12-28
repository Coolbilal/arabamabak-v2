// api şemasındaki işlevlerin döndürdüğü satırlar (frontend/lib/api/types.ts ile aynı).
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
  opening_price?: number; public_code?: string;
};

export type ListingRow = {
  id: string; listing_no: number; kind: "free" | "auction"; title: string; price: number;
  city: string | null; district: string | null; brand: string | null; model: string | null;
  model_year: number | null; km: number | null; fuel: string | null; gear: string | null;
  vehicle_type: string | null; cover_photo: string | null; photo_count: number;
  has_expertise_report: boolean; published_at: string; is_premium?: boolean; public_code?: string;
};

export type FavoriteRow = {
  id: string; public_code: string | null; listing_no: number; kind: string; status: string; title: string; price: number | null;
  city: string | null; brand: string | null; model: string | null; model_year: number | null; km: number | null;
  cover_photo: string | null; auction_starts_at: string | null;
};

export type ListingDetailData = {
  id: string; listing_no: number; public_code: string | null; kind: "free" | "auction"; status: string;
  title: string; description: string | null; price: number | null;
  city: string | null; district: string | null; published_at: string | null; expires_at: string | null;
  is_premium: boolean; is_owner?: boolean;
  vehicle: {
    vehicle_type: string; brand: string | null; model: string | null; sub_model_name: string | null;
    model_year: number | null; km: number | null; fuel: string | null; gear: string | null; body: string | null;
    drive: string | null; color: string | null; engine: string | null;
    tramer_status: "none" | "yes" | "unknown" | null; tramer_amount: number | null;
    warranty: boolean | null; swap_ok: boolean | null; first_owner: boolean | null;
  };
  photos: string[];
  paint_parts?: Record<string, string> | null;
  features: { id: number; name: string; group_id: number; group: string }[];
};

export type AuctionInfo = {
  id: string; status: string; opening_price: number; min_increment: number; current_price: number;
  bid_count: number; next_min_bid: number; starts_at: string; ends_at: string; server_now: string; seat_count: number;
  block_amount?: number; module_fee?: number;
  last_bids: { id: number; amount: number; created_at: string; bidder: { first_name: string; from_city: string | null } | null }[];
};

export type Profile = {
  id: string; email: string; full_name: string | null; phone: string | null; phone_verified: boolean;
  account_type: "individual" | "corporate"; status: string; consents_ok: boolean;
  city_id?: number | null; district_id?: number | null; marketing?: boolean;
};

export type LegalDoc = { code: string; title: string; version: number; body: string | null; pdf_path: string | null };

// İlan sahibi iletişim alanı (api.get_listing_contact). Kimin göreceğini sunucu belirler.
export type ListingContactData = {
  state: "open" | "sealed" | "login" | "own" | "hidden";
  kind: "free" | "auction" | null;
  full_name?: string | null; phone?: string | null; city?: string | null;
};

export type SeatInfo = { seated: boolean; is_last_bidder?: boolean; can_leave?: boolean };
export type WalletInfo = { available: number; held: number };
export type PendingLegal = { code: string; title: string; version: number; has_pdf: boolean };
export type BidRow = { id: number; amount: number; created_at: string; bidder: { first_name: string; from_city: string | null } | null };
export type VoteInfo = { enabled: boolean; votes: number; threshold: number; my_vote: boolean; can_vote: boolean; reason: string | null };
