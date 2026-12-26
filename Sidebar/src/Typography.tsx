import { useLayoutEffect, useState, type ReactNode } from "react";
import { Button, ToolbarButton, Input, Select, TooltipProvider } from "./components/ui";
import { MinusIcon, PlusIcon } from "./components/icons";

import { FormatBar } from "./FormatBar";

// Adapted from Scratch's EditorSettingsSection. The native editor owns all settings.
type Settings = {
  family: "system-sans" | "serif" | "monospace";
  chinese: string;
  size: number;
  weight: number;
  lineHeight: number;
  direction: "auto" | "ltr" | "rtl";
  width: "narrow" | "normal" | "wide" | "full" | "custom";
  customWidth: number;
  zoom: number;
};
export type TypographyState = {
  settings: Settings;
  dark: boolean;
  active: string[];
  editable: boolean;
  entry: string;
  fonts: { name: string; label: string }[];
};
const families = [["system-sans", "无衬线"], ["serif", "衬线"], ["monospace", "等宽"]];
const weights = [["500", "中等"], ["600", "半粗"], ["700", "粗体"], ["800", "特粗"]];
const directions = [["auto", "自动"], ["ltr", "从左到右"], ["rtl", "从右到左"]];
const widths = [["narrow", "窄"], ["normal", "标准"], ["wide", "宽"], ["full", "全宽"], ["custom", "自定义"]];

type NumberKey = "size" | "lineHeight" | "customWidth" | "zoom";
function Numeric({ id, label, min, max, step, value, unit, change }: {
  id: NumberKey; label: string; min: number; max: number; step: number;
  value: number; unit: string; change: (key: NumberKey, value: number) => void;
}) {
  const [draft, setDraft] = useState<string | null>(null);
  const commit = (number: number) => {
    if (Number.isFinite(number)) change(id, Math.min(max, Math.max(min, number)));
  };
  return <Row id={id} label={label}>
    <div className="numeric">
      <ToolbarButton tabIndex={0} title={"减小" + label}
                  onClick={() => commit(value - step)} disabled={value <= min}>
        <MinusIcon className="size-3.5"/>
      </ToolbarButton>
      <div className="relative min-w-0 grow">
        <Input id={id} aria-label={label} type="number" min={min} max={max} step={step}
               value={draft ?? (step < 1 ? value.toFixed(1) : value)}
               onFocus={e => e.target.select()}
               onChange={e => {
                 setDraft(e.target.value);
                 const n = e.target.valueAsNumber;
                 if (n >= min && n <= max) commit(n);
               }}
               onKeyDown={e => {
                 if (e.nativeEvent.isComposing) return;
                 if (e.key === "Enter") e.currentTarget.blur();
               }}
               onBlur={e => { commit(e.currentTarget.valueAsNumber); setDraft(null); }}
               className="h-7 text-center tabular-nums pl-0 pr-3 py-0 text-[13px] border-0 bg-transparent hover:bg-bg-muted [&::-webkit-inner-spin-button]:appearance-none [&::-webkit-outer-spin-button]:appearance-none"/>
        {unit && <span className="unit">{unit}</span>}
      </div>
      <ToolbarButton tabIndex={0} title={"增大" + label}
                  onClick={() => commit(value + step)} disabled={value >= max}>
        <PlusIcon className="size-3.5"/>
      </ToolbarButton>
    </div>
  </Row>;
}

function Row({ id, label, children }: { id: string; label: string; children: ReactNode }) {
  return <div className="setting"><label htmlFor={id}>{label}</label>{children}</div>;
}

export function Typography({ state, post }: { state: TypographyState; post: (event: object) => void }) {
  const { dark, fonts, settings: s } = state;
  useLayoutEffect(() => {
    document.documentElement.classList.toggle("dark", dark);
  }, [dark]);
  const change = (key: keyof Settings, value: string | number) => post({ action: "set", key, value });
  function select(id: keyof Settings, label: string, options: string[][]) {
    return <Row id={id} label={label}><Select title={label} aria-label={label}
              id={id} value={s[id]}
              onChange={e => change(id, id === "weight" ? Number(e.target.value) : e.target.value)}>
        {options.map(([value, text]) => <option key={value} value={value}>{text}</option>)}
    </Select></Row>;
  }
  if (state.editable) {
    return <TooltipProvider>
      <FormatBar key={state.entry} active={state.active}
                 send={event => post({ action: "format", entry: state.entry, ...event })}/>
    </TooltipProvider>;
  }
  return <TooltipProvider>
    <section className="reading" aria-label="正文排版" onContextMenu={e => e.preventDefault()}>
      <header className="flex items-center justify-between">
        <strong>正文排版</strong>
        <Button size="xs" variant="ghost" onClick={() => post({ action: "reset" })}>恢复默认</Button>
      </header>
      {select("width", "正文宽度", widths)}
      {s.width === "custom" && <Numeric id="customWidth" label="自定义宽度" value={s.customWidth}
                                       min={480} max={3840} step={10} unit="pt" change={change}/>}
      {select("family", "基础字体", families)}
      <Row id="chinese" label="中文字体">
        <Select id="chinese" value={s.chinese} onChange={e => change("chinese", e.target.value)}>
          <option value="">系统默认</option>
          {s.chinese && !fonts.some(f => f.name === s.chinese) &&
            <option disabled value={s.chinese}>{s.chinese}（不可用）</option>}
          {fonts.map(f => <option key={f.name} value={f.name}>{f.label}</option>)}
        </Select>
      </Row>
      <Numeric id="size" label="字号" min={12} max={24} step={1} value={s.size} unit="pt" change={change}/>
      {select("weight", "标题字重", weights.filter(([v]) => !(s.family === "monospace" && v === "500")))}
      <Numeric id="lineHeight" label="行距" min={1} max={2.5} step={0.1} value={s.lineHeight} unit="倍" change={change}/>
      {select("direction", "文字方向", directions)}
      <Numeric id="zoom" label="正文缩放" min={70} max={150} step={5} value={s.zoom} unit="%" change={change}/>
    </section>
  </TooltipProvider>;
}
