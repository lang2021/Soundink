import { useLayoutEffect, useState } from "react";
import { Input, ToolbarButton } from "./components/ui";
import { MinusIcon, PlusIcon } from "./components/icons";
import { FormatBar } from "./FormatBar";

export type TypographyState = { size: number; dark: boolean; active: string[]; entry: string };

export function Typography({ state, post }: { state: TypographyState; post: (event: object) => void }) {
  const [draft, setDraft] = useState<string | null>(null);
  useLayoutEffect(() => {
    document.documentElement.classList.toggle("dark", state.dark);
    setDraft(null);
  }, [state.dark, state.entry]);
  function change(value: number) {
    if (Number.isFinite(value)) post({ action: "size", value: Math.min(24, Math.max(12, Math.round(value))) });
  }
  function step(up: boolean) {
    const Icon = up ? PlusIcon : MinusIcon;
    const label = up ? "增大字号" : "减小字号";
    return <ToolbarButton tabIndex={0} aria-label={label} disabled={up ? state.size >= 24 : state.size <= 12}
                          onClick={() => change(state.size + (up ? 1 : -1))}
                          className="disabled:opacity-30">
      <span title={label} className="flex size-full items-center justify-center"><Icon className="size-3.5"/></span>
    </ToolbarButton>;
  }
  return <FormatBar key={state.entry} active={state.active}
                    send={event => post({ action: "format", entry: state.entry, ...event })}>
    <div className="size-control" role="group" aria-label="正文字号">
      {step(false)}
      <Input type="number" aria-label="字号" title="字号（12–24 pt）" id="size" min={12} max={24}
             value={draft ?? state.size}
             onFocus={e => e.currentTarget.select()}
             onChange={e => setDraft(e.target.value)}
             onBlur={e => { change(e.target.valueAsNumber); setDraft(null); }}
             onKeyDown={e => {
               if (e.key === "Enter") e.currentTarget.blur();
               if (e.key === "Escape") { e.currentTarget.value = String(state.size); e.currentTarget.blur(); }
             }}
             className="h-7 border-0 bg-transparent p-0 text-center text-[13px] tabular-nums hover:bg-bg-muted [&::-webkit-inner-spin-button]:appearance-none"/>
      {step(true)}
    </div>
  </FormatBar>;
}
