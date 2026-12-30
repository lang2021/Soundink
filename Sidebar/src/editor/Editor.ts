// Scratch 9a0cf13 Editor.tsx extension setup, adapted for the offline WKWebView.
import { Editor, Extension, type JSONContent } from "@tiptap/core";
import { Code } from "@tiptap/extension-code";
import { Markdown } from "@tiptap/markdown";
import StarterKit from "@tiptap/starter-kit";
import { TableKit } from "@tiptap/extension-table";
import TaskList from "@tiptap/extension-task-list";
import TaskItem from "@tiptap/extension-task-item";
import Image from "@tiptap/extension-image";
import { Plugin, Selection } from "@tiptap/pm/state";
import { CellSelection, TableMap } from "@tiptap/pm/tables";
import { closeHistory } from "@tiptap/pm/history";
import { Decoration, DecorationSet } from "@tiptap/pm/view";
import type { Node } from "@tiptap/pm/model";
import { Frontmatter } from "./Frontmatter";
import { Wikilink } from "./Wikilink";
import "./editor.css";
import { blocks } from "./Blocks";
import { markedContent, textMarks } from "./TextMarks";
import { interactions } from "./Interactions";

type Appearance = { language: string; dark: boolean; width: number; reading: {
  family: string; chinese: string; size: number; weight: number; lineHeight: number;
  direction: string; letterSpacing: number;
}};
type Command = { body?: boolean; switching?: boolean; action: string; text: string; key: string; rows: number; cols: number;
  index: number; all: boolean; style: Appearance; generation: number };

// Markdown permits inline code inside emphasis, links and annotations.
// Let the lexer decide what is literal inside the code span.
const InlineCode = Code.extend({
  excludes: "code",
});

// Never send a file URL to WebKit. Only Swift can resolve local attachments.
const Picture = Image.extend({
  renderHTML({ node }) {
    return ["img", { "data-path": node.attrs.src, alt: node.attrs.alt || node.attrs.src }];
  },
});

function appearance({ language, dark, width, reading: r }: Appearance, root: HTMLElement) {
  document.documentElement.classList.toggle("dark", dark);
  root.lang = language;
  root.dir = r.direction;
  const families = {
    "system-sans": '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif',
    serif: 'ui-serif, Georgia, Cambria, "Times New Roman", Times, serif',
    monospace: "ui-monospace, 'SF Mono', SFMono-Regular, Menlo, Monaco, 'Courier New', monospace",
  };
  const family = families[r.family as keyof typeof families] ?? families["system-sans"];
  const set = (key: string, value: string | number) => root.style.setProperty("--editor-" + key, String(value));
  set("font-family", r.chinese ? JSON.stringify(r.chinese) + ", " + family : family);
  set("max-width", width + "px");
  set("base-font-size", r.size + "px");
  set("bold-weight", r.weight);
  set("line-height", r.lineHeight);
  root.style.letterSpacing = r.letterSpacing + "px";
  [2.25, 1.75, 1.5, 1.25, 1, 1].forEach((n,i) => set("h" + (i+1) + "-size", r.size*n + "px"));
}

// Keep source spelling and whitespace for unedited blocks. If the token stream
// cannot be mapped losslessly, leave that document to the native editor.
function rewriteTable(editor: Editor, before: Node, after: Node, raw: string) {
  if (before.type.name !== "table" || after.type !== before.type || before.childCount !== after.childCount) return;
  const md = editor.markdown!;
  const lines = raw.split("\n");
  if (lines.length !== before.childCount + 1) return;
  for (let r = 0; r < before.childCount; r++) {
    const old = before.child(r), next = after.child(r);
    if (old.eq(next)) continue;
    if (old.childCount !== next.childCount) return;
    const line = r ? r+1 : 0;
    const cells = lines[line].split(/(?<!\\)\|/);
    const offset = cells[0].trim() === "" ? 1 : 0;
    for (let i = 0; i < old.childCount; i++) {
      const a = old.child(i), b = next.child(i);
      if (a.eq(b)) continue;
      const value = cells[i+offset];
      if (value === undefined) return;
      const inline = (n: Node) => md.serialize({type:"doc",content:[markedContent(n.firstChild!.toJSON())]});
      const previous = inline(a), updated = inline(b);
      const start = previous.length;
      let left = 0, right = 0;
      while (left < start && previous[left] === updated[left]) left++;
      while (right < start-left && right < updated.length-left &&
             previous.at(-1-right) === updated.at(-1-right)) right++;
      const changed = previous.slice(left, previous.length-right);
      const replacement = updated.slice(left, updated.length-right);
      const pos = value.indexOf(changed);
      cells[i+offset] = changed && pos >= 0 && pos === value.lastIndexOf(changed)
        ? value.slice(0,pos)+replacement+value.slice(pos+changed.length)
        : value.replace(value.trim(), updated);
    }
    lines[line] = cells.join("|");
  }
  const result = lines.join("\n");
  const parsed = md.parse(result).content;
  if (parsed?.length === 1 && editor.schema.nodeFromJSON(parsed[0]).eq(after)) return result;
}

// Keep only context-independent JSON in this web view. The source map,
// selection, history and resolved image URLs belong to each new document.
function blockCache() {
  const entries = new Map<string, JSONContent>();
  let size = 0;
  return (raw: string, parse: () => JSONContent) => {
    if (raw.length > 4096) return parse();
    const hit = entries.get(raw);
    if (hit) {
      entries.delete(raw);
      entries.set(raw, hit);
      return hit;
    }
    const value = parse();
    while (entries.size >= 1536 || size + raw.length > 256 * 1024) {
      const oldest = entries.keys().next().value!;
      entries.delete(oldest);
      size -= oldest.length;
    }
    entries.set(raw, value);
    size += raw.length;
    return value;
  };
}

function writer(editor: Editor, original: string, cached: ReturnType<typeof blockCache>) {
  const md = editor.markdown!;
  const source = original.replace(/\r\n/g, "\n");
  const tokens = md.instance.lexer(source);
  // Inspect actual HTML before TipTap converts it. Code spans and fenced
  // blocks are literal tokens, even when they contain tag-shaped text.
  md.instance.walkTokens(tokens, token => {
    if (token.type === "html") throw Error("native syntax");
  });
  const blocks: {raw: string; gap: string; type: string}[] = [];
  // Marked normalizes whitespace at the end of a table token (including a
  // final space-only line). Map its meaningful prefix into the original text,
  // and take separators from that text rather than normalized token.raw.
  let prefix = "", offset = 0;
  function separator(text: string) {
    const previous = blocks.at(-1);
    if (!previous) { prefix = text; return; }
    const horizontal = text.match(/^[ \t]*/)?.[0] ?? "";
    previous.raw += horizontal;
    previous.gap = text.slice(horizontal.length);
  }
  for (const token of tokens) {
    if (token.type === "space") continue;
    const core = token.raw.replace(/[ \t\n]+$/, "");
    const whitespace = source.slice(offset).match(/^[ \t\n]*/)?.[0] ?? "";
    const leading = core.match(/^[ \t\n]*/)?.[0] ?? "";
    const start = offset + whitespace.length - leading.length;
    if (!core || start < offset || !source.startsWith(core,start)) throw Error("unmapped source");
    separator(source.slice(offset,start));
    blocks.push({raw:core, type:token.type, gap:""});
    offset = start + core.length;
  }
  const tail = source.slice(offset);
  if (/[^ \t\n]/.test(tail)) throw Error("unmapped source");
  separator(tail);
  if (prefix + blocks.map(b => b.raw+b.gap).join("") !== source) throw Error("unmapped source");
  // Parse complete top-level tokens in isolation. The shared Markdown lexer can
  // otherwise yield an empty blockquote following a nested task list.
  const parse = (raw: string) => {
    const formula = raw.match(/^\$\$([\s\S]+?)\$\$$/);
    if (formula) return {type:"blockMath",attrs:{latex:formula[1].trim()}};
    const parts = md.parse(raw.replace(/^~~~([^\n]*)\n([\s\S]*?)\n~~~$/,"\x60\x60\x60$1\n$2\n\x60\x60\x60")).content ?? [];
    if (parts.length !== 1) throw Error("unsupported block");
    return parts[0];
  };
  const content = blocks.map(({raw, type}) =>
    type === "paragraph" || type === "heading" ? cached(raw, () => parse(raw)) : parse(raw)
  );
  if (content.length) {
    editor.chain().setMeta("addToHistory", false)
      .setContent({type:"doc",content},{errorOnInvalidContent:true,emitUpdate:false}).run();
  }
  const initial = editor.state.doc;
  if (content.length && initial.childCount !== content.length) throw Error("unmapped blocks");
  editor.view.dispatch(editor.state.tr.setSelection(Selection.atStart(initial)));
  const positions = new Map<Node,number>();
  initial.forEach((n,_,i) => positions.set(n,i));
  return () => {
    const doc = editor.state.doc;
    if (doc.eq(initial)) return original;
    let output = blocks.length ? prefix : "";
    doc.forEach((node,_,i) => {
      const pos = positions.get(node) ?? (i < initial.childCount && node.eq(initial.child(i)) ? i : -1);
      const block = blocks[pos];
      if (block) output += block.raw;
      else if (node.type.name !== "paragraph" || node.content.size)
        output += (blocks[i] && i < initial.childCount && rewriteTable(editor,initial.child(i),node,blocks[i].raw))
          || md.serialize({type:"doc",content:[markedContent(node.toJSON())]});
      if (i+1 < doc.childCount) {
        const next = positions.get(doc.child(i+1));
        const sameSlot = doc.childCount === initial.childCount && (pos === i || next === i+1);
        output += block && next === pos+1 ? block.gap : sameSlot && blocks[i]?.gap ? blocks[i].gap : "\n\n";
      }
    });
    output += blocks.at(-1)?.gap ?? "";
    return original.includes("\r\n") ? output.replace(/\n/g,"\r\n") : output;
  };
}

export function installEditor(post: (event: object) => void) {
  const root = document.getElementById("root")!;
  root.className = "manuscript";
  const cached = blockCache();
  let editor: Editor, generation = 0, query = "", index = 0;
  let actions: ReturnType<typeof interactions>;
  let composing = false;
  let cutID = 0;
  let pendingCut: {ticket: number; apply: () => boolean} | undefined;
  let hits: {from:number; to:number}[] = [];
  const send = (action: string, data = {}) => post({ action, generation, ...data });
  const search = Extension.create({
    name: "findInNote",
    addProseMirrorPlugins: () => [new Plugin({props: {
      decorations: state => DecorationSet.create(state.doc, hits.filter(hit => hit.to <= state.doc.content.size).map(({from,to},i) =>
        Decoration.inline(from,to,{class:i === index ? "search-match-active" : "search-match"}))),
    }})],
  });
  function find(scroll: boolean) {
    hits = [];
    if (query) {
      const re = new RegExp(query.replace(/[.*+?^$()|[\]\\{}]/g,"\\$&"),"giu");
      editor.state.doc.descendants((node,pos) => {
        if (node.text) for (const m of node.text.matchAll(re)) {
          hits.push({from:pos+m.index!,to:pos+m.index!+m[0].length});
        }
      });
    }
    if (index >= hits.length) index = 0;
    editor.view.dispatch(editor.state.tr.setMeta("find",true));
    send("matches",{hits,index,query});
    if (scroll) root.querySelector(".search-match-active")?.scrollIntoView({block:"nearest"});
  }
  const names: Record<string,string> = {bullet:"bulletList",ordered:"orderedList",task:"taskList",
    quote:"blockquote",block:"codeBlock",wiki:"wikilink"};
  function selection() {
    const active = ["bold","italic","strike","code","link","table","image",...Object.keys(names)]
      .filter(k => editor.isActive(names[k] ?? k));
    for (const level of [1,2,3,4]) if (editor.isActive("heading",{level})) active.push("h"+level);
    send("selection",{active});
  }
  function format({key,rows,cols}: Command) {
    const chain = editor.chain().focus();
    const {doc,selection:{from,to}} = editor.state;
    const text = doc.textBetween(from,to);
    switch (key) {
      case "link": return actions.link();
      case "image": return send("imagePicker");
      case "bold": return chain.toggleBold().run();
      case "italic": return chain.toggleItalic().run();
      case "strike": return chain.toggleStrike().run();
      case "code": return chain.toggleCode().run();
      case "h1": case "h2": case "h3": case "h4":
        return chain.toggleHeading({level:Number(key[1]) as 1|2|3|4}).run();
      case "bullet": return chain.toggleBulletList().run();
      case "ordered": return chain.toggleOrderedList().run();
      case "task": return chain.toggleTaskList().run();
      case "quote": return chain.toggleBlockquote().run();
      case "block": return chain.toggleCodeBlock().run();
      case "rule": return chain.setTextSelection(to).setHorizontalRule().run();
      case "table": return chain.setTextSelection(to).insertTable({rows,cols,withHeaderRow:true}).run();
      case "math": return chain.insertContent({type:"blockMath",attrs:{latex:text || "x"}}).run();
      case "wiki": {
        if (!editor.state.selection.$from.sameParent(editor.state.selection.$to)) return false;
        const prefix = key === "wiki" ? "[[" : "$$\n";
        const field = text;
        const suffix = key === "wiki" ? "]]" : "\n$$";
        const start = from + prefix.length;
        return chain.insertContent({type:"text",text:prefix+field+suffix})
          .setTextSelection({from:start,to:start+field.length}).run();
      }
    }
  }
  function load(text: string) {
    if (/^ {0,3}\[[^\]]+\]:|!\[\[|\r(?!\n)/m.test(text)) throw Error("native syntax");
    // Destroy the old editor before installing a new undo stack and selection.
    editor?.destroy();
    hits = [];
    editor = new Editor({
      element: root,
      extensions: [StarterKit.configure({
          code: false, codeBlock: false, trailingNode: false,
          link: {
            openOnClick: false, autolink: false,
            // TipTap rejects simple relative paths such as docs/. Only add
            // paths with a local first segment and no scheme or authority.
            isAllowedUri: (url, { defaultValidate }) =>
              defaultValidate(url) || /^[a-z0-9_.-]+\/(?!\/)[a-z0-9_./-]*$/i.test(url),
          },
        }),
        InlineCode, ...blocks(send,() => editor), Picture,TaskList,TaskItem.configure({nested:true}),TableKit.configure({table:{resizable:false,HTMLAttributes:{class:"not-prose"}}}),
        Frontmatter,Wikilink,...textMarks,Markdown,search],
      content: "",
      editorProps: { attributes:{class:"prose prose-lg dark:prose-invert",spellcheck:"false"},
        clipboardTextSerializer: (slice, view) => {
          const selection = view.state.selection;
          if (selection instanceof CellSelection || slice.content.childCount === 1 && slice.content.firstChild?.type.name === "table") {
            const table = slice.content.firstChild?.type.name === "table"
              ? slice.content.firstChild : editor.schema.nodes.table.create(null,slice.content);
            const map = TableMap.get(table);
            const seen = new Set<number>();
            const rows: string[] = [];
            for (let row = 0; row < map.height; row++) {
              const cells: string[] = [];
              for (let col = 0; col < map.width; col++) {
                const position = map.map[row * map.width + col];
                const cell = table.nodeAt(position);
                cells.push(seen.has(position) ? "" : cell?.textBetween(0,cell.content.size,"\n") ?? "");
                seen.add(position);
              }
              rows.push(cells.join("\t"));
            }
            return rows.join("\n");
          }
          if (slice.content.childCount === 1 && slice.content.firstChild?.type.name === "codeBlock")
            return slice.content.firstChild.textContent;
          for (let depth = selection.$from.depth; depth > 0; depth--) {
            if (selection.$from.node(depth).type.name === "table")
              return slice.content.textBetween(0,slice.content.size,"\n");
          }
          const content = slice.content.toJSON() ?? [];
          return editor.markdown!.serialize(markedContent({type:"doc",content}));
        },
        handlePaste: (_, event) => {
          const file = event.clipboardData?.files[0];
          if (!file || !file.type.startsWith("image/") || file.size > 32000000) return false;
          const reader = new FileReader();
          const current = generation;
          reader.onload = () => {
            if (current === generation) send("imagePaste",{text:String(reader.result).split(",")[1]});
          };
          reader.readAsDataURL(file);
          return true;
        },
        handleKeyDown: (_,event) => {
          if (event.key !== "Escape" || event.isComposing) return false;
          send("escape"); return true;
        }},
    });
    const markdown = writer(editor,text,cached);
    actions = interactions(editor,send);
    root.scrollTop = 0;
    editor.on("focus",() => { send("focus"); selection(); });
    editor.on("selectionUpdate",selection);
    editor.on("update",() => {
      send("change",{text:markdown()});
      selection();
      if (query) find(false);
    });
    send("selection",{active:[]});
    if (query) find(true);
  }
  root.addEventListener("scroll", () => {
    const top = root.getBoundingClientRect().top;
    const block = [...root.querySelectorAll(".prose > *")].find(n => n.getBoundingClientRect().bottom > top);
    if (block) send("visible",{text:block.textContent?.trim().slice(0,80)});
  });
  document.addEventListener("compositionstart",() => { composing = true; send("composition",{active:true}); });
  document.addEventListener("compositionend",() => {
    const current = generation;
    queueMicrotask(() => { if (generation === current) { composing = false; send("composition",{active:false}); } });
  });
  root.addEventListener("mousedown",e => { if (e.target === root) send("leave"); });
  Object.assign(window,{ manuscriptEditingCommand(c: {action: "copy" | "cut" | "paste" | "undo" | "redo" | "selectAll" | "commitCut"; generation: number; text?: string; html?: string; ticket?: number}) {
    if (c.generation !== generation || composing) return {};
    if (c.action === "commitCut") {
      const cut = pendingCut;
      pendingCut = undefined;
      return {applied: !!cut && cut.ticket === c.ticket && cut.apply()};
    }
    pendingCut = undefined;
    const active = document.activeElement;
    if (active instanceof HTMLSelectElement || active instanceof HTMLButtonElement) return {native:true};
    const field = active instanceof HTMLInputElement || active instanceof HTMLTextAreaElement ? active : undefined;
    if (field) {
      if (field.disabled || field instanceof HTMLInputElement && field.type === "password") return {};
      const start = field.selectionStart, end = field.selectionEnd;
      if (start === null || end === null) return {native:true};
      if (c.action === "selectAll") { field.select(); return {}; }
      if (c.action === "undo" || c.action === "redo") {
        if (!field.readOnly) document.execCommand(c.action);
        return {};
      }
      if (c.action === "paste") {
        if (!field.readOnly) {
          const text = c.text || new DOMParser().parseFromString(c.html ?? "","text/html").body.textContent || "";
          if (text && !document.execCommand("insertText",false,text)) return {native:true};
        }
        return {};
      }
      if (start === end) return {};
      const text = field.value.slice(start,end);
      if (c.action !== "cut" || field.readOnly) return {text,html:""};
      const value = field.value;
      const ticket = ++cutID;
      pendingCut = {ticket,apply: () => document.activeElement === field && field.value === value &&
        field.selectionStart === start && field.selectionEnd === end && document.execCommand("delete")};
      return {text,html:"",ticket};
    }
    if (active && !editor.view.dom.contains(active) && active !== document.body && active !== root) return {native:true};
    if (c.action === "selectAll") { editor.commands.selectAll(); return {}; }
    if (c.action === "undo" || c.action === "redo") {
      editor.commands[c.action]();
      return {};
    }
    if (c.action === "paste") {
      const data = new DataTransfer();
      if (c.html) data.setData("text/html",c.html);
      if (c.text) data.setData("text/plain",c.text);
      editor.view.dispatch(closeHistory(editor.state.tr));
      editor.view.dom.dispatchEvent(new ClipboardEvent("paste",{clipboardData:data,bubbles:true,cancelable:true}));
      editor.view.dispatch(closeHistory(editor.state.tr));
      return {};
    }
    if (editor.state.selection.empty) return {};
    const data = new DataTransfer();
    editor.view.dom.dispatchEvent(new ClipboardEvent("copy",{clipboardData:data,bubbles:true,cancelable:true}));
    if (!data.types.length) return {};
    if (c.action !== "cut") return {text:data.getData("text/plain"),html:data.getData("text/html")};
    const state = editor.state;
    const ticket = ++cutID;
    pendingCut = {ticket,apply: () => {
      if (document.activeElement !== active || editor.state.doc !== state.doc || !editor.state.selection.eq(state.selection)) return false;
      editor.view.dispatch(closeHistory(editor.state.tr));
      editor.commands.deleteSelection();
      editor.view.dispatch(closeHistory(editor.state.tr));
      return true;
    }};
    return {text:data.getData("text/plain"),html:data.getData("text/html"),ticket};
  }});
  Object.assign(window,{ manuscriptCommand(c:Command) {
    if (c.action === "load") {
      if (c.switching) {
        query = "";
        index = 0;
      }
      generation = c.generation;
      pendingCut = undefined;
      composing = false;
      load(c.text);
      if (c.key) [...root.querySelectorAll(".prose > *")].find(n => n.textContent?.includes(c.key))?.scrollIntoView();
      return;
    }
    if (c.generation !== generation) return;
    switch (c.action) {
      case "copyHTML": {
        const copy = editor.view.dom.cloneNode(true) as HTMLElement;
        copy.querySelectorAll(".code-options, .ProseMirror-separator, .ProseMirror-trailingBreak, [hidden]").forEach(n => n.remove());
        copy.querySelectorAll("[contenteditable]").forEach(n => n.removeAttribute("contenteditable"));
        send("html",{text:copy.innerHTML});
        break;
      }
      case "suggest": actions.suggest(c.text, (c as Command & {items: Parameters<typeof actions.suggest>[1]}).items); break;
      case "insertImage": editor.chain().focus().setImage({src:c.key,alt:"图片"}).run(); break;
      case "style": appearance(c.style,root); break;
      case "focus":
        if (c.body) {
          const first = editor.state.doc.firstChild;
          if (first?.type.name === "heading") {
            if (editor.state.doc.childCount === 1)
              editor.commands.insertContentAt(first.nodeSize,{type:"paragraph"});
            editor.commands.setTextSelection(first.nodeSize+1);
          } else editor.commands.setTextSelection(1);
        }
        if (c.all) editor.commands.setTextSelection({from:1,to:1+editor.state.doc.firstChild!.content.size});
        editor.commands.focus(); break;
      case "format": format(c); selection(); break;
      case "find": query=c.text; index=c.index; find(true); break;
      case "replace": {
        if (c.key !== query) return;
        const tr = closeHistory(editor.state.tr);
        for (const {from,to} of (c.all ? hits.slice().reverse() : hits.slice(index,index+1))) tr.insertText(c.text,from,to);
        editor.view.dispatch(tr); break;
      }
      case "image":
        for (const image of root.querySelectorAll<HTMLImageElement>("img[data-path]"))
          if (image.dataset.path === c.key) image.src="data:image/png;base64,"+c.text;
        break;
    }
  }});
  post({action:"ready"});
}
