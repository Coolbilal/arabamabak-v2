import AsyncStorage from "@react-native-async-storage/async-storage";

// Bu cihaza özel tercihler (hesaba yazılmaz). Web'deki "ab.sound" tercihinin uygulamadaki karşılığı: teklif geçilince titreşim.
const KEY_VIBRATE = "ab.vibrate";

// Varsayılan AÇIK (eskiden de titriyordu); yalnızca kullanıcı kapattıysa "0" yazılıdır.
export async function getVibrate(): Promise<boolean> {
  try { return (await AsyncStorage.getItem(KEY_VIBRATE)) !== "0"; } catch { return true; }
}
export async function setVibrate(on: boolean): Promise<void> {
  try { await AsyncStorage.setItem(KEY_VIBRATE, on ? "1" : "0"); } catch { /* yok say */ }
}
