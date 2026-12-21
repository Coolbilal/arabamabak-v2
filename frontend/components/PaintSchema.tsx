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
  const [active, setActive] = useState<PartId | null>(null);
  const editable = !!onChange;
  const set = (p: PartId, s: PartStatus) => onChange?.({ ...value, [p]: s });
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
                className={"paint-part" + (active === p ? " on" : "") + (editable ? " ed" : "")}
                role={editable ? "button" : undefined} tabIndex={editable ? 0 : undefined}
                aria-label={`${PART_LABEL[p]}: ${STATUS_LABEL[value[p]]}`}
                onClick={() => editable && setActive(p)}
                onKeyDown={(e) => { if (editable && (e.key === "Enter" || e.key === " ")) { e.preventDefault(); setActive(p); } }}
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
          <p className="paint-hint">
            {active ? <>Seçili parça: <strong>{PART_LABEL[active]}</strong></> : "Durumunu değiştirmek için çizimde bir parçaya dokun."}
          </p>
          <div className="paint-btns">
            {STATUS_IDS.map((s) => (
              <button
                key={s} type="button" disabled={!active}
                className={"pb" + (active && value[active] === s ? " on" : "")}
                onClick={() => active && set(active, s)}
              >
                <i style={{ background: STATUS_COLOR[s] }} />{STATUS_LABEL[s]}
              </button>
            ))}
          </div>
          <details className="paint-list">
            <summary>Liste olarak düzenle</summary>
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
