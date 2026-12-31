import { installButtonHints } from "./buttonHints";
import { type Modifier, DndContext, DragOverlay, PointerSensor, pointerWithin, useDraggable, useDroppable, useSensor, useSensors } from "@dnd-kit/core";
import * as DropdownMenu from "@radix-ui/react-dropdown-menu";
import { Language, useText } from "./language";
import "./sidebar.css";
import { SettingsPage, type SettingsState } from "./SettingsPage";
import { Typography, type TypographyState } from "./Typography";
import { memo, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { createRoot } from "react-dom/client";
import { IconButton, Input, ListItem, ToolbarButton, TooltipProvider } from "./components/ui";
import { PinIcon, PlusIcon, SearchIcon, XIcon, ChevronDownIcon, ChevronRightIcon, AddNoteIcon, FolderPlusIcon, FolderIcon, SettingsIcon, GitBranchIcon, GitCommitIcon } from "./components/icons";
import { mod, shift, shortcut } from "./lib/platform";

type Row = { id: string; title: string; time: string; detail: string; pinned: boolean; depth: number; expanded?: boolean; movable: boolean; hasRecording: boolean };
type State = {
  git?: { root: string; enabled: boolean; initialized: boolean; count: number; busy: boolean; error: string };
  rows: Row[];
  count?: number;
  directory: string;
  language: string;
  selected?: string;
  active?: string;
  recent: boolean;
  foldersEnabled: boolean;
  dark: boolean;
  locked: boolean;
  showing: boolean;
  query: string;
  searching: boolean;
  focus: number;
  listFocus: number;
  epoch: number;
};
type Action = "versions" | "commit" | "settings" | "mode" | "newNote" | "newFolder" | "folder" | "search" | "query" | "escape" | "select" | "enter" | "menu";

declare global {
  interface Window {
    webkit: { messageHandlers: {
      sidebar: { postMessage: (message: object) => void };
      manuscript?: { postMessage: (message: object) => void };
      settings?: { postMessage: (message: object) => void };
      typography?: { postMessage: (message: object) => void };
    } };
    renderSettings: (state: SettingsState) => void;
    renderTypography: (state: TypographyState) => void;
    renderSidebar: (state: State, updateRows: boolean) => void;
  }
}

const CachedItem = memo(ListItem);
const post = (message: object) => window.webkit.messageHandlers.sidebar.postMessage(message);

// Keep the destination label readable regardless of where the note was grabbed.
const belowPointer: Modifier = ({ transform, activatorEvent, activeNodeRect }) => {
  if (!(activatorEvent instanceof MouseEvent) || !activeNodeRect) return transform;
  const y = activatorEvent.clientY + transform.y;
  return { ...transform, y: y - activeNodeRect.top + (y > window.innerHeight - 72 ? -66 : 26) };
};

function DragNote({ row, disabled, children }: { row: Row; disabled: boolean; children: React.ReactNode }) {
  const { setNodeRef, listeners, isDragging } = useDraggable({ id: row.id, disabled: disabled || !row.movable });
  return <div ref={setNodeRef} {...listeners} data-note={row.id}
              style={{ marginLeft: Math.min(row.depth, 7) * 12, opacity: isDragging ? 0.4 : 1 }}>{children}</div>;
}

function FolderRow({ row, index, chosen, disabled, toggle }: {
  row: Row; index: number; chosen: boolean; disabled: boolean; toggle: () => void;
}) {
  const { setNodeRef, isOver } = useDroppable({ id: row.id, disabled, data: { path: row.id } });
  const Arrow = row.expanded ? ChevronDownIcon : ChevronRightIcon;
  return (
    <div data-entry={index} data-folder={row.id}>
      <button ref={setNodeRef} type="button" role="button" aria-expanded={row.expanded}
              disabled={disabled} onClick={toggle} title={row.id}
              style={{ paddingLeft: Math.min(row.depth, 7) * 12 + 8, paddingRight: 8 }}
              className={"flex w-full items-center gap-1.5 py-1.5 cursor-pointer rounded-md select-none transition-colors text-sm text-text-muted " +
                (isOver ? "bg-accent/10 ring-1 ring-accent" : chosen ? "bg-bg-muted" : "hover:bg-bg-muted")}>
        <Arrow className="size-4 shrink-0 stroke-[1.6]" />
        <FolderIcon className="size-4 shrink-0 stroke-[1.5]" />
        <span className="truncate">{row.title}</span>
        {row.pinned && <PinIcon className="ml-auto size-3.5 shrink-0 stroke-[1.5]" />}
      </button>
    </div>
  );
}

function Heading({ nested, children }: { nested: boolean; children: React.ReactNode }) {
  const t = useText();
  const { setNodeRef, isOver } = useDroppable({ id: "/", disabled: !nested, data: { path: "" } });
  return (
    <header ref={setNodeRef} className="sidebar-heading relative flex h-10 shrink-0 items-center gap-1.5 pl-4 pr-2.5">
      {children}
      {nested && <div className={"absolute inset-1 flex items-center justify-center rounded-md bg-bg text-sm " +
        (isOver ? "ring-1 ring-accent text-accent" : "text-text-muted")}>{t("移到根目录")}</div>}
    </header>
  );
}

function Sidebar({ state }: { state: State }) {
  const t = useText();
  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 5 } }));
  const [drag, setDrag] = useState<{ row: Row; epoch: number } | null>(null);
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
  const [multiple, setMultiple] = useState<string[]>([]);
  const anchor = useRef(-1);
  useLayoutEffect(() => { setMultiple([]); anchor.current = -1; }, [state.epoch, state.query]);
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
  }, [state.recent]);
  const lastFocus = useRef(state.listFocus);
  useLayoutEffect(() => {
    if (state.listFocus !== lastFocus.current) focusRow(selectedIndex);
    lastFocus.current = state.listFocus;
  }, [state.listFocus]);
  useLayoutEffect(() => {
    buttonAt(selectedIndex)?.scrollIntoView({ block: "nearest" });
  }, [state.selected, state.showing, state.locked, state.foldersEnabled]);

  function showMenu(e: React.MouseEvent<HTMLElement>) {
    e.preventDefault();
    if (state.locked || drag) return;
    const entry = (e.target as HTMLElement).closest<HTMLElement>("[data-entry]");
    if (!entry) return;
    const row = state.rows[Number(entry.dataset.entry)];
    if (!row) return;
    // Keep the click location across the asynchronous WebKit bridge and interface zoom.
    const rect = entry.getBoundingClientRect();
    const keyboard = e.clientX === 0 && e.clientY === 0;
    const x = keyboard ? rect.left + 20 : e.clientX;
    const y = keyboard ? rect.top + rect.height / 2 : e.clientY;
    post({ action: row.expanded == null ? "menu" : "folderMenu", value: row.id, epoch: state.epoch,
           x: x / window.innerWidth, y: y / window.innerHeight });
  }

  function navigate(e: KeyboardEvent<HTMLElement>) {
    if (drag || state.locked || composing.current || e.nativeEvent.isComposing ||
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
    if (!state.rows.length || (field.current && field.current.value !== state.query)) return;
    const index = current ? Number(current.dataset.entry) : -1;
    if (e.key === "Enter") {
      const row = state.rows[Math.max(index, 0)];
      send(row.expanded == null ? "enter" : "folder", row.id);
      return;
    }
    const delta = e.key === "ArrowDown" ? 1 : -1;
    const start = index < 0 && delta < 0 ? state.rows.length : index;
    focusRow(Math.max(0, Math.min(start + delta, state.rows.length - 1)));
  }

  return (
    <TooltipProvider>
      <DndContext sensors={sensors} collisionDetection={pointerWithin}
        onDragStart={({ active }) => {
          const row = state.rows.find(row => row.id === active.id);
          if (row) setDrag({ row, epoch: state.epoch });
        }}
        onDragCancel={() => setDrag(null)}
        onDragEnd={({ over }) => {
          const target = over?.data.current?.path;
          if (drag && !state.locked && drag.epoch === state.epoch && typeof target === "string") {
            const ids = multiple.includes(drag.row.id) ? multiple : [drag.row.id];
            const pending = ids.filter(id => id.slice(0,Math.max(0,id.lastIndexOf("/"))) !== target);
            if (pending.length) post({ action: "move", value: pending[0], ids:pending, target, epoch: drag.epoch });
            setMultiple([]);
          }
          setDrag(null);
        }}>
      <main className="relative flex h-full flex-col" onKeyDown={navigate} onContextMenu={showMenu}>
        <Heading nested={!!drag?.row.depth}>
          <button type="button" className="flex shrink-0 items-center gap-1 rounded-md text-[15px] font-semibold hover:text-text-muted"
                  aria-label={state.recent ? t("切换到笔记") : t("切换到最近打开")} data-hint
                  disabled={state.locked} onClick={() => send("mode")}>
            {state.recent ? t("最近打开") : t("笔记")}
            <svg className="size-3.5 text-text-muted" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
              <path d="m5 6 3-3 3 3M5 10l3 3 3-3"/>
            </svg>
          </button>
          <span data-count className="rounded bg-bg-muted px-1.5 text-2xs font-medium text-text-muted tabular-nums">
            {state.count ?? state.rows.length}
          </span>
          <div className="grow"/>
          <ToolbarButton data-hint aria-label={t("搜索全部笔记") + " " + shortcut(shift, mod, "F")} isActive={state.showing}
                         disabled={state.locked} tabIndex={0} onClick={() => send("search")}>
            <SearchIcon className="size-4.5 stroke-[1.65]"/>
          </ToolbarButton>
          {state.foldersEnabled ? (
            <DropdownMenu.Root modal={false} open={!state.locked && menuEpoch === state.epoch}
                               onOpenChange={open => setMenuEpoch(open ? state.epoch : null)}>
              <DropdownMenu.Trigger asChild>
                <IconButton variant="ghost" data-hint aria-label={t("新建笔记或文件夹")} tabIndex={0}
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
          ) : (
            <IconButton variant="ghost" data-hint aria-label={t("新建笔记")} tabIndex={0}
                        disabled={state.locked} onClick={() => send("newNote")}>
              <PlusIcon className="w-5.25 h-5.25 stroke-[1.4]" />
            </IconButton>
          )}
        </Heading>
        {state.showing && (
          <div className="relative mx-2.5 mb-2">
            <Input ref={field} aria-label={t("搜索日期、标题或正文")} placeholder={t("搜索日期、标题或正文")}
              defaultValue={state.query} className="h-8 border-transparent bg-bg-muted pr-8 pl-2 text-[13px]"
              onCompositionStart={() => { composing.current = true; }}
              onCompositionEnd={e => { composing.current = false; send("query", e.currentTarget.value); }}
              onBlur={() => { composing.current = false; }}
              onChange={e => { if (!composing.current) send("query", e.currentTarget.value); }}/>
            <IconButton data-hint aria-label={t("清空或退出搜索")} className="absolute right-0.5 top-0.5"
                        onClick={() => send("escape")} tabIndex={0}><XIcon className="size-3.5"/></IconButton>
          </div>
        )}
        <div ref={list} aria-label={t("笔记列表")} tabIndex={state.locked ? -1 : 0} aria-disabled={state.locked}
             className="entries min-h-0 flex-1 space-y-0.5 overflow-x-hidden overflow-y-auto border-t border-border p-1.5 outline-none">
          {!state.rows.length && !state.query && state.recent &&
            <p className="mt-6 text-center text-xs text-text-muted">{t("还没有打开过笔记")}</p>}
          {!state.rows.length && state.query && <p className="mt-6 text-center text-xs text-text-muted">
            {state.searching ? t("正在搜索…") : t("没有匹配的笔记")}
          </p>}
          {state.rows.map((row, i) => {
            if (row.expanded != null) {
              return <FolderRow key={row.id} row={row} index={i} chosen={state.directory === row.id}
                                disabled={state.locked} toggle={() => send("folder", row.id)}/>;
            }
            const selected = multiple.length ? multiple.includes(row.id) : state.selected === row.id;
            const active = state.selected === row.id && state.active;
            return (
              <DragNote key={row.id} row={row} disabled={state.locked || !state.foldersEnabled || state.recent || !!state.query}>
              <div data-entry={i} data-current={selected} data-active={!!active} inert={state.locked}
                   onClick={event => {
                     if (state.locked) return;
                     focusRow(i);
                     if (event.shiftKey || event.metaKey) {
                       const previous = anchor.current < 0 ? Math.max(0,selectedIndex) : anchor.current;
                       if (event.shiftKey) {
                         setMultiple(state.rows.slice(Math.min(i,previous),Math.max(i,previous)+1)
                           .filter(item => item.expanded == null).map(item => item.id));
                       } else {
                         const chosen = multiple.length ? multiple : state.selected ? [state.selected] : [];
                         setMultiple(chosen.includes(row.id) ? chosen.filter(id => id!==row.id) : [...chosen,row.id]);
                         anchor.current = i;
                       }
                       return;
                     }
                     anchor.current = i;
                     setMultiple([]);
                     send("select",row.id);
                   }}>
                <CachedItem hasRecording={!!active || row.hasRecording} title={active || row.title} meta={row.time} subtitle={active ? "" : row.detail}
                            isSelected={selected} isPinned={row.pinned}/>
              </div>
              </DragNote>
            );
          })}
        </div>
        <footer className="shrink-0 border-t border-border">
          <div className="pl-4 pr-3 pt-2 pb-2.5 flex items-center gap-1.5">
            {state.git?.enabled && <>
              <IconButton data-hint aria-label={t("版本管理")} disabled={state.locked || state.git.busy}
                          onClick={() => send("versions")}>
                <GitBranchIcon className="w-4.5 h-4.5 stroke-[1.5]" />
              </IconButton>
              <span className="min-w-0 truncate text-2xs text-text-muted" title={state.git.error}>
                {state.git.busy ? t("正在处理…") : state.git.error ? t("版本操作失败") : !state.git.initialized ? t("待初始化") : `${state.git.count} ${t("篇待提交")}`}
              </span>
            </>}
            <span className="flex-1" />
            {state.git?.enabled && state.git.initialized && <IconButton data-hint aria-label={t("提交更改")}
                disabled={state.locked || state.git.busy || !state.git.count} onClick={() => send("commit")}>
              <GitCommitIcon className="w-4.5 h-4.5 stroke-[1.5]" />
            </IconButton>}
            <IconButton tabIndex={0} disabled={state.locked} onClick={() => send("settings")}
                        data-hint aria-label={t("设置")}>
              <SettingsIcon className="w-4.5 h-4.5 stroke-[1.5]" />
            </IconButton>
          </div>
        </footer>
      </main>
      <DragOverlay modifiers={[belowPointer]} dropAnimation={null} style={{ pointerEvents: "none" }}>
        {drag && <div className="w-fit max-w-full truncate rounded-md border border-border bg-bg px-3 py-1.5 text-sm text-text shadow-md">
          {drag.row.title}
        </div>}
      </DragOverlay>
      </DndContext>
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
installButtonHints(typography ?? settings ?? window.webkit.messageHandlers.sidebar);
if (settings) {
  window.renderSettings = state => root.render(localized(state, <SettingsPage state={state} post={event => settings.postMessage(event)}/>));
  settings.postMessage({ action: "ready" });
} else if (typography) {
  window.renderTypography = state => root.render(localized(state, <Typography state={state} post={event => typography.postMessage(event)}/>));
  typography.postMessage({ action: "ready" });
} else {
  post({ action: "ready" });
}
