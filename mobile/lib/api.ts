import { supabase } from "./supabase";
import { setServerTime } from "./ticker";
import type { AuctionRow, BidRow, FavoriteRow, PendingLegal, SeatInfo, VoteInfo, WalletInfo, ListingContactData, ListingDetailData, ListingRow, Profile, Theme, AuctionInfo, LegalDoc } from "./types";

// Varsayılan renkler (veritabanı ulaşılamazsa uygulama yine açılır). Kaynak gerçek: core._theme_defaults()
export const DEFAULT_THEME: Theme = {
  header_bg: "#FFFFFF", header_text: "#111111", navy: "#14295A", live_btn: "#2F4B8F", accent: "#FFE600",
  hero_bg: "#FFF7CF", table_head: "#DCE3F1", table_head_text: "#14295A", page_bg: "#F7F7F5",
  footer_bg: "#111111", timer_glow: "#FFE600", live_color: "#16A34A", start_color: "#2F5D9B", logo_url: "",
};

async function rpcJson<T>(fn: string, args?: Record<string, unknown>): Promise<T | null> {
  try {
    const { data, error } = await supabase.rpc(fn, args);
    return error ? null : ((data ?? null) as T | null);
  } catch {
    return null;
  }
}

async function rpcRows<T>(fn: string, args?: Record<string, unknown>): Promise<T[]> {
  const data = await rpcJson<unknown>(fn, args);
  return Array.isArray(data) ? (data as T[]) : [];
}

export async function getTheme(): Promise<Theme> {
  const t = await rpcJson<Partial<Theme>>("get_theme");
  return t ? { ...DEFAULT_THEME, ...t } : DEFAULT_THEME;
}

// Canlı ve yaklaşan açık artırmalar tek işlevden gelir; durumuna göre ayrılır.
export async function getAuctions() {
  const rows = await rpcRows<AuctionRow>("list_upcoming_auctions", { p_limit: 60, p_offset: 0 });
  return {
    live: rows.filter((r) => r.status === "live"),
    upcoming: rows.filter((r) => r.status === "scheduled"),
  };
}

export const getPremium = (limit = 4) => rpcRows<ListingRow>("list_premium_listings", { p_limit: limit });

export const getFreeListings = (limit = 12) =>
  rpcRows<ListingRow>("list_public_listings", { p_kind: "free", p_sort: "newest", p_limit: limit, p_offset: 0 });

export const LIST_PER_PAGE = 24;
export type ListKind = "all" | "free" | "auction";
export type ListSort = "newest" | "price_asc" | "price_desc";

// Bir fazla satır istenir: fazlası varsa "sonraki sayfa" vardır.
export async function searchListings(kind: ListKind, sort: ListSort, page: number) {
  const rows = await rpcRows<ListingRow>("list_public_listings", {
    p_kind: kind === "all" ? null : kind,
    p_sort: sort,
    p_limit: LIST_PER_PAGE + 1,
    p_offset: (Math.max(page, 1) - 1) * LIST_PER_PAGE,
  });
  return { rows: rows.slice(0, LIST_PER_PAGE), hasNext: rows.length > LIST_PER_PAGE };
}

// ---- Süzgeçli listeler (İlanlar ekranları) ----
export type VehicleTypeInfo = { code: string; label: string; allow_auction: boolean; allow_free: boolean };
export const listVehicleTypes = () => rpcRows<VehicleTypeInfo>("list_vehicle_types");

export type ServerFilter = {
  kind: "free" | "auction"; vehicleType?: string; cityId?: number; brandId?: number; modelId?: number;
  yearMin?: number; yearMax?: number; kmMax?: number; priceMin?: number; priceMax?: number; sort?: ListSort;
};
// Ücretsiz ilanlar: süzgeçler sunucuda uygulanır (sitedeki /ilanlar ile aynı işlev).
export async function searchFiltered(f: ServerFilter, page: number, per = LIST_PER_PAGE) {
  const rows = await rpcRows<ListingRow>("list_public_listings", {
    p_kind: f.kind, p_vehicle_type: f.vehicleType ?? null, p_city_id: f.cityId ?? null,
    p_brand_id: f.brandId ?? null, p_model_id: f.modelId ?? null,
    p_year_min: f.yearMin ?? null, p_year_max: f.yearMax ?? null, p_km_max: f.kmMax ?? null,
    p_price_min: f.priceMin ?? null, p_price_max: f.priceMax ?? null,
    p_sort: f.sort ?? "newest", p_limit: per + 1, p_offset: (Math.max(page, 1) - 1) * per,
  });
  return { rows: rows.slice(0, per), hasNext: rows.length > per };
}
// Açık artırmalar: canlı ve yaklaşanlar tek işlevden gelir (en çok 100); süzgeç ekranda uygulanır.
export const getAuctionRows = () => rpcRows<AuctionRow>("list_upcoming_auctions", { p_limit: 100, p_offset: 0 });
// Araç sınıfına göre süzmek için: o sınıftaki açık artırma ilanlarının kimlikleri
export async function auctionIdsOfType(vehicleType: string): Promise<Set<string>> {
  const rows = await rpcRows<ListingRow>("list_public_listings", { p_kind: "auction", p_vehicle_type: vehicleType, p_limit: 100, p_offset: 0 });
  return new Set(rows.map((r) => r.id));
}

// Yazıyla arama (api.search_listings, 0060): bir fazla satır istenir, fazlası varsa sonraki sayfa vardır.
export const SEARCH_PER_PAGE = 20;
export async function searchByText(q: string, page: number) {
  const rows = await rpcRows<ListingRow>("search_listings", {
    p_q: q, p_kind: null, p_limit: SEARCH_PER_PAGE + 1, p_offset: (Math.max(page, 1) - 1) * SEARCH_PER_PAGE,
  });
  return { rows: rows.slice(0, SEARCH_PER_PAGE), hasNext: rows.length > SEARCH_PER_PAGE };
}

export const getListing = (id: string) => rpcJson<ListingDetailData>("get_listing", { p_id: id });
// Sunucu saatini de eşitler (sayaç yalnızca gösterim içindir; gerçek karar sunucudadır).
export async function getAuction(listingId: string): Promise<AuctionInfo | null> {
  const sent = Date.now();
  const a = await rpcJson<AuctionInfo>("get_auction", { p_listing: listingId });
  const received = Date.now();
  if (a?.server_now) {
    const ms = Date.parse(a.server_now);
    if (!Number.isNaN(ms)) setServerTime(ms, sent, received);
  }
  return a;
}
export const getListingContact = (listingId: string) => rpcJson<ListingContactData>("get_listing_contact", { p_listing: listingId });

export const getLegalDocument = (code: string) => rpcJson<LegalDoc>("get_legal_document", { p_code: code });

// ---- Üye işlevleri (oturum gerekir) ----
export const getMyProfile = () => rpcJson<Profile>("my_profile");
export async function getWalletAvailable(): Promise<number | null> {
  const w = await rpcJson<{ available: number }[]>("wallet_summary");
  return Array.isArray(w) && w[0] ? Number(w[0].available) : null;
}
export const getMyFavorites = () => rpcRows<FavoriteRow>("my_favorites");
export async function getMyFavoriteIds(): Promise<string[]> {
  const r = await rpcJson<unknown>("my_favorite_ids");
  return Array.isArray(r) ? (r as unknown[]).filter((x): x is string => typeof x === "string") : [];
}
export async function setFavorite(listingId: string, on: boolean): Promise<string | null> {
  const { error } = await supabase.rpc(on ? "add_favorite" : "remove_favorite", { p_listing: listingId });
  return error ? error.message : null;
}

// ---- Masa ve teklif (yazma işlemleri: sunucunun hata iletisi aynen gösterilir) ----
async function rpcWrite<T>(fn: string, args?: Record<string, unknown>): Promise<{ data: T | null; error: string | null }> {
  try {
    const { data, error } = await supabase.rpc(fn, args);
    if (error) return { data: null, error: error.message || "İşlem yapılamadı" };
    return { data: (data ?? null) as T | null, error: null };
  } catch {
    return { data: null, error: "Bağlantı hatası, tekrar dene" };
  }
}

export const getMySeat = (auctionId: string) => rpcJson<SeatInfo>("my_seat", { p_auction: auctionId });
export async function getWallet(): Promise<WalletInfo | null> {
  const w = await rpcJson<{ available: number; held: number }[]>("wallet_summary");
  return Array.isArray(w) && w[0] ? { available: Number(w[0].available), held: Number(w[0].held) } : null;
}
export const getPendingLegal = (place: string) => rpcRows<PendingLegal>("my_legal_pending", { p_place: place });
export const acceptLegal = async (place: string, codes: string[]) =>
  (await rpcWrite("accept_legal", { p_place: place, p_codes: codes })).error;
export const sitDown = async (auctionId: string, acceptFee: boolean) =>
  (await rpcWrite("sit_down", { p_auction: auctionId, p_accept_fee: acceptFee })).error;
export const leaveSeat = async (auctionId: string) => (await rpcWrite("leave_seat", { p_auction: auctionId })).error;
export const placeBid = async (auctionId: string, amount: number) =>
  (await rpcWrite("place_bid", { p_auction: auctionId, p_amount: amount })).error;
export const listBids = (auctionId: string) => rpcRows<BidRow>("list_auction_bids", { p_auction: auctionId, p_limit: 200, p_offset: 0 });

// ---- Açık artırmaya çıkar oyu (yalnızca ücretsiz ilan) ----
export const getVoteInfo = (listingId: string) => rpcJson<VoteInfo>("get_vote_info", { p_listing: listingId });
export const voteForAuction = (listingId: string) => rpcWrite<VoteInfo>("vote_for_auction", { p_listing: listingId });

// --- Mağaza zorunlu özellikleri: hesap silme, ilan şikayeti, engelleme (api, 0059) ---
export type DeletionBlocker = { code: string; label: string; amount?: number; held?: number };
export type DeletionStatus = {
  grace_days: number; blockers: DeletionBlocker[]; can_request: boolean;
  pending: null | { id: string; code: string; requested_at: string; scheduled_at: string };
};
export const getDeletionStatus = () => rpcJson<DeletionStatus>("my_deletion_status");
export const requestAccountDeletion = () => rpcWrite<{ ok: boolean; blockers?: DeletionBlocker[] }>("request_account_deletion");
export const cancelAccountDeletion = () => rpcWrite<{ ok: boolean }>("cancel_account_deletion");

export type ListingFlags = { logged_in: boolean; own: boolean; reported: boolean; owner_blocked: boolean };
export const getListingFlags = (listingId: string) => rpcJson<ListingFlags>("my_listing_flags", { p_listing: listingId });
export const reportListing = (listingId: string, reason: string, note: string | null) =>
  rpcWrite<{ ok: boolean; already?: boolean }>("report_listing", { p_listing: listingId, p_reason: reason, p_note: note });
export const blockListingOwner = (listingId: string) => rpcWrite<{ ok: boolean }>("block_listing_owner", { p_listing: listingId });
export type BlockedUser = { user_id: string; name: string; blocked_at: string };
export const getMyBlocks = () => rpcRows<BlockedUser>("my_blocks");
export const unblockUser = (userId: string) => rpcWrite<unknown>("unblock_user", { p_user: userId });

// ---- Ekspertiz talebi (siteyle aynı işlevler) ----
export type Named = { id: number; name: string };
export type ExpertisePackage = { id: string; name: string; description: string; price: number; is_default: boolean; items?: { group: string; name: string }[] };
export type ExpertiseDealer = { id: string; kind: string; name: string; city_id: number; city: string; district: string | null; address: string | null; phone: string | null };
export type DealerSlot = { at: string; free: boolean };
export type GuaranteeLink = { token: string; amount: number; status: string; disputed: boolean };

export const getPublicSettings = () => rpcJson<Record<string, unknown>>("get_public_settings");
export const listCities = () => rpcRows<Named>("list_cities");
export const listDistricts = (cityId: number) => rpcRows<Named>("list_districts", { p_city: cityId });
export const listBrands = (vehicleType: string | null = null) => rpcRows<Named>("list_brands", { p_vehicle_type: vehicleType });
export const listModels = (brandId: number, vehicleType: string | null = null) => rpcRows<Named>("list_models", { p_brand: brandId, p_vehicle_type: vehicleType });
export const listExpertisePackages = () => rpcRows<ExpertisePackage>("list_expertise_packages");
export const listExpertiseDealers = (cityId: number | null) => rpcRows<ExpertiseDealer>("list_expertise_dealers", { p_city: cityId, p_kind: null });
export const listDealerSlots = (dealerId: string, day: string) => rpcRows<DealerSlot>("list_dealer_slots", { p_dealer: dealerId, p_day: day });
export async function quoteExpertise(pkg: string, dealer: string, carCity: number, delivery: "valet" | "self"): Promise<number | null> {
  const r = await rpcJson<{ total?: number }>("quote_expertise", { p_package: pkg, p_dealer: dealer, p_car_city: carCity, p_delivery: delivery });
  return typeof r?.total === "number" ? r.total : null;
}
export type NewExpertise = {
  package: string; dealer: string; carCity: number; carDistrict: number | null; address: string;
  brand: number; model: number; year: number; km: number; plate: string;
  ownerName: string; ownerPhone: string; requesterName: string; requesterPhone: string; note: string | null;
  delivery: "valet" | "self"; appointment: string | null; ack: boolean;
};
export const createExpertiseRequest = (x: NewExpertise) => rpcWrite<string>("create_expertise_request", {
  p_package: x.package, p_dealer: x.dealer, p_car_city: x.carCity, p_car_district: x.carDistrict, p_address: x.address,
  p_brand: x.brand, p_model: x.model, p_year: x.year, p_km: x.km, p_plate: x.plate,
  p_owner_name: x.ownerName, p_owner_phone: x.ownerPhone, p_requester_name: x.requesterName, p_requester_phone: x.requesterPhone,
  p_note: x.note, p_delivery: x.delivery, p_appointment: x.appointment, p_ack: x.ack,
});
export const getGuaranteeLink = (requestId: string) => rpcJson<GuaranteeLink>("get_my_guarantee_link", { p_request: requestId });

// ---- Hesabım (aşama 1): ilanlarım, teklif, bildirim, profil (web ile aynı api işlevleri) ----
export type MyListingRow = {
  id: string; listing_no: number; kind: string; status: string; title: string | null; price: number | null;
  created_at: string; published_at: string | null; expires_at: string | null; decision_note: string | null;
};
export type ListingQuota = { year_limit: number; year_used: number; year_remaining: number; max_live: number; live_now: number; can_submit_free: boolean };
export type AuctionOfferRow = { listing_id: string; title: string | null; votes: number; expires_at: string };
export type AuctionOfferDetail = {
  listing: { id: string; title: string | null; price: number | null; public_code: string | null };
  offer: { status: string; votes: number; threshold: number; expires_at: string };
  fees: { listing_fee: number; use_package_right: boolean; account_type: string; block_amount: number; module_fee: number };
  can_accept: boolean; reason: string | null;
};
export type NotificationRow = { id: number; kind: string; title: string; body: string | null; link: string | null; created_at: string; read_at: string | null };
export type NotifyPrefs = { email_enabled: boolean; sms_enabled: boolean; email: string | null; phone: string | null; phone_verified: boolean; outbox_on: boolean };
export type CorporateInfo = { status: string; company_name?: string; short_name?: string; decision_note?: string | null };

export const getMyListings = () => rpcRows<MyListingRow>("my_listings");
export async function getListingQuota(): Promise<ListingQuota | null> {
  const q = await rpcJson<ListingQuota[] | ListingQuota>("my_listing_quota");
  return Array.isArray(q) ? q[0] ?? null : q;
}
export const getMyAuctionOffers = () => rpcRows<AuctionOfferRow>("my_auction_offers");
export const removeMyListing = async (id: string) => (await rpcWrite("remove_my_listing", { p_id: id })).error;
export const makeListingPremium = async (id: string) => (await rpcWrite("make_premium", { p_listing: id })).error;
export const getAuctionOffer = (id: string) => rpcWrite<AuctionOfferDetail>("my_auction_offer", { p_listing: id });
export const acceptAuctionOffer = async (id: string) => (await rpcWrite("accept_auction_offer", { p_listing: id })).error;
export const declineAuctionOffer = async (id: string) => (await rpcWrite("decline_auction_offer", { p_listing: id })).error;

export const getNotifications = (limit = 50) => rpcRows<NotificationRow>("my_notifications", { p_limit: limit });
export const markNotificationsRead = async (ids: number[] | null) => (await rpcWrite("mark_notifications_read", { p_ids: ids })).error;
export async function getUnreadCount(): Promise<number> {
  const n = await rpcJson<number>("unread_notification_count");
  return typeof n === "number" ? n : 0;
}
export const getNotifyPrefs = () => rpcJson<NotifyPrefs>("my_notify_prefs");
export const setNotifyPrefs = async (email: boolean, sms: boolean) => (await rpcWrite("set_notify_prefs", { p_email: email, p_sms: sms })).error;

export const getCorporateInfo = () => rpcJson<CorporateInfo>("my_corporate");
export const updateMyProfile = async (fullName: string, phone: string, cityId: number | null, districtId: number | null) =>
  (await rpcWrite("update_my_profile", { p_full_name: fullName, p_phone: phone, p_city_id: cityId, p_district_id: districtId })).error;
export const acceptConsents = async (marketing: boolean) => (await rpcWrite("accept_consents", { p_marketing: marketing })).error;
