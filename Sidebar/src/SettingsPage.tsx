import { Glossary } from "./settings/Glossary";
import appIcon from "../../Assets/AppIcon.svg";
import { useText } from "./language";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import {
  ArrowLeftIcon,
  FolderIcon,
  IntegrationsIcon,
  SwatchIcon,
  KeyboardIcon,
  InfoIcon,
  BracketsIcon,
} from "./components/icons";
import { Button, IconButton, SettingsSelect, TooltipProvider } from "./components/ui";
import { FolderSettings } from "./settings/FolderSettings";
import { Appearance } from "./settings/Appearance";
import { Integrations } from "./settings/Integrations";
import { divider } from "./settings/shared";

// Adapted from Scratch SettingsPage. The native host owns all preferences and file actions.
const tabs = [
  ["文件夹", FolderIcon],
  ["集成", IntegrationsIcon],
  ["外观", SwatchIcon],
  ["快捷键", KeyboardIcon],
  ["个人术语库", BracketsIcon],
  ["关于", InfoIcon],
] as const;
export type SettingsState = {
  git?: { root: string; enabled: boolean; initialized: boolean; count: number; busy: boolean; error: string };
  engine: string;
  engines: string[];
  dark: boolean;
  theme: string;
  themes: string[];
  waveform: string;
  waveforms: string[];
  size: number;
  letterSpacing: number;
  scratch: boolean;
  folder: string;
  template: string;
  counter: number;
  ignored: string[];
  foldersEnabled: boolean;
  noteSort: "modified" | "created" | "filename";
  noteDirection: "ascending" | "descending";
  canSwitch: boolean;
  style: {
    family: string;
    chinese: string;
    weight: number;
    lineHeight: number;
    direction: string;
    width: string;
    customWidth: number;
    zoom: number;
  };
  colors: Record<string, string>;
  fonts: { name: string; label: string }[];
  language: string;
  cli: boolean;
  cliPath: string;
  notice: string;
  version: string;
  initialTab: number;
  refinerReady: boolean;
  dictionary: {
    automatic: boolean; remember: boolean;
    words: {id:string; term:string; aliases:string[]; enabled:boolean}[];
    history: {id:string; date:number; before:string; after:string}[];
  };
};

export function SettingsPage({ state, post }: { state: SettingsState; post: (event: object) => void }) {
  const t = useText();
  const [active, setActive] = useState(state.initialTab);
  const scroll = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    document.documentElement.classList.toggle("dark", state.dark);
  }, [state.dark]);
  useEffect(() => {
    scroll.current?.scrollTo(0, 0);
  }, [active]);
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (e.isComposing) return;
      if (e.key === "Escape") {
        e.preventDefault();
        post({ action: "back" });
      } else if ((e.metaKey || e.ctrlKey) && /^[1-6]$/.test(e.key)) {
        e.preventDefault();
        setActive(Number(e.key) - 1);
      }
    }
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [post]);
  const picker = (id: "engine" | "theme" | "waveform", options: string[], label: string) => (
    <SettingsSelect
      className="w-40"
      aria-label={t(label)}
      value={state[id]}
      id={id}
      onChange={value => post({ action: id, value })}
    >
      {options.map((option) => (
        <option key={option} value={option}>{t(option)}</option>
      ))}
    </SettingsSelect>
  );
  return (
    <TooltipProvider>
      <div className="flex h-full w-full bg-bg text-text">
        <aside className="settings-nav flex h-full w-64 shrink-0 select-none flex-col border-r border-border bg-bg-secondary">
          <div className="h-11 shrink-0" />
          <header className="flex shrink-0 items-center gap-1 border-b border-border px-3 pb-2">
            <IconButton tabIndex={0} onClick={() => post({ action: "back" })} data-hint aria-label={t("返回笔记")}>
              <ArrowLeftIcon className="size-4.5 stroke-[1.5]" />
            </IconButton>
            <h1 className="text-base font-medium">{t("设置")}</h1>
            <span className="ml-auto text-xs tabular-nums text-text-muted">{state.version}</span>
          </header>
          <nav className="flex flex-1 flex-col gap-1 p-2">
            {tabs.map(([label, Icon], i) => (
              <Button
                key={label}
                onClick={() => setActive(i)}
                aria-current={active === i ? "page" : undefined}
                variant={active === i ? "secondary" : "ghost"}
                size="sm"
                className="h-10 justify-between gap-2.5 pr-3.5"
              >
                <span className="flex items-center gap-2.5">
                  <Icon className="size-4.5 stroke-[1.5]" />
                  {t(label)}
                </span>
                <span aria-hidden className="text-xs text-text-muted">
                  ⌘ {i + 1}
                </span>
              </Button>
            ))}
          </nav>
        </aside>
        <main ref={scroll} className="preferences min-w-0 flex-1 overflow-auto scrollbar-gutter-stable">
          <div className="mx-auto w-full max-w-3xl space-y-8 px-6 pt-17 pb-8 text-sm">
            {state.notice && (
              <p role="status" className="rounded-md bg-bg-muted px-3 py-2">
                {state.notice}
              </p>
            )}
            {active === 0 && <FolderSettings state={state} post={post} />}
            {active === 1 && (
              <Integrations state={state} post={post}>
                {picker("engine", state.engines, "转录模型")}
              </Integrations>
            )}
            {active === 2 && (
              <Appearance state={state} post={post}>
                {picker("waveform", state.waveforms, "声波样式")}
              </Appearance>
            )}
            {active === 3 && <Shortcuts />}
            {active === 4 && <Glossary state={state} post={post} />}
            {active === 5 && (
              <section>
                <div className="mb-3 flex items-center gap-3">
                  <img src={appIcon} width={64} height={64} alt="" />
                  <div>
                    <h2>Soundink</h2>
                    <p className="text-text-muted tabular-nums">{state.version}</p>
                  </div>
                </div>
                <p className="hint">{t("录音时，Soundink 会在这台 Mac 上实时转写你的语音。")}</p>
                <p className="hint">{t("笔记保存为 Markdown 文件。你可以边听录音边修改文字，也可以把新录音追加到同一篇笔记。")}</p>
                <div className="flex flex-wrap items-center gap-2">
                  <Button variant="outline" onClick={() => post({ action: "copyVersion" })}>
                    {t("复制版本信息")}
                  </Button>
                  <Button variant="ghost" onClick={() => post({ action: "licenses" })}>
                    {t("开源许可")}
                  </Button>
                </div>
              </section>
            )}
          </div>
        </main>
      </div>
    </TooltipProvider>
  );
}

const shortcutGroups = [
  [
    "导航",
    [
      ["搜索全部笔记", "⇧ ⌘ F"],
      ["切换最近打开", "⇧ ⌘ O"],
      ["显示或隐藏侧栏", "⌘ \\"],
      ["设置", "⌘ ,"],
      ["快捷键", "⌘ /"],
      ["关闭窗口", "⌘ W"],
      ["放大界面", "⌘ ="],
      ["缩小界面", "⌘ -"],
      ["还原缩放", "⌘ 0"],
    ],
  ],
  [
    "笔记",
    [
      ["新建笔记", "⌘ N"],
      ["新建录音", "⇧ ⌘ N"],
      ["重新载入", "⌘ R"],
      ["选择笔记", "↑ ↓"],
      ["进入正文", "Enter"],
      ["返回列表", "Esc"],
    ],
  ],
  [
    "编辑器",
    [
      ["保存", "⌘ S"],
      ["撤销", "⌘ Z"],
      ["重做", "⇧ ⌘ Z"],
      ["粗体", "⌘ B"],
      ["斜体", "⌘ I"],
      ["插入链接", "⌘ K"],
      ["篇内查找", "⌘ F"],
      ["查找与替换", "⌥ ⌘ F"],
      ["复制纯文本", "⇧ ⌘ C"],
      ["切换 Markdown 源码", "⇧ ⌘ M"],
    ],
  ],
  ["设置", tabs.map(([label], i) => [label, "⌘ " + (i + 1)])],
] as const;
// Render individual key as keyboard button
function KeyboardKey({ keyLabel }: { keyLabel: string }) {
  return (
    <kbd className="text-xs px-1.5 py-0.5 rounded-md bg-bg-muted text-text min-w-6.5 inline-flex items-center justify-center">
      {keyLabel}
    </kbd>
  );
}

// Render shortcut keys
function ShortcutKeys({ keys }: { keys: string[] }) {
  return (
    <div className="flex items-center gap-1.5">
      {keys.map((key) => (
        <KeyboardKey key={key} keyLabel={key} />
      ))}
    </div>
  );
}

function Shortcuts() {
  const t = useText();
  return (
    <>
      {shortcutGroups.map(([group, items], i) => (
        <section key={group}>
          {i > 0 && divider}
          <h2 className={i > 0 ? "pt-8 mb-4" : "mb-4"}>{t(group)}</h2>
          <div className="space-y-3">
            {items.map(([description, keys]) => (
              <div className="row" key={description}>
                <span>{t(description)}</span>
                <ShortcutKeys keys={keys.split(" ")} />
              </div>
            ))}
          </div>
        </section>
      ))}
    </>
  );
}
