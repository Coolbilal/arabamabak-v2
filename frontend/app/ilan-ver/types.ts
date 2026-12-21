import type { Draft, PublicSettings, Sb } from "@/lib/listing/api";

// Her adımın aldığı ortak bilgi
export type Ctx = {
  sb: Sb;
  d: Draft;
  settings: PublicSettings;
  patch: (p: Partial<Draft>) => void;
  reload: () => Promise<void>;   // sunucudaki taslağı yeniden okur
  next: () => void;
  back: () => void;
  goto: (step: number) => void;
};
