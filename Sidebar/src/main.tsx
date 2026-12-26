import * as DropdownMenu from "@radix-ui/react-dropdown-menu";
import { Language, useText } from "./language";
import "./sidebar.css";
import { DocumentTools, type DocumentState } from "./DocumentTools";
import { SettingsPage, type SettingsState } from "./SettingsPage";
import { Typography, type TypographyState } from "./Typography";
import { memo, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { createRoot } from "react-dom/client";
import { IconButton, Input, ListItem, ToolbarButton, TooltipProvider } from "./components/ui";
import { PlusIcon, SearchIcon, XIcon, FolderIcon, ArrowLeftIcon, AddNoteIcon, FolderPlusIcon, SettingsIcon } from "./components/icons";
import { mod, shift, shortcut } from "./lib/platform";

type Row = { id: string; title: string; time: string; detail: string; pinned: boolean };
type State = {
  rows: Row[];
  folders: string[];
  directory: string;
  language: string;
  selected?: string;
  active?: string;
  recent: boolean;
  dark: boolean;
  locked: boolean;
  showing: boolean;
  query: string;
  searching: boolean;
  focus: number;
  listFocus: number;
  epoch: number;
};
type Action = "settings" | "mode" | "newNote" | "newFolder" | "folder" | "search" | "query" | "escape" | "select" | "enter" | "menu";

declare global {
  interface Window {
    webkit: { messageHandlers: {
      sidebar: { postMessage: (message: object) => void };
      documentTools?: { postMessage: (message: object) => void };
      settings?: { postMessage: (message: object) => void };
      typography?: { postMessage: (message: object) => void };
    } };
    renderDocumentTools: (state: DocumentState) => void;
    renderSettings: (state: SettingsState) => void;
    renderTypography: (state: TypographyState) => void;
    renderSidebar: (state: State, updateRows: boolean) => void;
  }
}

const CachedItem = memo(ListItem);
const post = (message: object) => window.webkit.messageHandlers.sidebar.postMessage(message);

function Sidebar({ state }: { state: State }) {
  const t = useText();
  const list = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const composing = useRef(false);
  // The editor is a separate AppKit view. Radix cannot see clicks beyond this web view.
  const [menuEpoch, setMenuEpoch] = useState<number | null>(null);
  useLayoutEffect(() => {
    const close = () => setMenuEpoch(null);
    window.addEventListener("blur", close);
    return () => window.removeEventListener("blur", close);
  }, []);
  const selectedIndex = state.rows.findIndex(row => row.id === state.selected);
  const send = (action: Action, value = "") => {
    if (!state.locked) post({ action, value, epoch: state.epoch });
  };
  const buttonAt = (i: number) => list.current?.querySelector<HTMLElement>(`[data-entry="${i}"] [role=button]`);
  function focusRow(i: number) {
    const button = buttonAt(i);
    (button || list.current)?.focus({ preventScroll: true });
    button?.scrollIntoView({ block: "nearest" });
  }

  useLayoutEffect(() => {
    document.documentElement.classList.toggle("dark", state.dark);
  }, [state.dark]);
  useLayoutEffect(() => {
    if (state.showing && field.current) {
      field.current.value = state.query;
      field.current.focus();
    }
  }, [state.showing, state.focus]);
  useLayoutEffect(() => {
    if (list.current) list.current.scrollTop = 0;
  }, [state.directory]);
  const lastFocus = useRef(state.listFocus);
  useLayoutEffect(() => {
    if (state.listFocus !== lastFocus.current) focusRow(selectedIndex);
    lastFocus.current = state.listFocus;
  }, [state.listFocus]);
  useLayoutEffect(() => {
    buttonAt(selectedIndex)?.scrollIntoView({ block: "nearest" });
  }, [state.selected, state.showing, state.locked]);

  function navigate(e: KeyboardEvent<HTMLElement>) {
    if (state.locked || composing.current || e.nativeEvent.isComposing ||
        e.nativeEvent.keyCode === 229 || e.metaKey || e.altKey || e.ctrlKey) return;
    const input = e.target === field.current;
    const current = (e.target as HTMLElement).closest<HTMLElement>("[data-entry]");
    if (!input && !current && e.target !== list.current) return;
    if (e.key === "Escape") {
      e.preventDefault();
      send("escape");
      return;
    }
    if (!["ArrowDown", "ArrowUp", "Enter"].includes(e.key)) return;
    e.preventDefault();
    if (!state.rows.length || state.searching || (field.current && field.current.value !== state.query)) return;
    const index = current ? Number(current.dataset.entry) : -1;
    if (e.key === "Enter") {
      send("enter", state.rows[Math.max(index, 0)].id);
      return;
    }
    const delta = e.key === "ArrowDown" ? 1 : -1;
    const start = index < 0 && delta < 0 ? state.rows.length : index;
    focusRow(Math.max(0, Math.min(start + delta, state.rows.length - 1)));
  }

  return (
    <TooltipProvider>
      <main className="relative flex h-full flex-col" onKeyDown={navigate} onContextMenu={e => e.preventDefault()}>
        <header className="sidebar-heading flex h-10 shrink-0 items-center gap-1.5 pl-4 pr-2.5">
          <button type="button" className="flex shrink-0 items-center gap-1 rounded-md text-[15px] font-semibold hover:text-text-muted"
                  aria-label={state.recent ? t("切换到笔记") : t("切换到最近打开")} title={state.recent ? t("切换到笔记") : t("切换到最近打开")}
                  disabled={state.locked} onClick={() => send("mode")}>
            {state.recent ? t("最近打开") : t("笔记")}
            <svg className="size-3.5 text-text-muted" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
              <path d="m5 6 3-3 3 3M5 10l3 3 3-3"/>
            </svg>
          </button>
          <span data-count className="rounded bg-bg-muted px-1.5 text-2xs font-medium text-text-muted tabular-nums">
            {state.rows.length}
          </span>
          <div className="grow"/>
          <ToolbarButton title={t("搜索全部笔记") + " " + shortcut(shift, mod, "F")} isActive={state.showing}
                         disabled={state.locked} tabIndex={0} onClick={() => send("search")}>
            <SearchIcon className="size-4.5 stroke-[1.65]"/>
          </ToolbarButton>
          <DropdownMenu.Root modal={false} open={!state.locked && menuEpoch === state.epoch}
                             onOpenChange={open => setMenuEpoch(open ? state.epoch : null)}>
            <DropdownMenu.Trigger asChild>
              <IconButton variant="ghost" aria-label={t("新建笔记或文件夹")} tabIndex={0}
                          disabled={state.locked} className="data-[state=open]:bg-bg-muted">
                <PlusIcon className="w-5.25 h-5.25 stroke-[1.4]" />
              </IconButton>
            </DropdownMenu.Trigger>
            <DropdownMenu.Portal>
              <DropdownMenu.Content
                className="min-w-40 bg-bg border border-border rounded-md shadow-lg py-1 z-50"
                sideOffset={5} align="end" collisionPadding={6}
                onCloseAutoFocus={e => e.preventDefault()}>
                <DropdownMenu.Item onSelect={() => send("newNote")}
                    className="px-3 py-1.5 text-sm text-text cursor-pointer outline-none hover:bg-bg-muted focus:bg-bg-muted flex items-center gap-2">
                  <AddNoteIcon className="w-4 h-4 stroke-[1.6]" />
                  <span className="flex-1">{t("新建笔记")}</span>
                  <kbd className="text-xs text-text-muted ml-2">{shortcut(mod, "N")}</kbd>
                </DropdownMenu.Item>
                <DropdownMenu.Item onSelect={() => send("newFolder")}
                    className="px-3 py-1.5 text-sm text-text cursor-pointer outline-none hover:bg-bg-muted focus:bg-bg-muted flex items-center gap-2">
                  <FolderPlusIcon className="w-4 h-4 stroke-[1.6]" />
                  {t("新建文件夹")}
                </DropdownMenu.Item>
              </DropdownMenu.Content>
            </DropdownMenu.Portal>
          </DropdownMenu.Root>
        </header>
        {state.showing && (
          <div className="relative mx-2.5 mb-2">
            <Input ref={field} aria-label={t("搜索日期、标题或正文")} placeholder={t("搜索日期、标题或正文")}
              defaultValue={state.query} className="h-8 border-transparent bg-bg-muted pr-8 pl-2 text-[13px]"
              onCompositionStart={() => { composing.current = true; }}
              onCompositionEnd={e => { composing.current = false; send("query", e.currentTarget.value); }}
              onBlur={() => { composing.current = false; }}
              onChange={e => { if (!composing.current) send("query", e.currentTarget.value); }}/>
            <IconButton title={t("清空或退出搜索")} className="absolute right-0.5 top-0.5"
                        onClick={() => send("escape")} tabIndex={0}><XIcon className="size-3.5"/></IconButton>
          </div>
        )}
        {state.directory && (
          <button type="button" disabled={state.locked} onClick={() => send("folder")}
                  aria-label={t("返回上级文件夹")} title={state.directory}
                  className="flex shrink-0 items-center gap-2 px-4 py-1.5 text-xs text-text-muted hover:text-text">
            <ArrowLeftIcon className="size-4 shrink-0 stroke-[1.5]" />
            <span className="truncate">{state.directory}</span>
          </button>
        )}
        <div ref={list} aria-label={t("笔记列表")} tabIndex={state.locked ? -1 : 0} aria-disabled={state.locked}
             className="entries min-h-0 flex-1 space-y-0.5 overflow-x-hidden overflow-y-auto border-t border-border p-1.5 outline-none">
          {!state.rows.length && !state.query && state.recent &&
            <p className="mt-6 text-center text-xs text-text-muted">{t("还没有打开过笔记")}</p>}
          {!state.rows.length && state.query && <p className="mt-6 text-center text-xs text-text-muted">
            {state.searching ? t("正在搜索…") : t("没有匹配的笔记")}
          </p>}
          {state.folders.map(name => (
            <button key={name} type="button" disabled={state.locked} onClick={() => send("folder", name)}
                    className="flex w-full items-center gap-2 rounded-md px-2.5 py-1.5 text-sm hover:bg-bg-muted disabled:opacity-40">
              <FolderIcon className="size-4 shrink-0 text-text-muted stroke-[1.5]" />
              <span className="truncate">{name}</span>
            </button>
          ))}
          {state.rows.map((row, i) => {
            const selected = state.selected === row.id;
            const active = selected && state.active;
            return (
              <div key={row.id} data-entry={i} data-current={selected} data-active={!!active} inert={state.locked}
                   onClick={() => { if (!state.locked) { focusRow(i); send("select", row.id); } }}
                   onContextMenu={e => {
                     e.preventDefault();
                     if (state.locked) return;
                     // WebKit delivers the message asynchronously. Keep the original click,
                     // including when interface zoom changes the native view's scale.
                     const rect = e.currentTarget.getBoundingClientRect();
                     const keyboard = e.clientX === 0 && e.clientY === 0;
                     const x = keyboard ? rect.left + 20 : e.clientX;
                     const y = keyboard ? rect.top + rect.height / 2 : e.clientY;
                     post({ action: "menu", value: row.id, epoch: state.epoch,
                            x: x / window.innerWidth, y: y / window.innerHeight });
                   }}>
                <CachedItem title={active || row.title} meta={row.time} subtitle={active ? "" : row.detail}
                            isSelected={selected} isPinned={row.pinned}/>
              </div>
            );
          })}
        </div>
        <footer className="shrink-0 border-t border-border">
          <div className="pl-4 pr-3 pt-2 pb-2.5 flex items-center justify-end">
            <IconButton tabIndex={0} disabled={state.locked} onClick={() => send("settings")}
                        aria-label={t("设置")}>
              <SettingsIcon className="w-4.5 h-4.5 stroke-[1.5]" />
            </IconButton>
          </div>
        </footer>
      </main>
    </TooltipProvider>
  );
}

function localized(state: {language: string}, element: React.ReactNode) {
  document.documentElement.lang = state.language;
  return <Language.Provider value={state.language}>{element}</Language.Provider>;
}

const root = createRoot(document.getElementById("root")!);
let rows: Row[] = [];
window.renderSidebar = (state, updateRows) => {
  if (updateRows) rows = state.rows;
  root.render(localized(state, <Sidebar state={{ ...state, rows }}/>));
};
const typography = window.webkit.messageHandlers.typography;
const settings = window.webkit.messageHandlers.settings;
const tools = window.webkit.messageHandlers.documentTools;
if (tools) {
  window.renderDocumentTools = state => root.render(localized(state, <DocumentTools state={state} post={event => tools.postMessage(event)}/>));
  tools.postMessage({ action: "ready" });
} else if (settings) {
  window.renderSettings = state => root.render(localized(state, <SettingsPage state={state} post={event => settings.postMessage(event)}/>));
  settings.postMessage({ action: "ready" });
} else if (typography) {
  window.renderTypography = state => root.render(localized(state, <Typography state={state} post={event => typography.postMessage(event)}/>));
  typography.postMessage({ action: "ready" });
} else {
  post({ action: "ready" });
}
