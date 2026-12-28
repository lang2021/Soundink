import { useText } from "../../language";
import * as React from "react";
import { type ButtonHTMLAttributes, type ReactNode } from "react";
import { cn } from "../../lib/utils";
import { Tooltip } from "./Tooltip";
import { PinIcon } from "../icons";

export { TooltipProvider } from "./Tooltip";
export { Select, SettingsSelect } from "./Select";
export { Button } from "./Button";
export { Input } from "./Input";

// Toolbar button with active state and tooltip
interface ToolbarButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  isActive?: boolean;
  children: ReactNode;
}

export function ToolbarButton({
  isActive = false,
  className = "",
  children,
  title,
  ...props
}: ToolbarButtonProps) {
  const button = (
    <button
      className={cn(
        "h-7 w-7 flex items-center justify-center text-sm rounded transition-colors shrink-0",
        "focus:outline-none focus-visible:ring-2 focus-visible:ring-accent focus-visible:ring-offset-1",
        isActive
          ? "bg-bg-muted text-text"
          : "hover:bg-bg-muted text-text-muted",
        className
      )}
      tabIndex={-1}
      aria-label={title}
      {...props}
    >
      {children}
    </button>
  );

  if (title) {
    return <Tooltip content={title}>{button}</Tooltip>;
  }

  return button;
}

// Icon button (for sidebar actions, etc.)
export interface IconButtonProps
  extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  children: ReactNode;
  size?: "xs" | "sm" | "md" | "lg" | "xl";
  variant?: "primary" | "default" | "secondary" | "ghost" | "outline";
  title?: string;
}

const iconButtonSizes = {
  xs: "w-6 h-6", // 24px
  sm: "w-7 h-7", // 28px
  md: "w-8 h-8", // 32px
  lg: "w-9 h-9", // 36px
  xl: "w-10 h-10", // 40px
};

const iconButtonVariants = {
  primary: "bg-accent text-text-inverse hover:bg-accent/90",
  default: "bg-bg-emphasis text-text hover:bg-bg-muted",
  secondary: "bg-bg-muted text-text hover:bg-bg-emphasis",
  ghost: "hover:bg-bg-muted text-text-muted hover:text-text",
  outline:
    "border border-border text-text-muted hover:bg-bg-muted hover:text-text",
};

export const IconButton = React.forwardRef<HTMLButtonElement, IconButtonProps>(
  (
    { className, children, title, size = "sm", variant = "ghost", ...props },
    ref
  ) => {
    const button = (
      <button
        ref={ref}
        className={cn(
          "flex items-center justify-center rounded-md transition-colors",
          "focus:outline-none focus-visible:ring-2 focus-visible:ring-accent focus-visible:ring-offset-1",
          "disabled:pointer-events-none disabled:opacity-50 cursor-pointer",
          iconButtonSizes[size],
          iconButtonVariants[variant],
          className
        )}
        tabIndex={-1}
        aria-label={title}
        {...props}
      >
        {children}
      </button>
    );

    if (title) {
      return <Tooltip content={title}>{button}</Tooltip>;
    }

    return button;
  }
);
IconButton.displayName = "IconButton";

function NoteIcon({ recorded }: { recorded: boolean }) {
  const t = useText();
  const label = t(recorded ? "录音笔记" : "文本笔记");
  return (
    <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.45"
         strokeLinecap="round" strokeLinejoin="round" role="img" aria-label={label}
         className="size-4.5 shrink-0 text-text-muted" data-note-kind={recorded ? "recording" : "text"}>
      <title>{label}</title>
      <path d="M5 2.5h6.5L16 7v9a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 4 16V4a1.5 1.5 0 0 1 1-1.5Z M11.5 2.5V7H16"/>
      {recorded ? <path d="M6.6 10.5v1m2.2-2.8v4.6m2.4-3.6v2.6m2.2-1.8v1M7 15h6"/> :
        <path d="M7 8h2M7 11.5h6M7 14.5h4"/>}
    </svg>
  );
}

// List item for sidebar
interface ListItemProps {
  title: string;
  subtitle?: string;
  meta?: string;
  isSelected?: boolean;
  isPinned?: boolean;
  onClick?: () => void;
  hasRecording?: boolean;
}

export function ListItem({
  title,
  subtitle,
  meta,
  isSelected = false,
  isPinned = false,
  hasRecording = false,
  onClick,
  onContextMenu,
}: ListItemProps & { onContextMenu?: (e: React.MouseEvent) => void }) {
  // Clean subtitle: treat whitespace-only or &nbsp; as empty
  const cleanSubtitle = subtitle
    ?.replace(/&nbsp;/g, " ")
    .replace(/\u00A0/g, " ")
    .trim();
  const hasSubtitle = cleanSubtitle && cleanSubtitle.length > 0;

  return (
    <div
      onClick={onClick}
      onContextMenu={onContextMenu}
      role="button"
      aria-current={isSelected ? "true" : undefined}
      tabIndex={-1}
      className={cn(
        "w-full text-left px-2.5 py-2.25 transition-colors cursor-pointer select-none rounded-md",
        "focus:outline-none focus-visible:outline-none",
        isSelected
          ? "bg-bg-muted group-focus/notelist:ring-1 group-focus/notelist:ring-text-muted"
          : "hover:bg-bg-muted"
      )}
    >
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-1 min-w-0">
          <NoteIcon recorded={hasRecording} />
          {isPinned && (
            <PinIcon className="w-4.25 h-4.25 stroke-[1.6] fill-current text-text-muted shrink-0" />
          )}
          <span className={cn("text-sm font-medium truncate text-text")}>
            {title}
          </span>
        </div>
      </div>
      <div className="flex items-center gap-1.5 shrink-0">
        {meta && (
          <div
            className={cn(
              "text-xs truncate",
              hasSubtitle && "max-w-[70%]",
              isSelected ? "text-text" : "text-text-muted"
            )}
          >
            {meta}
          </div>
        )}
        <p
          className={cn(
            "min-w-0 flex-1 truncate text-xs min-h-5",
            hasSubtitle ? "text-text-muted" : "text-transparent",
            isSelected ? "opacity-100" : "opacity-70"
          )}
        >
          {hasSubtitle ? cleanSubtitle : "\u00A0"}
        </p>
      </div>
    </div>
  );
}
