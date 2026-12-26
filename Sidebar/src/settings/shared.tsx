import { ChevronRightIcon } from "../components/icons";
import type { SettingsState } from "../SettingsPage";

export type Props = { state: SettingsState; post: (event: object) => void; children?: React.ReactNode };
export const divider = <div className="border-t border-dashed border-border" />;
export const chevron = <ChevronRightIcon className="size-3.5 transition-transform [[open]>&]:rotate-90" />;
