// Supabase Auth hatalarını anlaşılır Türkçe mesaja çevirir.
type AuthLikeError = { message?: string; code?: string; status?: number } | null | undefined;

export function authMessage(error: AuthLikeError): string {
  const code = error?.code ?? "";
  const msg = (error?.message ?? "").toLowerCase();
  if (code === "invalid_credentials" || msg.includes("invalid login credentials")) return "E-posta ya da şifre hatalı.";
  if (code === "email_not_confirmed" || msg.includes("email not confirmed"))
    return "E-posta adresin henüz doğrulanmadı. Gelen kutundaki doğrulama bağlantısına tıkla.";
  if (code === "user_already_exists" || msg.includes("already registered")) return "Bu e-posta ile zaten bir üyelik var. Giriş yapmayı dene.";
  if (code === "weak_password" || msg.includes("password should")) return "Şifre yeterince güçlü değil. Daha uzun ve tahmin edilmesi zor bir şifre seç.";
  if (code === "over_email_send_rate_limit" || code === "over_request_rate_limit" || error?.status === 429 || msg.includes("rate limit"))
    return "Çok sık denedin. Biraz bekleyip tekrar dene.";
  if (code === "same_password" || msg.includes("different from the old")) return "Yeni şifre eskisinden farklı olmalı.";
  if (code === "email_address_invalid" || msg.includes("invalid email")) return "E-posta adresi geçersiz.";
  if (code === "signup_disabled") return "Yeni üyelik şu an kapalı.";
  if (msg.includes("database error saving new user")) return "Üyelik oluşturulamadı. Bilgilerini kontrol edip tekrar dene.";
  return "İşlem tamamlanamadı. Biraz sonra tekrar dene.";
}
