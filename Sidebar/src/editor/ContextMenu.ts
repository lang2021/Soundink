import type { Editor } from "@tiptap/core";
import { closeHistory } from "@tiptap/pm/history";
import { colors, selectedText } from "./TextMarks";

function panel() {
  const el = document.createElement("div");
  el.className = "note-popup text-menu";
  el.setAttribute("role","menu");
  el.onmousedown = e => e.preventDefault();
  el.oncontextmenu = e => e.preventDefault();
  return el;
}

function place(el: HTMLElement, x:number, y:number) {
  document.body.append(el);
  el.style.left = Math.max(4,Math.min(x,innerWidth-el.offsetWidth-4))+"px";
  el.style.top = Math.max(4,Math.min(y,innerHeight-el.offsetHeight-4))+"px";
}

export function contextMenu(editor: Editor, post:(action:string,data:object)=>void, hide:()=>void) {
  const root = editor.view.dom;
  const menu = panel(), sub = panel();
  const events = new AbortController();
  const signal = events.signal;
  let opener: HTMLButtonElement | undefined;
  let timer = 0;
  function fold() {
    clearTimeout(timer);
    opener?.setAttribute("aria-expanded","false");
    sub.remove();
  }
  function dismiss() {
    fold();
    menu.remove();
    menu.replaceChildren();
    sub.replaceChildren();
    opener = undefined;
  }
  function choose(el:HTMLButtonElement) {
    el.parentElement?.querySelector(".chosen")?.classList.remove("chosen");
    el.classList.add("chosen");
    el.scrollIntoView({block:"nearest"});
  }
  function expand() {
    if (!opener) return;
    clearTimeout(timer);
    opener.setAttribute("aria-expanded","true");
    const rect = menu.getBoundingClientRect();
    const top = opener.getBoundingClientRect().top-5;
    place(sub,rect.right-1,top);
    if (rect.right+sub.offsetWidth > innerWidth-4)
      place(sub,rect.left-sub.offsetWidth+1,top);
  }
  function item(parent:HTMLElement,key:string,title:string,run:()=>void,disabled=false) {
    const b = document.createElement("button");
    b.dataset.command = key;
    b.setAttribute("role","menuitem");
    b.disabled = disabled;
    b.textContent = title;
    b.onmouseenter = () => {
      choose(b);
      if (b === opener) expand();
      else if (parent === menu) {
        clearTimeout(timer);
        timer = window.setTimeout(fold,180);
      }
    };
    b.onclick = () => { if (b !== opener) dismiss(); run(); };
    parent.append(b);
    return b;
  }
  sub.onmouseenter = () => { clearTimeout(timer); if (opener) choose(opener); };
  root.addEventListener("contextmenu",event => {
    if (editor.view.composing) return;
    event.preventDefault();
    dismiss();
    hide();
    const en = root.closest<HTMLElement>("[lang]")?.lang === "en";
    const selection = selectedText(editor,event);
    const cell = (event.target as Element).closest("td,th");
    if (!selection) {
      const p = editor.view.posAtCoords({left:event.clientX,top:event.clientY});
      if (p) editor.commands.setTextSelection(p.pos);
    }
    function clipboard() {
      for (const [key,zh,label] of [["cut","剪切","Cut"],["copy","复制","Copy"],["paste","粘贴","Paste"]])
        item(menu,key,en ? label : zh,()=>post("clipboardCommand",{key}),!selection && key !== "paste");
    }
    if (!cell || selection) clipboard();
    if (selection?.valid) {
      menu.append(document.createElement("hr"));
      const {from,to} = editor.state.selection;
      const text = editor.state.doc.textBetween(from,to,"\n").trim();
      if (text && !text.includes("\n") && Array.from(text).length <= 80)
        item(menu,"addTerm",en ? "Add to glossary":"添加到个人术语库",()=>post("addTerm",{text}));
      const label = selection.highlighted ? (en ? "Remove highlight":"取消高亮") : (en ? "Highlight":"高亮");
      item(menu,"highlight",label,()=>selection.apply("highlight"));
      opener = item(menu,"ink",en ? "Text color":"文字颜色",expand);
      opener.setAttribute("aria-haspopup","menu");
      opener.setAttribute("aria-expanded","false");
      for (const [key,zh,label] of [["default","默认","Default"],["red","红色","Red"],
          ["blue","蓝色","Blue"],["green","绿色","Green"]] as const) {
        const b = item(sub,key,en ? label : zh,()=>selection.apply(key));
        b.setAttribute("role","menuitemradio");
        b.setAttribute("aria-checked",String(selection.ink===key));
        if (key !== "default") b.style.setProperty("--swatch",colors[key]);
      }
    }
    if (cell) {
      if (selection) menu.append(document.createElement("hr"));
      for (const [key,zh,label] of [["addRowAfter","下方插行","Insert row below"],["deleteRow","删除行","Delete row"],
          ["addColumnAfter","右侧插列","Insert column right"],["deleteColumn","删除列","Delete column"],
          ["toggleHeaderRow","切换表头","Toggle header"]] as const) {
        item(menu,key,en ? label : zh,()=> {
          editor.view.dispatch(closeHistory(editor.state.tr));
          editor.commands[key]();
          editor.commands.focus();
        });
      }
    }
    if (cell && !selection) {
      menu.append(document.createElement("hr"));
      clipboard();
    }
    place(menu,event.clientX,event.clientY);
  });
  root.addEventListener("keydown",event => {
    if (!menu.isConnected) return;
    const parent = sub.isConnected ? sub : menu;
    const items = [...parent.querySelectorAll<HTMLButtonElement>("button:enabled")];
    const idx = items.findIndex(b=>b.classList.contains("chosen"));
    switch (event.key) {
      case "Escape": case "ArrowLeft": sub.isConnected ? fold() : dismiss(); break;
      case "ArrowRight": if (opener && items[idx]===opener) { expand(); choose(sub.querySelector("button")!); } break;
      case "ArrowUp": choose(items[idx<=0 ? items.length-1 : idx-1]); break;
      case "ArrowDown": choose(items[(idx+1)%items.length]); break;
      case "Enter": items[idx]?.click(); break;
      default: dismiss(); return;
    }
    event.preventDefault();
    event.stopImmediatePropagation();
  },true);
  document.addEventListener("mousedown",e=>{
    if (!menu.contains(e.target as Node) && !sub.contains(e.target as Node)) dismiss();
  },{signal,capture:true});
  root.parentElement?.addEventListener("scroll",dismiss,{signal});
  window.addEventListener("resize",dismiss,{signal});
  window.addEventListener("blur",dismiss,{signal});
  editor.on("blur",dismiss);
  editor.on("update",dismiss);
  editor.on("destroy",()=>{ events.abort(); dismiss(); });
}
