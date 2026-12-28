import type { Editor } from "@tiptap/core";
import { CodeBlockLowlight } from "@tiptap/extension-code-block-lowlight";
import type { Mermaid } from "mermaid";

declare global {
  interface Window {
    soundinkMermaid?: Mermaid;
    diagramEngineReady?: (error?: string) => void;
  }
}
let engine: Promise<Mermaid> | undefined;
function diagramEngine(send: Send): Promise<Mermaid> {
  if (window.soundinkMermaid) return Promise.resolve(window.soundinkMermaid);
  if (!engine) {
    engine = new Promise<Mermaid>((resolve,reject) => {
      window.diagramEngineReady = error => {
        if (error || !window.soundinkMermaid) {
          engine = undefined;
          reject(Error(error || "Mermaid unavailable"));
        } else resolve(window.soundinkMermaid);
      };
      send("diagramEngine");
    });
  }
  return engine;
}
let diagramID = 0;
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
        const error = document.createElement("p");
        error.className = "diagram-error";
        error.contentEditable = "false";
        error.setAttribute("role","status");
        let revision = 0, showDiagram = true;
        let renderedSource = "";
        const preview = async () => {
          const current = ++revision;
          const source = node.textContent;
          error.hidden = true;
          try {
            const mermaid = await diagramEngine(send);
            if (current !== revision) return;
            const {svg} = await mermaid.render("soundink-diagram-" + ++diagramID, source);
            if (current !== revision) return;
            const document = new DOMParser().parseFromString(svg,"image/svg+xml");
            const viewBox = document.documentElement.getAttribute("viewBox")?.trim().split(/[ ,]+/).map(Number);
            if (viewBox?.length === 4 && Number.isFinite(viewBox[2]) && viewBox[2] > 0) {
              image.width = Math.ceil(viewBox[2]);
            }
            renderedSource = source;
            image.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svg);
            pre.hidden = showDiagram;
            image.hidden = !showDiagram;
            diagram.textContent = showDiagram ? "源码" : "图示";
          } catch (cause) {
            if (current !== revision) return;
            error.textContent = "Mermaid 图示有误 · " + String(cause);
            error.hidden = false;
            pre.hidden = false;
            image.hidden = true;
            diagram.textContent = "重试图示";
          }
        };
        diagram.onclick = () => {
          showDiagram = image.hidden;
          if (showDiagram) void preview();
          else { ++revision; image.hidden = true; pre.hidden = false; diagram.textContent = "图示"; }
        };
        language.onchange = () => {
          const pos = getPos();
          if (pos != null) editor.view.dispatch(editor.state.tr.setNodeMarkup(pos,undefined,{language:language.value || null}));
        };
        const update = (next: typeof node) => {
          if (next.type !== node.type) return false;
          node = next;
          language.value = node.attrs.language ?? "";
          const isMermaid = String(node.attrs.language ?? "").toLowerCase() === "mermaid";
          dom.classList.toggle("diagram-block",isMermaid);
          diagram.hidden = !isMermaid;
          if (isMermaid) {
            if (renderedSource !== node.textContent) void preview();
          } else {
            ++revision;
            error.hidden = true;
            image.hidden = true;
            pre.hidden = false;
          }
          return true;
        };
        update(node);
        pre.append(contentDOM);
        controls.append(language,diagram,copy);
        dom.append(controls,pre,image,error);
        return {dom,contentDOM,update, destroy: () => { ++revision; },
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
