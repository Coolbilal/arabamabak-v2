// Tarayıcıdaki ön denetimler (kolaylık içindir). Asıl denetim her zaman veritabanı işlevlerindedir.

// Telefon: +905XXXXXXXXX biçimine çevirir, geçersizse null. (Veritabanındaki core.normalize_phone ile aynı kural)
export function normalizePhone(input: string): string | null {
  const s = input.replace(/[^0-9]/g, "");
  if (/^905[0-9]{9}$/.test(s)) return "+" + s;
  if (/^05[0-9]{9}$/.test(s)) return "+9" + s;
  if (/^5[0-9]{9}$/.test(s)) return "+90" + s;
  if (/^00905[0-9]{9}$/.test(s)) return "+" + s.slice(2);
  return null;
}

// T.C. kimlik numarası algoritması
export function validTc(tc: string): boolean {
  if (!/^[1-9][0-9]{10}$/.test(tc)) return false;
  const d = tc.split("").map(Number);
  const odd = d[0] + d[2] + d[4] + d[6] + d[8];
  const even = d[1] + d[3] + d[5] + d[7];
  const d10 = (((odd * 7 - even) % 10) + 10) % 10;
  const d11 = d.slice(0, 10).reduce((a, b) => a + b, 0) % 10;
  return d[9] === d10 && d[10] === d11;
}

// Şifre: en az 8 karakter, en az bir harf ve bir rakam
export function passwordProblem(p: string): string | null {
  if (p.length < 8) return "Şifre en az 8 karakter olmalı.";
  if (!/[A-Za-zÇĞİÖŞÜçğıöşü]/.test(p) || !/[0-9]/.test(p)) return "Şifre en az bir harf ve bir rakam içermeli.";
  return null;
}

export const validEmail = (e: string) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(e.trim());

// Yönlendirme adresi yalnızca bu sitenin içinde olabilir (açık yönlendirme saldırısını önler)
export function safeNext(next: string | null | undefined, fallback = "/hesabim"): string {
  if (!next || !next.startsWith("/") || next.startsWith("//") || next.includes("\\")) return fallback;
  return next;
}
