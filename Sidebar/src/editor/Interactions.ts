import { contextMenu } from "./ContextMenu";
import type { Editor } from "@tiptap/core";
import { closeHistory } from "@tiptap/pm/history";
import { linkPreview, type LinkTarget } from "./LinkPreview";


type Item = { key: string; title: string; folder: string };
type Post = (action: string, data?: object) => void;

export function interactions(editor: Editor, post: Post) {
  const root = editor.view.dom;
  const popup = document.createElement("div");
  popup.className = "note-popup";
  popup.hidden = true;
  document.body.append(popup);
  let query = "";
  let active = 0;
  let choice: (() => void)[] = [];
  let trigger = "";
  function hide() {
    popup.hidden = true;
    popup.replaceChildren();
    choice = [];
    trigger = "";
  }
  function show(x: number, y: number) {
    popup.hidden = false;
    popup.style.left = Math.max(4,Math.min(x,innerWidth-popup.offsetWidth-4))+"px";
    popup.style.top = Math.max(4,Math.min(y,innerHeight-popup.offsetHeight-4))+"px";
  }
  function button(text: string, fn: () => void, close = true) {
    const b = document.createElement("button");
    b.textContent = text;
    b.onmousedown = e => e.preventDefault();
    b.onclick = () => { if (close) hide(); fn(); };
    popup.append(b);
    choice.push(b.onclick.bind(b) as () => void);
  }
  function highlight() {
    [...popup.querySelectorAll("button")].forEach((b,i) => b.classList.toggle("chosen",i===active));
  }
  function menu(items: Item[], slash: boolean) {
    const {from} = editor.state.selection;
    const start = from-trigger.length;
    const prefix = trigger;
    hide();
    trigger = prefix;
    active = 0;
    for (const item of items) {
      button(item.title + (item.folder ? " · "+item.folder : ""), () => {
        const chain = editor.chain().focus().deleteRange({from:start,to:from});
        if (slash) chain.toggleTaskList().run();
        else chain.insertContent({type:"wikilink",attrs:{noteTitle:item.key}}).run();
      });
    }
    if (!items.length) return;
    highlight();
    const point = editor.view.coordsAtPos(from);
    show(point.left,point.bottom+5);
  }
  function suggest() {
    if (editor.view.composing || editor.isActive("code") || editor.isActive("codeBlock") ||
        editor.isActive("frontmatter") || !editor.state.selection.empty) { hide(); return; }
    const { $from } = editor.state.selection;
    const before = $from.parent.textBetween(0,$from.parentOffset,"\n","\ufffc");
    const match = before.match(/(?:^\/(?:todo|任务|t|to|tod|任)?$|\[\[[^\[\]\n]*$)/i);
    if (!match) { hide(); return; }
    trigger = match[0];
    if (trigger.startsWith("/")) {
      menu([{key:"task",title:"任务清单",folder:""}],true);
    } else {
      query = trigger.slice(2);
      post("suggest",{text:query});
    }
  }
  const preview = linkPreview(editor, post, target => link(target), () => !popup.hidden);
  function link(target?: LinkTarget) {
    if (target && target.doc !== editor.state.doc) return;
    preview.hide();
    hide();
    const selected = target ?? editor.state.selection;
    const doc = editor.state.doc;
    const existing = target?.href ?? editor.getAttributes("link").href;
    const en = root.closest<HTMLElement>("[lang]")?.lang === "en";
    const input = document.createElement("input");
    input.type = "url";
    input.placeholder = "https://";
    input.setAttribute("aria-label", en ? "Link address" : "链接地址");
    input.value = existing ?? "";
    popup.append(input);
    function apply() {
      const url = input.value.trim();
      if (doc !== editor.state.doc || editor.view.composing) { hide(); return; }
      if (!url || !editor.can().setLink({href:url})) {
        input.setAttribute("aria-invalid", "true"); input.focus(); return;
      }
      editor.view.dispatch(closeHistory(editor.state.tr));
      const chain = editor.chain().focus().setTextSelection({from:selected.from,to:selected.to});
      if (existing && !target) chain.extendMarkRange("link");
      if (selected.from === selected.to && !existing) chain.insertContent({type:"text",text:url,marks:[{type:"link",attrs:{href:url}}]}).run();
      else chain.setLink({href:url}).run();
      editor.view.dispatch(closeHistory(editor.state.tr));
      hide();
    }
    button(en ? "Apply" : "应用",apply,false);
    if (existing) button(en ? "Remove link" : "移除链接",() => {
      if (doc !== editor.state.doc || editor.view.composing) return;
      editor.view.dispatch(closeHistory(editor.state.tr));
      const chain = editor.chain().focus().setTextSelection({from:selected.from,to:selected.to});
      if (!target) chain.extendMarkRange("link");
      chain.unsetLink().run();
      editor.view.dispatch(closeHistory(editor.state.tr));
    });
    input.onkeydown = event => {
      if (event.key === "Escape") { hide(); editor.commands.focus(); }
      if (event.key === "Enter") { event.preventDefault(); apply(); }
    };
    const point = editor.view.coordsAtPos(selected.from);
    show(point.left, point.bottom+5);
    input.focus();
    input.select();
  }
  root.addEventListener("click",event => {
    const target = event.target as Element;
    const wiki = target.closest<HTMLElement>("[data-wikilink]");
    if (wiki) post("jump",{key:wiki.dataset.noteTitle});
    const anchor = target.closest("a");
    if (!anchor) return;
    if (event.metaKey) { event.preventDefault(); post("open",{key:anchor.getAttribute("href")}); }
  });
  contextMenu(editor,post,() => {hide();preview.hide();});
  root.addEventListener("keydown",event => {
    if (event.isComposing || popup.hidden) return;
    if (event.key === "Escape") hide();
    else if (event.key === "Enter" && choice.length) choice[active]();
    else if ((event.key === "ArrowDown" || event.key === "ArrowUp") && choice.length) {
      active = (active + (event.key==="ArrowDown" ? 1 : -1) + choice.length) % choice.length;
      highlight();
    } else return;
    event.preventDefault();
    event.stopImmediatePropagation();
  },true);
  root.addEventListener("mousedown",hide);
  editor.on("update",suggest);
  editor.on("destroy",() => popup.remove());
  return {link, suggest: (text:string,items:Item[]) => {
    if (trigger.startsWith("[[") && text === query) menu(items,false);
  }};
}
