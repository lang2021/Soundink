import type { Editor } from "@tiptap/core";
import { CodeBlockLowlight } from "@tiptap/extension-code-block-lowlight";
import { renderMermaidSVG } from "beautiful-mermaid";
import { lowlight, SUPPORTED_LANGUAGES } from "./lowlight";
import { ScratchBlockMath } from "./MathExtensions";
import "katex/dist/katex.min.css";

type Send = (action: string, data?: object) => void;

export function blocks(send: Send, getEditor: () => Editor) {
  const code = CodeBlockLowlight.extend({
    addNodeView() {
      return ({node,editor,getPos}) => {
        const dom = document.createElement("div");
        const pre = document.createElement("pre");
        const contentDOM = document.createElement("code");
        const controls = document.createElement("div");
        controls.className = "code-options";
        controls.contentEditable = "false";
        const language = document.createElement("select");
        language.setAttribute("aria-label","代码语言");
        for (const item of SUPPORTED_LANGUAGES) language.add(new Option(item.label,item.value));
        const copy = document.createElement("button");
        copy.textContent = "复制";
        copy.onclick = () => send("copy",{text:node.textContent});
        const diagram = document.createElement("button");
        const image = document.createElement("img");
        image.contentEditable = "false";
        image.alt = "Mermaid";
        image.hidden = true;
        const preview = () => {
          try {
            const svg = renderMermaidSVG(node.textContent, {bg:"#ffffff",fg:"#252525"});
            image.src = "data:image/svg+xml;charset=utf-8,"+encodeURIComponent(svg.replace(/@import[^\n]*/g,""));
            pre.hidden = true;
            image.hidden = false;
            diagram.textContent = "源码";
          } catch {
            diagram.textContent = "图示有误";
            pre.hidden = false;
            image.hidden = true;
          }
        };
        diagram.onclick = () => {
          if (image.hidden) preview();
          else { image.hidden = true; pre.hidden = false; diagram.textContent = "图示"; }
        };
        language.onchange = () => {
          const pos = getPos();
          if (pos != null) editor.view.dispatch(editor.state.tr.setNodeMarkup(pos,undefined,{language:language.value || null}));
        };
        const update = (next: typeof node) => {
          if (next.type !== node.type) return false;
          node = next;
          language.value = node.attrs.language ?? "";
          diagram.hidden = node.attrs.language !== "mermaid";
          diagram.textContent = "图示";
          image.hidden = true;
          pre.hidden = false;
          return true;
        };
        update(node);
        pre.append(contentDOM);
        controls.append(language,diagram,copy);
        dom.append(controls,pre,image);
        return {dom,contentDOM,update,
          ignoreMutation: mutation => !contentDOM.contains(mutation.target),
          stopEvent: event => controls.contains(event.target as Node)};
      };
    }
  }).configure({lowlight,defaultLanguage:null});
  const math = ScratchBlockMath.configure({
    katexOptions:{throwOnError:false,displayMode:true,trust:false},
    onClick: (node,pos) => {
      const dialog = document.createElement("dialog");
      dialog.className = "note-popup";
      const input = document.createElement("textarea");
      input.value = node.attrs.latex;
      dialog.append(input);
      const apply = document.createElement("button");
      apply.textContent = "应用 ⌘↵";
      const cancel = document.createElement("button");
      cancel.textContent = "取消";
      dialog.append(apply,cancel);
      dialog.onclose = () => dialog.remove();
      cancel.onclick = () => dialog.close();
      apply.onclick = () => {
        if (input.value.trim()) {
          const editor = getEditor();
          editor.view.dispatch(editor.state.tr.setNodeMarkup(pos,undefined,{latex:input.value.trim()}));
          dialog.close();
        }
      };
      input.onkeydown = event => {
        if (event.metaKey && event.key === "Enter" && !event.isComposing) apply.click();
      };
      document.body.append(dialog);
      dialog.showModal();
      input.focus();
    }
  });
  return [code,math];
}
