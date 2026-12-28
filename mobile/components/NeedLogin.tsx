import { router } from "expo-router";
import { ScrollView, StyleSheet, Text } from "react-native";
import { Button, Card } from "@/components/ui";

// Giriş gerektiren Hesabım ekranlarında oturum yoksa gösterilir.
export function NeedLogin({ text }: { text: string }) {
  return (
    <ScrollView contentContainerStyle={{ padding: 16 }}>
      <Card>
        <Text style={s.p}>{text}</Text>
        <Button title="Giriş yap" onPress={() => router.push("/giris")} />
      </Card>
    </ScrollView>
  );
}

const s = StyleSheet.create({ p: { fontSize: 15, color: "#374151", marginBottom: 8, lineHeight: 21 } });
