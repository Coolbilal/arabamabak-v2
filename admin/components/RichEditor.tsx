"use client";
import { useCallback, useEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { escapeHtml, isEmptyHtml, plainToHtml, sanitizeHtml, toSafeHtml, looksHtml } from "@/lib/admin/richtext";

// Biçimli metin gösterimi (sitedeki sözleşme penceresiyle aynı görünüm)
export function RichView({ body, style }: { body: string; style?: CSSProperties }) {
  const [html, setHtml] = useState("");
  useEffect(() => { setHtml(toSafeHtml(body)); }, [body]);
  return <div className="lg-body" style={style} dangerouslySetInnerHTML={{ __html: html }} />;
}

const TEXT_COLORS = ["#000000", "#14295A", "#B3261E", "#1B7F3B", "#6B6B6B"];
const MARKS = ["#FFF176", "#FFD54F", "#FFAB91", "#A5D6A7", "#90CAF9"];

function exec(cmd: string, val?: string) {
  document.execCommand(cmd, false, val);
}

function Btn({ title, onClick, active, children }: { title: string; onClick: () => void; active?: boolean; children: ReactNode }) {
  return (
    <button type="button" className={"rte-b" + (active ? " on" : "")} title={title} aria-label={title}
      onMouseDown={(e) => e.preventDefault()} onClick={onClick}>{children}</button>
  );
}

// Zengin metin editörü: kalın, italik, başlık, liste, renk, vurgu, önemli kutu, bağlantı.
// value yalnızca ilk yüklemede okunur (editör kendi içeriğini yönetir); `resetKey` değişirse yeniden yüklenir.
export function RichEditor({ value, onChange, disabled, resetKey, minHeight = 320 }: {
  value: string; onChange: (html: string) => void; disabled?: boolean; resetKey?: string | number; minHeight?: number;
}) {
  const ref = useRef<HTMLDivElement | null>(null);
  const saved = useRef<Range | null>(null);
  const [linkOpen, setLinkOpen] = useState(false);
  const [url, setUrl] = useState("https://");
  const [, bump] = useState(0);
  const [notice, setNotice] = useState<string | null>(null);

  useEffect(() => {
    if (!ref.current) return;
    ref.current.innerHTML = toSafeHtml(value ?? "");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [resetKey]);

  const emit = useCallback(() => {
    if (!ref.current) return;
    const html = ref.current.innerHTML;
    onChange(isEmptyHtml(html) ? "" : sanitizeHtml(html));
  }, [onChange]);

  const run = (cmd: string, val?: string) => {
    ref.current?.focus();
    exec("styleWithCSS", "true");
    exec(cmd, val);
    emit();
    bump((n) => n + 1);
  };

  const inBlock = (tag: string) => {
    const sel = window.getSelection();
    let n: Node | null = sel?.anchorNode ?? null;
    while (n && n !== ref.current) {
      if (n.nodeType === 1 && (n as Element).tagName.toLowerCase() === tag) return true;
      n = n.parentNode;
    }
    return false;
  };
  const block = (tag: string) => run("formatBlock", inBlock(tag) ? "<p>" : `<${tag}>`);

  const onFocus = () => { exec("defaultParagraphSeparator", "p"); };

  function onPaste(e: { preventDefault(): void; clipboardData: DataTransfer }) {
    e.preventDefault();
    const h = e.clipboardData.getData("text/html");
    const t = e.clipboardData.getData("text/plain");
    let out = h ? sanitizeHtml(h) : looksHtml(t) ? escapeHtml(t) : escapeHtml(t).replace(/\r?\n/g, "<br>");
    setNotice(null);
    if (h && t.trim()) {
      // Biçimli yapıştırmada yazı kaybolduysa düz yazıyı kullan (biçim gider, yazı kalır)
      const len = (x: string) => x.replace(/\s+/g, "").length;
      const kept = len(new DOMParser().parseFromString(out, "text/html").body.textContent ?? "");
      if (kept < len(t) * 0.9) {
        out = plainToHtml(t);
        setNotice("Yapıştırdığın metnin biçimi desteklenmediği için düz yazı olarak eklendi. Başlık, kalın gibi biçimleri araç çubuğundan verebilirsin.");
      }
    }
    exec("insertHTML", out);
    emit();
  }

  function openLink() {
    const sel = window.getSelection();
    saved.current = sel && sel.rangeCount ? sel.getRangeAt(0).cloneRange() : null;
    setLinkOpen(true);
  }
  function applyLink() {
    const u = url.trim();
    setLinkOpen(false);
    if (!/^(https?:\/\/|mailto:|tel:|\/)/i.test(u) || u === "https://") return;
    ref.current?.focus();
    const sel = window.getSelection();
    if (saved.current && sel) { sel.removeAllRanges(); sel.addRange(saved.current); }
    if (sel && sel.isCollapsed) exec("insertHTML", `<a href="${escapeHtml(u).replace(/"/g, "&quot;")}">${escapeHtml(u)}</a>`);
    else exec("createLink", u);
    emit();
  }

  const off = !!disabled;
  return (
    <div className="rte">
      {!off && (
        <div className="rte-bar" role="toolbar" aria-label="Biçimlendirme">
          <div className="rte-g">
            <Btn title="Geri al" onClick={() => run("undo")}>↶</Btn>
            <Btn title="İleri al" onClick={() => run("redo")}>↷</Btn>
          </div>
          <div className="rte-g">
            <Btn title="Büyük başlık" onClick={() => block("h2")}><b>H1</b></Btn>
            <Btn title="Alt başlık" onClick={() => block("h3")}><b>H2</b></Btn>
            <Btn title="Normal paragraf" onClick={() => run("formatBlock", "<p>")}>¶</Btn>
          </div>
          <div className="rte-g">
            <Btn title="Kalın (Ctrl+B)" onClick={() => run("bold")}><b>B</b></Btn>
            <Btn title="İtalik (Ctrl+I)" onClick={() => run("italic")}><i>I</i></Btn>
            <Btn title="Altı çizili (Ctrl+U)" onClick={() => run("underline")}><u>U</u></Btn>
            <Btn title="Üstü çizili" onClick={() => run("strikeThrough")}><s>S</s></Btn>
          </div>
          <div className="rte-g" title="Yazı rengi">
            <span className="rte-l">Renk</span>
            {TEXT_COLORS.map((c) => (
              <button key={c} type="button" className="rte-sw" style={{ background: c }} title={`Yazı rengi ${c}`} aria-label={`Yazı rengi ${c}`}
                onMouseDown={(e) => e.preventDefault()} onClick={() => run("foreColor", c)} />
            ))}
            <label className="rte-pick" title="Başka renk seç" onMouseDown={() => { const s = window.getSelection(); saved.current = s && s.rangeCount ? s.getRangeAt(0).cloneRange() : null; }}>
              <input type="color" defaultValue="#14295A" onChange={(e) => {
                const s = window.getSelection();
                if (saved.current && s) { ref.current?.focus(); s.removeAllRanges(); s.addRange(saved.current); }
                run("foreColor", e.target.value);
              }} />
            </label>
          </div>
          <div className="rte-g" title="Vurgu (fosforlu kalem)">
            <span className="rte-l">Vurgu</span>
            {MARKS.map((c) => (
              <button key={c} type="button" className="rte-sw" style={{ background: c }} title={`Vurgu ${c}`} aria-label={`Vurgu ${c}`}
                onMouseDown={(e) => e.preventDefault()} onClick={() => run("hiliteColor", c)} />
            ))}
            <Btn title="Vurguyu kaldır" onClick={() => run("hiliteColor", "transparent")}>⌫</Btn>
          </div>
          <div className="rte-g">
            <Btn title="Madde işaretli liste" onClick={() => run("insertUnorderedList")}>• ≡</Btn>
            <Btn title="Numaralı liste" onClick={() => run("insertOrderedList")}>1. ≡</Btn>
            <Btn title="Önemli kutu (sarı çerçeveli)" onClick={() => block("blockquote")}>❝ Önemli</Btn>
          </div>
          <div className="rte-g">
            <Btn title="Sola yasla" onClick={() => run("justifyLeft")}>⯇</Btn>
            <Btn title="Ortala" onClick={() => run("justifyCenter")}>≡</Btn>
            <Btn title="Sağa yasla" onClick={() => run("justifyRight")}>⯈</Btn>
            <Btn title="İki yana yasla" onClick={() => run("justifyFull")}>☰</Btn>
          </div>
          <div className="rte-g">
            <Btn title="Bağlantı ekle" onClick={openLink}>🔗</Btn>
            <Btn title="Bağlantıyı kaldır" onClick={() => run("unlink")}>⛓︎✕</Btn>
            <Btn title="Ayırıcı çizgi" onClick={() => run("insertHorizontalRule")}>―</Btn>
            <Btn title="Biçimi temizle" onClick={() => run("removeFormat")}>Tx</Btn>
          </div>
        </div>
      )}
      {linkOpen && (
        <div className="rte-link">
          <input value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://..." aria-label="Bağlantı adresi"
            onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); applyLink(); } }} autoFocus />
          <button type="button" className="btn btn-p" onClick={applyLink}>Ekle</button>
          <button type="button" className="btn btn-o" onClick={() => setLinkOpen(false)}>Vazgeç</button>
          <small className="mute">Önce bağlantı yapılacak yazıyı seç. https://, mailto: ya da tel: ile başlamalı.</small>
        </div>
      )}
      {notice && <p className="msg msg-info" role="status" style={{ margin: 0, borderRadius: 0 }}>{notice} <button type="button" className="lnk" onClick={() => setNotice(null)}>Tamam</button></p>}
      <div ref={ref} className="rte-area lg-body" contentEditable={!off} suppressContentEditableWarning spellCheck lang="tr"
        style={{ minHeight }} onInput={emit} onBlur={emit} onFocus={onFocus} onPaste={onPaste} onKeyUp={() => bump((n) => n + 1)}
        data-placeholder="Sözleşme metnini buraya yaz ya da yapıştır. Word veya web sayfasından yapıştırırsan biçim korunur, zararlı kısımlar temizlenir." />
    </div>
  );
}
