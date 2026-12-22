import type { ReactNode } from "react";

export function Msg({ kind, children }: { kind: "ok" | "err" | "info"; children: ReactNode }) {
  return <p className={"msg msg-" + kind} role={kind === "err" ? "alert" : "status"}>{children}</p>;
}
export function PageHead({ title, sub, right }: { title: string; sub?: string; right?: ReactNode }) {
  return (
    <header className="pagehead">
      <div><h1>{title}</h1>{sub && <p className="sub">{sub}</p>}</div>
      {right && <div>{right}</div>}
    </header>
  );
}
export const fmtDate = (s: string | null | undefined) =>
  s ? new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit", second: "2-digit" }).format(new Date(s)) : "-";
