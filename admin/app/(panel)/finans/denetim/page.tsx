"use client";
import AuditBoard from "@/components/AuditBoard";

export default function FinanceAudit() {
  return <AuditBoard financeOnly title="Finans denetim kaydı" sub="Dekont isteme/yükleme/indirme, finans raporu görme ve CSV indirme, güvence işaretleri, IBAN görüntüleme ve cüzdan düzeltmeleri. Kayıtlar silinemez." />;
}
