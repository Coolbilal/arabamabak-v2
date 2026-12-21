"use client";
import { useEffect, useState } from "react";

// İlanı paylaş: WhatsApp, Facebook, X, Telegram, e-posta, bağlantıyı kopyala (telefonda sistem paylaşımı da var)
export default function ShareBar({ title }: { title: string }) {
  const [url, setUrl] = useState("");
  const [copied, setCopied] = useState(false);
  const [native, setNative] = useState(false);

  useEffect(() => {
    // Adres çubuğundaki adres; arama süzgeci gibi ek parçalar atılır
    setUrl(window.location.origin + window.location.pathname);
    setNative(typeof navigator !== "undefined" && typeof navigator.share === "function");
  }, []);

  if (!url) return null;
  const u = encodeURIComponent(url), t = encodeURIComponent(title);
  const items: { label: string; href: string; color: string; glyph: string }[] = [
    { label: "WhatsApp", href: `https://wa.me/?text=${t}%20${u}`, color: "#1FA855", glyph: "☎" },
    { label: "Facebook", href: `https://www.facebook.com/sharer/sharer.php?u=${u}`, color: "#1877F2", glyph: "f" },
    { label: "X", href: `https://twitter.com/intent/tweet?text=${t}&url=${u}`, color: "#111111", glyph: "𝕏" },
    { label: "Telegram", href: `https://t.me/share/url?url=${u}&text=${t}`, color: "#229ED9", glyph: "✈" },
    { label: "E-posta", href: `mailto:?subject=${t}&body=${u}`, color: "#5B5F66", glyph: "✉" },
  ];

  async function copy() {
    try { await navigator.clipboard.writeText(url); setCopied(true); setTimeout(() => setCopied(false), 2000); }
    catch { window.prompt("Bağlantıyı kopyala:", url); }
  }
  async function share() {
    try { await navigator.share({ title, url }); } catch { /* vazgeçti */ }
  }

  return (
    <div className="shr" role="group" aria-label="İlanı paylaş">
      <span>Paylaş:</span>
      {items.map((i) => (
        <a key={i.label} href={i.href} target="_blank" rel="noopener noreferrer" className="soc-i" style={{ background: i.color }} aria-label={`${i.label} ile paylaş`} title={i.label}>{i.glyph}</a>
      ))}
      <button type="button" className="shr-b" onClick={copy}>{copied ? "Kopyalandı ✓" : "Bağlantıyı kopyala"}</button>
      {native && <button type="button" className="shr-b" onClick={share}>Diğer…</button>}
    </div>
  );
}
