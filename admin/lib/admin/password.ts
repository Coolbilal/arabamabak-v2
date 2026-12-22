// Şifre kuralı: en az 12 karakter, en az bir harf ve bir rakam, kullanıcı adına eşit olamaz.
export function checkPassword(pw: string, username?: string): string | null {
  if (pw.length < 12) return "Şifre en az 12 karakter olmalı.";
  if (!/[A-Za-zÇĞİÖŞÜçğıöşü]/.test(pw) || !/[0-9]/.test(pw)) return "Şifre en az bir harf ve bir rakam içermeli.";
  if (username && pw.toLowerCase().includes(username.toLowerCase())) return "Şifre kullanıcı adını içermemeli.";
  return null;
}

// Geçici şifre üretici (karışabilen karakterler yok). Tarayıcının güvenli rastgele üreticisini kullanır.
export function generatePassword(length = 16): string {
  const chars = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const buf = new Uint32Array(length);
  crypto.getRandomValues(buf);
  let out = Array.from(buf, (n) => chars[n % chars.length]).join("");
  if (!/[0-9]/.test(out)) out = out.slice(0, -1) + "7";
  if (!/[a-z]/.test(out)) out = "k" + out.slice(1);
  return out;
}
