import * as React from "react";
import { cn } from "../../lib/utils";
import * as Menu from "@radix-ui/react-dropdown-menu";
import { CheckIcon, ChevronDownIcon } from "../icons";

export interface SelectProps
  extends React.SelectHTMLAttributes<HTMLSelectElement> {}

const Select = React.forwardRef<HTMLSelectElement, SelectProps>(
  ({ className, children, ...props }, ref) => {
    return (
      <div className="relative">
        <select
          className={cn(
            "flex h-9 w-full items-center justify-between rounded-md border border-border bg-bg px-3 py-2 text-sm text-text",
            "focus:outline focus:outline-accent",
            "disabled:cursor-not-allowed disabled:opacity-50",
            "[&>option]:bg-bg [&>option]:text-text",
            "appearance-none pr-8",
            className
          )}
          ref={ref}
          {...props}
        >
          {children}
        </select>
        <ChevronDownIcon className="absolute right-2.5 top-1/2 -translate-y-1/2 w-4 h-4 stroke-[1.7] text-text-muted pointer-events-none" />
      </div>
    );
  }
);
Select.displayName = "Select";

export { Select };

// Settings menus use a fixed anchor. Native selects align to the chosen row,
// which moves the menu when the choice changes.
type ChoiceProps = {
  id?: string;
  "aria-label"?: string;
  className?: string;
  value: string | number;
  onChange: (value: string) => void;
  children: React.ReactNode;
};

export function SettingsSelect({ id, "aria-label": label, className, value, onChange, children }: ChoiceProps) {
  const trigger = React.useRef<HTMLButtonElement>(null);
  const [open, setOpen] = React.useState(false);
  const options = React.Children.toArray(children).filter(
    (child): child is React.ReactElement<React.OptionHTMLAttributes<HTMLOptionElement>> =>
      React.isValidElement(child) && child.type === "option"
  );
  const selected = options.find(item => String(item.props.value) === String(value));
  function changeOpen(next: boolean) {
    const button = trigger.current;
    if (next && button) {
      const scroll = button.closest<HTMLElement>(".preferences");
      const bottom = button.getBoundingClientRect().bottom;
      const space = Math.min(260, options.length * 32 + 10);
      if (scroll && bottom + space + 10 > window.innerHeight) {
        scroll.scrollTop += bottom + space + 10 - window.innerHeight;
      }
    }
    setOpen(next);
  }
  React.useEffect(() => {
    if (!open) return;
    const close = () => setOpen(false);
    const scroll = trigger.current?.closest(".preferences");
    const onScroll = () => {
      const rect = trigger.current?.getBoundingClientRect();
      if (rect && (rect.top < 0 || rect.bottom + 40 > window.innerHeight)) close();
    };
    scroll?.addEventListener("scroll", onScroll);
    window.addEventListener("blur", close);
    window.addEventListener("resize", close);
    return () => {
      scroll?.removeEventListener("scroll", onScroll);
      window.removeEventListener("blur", close);
      window.removeEventListener("resize", close);
    };
  }, [open]);
  return (
    <Menu.Root modal={false} open={open} onOpenChange={changeOpen}>
      <Menu.Trigger ref={trigger} id={id} aria-label={label} value={value} type="button"
        className={cn("flex h-9 min-w-0 items-center justify-between gap-2 rounded-md border border-border bg-bg px-3 text-sm text-text data-[state=open]:bg-bg-muted", className)}>
        <span className="truncate">{selected?.props.children ?? value}</span>
        <ChevronDownIcon className="size-4 shrink-0 stroke-[1.7] text-text-muted" />
      </Menu.Trigger>
      <Menu.Portal>
        <Menu.Content side="bottom" align="start" sideOffset={5} avoidCollisions={false}
          className="settings-options z-50 rounded-lg border border-border bg-bg p-1 text-sm text-text shadow-lg"
          onEscapeKeyDown={e => e.stopPropagation()}>
          <Menu.RadioGroup value={String(value)} onValueChange={onChange}>
            {options.map(({ props }) => (
              <Menu.RadioItem key={String(props.value)} value={String(props.value)} disabled={props.disabled}
                className="flex items-center gap-2 rounded px-2 py-1.5 outline-none data-[highlighted]:bg-bg-muted">
                <span className="min-w-0 flex-1 truncate">{props.children}</span>
                <span className="size-4 shrink-0">
                  <Menu.ItemIndicator><CheckIcon className="size-4 stroke-[1.7]" /></Menu.ItemIndicator>
                </span>
              </Menu.RadioItem>
            ))}
          </Menu.RadioGroup>
        </Menu.Content>
      </Menu.Portal>
    </Menu.Root>
  );
}
