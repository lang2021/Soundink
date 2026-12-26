import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { ArrowLeftIcon, MinusIcon, PlusIcon, FolderIcon, IntegrationsIcon, SwatchIcon, KeyboardIcon, InfoIcon } from "./components/icons";
import { Button, IconButton, Input, ToolbarButton, Select, TooltipProvider } from "./components/ui";

// Adapted from Scratch SettingsPage. The native host owns all preferences and file actions.
const tabs = [
  ["转录模型", IntegrationsIcon], ["日记文件夹", FolderIcon], ["外观", SwatchIcon],
  ["快捷键", KeyboardIcon], ["关于", InfoIcon]
] as const;
const shortcuts = [["打开或关闭设置", "⌘ ,"], ["显示或隐藏侧栏", "⌘ \\"], ["搜索全部日记", "⇧ ⌘ F"],
  ["篇内查找", "⌘ F"], ["查找与替换", "⌥ ⌘ F"], ["切换 Markdown 源码", "⇧ ⌘ M"], ["复制纯文本", "⇧ ⌘ C"], ["保存", "⌘ S"], ["撤销", "⌘ Z"]];
export type SettingsState = {
  engine: string; engines: string[]; dark: boolean; theme: string; themes: string[];
  waveform: string; waveforms: string[];
  size: number; letterSpacing: number;
  scratch: boolean; version: string; folder: string;
};

function PointControl({ id, label, value, min, max, step, change }: {
  id: string; label: string; value: number; min: number; max: number; step: number; change: (value: number) => void;
}) {
  const [draft, setDraft] = useState<string | null>(null);
  const commit = (n: number) => {
    if (!Number.isFinite(n)) return;
    const next = Math.max(min, Math.min(max, Math.round(n / step) * step));
    if (next !== value) change(next);
  };
  function button(up: boolean) {
    const Icon = up ? PlusIcon : MinusIcon;
    return <ToolbarButton tabIndex={0} aria-label={(up ? "增大" : "减小") + label}
                          className="disabled:opacity-30" disabled={up ? value >= max : value <= min}
                          onClick={() => commit(value + (up ? step : -step))}>
      <Icon className="size-4"/>
    </ToolbarButton>;
  }
  return <div className="flex items-center justify-between">
    <label htmlFor={id}>{label}</label>
    <div className="flex h-9 w-40 items-center justify-between rounded-md border border-border px-1">
      {button(false)}
      <Input id={id} type="number" min={min} max={max} step={step} aria-label={label}
             value={draft ?? value} onChange={e => setDraft(e.target.value)}
             onFocus={e => e.currentTarget.select()}
             onBlur={e => { commit(e.currentTarget.valueAsNumber); setDraft(null); }}
             onKeyDown={e => {
               if (e.key === "Enter") e.currentTarget.blur();
               if (e.key === "Escape") {
                 e.stopPropagation();
                 e.currentTarget.value = String(value);
                 e.currentTarget.blur();
               }
             }}
             className="h-7 w-12 border-0 bg-transparent p-0 text-center tabular-nums focus-visible:bg-bg-muted [&::-webkit-inner-spin-button]:appearance-none"/>
      <span className="mr-2 text-xs text-text-muted">pt</span>
      {button(true)}
    </div>
  </div>;
}

export function SettingsPage({ state, post }: { state: SettingsState; post: (event: object) => void }) {
  const [active, setActive] = useState(0);
  const scroll = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => { document.documentElement.classList.toggle("dark", state.dark); }, [state.dark]);
  useEffect(() => { scroll.current?.scrollTo(0, 0); }, [active]);
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (e.isComposing) return;
      if (e.key === "Escape") { e.preventDefault(); post({ action: "back" }); }
      else if ((e.metaKey || e.ctrlKey) && /^[1-5]$/.test(e.key)) {
        e.preventDefault(); setActive(Number(e.key) - 1);
      }
    }
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [post]);
  const picker = (id: "engine" | "theme" | "waveform", options: string[], label: string) =>
    <Select className="w-40" aria-label={label} value={state[id]} id={id}
            onChange={e => post({ action: id, value: e.target.value })}>
      {options.map(option => <option key={option}>{option}</option>)}
    </Select>;
  return <TooltipProvider>
    <div className="flex h-full w-full bg-bg text-text">
      <aside className="flex h-full w-64 shrink-0 select-none flex-col border-r border-border bg-bg-secondary">
        <div className="h-11 shrink-0"/>
        <header className="flex shrink-0 items-center gap-1 border-b border-border px-3 pb-2">
          <IconButton tabIndex={0} onClick={() => post({ action: "back" })} title="返回日记">
            <ArrowLeftIcon className="size-4.5 stroke-[1.5]"/>
          </IconButton>
          <h1 className="text-base font-medium">设置</h1>
        </header>
        <nav className="flex flex-1 flex-col gap-1 p-2">
          {tabs.map(([label, Icon], i) =>
            <Button key={label} onClick={() => setActive(i)} aria-current={active === i ? "page" : undefined}
                    variant={active === i ? "secondary" : "ghost"} size="sm"
                    className="h-10 justify-between gap-2.5 pr-3.5">
              <span className="flex items-center gap-2.5"><Icon className="size-4.5 stroke-[1.5]"/>{label}</span>
              <span aria-hidden className="text-xs text-text-muted">⌘ {i + 1}</span>
            </Button>)}
        </nav>
      </aside>
      <main ref={scroll} className="flex-1 overflow-auto">
        <div className="mx-auto w-full max-w-3xl space-y-6 px-6 pt-19 pb-6 text-sm">
          <h2 className="text-xl font-medium">{tabs[active][0]}</h2>
          {active === 0 && <>
            <div className="flex items-center justify-between gap-4">
              <div><label htmlFor="engine" className="font-medium">实时字幕</label>
                <p className="mt-1 text-text-muted">从下一次录音开始生效。</p></div>
              {picker("engine", state.engines, "转录模型")}
            </div>
            <div className="space-y-3 border-t border-border pt-5 leading-relaxed text-text-muted">
              <p>中英文混说时，建议选用 Whisper 自动识别语言。</p>
              <p>使用 Apple 语音识别时，请选择对应语言。如果本机识别资源不可用，本次录音会自动切回 Whisper。</p>
            </div>
          </>}
          {active === 1 && <>
            <p className="break-all select-text leading-relaxed text-text-muted">{state.folder}</p>
            <Button onClick={() => post({ action: "folder" })}>在访达中打开</Button>
          </>}
          {active === 2 && <>
            <div className="flex items-center justify-between">
              <label htmlFor="theme">主题</label>{picker("theme", state.themes, "主题")}
            </div>
            <div className="flex items-center justify-between">
              <label htmlFor="waveform">声波样式</label>{picker("waveform", state.waveforms, "声波样式")}
            </div>
            <section className="space-y-4 border-t border-border pt-5" aria-label="正文显示">
              <PointControl id="size" label="正文字号" value={state.size} min={12} max={24} step={1}
                            change={value => post({ action: "size", value })}/>
              <PointControl id="letterSpacing" label="字间距" value={state.letterSpacing} min={-1} max={4} step={0.5}
                            change={value => post({ action: "letterSpacing", value })}/>
              <p aria-label="正文预览" className="rounded-md bg-bg-secondary px-4 py-3 leading-[1.6]"
                 style={{ fontSize: state.size, letterSpacing: state.letterSpacing || "normal" }}>
                傍晚沿着海边散步，听见潮水漫过石阶。
              </p>
            </section>
            <label className="flex items-center justify-between border-t border-border pt-5">
              使用 Scratch 侧栏
              <input type="checkbox" checked={state.scratch} className="size-4 accent-accent"
                     onChange={e => post({ action: "scratch", value: e.target.checked })}/>
            </label>
          </>}
          {active === 3 && <div className="divide-y divide-border">{shortcuts.map(([label, keys]) =>
            <div key={keys} className="flex justify-between py-3">{label}<kbd className="text-text-muted">{keys}</kbd></div>)}</div>}
          {active === 4 && <div className="space-y-2">
            <p>SoundCanvas {state.version}</p>
            <p className="text-text-muted">在本机录音与转录，日记以 Markdown 文件保存。</p>
          </div>}
        </div>
      </main>
    </div>
  </TooltipProvider>;
}
