// Sözleşme metinleri için güvenli zengin metin (HTML).
// İzin listesi dışındaki her şey atılır; yalnızca tarayıcıda çalışır (DOMParser gerekir).
// Aynı dosya admin/lib/admin/richtext.ts içinde de durur: ikisini birlikte değiştir.

const ALLOWED = new Set(["p", "br", "strong", "b", "em", "i", "u", "s", "strike", "h2", "h3", "h4", "ul", "ol", "li", "blockquote", "a", "hr", "span", "div"]);
const DROP = new Set(["script", "style", "iframe", "object", "embed", "link", "meta", "head", "title", "template", "noscript", "svg", "math", "form", "input", "button", "textarea", "select", "img", "video", "audio", "canvas", "base"]);
const MAP: Record<string, string> = { h1: "h2", h5: "h4", h6: "h4" };
const COLOR = /^(#[0-9a-f]{3,8}|rgba?\(\s*\d{1,3}\s*,\s*\d{1,3}\s*,\s*\d{1,3}\s*(,\s*[01]?(\.\d+)?\s*)?\))$/i;
const ALIGN = new Set(["left", "right", "center", "justify"]);
const MAX = 500_000;

export function looksHtml(s: string): boolean {
  return /<\/?(p|div|br|hr|h[1-6]|ul|ol|li|strong|b|em|i|u|s|span|blockquote|a)\b/i.test(s);
}

export function escapeHtml(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

// Eski düz yazı sürümleri: boş satırlar paragraf, tek satır sonları <br> olur
export function plainToHtml(s: string): string {
  return s.split(/\n{2,}/).map((p) => `<p>${escapeHtml(p).replace(/\n/g, "<br>")}</p>`).join("");
}

function safeStyle(el: Element): string {
  const raw = el.getAttribute("style");
  if (!raw) return "";
  const out: string[] = [];
  for (const part of raw.split(";")) {
    const i = part.indexOf(":");
    if (i < 0) continue;
    const k = part.slice(0, i).trim().toLowerCase();
    const v = part.slice(i + 1).trim().toLowerCase();
    if ((k === "color" || k === "background-color") && COLOR.test(v)) out.push(`${k}:${v}`);
    else if (k === "text-align" && ALIGN.has(v)) out.push(`${k}:${v}`);
  }
  return out.join(";");
}

function walk(src: Node, dst: Node, doc: Document) {
  src.childNodes.forEach((n) => {
    if (n.nodeType === 3) { dst.appendChild(doc.createTextNode(n.nodeValue ?? "")); return; }
    if (n.nodeType !== 1) return;
    const el = n as Element;
    const raw = el.tagName.toLowerCase();
    if (DROP.has(raw)) return;
    const tag = MAP[raw] ?? raw;
    if (!ALLOWED.has(tag)) { walk(el, dst, doc); return; }
    const style = tag === "a" ? "" : safeStyle(el);
    if (tag === "span" && !style) { walk(el, dst, doc); return; }
    const c = doc.createElement(tag);
    if (tag === "a") {
      const href = (el.getAttribute("href") ?? "").trim();
      if (!/^(https?:\/\/|mailto:|tel:|\/(?!\/))/i.test(href)) { walk(el, dst, doc); return; }
      c.setAttribute("href", href);
      c.setAttribute("target", "_blank");
      c.setAttribute("rel", "noopener noreferrer");
    } else if (style) {
      c.setAttribute("style", style);
    }
    walk(el, c, doc);
    dst.appendChild(c);
  });
}

export function sanitizeHtml(html: string): string {
  if (typeof DOMParser === "undefined" || !html) return "";
  const doc = new DOMParser().parseFromString(html.slice(0, MAX), "text/html");
  const out = doc.createElement("div");
  walk(doc.body, out, doc);
  return out.innerHTML;
}

// Düz yazı da, HTML de güvenli HTML olarak döner
export function toSafeHtml(body: string): string {
  return sanitizeHtml(looksHtml(body) ? body : plainToHtml(body));
}

// Editör boşken ("<p><br></p>" gibi) true
export function isEmptyHtml(html: string): boolean {
  if (typeof DOMParser === "undefined") return !html.trim();
  const doc = new DOMParser().parseFromString(html, "text/html");
  return !(doc.body.textContent ?? "").trim() && !doc.body.querySelector("hr");
}
