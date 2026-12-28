import { Stack } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { SafeAreaProvider } from "react-native-safe-area-context";
import { AuthProvider } from "@/lib/auth";
import { ThemeProvider, useTheme } from "@/lib/theme";

function Navigator() {
  const t = useTheme();
  return (
    <Stack
      screenOptions={{
        headerStyle: { backgroundColor: t.header_bg },
        headerTintColor: t.navy,
        headerTitleStyle: { fontWeight: "800" },
        contentStyle: { backgroundColor: t.page_bg },
      }}
    >
      <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
      <Stack.Screen name="giris" options={{ title: "Giriş yap" }} />
      <Stack.Screen name="uye-ol" options={{ title: "Üye ol" }} />
      <Stack.Screen name="ilan/[id]" options={{ title: "İlan" }} />
      <Stack.Screen name="ekspertiz-cins" options={{ title: "Ekspertiz yaptır" }} />
      <Stack.Screen name="ekspertiz" options={{ title: "Ekspertiz yaptır" }} />
      <Stack.Screen name="ilan-ver" options={{ title: "İlan ver" }} />
      <Stack.Screen name="liste" options={{ title: "İlanlar" }} />
      <Stack.Screen name="ara" options={{ title: "Arama" }} />
      <Stack.Screen name="hesabi-sil" options={{ title: "Hesabı sil" }} />
      <Stack.Screen name="engellediklerim" options={{ title: "Engellediklerim" }} />
      <Stack.Screen name="ilanlarim" options={{ title: "İlanlarım" }} />
      <Stack.Screen name="acik-artirmaya-cik" options={{ title: "Açık artırmaya çıkar" }} />
      <Stack.Screen name="bildirimler" options={{ title: "Bildirimlerim" }} />
      <Stack.Screen name="bilgilerim" options={{ title: "Hesap bilgilerim" }} />
      <Stack.Screen name="guvenlik" options={{ title: "Güvenlik" }} />
      <Stack.Screen name="ayarlar" options={{ title: "Uygulama ayarları" }} />
    </Stack>
  );
}

export default function RootLayout() {
  return (
    <SafeAreaProvider>
      <ThemeProvider>
        <AuthProvider>
          <StatusBar style="dark" />
          <Navigator />
        </AuthProvider>
      </ThemeProvider>
    </SafeAreaProvider>
  );
}
