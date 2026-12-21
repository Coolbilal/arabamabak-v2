"use client";
import { useState } from "react";
import {
  DEFAULT_PAINT_SCHEMA, PART_IDS, PART_LABEL, STATUS_COLOR, STATUS_IDS, STATUS_LABEL,
  type PaintSchema as Schema, type PartId, type PartStatus,
} from "@/lib/paint/schema";

type Props = {
  value: Record<PartId, PartStatus>;
  onChange?: (next: Record<PartId, PartStatus>) => void; // verilmezse yalnızca gösterir
  schema?: Schema;
};

// Boya ve değişen şeması. Parçaya dokun, altından durumunu seç. Liste olarak da düzenlenebilir.
export default function PaintSchema({ value, onChange, schema = DEFAULT_PAINT_SCHEMA }: Props) {
  const [last, setLast] = useState<PartId | null>(null);
  const editable = !!onChange;
  const set = (p: PartId, s: PartStatus) => onChange?.({ ...value, [p]: s });
  // Her dokunuşta bir sonraki duruma geçer: Orijinal → Lokal boyalı → Boyalı → Değişen → Orijinal
  const cycle = (p: PartId) => {
    const nxt = STATUS_IDS[(STATUS_IDS.indexOf(value[p]) + 1) % STATUS_IDS.length];
    set(p, nxt); setLast(p);
  };
  const pat = "wm-" + schema.watermark.replace(/[^a-z0-9]/gi, "");

  return (
    <div className="paint">
      <div className="paint-fig">
        <svg viewBox={schema.viewBox} role="group" aria-label="Araç boya ve değişen şeması">
          <defs>
            <pattern id={pat} width="120" height="80" patternUnits="userSpaceOnUse" patternTransform="rotate(-28)">
              <text x="4" y="44" fontSize="11" fontWeight="700" fill="#14295A" fillOpacity=".10">{schema.watermark}</text>
            </pattern>
          </defs>
          {schema.decor.map((d, i) => (
            <path key={i} d={d.d} fill={d.fill} stroke={d.stroke ?? "#4a4a4a"} strokeWidth={1} pointerEvents="none" />
          ))}
          <g stroke="#4a4a4a" strokeWidth={2} strokeLinejoin="round">
            {PART_IDS.map((p) => (
              <path
                key={p} d={schema.parts[p]} fill={STATUS_COLOR[value[p]]}
                className={"paint-part" + (last === p ? " on" : "") + (editable ? " ed" : "")}
                role={editable ? "button" : undefined} tabIndex={editable ? 0 : undefined}
                aria-label={`${PART_LABEL[p]}: ${STATUS_LABEL[value[p]]}`}
                onClick={() => editable && cycle(p)}
                onKeyDown={(e) => { if (editable && (e.key === "Enter" || e.key === " ")) { e.preventDefault(); cycle(p); } }}
              />
            ))}
          </g>
          <rect width="100%" height="100%" fill={`url(#${pat})`} pointerEvents="none" />
        </svg>
        <div className="paint-legend">
          {STATUS_IDS.map((s) => (
            <span key={s}><i style={{ background: STATUS_COLOR[s] }} />{STATUS_LABEL[s]}</span>
          ))}
        </div>
      </div>

      {editable && (
        <div className="paint-side">
          <p className="paint-hint" aria-live="polite">
            {last ? <><strong>{PART_LABEL[last]}</strong>: {STATUS_LABEL[value[last]]}</> : "Çizimde bir parçaya dokun. Her dokunuşta durum değişir."}
          </p>
          <p className="paint-steps">Orijinal → Lokal boyalı → Boyalı → Değişen → Orijinal. Dokunmadığın parça orijinal sayılır.</p>
          <details className="paint-list">
            <summary>Elle seç (liste)</summary>
            {PART_IDS.map((p) => (
              <label key={p} className="paint-row">
                <span>{PART_LABEL[p]}</span>
                <select value={value[p]} onChange={(e) => set(p, e.target.value as PartStatus)}>
                  {STATUS_IDS.map((s) => <option key={s} value={s}>{STATUS_LABEL[s]}</option>)}
                </select>
              </label>
            ))}
          </details>
          <button type="button" className="linkbtn" onClick={() => onChange?.(Object.fromEntries(PART_IDS.map((p) => [p, "original"])) as Record<PartId, PartStatus>)}>
            Hepsini orijinal yap
          </button>
        </div>
      )}
    </div>
  );
}
