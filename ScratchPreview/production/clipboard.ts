import type { Editor } from '@tiptap/react';
import { closeHistory } from '@tiptap/pm/history';
export function installClipboard(editor: Editor, context: {
    generation: number;
    composing: boolean;
}) {
    let pendingCut: {
        ticket: number;
        apply: () => boolean;
    } | undefined, cutID = 0;
    Object.assign(window, { manuscriptEditingCommand(c: {
            action: "copy" | "cut" | "paste" | "undo" | "redo" | "selectAll" | "commitCut";
            generation: number;
            text?: string;
            html?: string;
            ticket?: number;
        }) {
            if (c.generation !== context.generation || context.composing)
                return {};
            if (c.action === "commitCut") {
                const cut = pendingCut;
                pendingCut = undefined;
                return { applied: !!cut && cut.ticket === c.ticket && cut.apply() };
            }
            pendingCut = undefined;
            const active = document.activeElement;
            if (active instanceof HTMLSelectElement || active instanceof HTMLButtonElement)
                return { native: true };
            const field = active instanceof HTMLInputElement || active instanceof HTMLTextAreaElement ? active : undefined;
            if (field) {
                if (field.disabled || field instanceof HTMLInputElement && field.type === "password")
                    return {};
                const start = field.selectionStart, end = field.selectionEnd;
                if (start === null || end === null)
                    return { native: true };
                if (c.action === "selectAll") {
                    field.select();
                    return {};
                }
                if (c.action === "undo" || c.action === "redo") {
                    if (!field.readOnly)
                        document.execCommand(c.action);
                    return {};
                }
                if (c.action === "paste") {
                    if (!field.readOnly) {
                        const text = c.text || new DOMParser().parseFromString(c.html ?? "", "text/html").body.textContent || "";
                        if (text && !document.execCommand("insertText", false, text))
                            return { native: true };
                    }
                    return {};
                }
                if (start === end)
                    return {};
                const text = field.value.slice(start, end);
                if (c.action !== "cut" || field.readOnly)
                    return { text, html: "" };
                const value = field.value;
                const ticket = ++cutID;
                pendingCut = { ticket, apply: () => document.activeElement === field && field.value === value &&
                        field.selectionStart === start && field.selectionEnd === end && document.execCommand("delete") };
                return { text, html: "", ticket };
            }
            if (active && !editor.view.dom.contains(active) && active !== document.body && active !== document.getElementById("root"))
                return { native: true };
            if (c.action === "selectAll") {
                editor.commands.selectAll();
                return {};
            }
            if (c.action === "undo" || c.action === "redo") {
                editor.commands[c.action]();
                return {};
            }
            if (c.action === "paste") {
                const {selection, doc} = editor.state;
                let marks = selection.empty ? editor.state.storedMarks ?? selection.$from.marks() : undefined;
                let mixed = false;
                if (!selection.empty) doc.nodesBetween(selection.from, selection.to, node => {
                    if (!node.isText) return;
                    if (!marks) marks = node.marks;
                    else if (marks.length !== node.marks.length || !marks.every((mark, index) => mark.eq(node.marks[index]))) mixed = true;
                });
                // Pasting into one code run is literal text replacement. Reuse its
                // complete mark set so the default code exclusion rule cannot
                // strip an existing link or formatting during the paste pipeline.
                if (!mixed && c.text && marks?.some(mark => mark.type.name === 'code')) {
                    const tr = closeHistory(editor.state.tr).replaceSelectionWith(editor.schema.text(c.text, marks), false);
                    editor.view.dispatch(tr);
                    editor.view.dispatch(closeHistory(editor.state.tr));
                    return {};
                }
                const data = new DataTransfer();
                if (c.html)
                    data.setData("text/html", c.html);
                if (c.text)
                    data.setData("text/plain", c.text);
                editor.view.dispatch(closeHistory(editor.state.tr));
                editor.view.dom.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }));
                editor.view.dispatch(closeHistory(editor.state.tr));
                return {};
            }
            if (editor.state.selection.empty)
                return {};
            const data = new DataTransfer();
            editor.view.dom.dispatchEvent(new ClipboardEvent("copy", { clipboardData: data, bubbles: true, cancelable: true }));
            if (!data.types.length)
                return {};
            if (c.action !== "cut")
                return { text: data.getData("text/plain"), html: data.getData("text/html") };
            const state = editor.state;
            const ticket = ++cutID;
            pendingCut = { ticket, apply: () => {
                    if (document.activeElement !== active || editor.state.doc !== state.doc || !editor.state.selection.eq(state.selection))
                        return false;
                    editor.view.dispatch(closeHistory(editor.state.tr));
                    editor.commands.deleteSelection();
                    editor.view.dispatch(closeHistory(editor.state.tr));
                    return true;
                } };
            return { text: data.getData("text/plain"), html: data.getData("text/html"), ticket };
        } });
}
