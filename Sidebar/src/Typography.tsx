import { useLayoutEffect } from "react";
import { FormatBar } from "./FormatBar";

export type TypographyState = { language: string; dark: boolean; active: string[]; entry: string };

export function Typography({ state, post }: { state: TypographyState; post: (event: object) => void }) {
  useLayoutEffect(() => { document.documentElement.classList.toggle("dark", state.dark); }, [state.dark]);
  return <FormatBar key={state.entry} active={state.active}
                    send={event => post({ action: "format", entry: state.entry, ...event })}/>;
}
