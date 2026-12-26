import { useText } from "./language";
import { useLayoutEffect, type ReactNode } from "react";
import { IconButton } from "./components/ui";
import { CircleCheckIcon, MarkdownIcon, MarkdownOffIcon, PinIcon, RefreshCwIcon, SearchIcon, ShareIcon, XIcon } from "./components/icons";
import { cn } from "./lib/utils";

// Scratch Editor.tsx title bar. The native editor owns the document and its save state.
export type DocumentState = {
  language: string; entry: string; dark: boolean; windowPinned: boolean; source: boolean; finding: boolean;
  status: "saved" | "dirty" | "external" | "failed" | "unavailable";
};

const statuses = {
  unavailable: ["稿件尚未生成", <span className="size-3.5 rounded-full border border-text-muted"/>],
  saved: ["所有更改已保存", <CircleCheckIcon className="size-4.5 mt-px stroke-[1.5] text-text-muted/40"/>],
  dirty: ["尚未保存，离开正文时自动保存", <span className="size-2 rounded-full bg-text-muted"/>],
  external: ["磁盘上的稿件已更新", <RefreshCwIcon className="size-4 stroke-[1.6] text-amber-600"/>],
  failed: ["保存失败，草稿已保留", <XIcon className="size-4 rounded-full border border-current text-red-500"/>],
} as const;

export function DocumentTools({ state, post }: { state: DocumentState; post: (event: object) => void }) {
  useLayoutEffect(() => { document.documentElement.classList.toggle("dark", state.dark); }, [state.dark]);
  const t = useText();
  const [label, icon] = statuses[state.status];
  const button = (action: string, name: string, child: ReactNode, pressed?: boolean) =>
    <IconButton disabled={action !== "pin" && state.status === "unavailable"} tabIndex={0} className="disabled:opacity-[0.36]" aria-label={t(name)} aria-pressed={pressed} data-action={action}
                onClick={() => post({ action, entry: state.entry })}>
      <span title={t(name)} className="flex size-full items-center justify-center">{child}</span>
    </IconButton>;
  return <div role="group" aria-label={t("稿件工具")} className="flex h-full items-center gap-px bg-bg">
    <div role="status" aria-live="polite" aria-label={t(label)} title={t(label)}
         className={cn("flex size-7 shrink-0 items-center justify-center rounded-full", state.status === "unavailable" && "opacity-[0.36]")}>{icon}</div>
    {button("pin", state.windowPinned ? "取消窗口置顶" : "窗口置顶",
      <PinIcon className={cn("size-5 stroke-[1.3]", state.windowPinned && "fill-current text-text")}/>, state.windowPinned)}
    {button("find", "篇内查找 ⌘F", <SearchIcon className={cn("size-4.25 stroke-[1.6]", state.finding && "text-text")}/>)}
    {button("source", state.source ? "返回排版视图 ⇧⌘M" : "查看 Markdown 源码 ⇧⌘M",
      state.source ? <MarkdownOffIcon className="size-4.75 stroke-[1.4]"/> :
        <MarkdownIcon className="size-4.75 stroke-[1.4]"/>, state.source)}
    {button("export", "导出 Markdown…", <ShareIcon className="size-4.25 stroke-[1.6]"/>)}
  </div>;
}
