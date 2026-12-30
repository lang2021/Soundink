import { getMarkRange, type Editor } from "@tiptap/core";
import type { Node as DocumentNode } from "@tiptap/pm/model";
import { closeHistory } from "@tiptap/pm/history";
import type { Transaction } from "@tiptap/pm/state";

export type LinkTarget = { from: number; to: number; href: string; doc: DocumentNode };

// The target belongs to the hovered mark, never the unrelated current selection.
// A document change invalidates it before any clipboard or editing action.
export function linkPreview(editor: Editor, post: (action: string, data?: object) => void,
                            edit: (target: LinkTarget) => void, blocked: () => boolean) {
  const root = editor.view.dom;
  const bar = document.createElement("div");
  bar.className = "note-popup link-preview";
  bar.hidden = true;
  bar.setAttribute("role", "toolbar");
  const labels = {copy:["Copy link","复制链接"],edit:["Edit link","编辑链接"],remove:["Remove link","删除链接"]};
  const url = document.createElement("span");
  url.className = "link-address";
  bar.append(url);
  document.body.append(bar);
  const events = new AbortController(), signal = events.signal;
  let target: LinkTarget | undefined;
  let anchor: HTMLAnchorElement | undefined;
  let timer = 0;
  function hide() {
    clearTimeout(timer);
    bar.hidden = true;
    anchor = undefined;
    target = undefined;
  }
  function valid() {
    return target && target.doc === editor.state.doc && !editor.view.composing && !blocked();
  }
  function later() { clearTimeout(timer); timer = window.setTimeout(hide, 180); }
  function button(key: keyof typeof labels, paths: string, run: (target: LinkTarget) => void) {
    const b = document.createElement("button");
    b.type = "button";
    b.dataset.linkAction = key;
    b.setAttribute("aria-label", labels[key][1]);
    b.dataset.hint = "";
    b.innerHTML = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths}</svg>`;
    b.onmousedown = event => event.preventDefault();
    b.onclick = () => { if (valid()) run(target!); else hide(); };
    bar.append(b);
  }
  button("copy",
    '<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V4H4v12h4"/>',
    t => post("copy", {text:t.href}));
  button("edit",
    '<path d="m15 4 5 5M4 20l5-1L21 7a2 2 0 0 0-5-5L4 14Z"/>',
    t => { hide(); edit(t); });
  button("remove",
    '<path d="m9 15 6-6M4 10l-1 1a5 5 0 0 0 7 7l1-1M14 4l1-1a5 5 0 0 1 7 7l-1 1M3 3l18 18"/>',
    t => {
      hide();
      editor.view.dispatch(closeHistory(editor.state.tr));
      editor.chain().focus().setTextSelection({from:t.from,to:t.to}).unsetLink().run();
      editor.view.dispatch(closeHistory(editor.state.tr));
    });
  function show(a: HTMLAnchorElement) {
    if (blocked() || editor.view.composing || !root.contains(a) || !a.getAttribute("href")) return;
    clearTimeout(timer);
    if (a === anchor && valid() && !bar.hidden) return;
    const pos = editor.view.posAtDOM(a, 0), href = a.getAttribute("href")!;
    const resolved = editor.state.doc.resolve(pos), type = editor.schema.marks.link;
    const mark = resolved.nodeAfter?.marks.find(m => m.type === type && m.attrs.href === href);
    const range = mark && getMarkRange(resolved,type,mark.attrs);
    if (!range) { hide(); return; }
    target = {...range,href,doc:editor.state.doc};
    anchor = a;
    const en = root.closest<HTMLElement>("[lang]")?.lang === "en";
    bar.setAttribute("aria-label", en ? "Link actions" : "链接操作");
    bar.querySelectorAll<HTMLButtonElement>("button").forEach(b => {
      b.setAttribute("aria-label",labels[b.dataset.linkAction as keyof typeof labels][en ? 0 : 1]);
    });
    url.textContent = href;
    url.title = href;
    bar.hidden = false;
    const r = a.getBoundingClientRect();
    bar.style.left = Math.max(4,Math.min(r.left,innerWidth-bar.offsetWidth-4))+"px";
    const y = r.bottom+6;
    bar.style.top = Math.max(4,y+bar.offsetHeight <= innerHeight-4 ? y : r.top-bar.offsetHeight-6)+"px";
  }
  root.addEventListener("pointerover", event => {
    if (event.buttons) return;
    const a = event.target instanceof Element ? event.target.closest("a") : null;
    if (a) show(a);
  }, {signal});
  root.addEventListener("pointerout", event => {
    if (event.relatedTarget instanceof Node && (anchor?.contains(event.relatedTarget) || bar.contains(event.relatedTarget))) return;
    later();
  }, {signal});
  root.addEventListener("focusin", event => {
    if (event.target instanceof HTMLAnchorElement) show(event.target);
  }, {signal});
  bar.addEventListener("pointerenter", () => clearTimeout(timer), {signal});
  bar.addEventListener("pointerleave", later, {signal});
  bar.addEventListener("focusin", () => clearTimeout(timer), {signal});
  bar.addEventListener("focusout", event => {
    if (!(event.relatedTarget instanceof Node && bar.contains(event.relatedTarget))) later();
  }, {signal});
  document.addEventListener("pointerdown", event => {
    if (!(event.target instanceof Node && bar.contains(event.target))) hide();
  }, {signal,capture:true});
  document.addEventListener("scroll", hide, {signal,capture:true});
  window.addEventListener("resize", hide, {signal});
  window.addEventListener("blur", hide, {signal});
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && !bar.hidden) { hide(); editor.commands.focus(); }
  }, {signal});
  const changed = ({transaction}: {transaction: Transaction}) => {
    if (transaction.docChanged) hide();
  };
  editor.on("transaction", changed);
  editor.on("destroy", () => { hide(); events.abort(); bar.remove(); });
  return {hide};
}
