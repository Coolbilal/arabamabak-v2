import type { ReactNode } from "react";
import type { SocialKey } from "@/lib/api/public";

// Marka rengi + kısa simge. Resmî logolar sonra eklenebilir; adres ve görünüm ayarlardan bağımsızdır.
export const SOCIAL_META: Record<SocialKey, { label: string; color: string; glyph: ReactNode }> = {
  facebook:  { label: "Facebook",  color: "#1877F2", glyph: "f" },
  instagram: { label: "Instagram", color: "#C13584", glyph: "ig" },
  x:         { label: "X",         color: "#111111", glyph: "𝕏" },
  youtube:   { label: "YouTube",   color: "#D32F2F", glyph: "▶" },
  tiktok:    { label: "TikTok",    color: "#111111", glyph: "♪" },
  linkedin:  { label: "LinkedIn",  color: "#0A66C2", glyph: "in" },
  telegram:  { label: "Telegram",  color: "#229ED9", glyph: "✈" },
  whatsapp:  { label: "WhatsApp",  color: "#1FA855", glyph: "☎" },
};
