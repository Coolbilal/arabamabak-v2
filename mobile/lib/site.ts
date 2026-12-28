// Sitenin adresi (güvence bağlantısı gibi paylaşılan adresler için). Alan adı bağlanınca .env'e EXPO_PUBLIC_SITE_URL eklenir.
export const SITE_URL = (process.env.EXPO_PUBLIC_SITE_URL || "https://arabamabak-web.vercel.app").replace(/\/+$/, "");
