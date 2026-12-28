import { Mark, type Editor, type JSONContent } from "@tiptap/core";
import { TextSelection } from "@tiptap/pm/state";
import { closeHistory } from "@tiptap/pm/history";

export const colors = { red:"#B42318", blue:"#175CD3", green:"#087443" };
const palette = Object.keys(colors);
const span = (hex: string) => `<span style="color:${hex}">`;

// TipTap 3.20 tracks active Markdown marks by name. Separate names keep
// adjacent runs of different colors distinct when serializing a paragraph.
function inlineMark(name: string, hex?: string) {
  const open = hex ? span(hex) : "==";
  const close = hex ? "</span>" : "==";
  return Mark.create({
    name, inclusive:false,
    group: hex ? "ink" : undefined,
    excludes: hex ? "ink" : name,
    renderHTML: () => hex
      ? ["span", {"data-ink":name, style:"color:"+hex}, 0]
      : ["mark", {}, 0],
    markdownTokenName:name,
    markdownTokenizer: {
      name, level:"inline", start:open,
      tokenize(src, _, lexer) {
        if (!src.startsWith(open)) return;
        const end = src.indexOf(close,open.length);
        if (end <= open.length) return;
        const text = src.slice(open.length,end);
        if (text.includes("\n")) return;
        return {type:name, raw:src.slice(0,end+close.length), text, tokens:lexer.inlineTokens(text)};
      },
    },
    parseMarkdown: (token,h) => h.applyMark(name,h.parseInline(token.tokens ?? [])),
    renderMarkdown: (node,h) => open+h.renderChildren(node)+close,
  });
}

export const textMarks = [inlineMark("highlight"),
  ...Object.entries(colors).map(([name,hex]) => inlineMark(name,hex))];

// Close annotations within each text run. The default writer can cross
// delimiters when only the first half of a highlighted phrase has a color.
export function markedContent(node: JSONContent): JSONContent {
  if (!node.content) return node;
  const content = node.content.map((child,i,items) => {
    if (!child.text || !child.marks?.length) return markedContent(child);
    const shared = child.marks.some(({type}) =>
      (type === "highlight" || palette.includes(type)) &&
      [items[i-1],items[i+1]].some(n=>n?.marks?.some(m=>m.type===type)));
    // TipTap closes marks in schema order. Serialize a nested code span as
    // one literal so the outer emphasis or link closes after the backticks.
    const nestedCode = child.marks.length > 1 && child.marks.some(m => m.type === "code");
    if (!shared && !nestedCode) return child;
    let text = child.text;
    const marks = child.marks.filter(({type}) => {
      if (type === "code" && nestedCode) {
        const ticks = text.match(/`+/g) ?? [];
        const fence = "`".repeat(1 + Math.max(0, ...ticks.map(run => run.length)));
        const pad = /^`|`$|^ .* $/.test(text) && text.trim() ? " " : "";
        text = fence + pad + text + pad + fence;
      }
      else if (type === "highlight") text = "=="+text+"==";
      else if (palette.includes(type)) text = span(colors[type as keyof typeof colors])+text+"</span>";
      else return true;
      return false;
    });
    return {...child,text,marks};
  });
  return {...node,content};
}

export function selectedText(editor: Editor, event: MouseEvent) {
  const selection = editor.state.selection;
  if (!(selection instanceof TextSelection) || selection.empty || editor.view.composing) return;
  const native = window.getSelection();
  if (!native?.rangeCount || !Array.from(native.getRangeAt(0).getClientRects()).some(r =>
    event.clientX >= r.left && event.clientX <= r.right && event.clientY >= r.top && event.clientY <= r.bottom)) return;
  const {from,to} = selection;
  let valid = true;
  editor.state.doc.nodesBetween(from,to,node => {
    if (node.type.spec.code || node.type.name === "frontmatter" || node.isInline &&
        (!node.isText || node.marks.some(m => m.type.spec.code))) valid = false;
  });
  const {marks} = editor.schema;
  return {
    valid, highlighted:editor.isActive("highlight"),
    ink:palette.find(key => editor.isActive(key)) ??
      (palette.some(key => editor.state.doc.rangeHasMark(from,to,marks[key])) ? "mixed" : "default"),
    apply(key:string) {
      if (!valid || selection.$from.doc !== editor.state.doc ||
          !selection.eq(editor.state.selection) || editor.view.composing) return;
      const tr = closeHistory(editor.state.tr);
      if (key === "highlight") {
        if (editor.isActive(key)) tr.removeMark(from,to,marks.highlight);
        else tr.addMark(from,to,marks.highlight.create());
      } else if (key === "default" || palette.includes(key)) {
        for (const name of palette) tr.removeMark(from,to,marks[name]);
        if (key !== "default") tr.addMark(from,to,marks[key].create());
      } else return;
      tr.setSelection(TextSelection.create(tr.doc,to)).removeStoredMark(marks.highlight);
      for (const name of palette) tr.removeStoredMark(marks[name]);
      editor.view.dispatch(tr);
      editor.view.focus();
    }
  };
}
