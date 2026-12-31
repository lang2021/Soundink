import { useCallback, useState, useRef, useEffect } from 'react';
import { createRoot } from 'react-dom/client';
import type { Editor as TiptapEditor } from '@tiptap/react';
import type { Node } from '@tiptap/pm/model';
import { Decoration, DecorationSet } from '@tiptap/pm/view';
import { CellSelection, TableMap } from '@tiptap/pm/tables';
import { Editor } from './upstream/src/components/editor/Editor';
import { ThemeProvider, useTheme } from './upstream/src/context/ThemeContext';
import { TooltipProvider } from './upstream/src/components/ui';
import {installCodeLinkSerialization} from './host/markdown';
import { PagedDocument } from './production/pages';
import { marked } from 'marked';
import { installClipboard } from './production/clipboard';
import './upstream/src/App.css';
import 'katex/dist/katex.min.css';
import 'tippy.js/dist/tippy.css';
import './production/shell.css';
type Command = {
    action: string;
    generation: number;
    text?: string;
    path?: string;
    body?: boolean;
    all?: boolean;
    key?: string;
    index?: number;
    rows?: number;
    cols?: number;
    items?: {
        title: string;
        id: string;
    }[];
    style?: {
        language: string;
        focused: boolean;
        dark: boolean;
        width: number;
        reading: {
            letterSpacing: number;
        };
    };
};
const context = { generation: 0, composing: false };
let active: TiptapEditor | null = null, loading = false;
let paged = new PagedDocument('');
let refreshPageControls = () => {};
let lastFind: Command | undefined;
let sourceText = '', savedJSON = '', lastPublished = '', pending: Command[] = [];
function send(action: string, values: object = {}) { window.webkit.messageHandlers.manuscript?.postMessage({ action, generation: context.generation, ...values }); }
function signature(doc: Node) {
    const text: string[] = [], links: string[] = [];
    doc.descendants(n => { if (n.isTextblock) {
        const t = n.type.spec.code ? n.textContent : n.textContent.replaceAll('\u00a0', ' ').trim();
        if (t)
            text.push(t);
    } n.marks.forEach(m => { if (m.type.name === 'link')
        links.push(m.attrs.href); }); });
    return JSON.stringify([text, [...new Set(links)].sort()]);
}
function markdown(editor: TiptapEditor) {
    return editor.storage.markdown.manager.serialize(editor.getJSON()).replace(/reference:\/\/asset\?path=([^\s)]+)/g, (_, path: string) => decodeURIComponent(path));
}
function publish(content?: string): boolean {
    if (!active || active.isDestroyed || loading || context.composing)
        return false;
    const source = document.querySelector<HTMLTextAreaElement>('[data-editor-content-area] textarea');
    const json = JSON.stringify(active.getJSON());
    if (!source && json === savedJSON) {
        send('safeState');
        return true;
    }
    const text = content ?? source?.value ?? markdown(active);
    if (!source) {
        const parsed = active.schema.nodeFromJSON(active.storage.markdown.manager.parse(text));
        if (signature(active.state.doc) !== signature(parsed)) {
            send('unsafeSave', { text: '保存会改变正文或链接目标，已阻止写入。请撤销这次修改，或复制内容后切换源码编辑。' });
            return false;
        }
    }
    let complete = text;
    const sectionCount = paged.parts.length;
    try { if (paged.enabled) complete = paged.update(text); }
    catch (error) { send('unsafeSave', {text:String(error)}); return false; }
    if (sectionCount !== paged.parts.length) refreshPageControls();
    if (complete !== lastPublished) {
        lastPublished = complete;
        sourceText = complete;
        send('change', { text: complete });
    }
    savedJSON = json;
    return true;
}
function tableText(editor: TiptapEditor, slice: import('@tiptap/pm/model').Slice) {
    const selection = editor.state.selection;
    if (selection instanceof CellSelection || slice.content.firstChild?.type.name === 'table') {
        const table = slice.content.firstChild?.type.name === 'table' ? slice.content.firstChild : editor.schema.nodes.table.create(null, slice.content);
        const map = TableMap.get(table), seen = new Set<number>(), rows: string[] = [];
        for (let row = 0; row < map.height; row++) {
            const cells: string[] = [];
            for (let col = 0; col < map.width; col++) {
                const pos = map.map[row * map.width + col];
                const cell = table.nodeAt(pos);
                cells.push(seen.has(pos) ? '' : cell?.textBetween(0, cell.content.size, '\n') ?? '');
                seen.add(pos);
            }
            rows.push(cells.join('\t'));
        }
        return rows.join('\n');
    }
    if (slice.content.childCount === 1 && slice.content.firstChild?.type.name === 'codeBlock')
        return slice.content.firstChild.textContent;
    return slice.content.textBetween(0, slice.content.size, '\n\n');
}
function App() {
    const theme = useTheme();
    const [language, setLanguage] = useState('zh');
    const [menu, setMenu] = useState<{
        x: number;
        y: number;
        text: string;
    } | null>(null);
    const [focusMode, setFocusMode] = useState(false);
    const [instance, setInstance] = useState<TiptapEditor | null>(null);
    const [note, setNote] = useState<{
        text: string;
        path: string;
        version: number;
    } | null>(null);
    const version = useRef(0);
    const [pageIndex, setPageIndex] = useState(0);
    const [, refreshSections] = useState(0);
    refreshPageControls = () => {
        refreshSections(value => value+1);
        const owner = paged;
        if (owner.parts.length === 1 && (owner.current.start !== 0 || owner.current.end !== owner.source.length))
            queueMicrotask(() => { if (paged === owner) showPage(0); });
    };
    function showPage(index: number) {
        if (!publish()) return;
        const text = paged.select(index);
        loading = true; savedJSON = ''; pending = []; lastFind = undefined;
        setPageIndex(paged.index);
        setNote(previous => ({text, path:previous?.path ?? '', version:++version.current}));
    }
    const onReady = useCallback((editor: TiptapEditor | null) => {
        if (!editor) {
            active = null;
            setInstance(null);
            return;
        }
        installCodeLinkSerialization(editor);
        active = editor;
        setInstance(editor);
        (editor.view.dom as HTMLElement & {
            editor: TiptapEditor;
        }).editor = editor;
        editor.setOptions({ editorProps: { ...editor.options.editorProps, clipboardTextSerializer: slice => tableText(editor, slice) } });
        const copy = (event: ClipboardEvent) => {
            if (editor.state.selection.empty || !event.clipboardData)
                return;
            const slice = editor.state.selection.content();
            const { dom } = editor.view.serializeForClipboard(slice);
            event.clipboardData.setData('text/plain', tableText(editor, slice));
            event.clipboardData.setData('text/html', dom.innerHTML);
            event.preventDefault();
            event.stopImmediatePropagation();
        };
        editor.view.dom.addEventListener('copy', copy, true);
        installClipboard(editor, context);
    }, []);
    useEffect(() => {
        if (!active || active.isDestroyed || !note)
            return;
        const editor = active;
        const changed = () => { publish(); if (lastFind && !loading)
            command(lastFind); };
        const focused = () => send('focus');
        editor.on('update', changed);
        editor.on('focus', focused);
        const epoch = context.generation;
        queueMicrotask(() => { if (context.generation !== epoch)
            return; loading = false; savedJSON = JSON.stringify(editor.getJSON()); pending.splice(0).forEach(command); });
        return () => { editor.off('update', changed); editor.off('focus', focused); };
    }, [note, instance]);
    function command(c: Command) {
        if (c.action === 'load') {
            context.generation = c.generation;
            context.composing = false;
            loading = true;
            pending = [];
            lastFind = undefined;
            if (c.key)
                pending.push({ action: 'anchor', generation: c.generation, key: c.key });
            sourceText = c.text ?? '';
            paged = new PagedDocument(sourceText);
            setPageIndex(0);
            lastPublished = sourceText;
            savedJSON = '';
            setNote({ text: paged.enabled ? paged.text : sourceText, path: c.path ?? '', version: ++version.current });
            return;
        }
        if (c.generation !== context.generation)
            return;
        if (c.action === 'style') {
            setFocusMode(c.style?.focused ?? false);
            setLanguage(c.style?.language ?? 'zh');
            void theme.reloadSettings();
            document.documentElement.style.letterSpacing = (c.style?.reading.letterSpacing ?? 0) + 'px';
            return;
        }
        if (loading) {
            pending.push(c);
            return;
        }
        const editor = active;
        if (!editor)
            return;
        switch (c.action) {
            case 'focus': {
                if (c.body) {
                    const first = editor.state.doc.firstChild;
                    if (first?.type.name === 'heading') {
                        if (editor.state.doc.childCount === 1)
                            editor.commands.insertContentAt(first.nodeSize, { type: 'paragraph' });
                        editor.commands.setTextSelection(first.nodeSize + 1);
                    }
                    else
                        editor.commands.setTextSelection(1);
                }
                if (c.all)
                    editor.commands.setTextSelection({ from: 1, to: 1 + (editor.state.doc.firstChild?.content.size ?? 0) });
                editor.commands.focus();
                break;
            }
            case 'notes': {
                (editor.storage as unknown as {
                    wikilink: {
                        notes: unknown[];
                    };
                }).wikilink.notes = (c.items ?? []).map(n => ({ ...n, preview: '', modified: 0 }));
                break;
            }
            case 'anchor': {
                [...document.querySelectorAll('.ProseMirror > *')].find(n => n.textContent?.includes(c.key ?? ''))?.scrollIntoView({ block: 'start' });
                break;
            }
            case 'find': {
                lastFind = c;
                const hits: {
                    from: number;
                    to: number;
                }[] = [];
                const query = c.text?.toLocaleLowerCase() ?? '';
                if (query)
                    editor.state.doc.descendants((n, pos) => { if (n.isText) {
                        let offset = 0;
                        for (;;) {
                            const at = n.text!.toLocaleLowerCase().indexOf(query, offset);
                            if (at < 0 || hits.length >= 500)
                                break;
                            hits.push({ from: pos + at, to: pos + at + query.length });
                            offset = at + query.length;
                        }
                    } });
                const index = hits.length ? Math.max(0, c.index ?? 0) % hits.length : 0;
                const plugin = editor.state.plugins.find(p => (p as unknown as {
                    key: string;
                }).key.startsWith('searchHighlight'));
                if (plugin)
                    editor.view.dispatch(editor.state.tr.setMeta(plugin, { decorationSet: DecorationSet.create(editor.state.doc, hits.map((h, i) => Decoration.inline(h.from, h.to, { class: i === index ? 'search-match-active' : 'search-match' }))) }));
                if (hits[index])
                    editor.commands.setTextSelection(hits[index]);
                send('matches', { query: c.text ?? '', hits, index });
                break;
            }
            case 'replace': {
                const query = c.key ?? '';
                if (!query)
                    break;
                const hits: {
                    from: number;
                    to: number;
                }[] = [];
                editor.state.doc.descendants((n, pos) => { if (n.isText) {
                    let start = 0;
                    for (;;) {
                        const at = n.text!.toLowerCase().indexOf(query.toLowerCase(), start);
                        if (at < 0)
                            break;
                        hits.push({ from: pos + at, to: pos + at + query.length });
                        start = at + query.length;
                    }
                } });
                const tr = editor.state.tr;
                for (const hit of (c.all ? hits.slice().reverse() : hits.filter(h => h.from === editor.state.selection.from)))
                    tr.insertText(c.text ?? '', hit.from, hit.to);
                editor.view.dispatch(tr);
                break;
            }
            case 'copyHTML':
                send('html', { text: paged.enabled ? marked.parse(sourceText, {async:false}) : editor.getHTML() });
                break;
            case 'insertImage':
                editor.chain().focus().setImage({ src: c.key ?? '' }).run();
                break;
            case 'format': {
                const chain = editor.chain().focus();
                switch (c.key) {
                    case 'bold':
                        chain.toggleBold().run();
                        break;
                    case 'italic':
                        chain.toggleItalic().run();
                        break;
                    case 'strike':
                        chain.toggleStrike().run();
                        break;
                    case 'link':
                        editor.view.dom.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', metaKey: true, bubbles: true, cancelable: true }));
                        break;
                    case 'image':
                        window.dispatchEvent(new Event('slash-command-image'));
                        break;
                    case 'math':
                        window.dispatchEvent(new Event('slash-command-block-math'));
                        break;
                    case 'wiki':
                        chain.insertContent('[[').run();
                        break;
                    case 'code':
                        chain.toggleCode().run();
                        break;
                    case 'bullet':
                        chain.toggleBulletList().run();
                        break;
                    case 'ordered':
                        chain.toggleOrderedList().run();
                        break;
                    case 'task':
                        chain.toggleTaskList().run();
                        break;
                    case 'quote':
                        chain.toggleBlockquote().run();
                        break;
                    case 'block':
                        chain.toggleCodeBlock().run();
                        break;
                    case 'rule':
                        chain.setHorizontalRule().run();
                        break;
                    case 'table':
                        chain.insertTable({ rows: c.rows ?? 3, cols: c.cols ?? 3, withHeaderRow: true }).run();
                        break;
                    default: if (/^h[1-4]$/.test(c.key ?? ''))
                        chain.toggleHeading({ level: Number(c.key![1]) as 1 | 2 | 3 | 4 }).run();
                }
                break;
            }
        }
    }
    Object.assign(window, { manuscriptCommand: command, referenceEditor: active, referenceFlush: publish, referenceState: () => ({ loading, generation: context.generation, note: note?.path, instance: !!instance, sourceText, savedJSON, lastPublished, pages:paged.enabled ? {index:pageIndex,count:paged.parts.length,sourceLength:paged.source.length,span:paged.current} : null }), referencePage:(index:number) => showPage(index) });
    useEffect(() => {
        const contextMenu = (event: MouseEvent) => {
            if (!active || !((event.target as Element).closest?.('.ProseMirror')) || active.state.selection.empty || active.state.selection instanceof CellSelection)
                return;
            const { from, to } = active.state.selection;
            const text = active.state.doc.textBetween(from, to, ' ').trim();
            event.preventDefault();
            event.stopImmediatePropagation();
            setMenu({ x: Math.min(event.clientX, Math.max(0, innerWidth - 190)), y: Math.min(event.clientY, Math.max(0, innerHeight - 160)), text });
        };
        const close = (event: MouseEvent) => { if (!(event.target as Element).closest?.('.soundink-context-menu'))
            setMenu(null); };
        const escape = (event: KeyboardEvent) => { if (event.key === 'Escape')
            setMenu(null); };
        document.addEventListener('keydown', escape);
        document.addEventListener('contextmenu', contextMenu, true);
        document.addEventListener('mousedown', close, true);
        return () => { document.removeEventListener('keydown', escape); document.removeEventListener('contextmenu', contextMenu, true); document.removeEventListener('mousedown', close, true); };
    }, []);
    useEffect(() => { setMenu(null); }, [note]);
    useEffect(() => { send('ready'); }, []);
    return <>{paged.enabled && <nav className="soundink-pages" aria-label={language === 'en' ? 'Document sections' : '正文分段'}>
      <span>{language === 'en' ? `Section ${pageIndex+1} / ${paged.parts.length}` : `第 ${pageIndex+1} / ${paged.parts.length} 段`}</span>
      <button disabled={pageIndex === 0} onClick={() => showPage(pageIndex-1)}>{language === 'en' ? 'Previous' : '上一段'}</button>
      <input aria-label={language === 'en' ? 'Go to section' : '跳转到段'} type="number" min="1" max={paged.parts.length} value={pageIndex+1} onChange={e => {const n=Number(e.target.value); if(n>=1 && n<=paged.parts.length) showPage(n-1);}} />
      <button disabled={pageIndex+1 >= paged.parts.length} onClick={() => showPage(pageIndex+1)}>{language === 'en' ? 'Next' : '下一段'}</button>
      <small>{language === 'en' ? 'Selection, edits, search and undo apply to this section. Use the native source/copy buttons for the whole note.' : '选择、编辑、搜索与撤销仅当前段；全文用顶部源码／复制按钮。'}</small>
    </nav>}<Editor key={note ? note.path + ':' + note.version : 'empty'} focusMode={focusMode} previewMode={{ content: note?.text ?? null, title: '', filePath: note?.path ?? '', modified: 0, hasExternalChanges: false, reloadVersion: note?.version ?? 0, save: async () => { publish(); }, reload: async () => { } }} onEditorReady={onReady}/>{menu && <div className="soundink-context-menu" role="menu" style={{ left: menu.x, top: menu.y }} onMouseDown={event => event.preventDefault()}>
 {(['copy', 'cut', 'paste'] as const).map((key, index) => <button role="menuitem" key={key} onClick={() => { send('clipboardCommand', { key }); setMenu(null); }}>{language === 'en' ? ['Copy', 'Cut', 'Paste'][index] : ['复制', '剪切', '粘贴'][index]}</button>)}
 <button role="menuitem" onClick={() => { send('addTerm', { text: menu.text }); setMenu(null); }}>{language === 'en' ? 'Add to personal glossary' : '添加到个人术语库'}</button>
 </div>}</>;
}
document.addEventListener('click', event => {
    const link = (event.target as Element).closest?.('[data-wikilink]');
    if (link) {
        event.preventDefault();
        event.stopImmediatePropagation();
        send('jump', { key: link.getAttribute('data-note-title') ?? '' });
    }
}, true);
document.addEventListener('scroll', event => {
    const scroll = event.target;
    if (!(scroll instanceof HTMLElement) || !scroll.hasAttribute('data-editor-scroll'))
        return;
    const top = scroll.getBoundingClientRect().top;
    const block = [...scroll.querySelectorAll('.ProseMirror > *')].find(n => n.getBoundingClientRect().bottom > top);
    if (block)
        send('visible', { text: block.textContent?.trim().slice(0, 80) ?? '' });
}, true);
document.addEventListener('compositionstart', () => { context.composing = true; send('composition', { active: true }); });
document.addEventListener('compositionend', () => { context.composing = false; send('composition', { active: false }); publish(); });
document.addEventListener('input', event => { if (event.target instanceof HTMLTextAreaElement)
    publish(event.target.value); });
// Keep the native shell's Save/Pin/Search/Source/Export controls. Only the
// duplicate reference title bar is removed; manuscript and format styling is original.
const images = new MutationObserver(() => { for (const image of document.querySelectorAll<HTMLImageElement>('.ProseMirror img')) {
    const raw = image.getAttribute('src');
    if (raw && !/^(reference:|https?:|data:|blob:)/.test(raw))
        image.src = 'reference://asset?path=' + encodeURIComponent(raw);
} });
images.observe(document.getElementById('root')!, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });
createRoot(document.getElementById('root')!).render(<ThemeProvider><TooltipProvider><App /></TooltipProvider></ThemeProvider>);
