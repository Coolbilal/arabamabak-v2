import type { CSSProperties } from "react";
import type { Theme } from "./api/types";

// Tema değerlerini CSS değişkenlerine çevirir. Değerler sunucuda #RRGGBB olarak doğrulanmıştır.
export function themeVars(t: Theme): CSSProperties {
  return {
    "--header-bg": t.header_bg, "--header-text": t.header_text, "--navy": t.navy, "--live-btn": t.live_btn,
    "--accent": t.accent, "--hero-bg": t.hero_bg, "--table-head": t.table_head,
    "--table-head-text": t.table_head_text, "--page-bg": t.page_bg, "--footer-bg": t.footer_bg,
    "--timer-glow": t.timer_glow, "--live-color": t.live_color, "--start-color": t.start_color,
  } as CSSProperties;
}
