import { Extension, type JSONContent } from '@tiptap/core';
import type { Editor } from '@tiptap/react';
import { Marked, type TokenizerThis } from 'marked';
const wrappedStarts = new WeakSet<Function>();
const installed = new WeakSet<object>();
const plainMarkdown = new Marked();
type Mark = NonNullable<JSONContent['marks']>[number];
function codeSpan(text: string): string {
    const runs = text.match(/`+/g) ?? [];
    const fence = '`'.repeat(1 + Math.max(0, ...runs.map(run => run.length)));
    const padding = (/^`|`$|^ .* $/.test(text) && text.trim()) ? ' ' : '';
    return fence + padding + text + padding + fence;
}
// Limit the base link tokenizer to the first complete label/destination. Marked
// 17 can otherwise swallow later links when labels contain different code fences.
function codeLinkPrefix(source: string): string | undefined {
    if (!source.startsWith('['))
        return;
    let depth = 1, code = false, index = 1;
    for (; index < source.length; index++) {
        const char = source[index];
        if (char === '\\') {
            index++;
            continue;
        }
        if (char === '`') {
            const run = source.slice(index).match(/^`+/)![0];
            let next = index + run.length;
            while (next < source.length) {
                const end = source.indexOf('`', next);
                if (end < 0)
                    break;
                const close = source.slice(end).match(/^`+/)![0];
                next = end + close.length;
                if (close.length === run.length) {
                    index = next - 1;
                    code = true;
                    break;
                }
            }
        }
        else if (char === '[')
            depth++;
        else if (char === ']' && --depth === 0)
            break;
    }
    if (!code || depth !== 0 || source[index + 1] !== '(')
        return;
    depth = 1;
    let quote = '', angle = false;
    for (index += 2; index < source.length; index++) {
        const char = source[index];
        if (char === '\\') {
            index++;
            continue;
        }
        if (quote) {
            if (char === quote)
                quote = '';
            continue;
        }
        if (angle) {
            if (char === '>')
                angle = false;
            continue;
        }
        if (char === '<') {
            angle = true;
            continue;
        }
        if ((char === '"' || char === "'") && /\s/.test(source[index - 1])) {
            quote = char;
            continue;
        }
        if (char === '(')
            depth++;
        else if (char === ')' && --depth === 0)
            return source.slice(0, index + 1);
    }
}
function link(mark: Mark, text: string): string {
    const destination = String(mark.attrs?.href ?? '').replace(/[\\<>]/g, '\\$&');
    const title = mark.attrs?.title;
    const suffix = title ? ' "' + String(title).replace(/[\\"]/g, '\\$&') + '"' : '';
    return `[${text}](<${destination}>${suffix})`;
}
/** Correct code/link persistence without changing the pinned editor or its CSS. */
export function installCodeLinkSerialization(editor: Editor): void {
    const manager = editor.storage.markdown.manager;
    if (installed.has(manager))
        return;
    installed.add(manager);
    manager.registerExtension(Extension.create({
        name: 'soundinkCodeLinkBoundary',
        markdownTokenizer: {
            name: 'soundinkCodeLinkBoundary', level: 'inline', start: '[',
            tokenize(source, _tokens, lexer) {
                const prefix = codeLinkPrefix(source);
                if (!prefix)
                    return;
                const block = plainMarkdown.lexer(prefix)[0];
                const token = block?.type === 'paragraph' ? block.tokens?.[0] : undefined;
                if (token?.type !== 'link' || token.raw !== prefix)
                    return;
                return { ...token, tokens: lexer.inlineTokens(token.text) };
            },
        },
    }));
    const starts = manager.instance.defaults.extensions?.startBlock;
    if (starts) {
        // The reference block-math start hint also sees $$ inside a code link.
        // Keep its block grammar, but skip only those protected inline ranges.
        for (let i = 0; i < starts.length; i++) {
            const start = starts[i];
            if (wrappedStarts.has(start)) continue;
            const bounded = function(this: TokenizerThis, source: string) {
                let offset = 0;
                while (offset < source.length) {
                    const candidate = start.call(this, source.slice(offset));
                    if (candidate === undefined || candidate < 0) return candidate;
                    const index = offset + candidate;
                    if (source.slice(index, index + 2) !== '$$') return index;
                    let end = -1;
                    for (let at = source.indexOf('['); at >= 0 && at <= index; at = source.indexOf('[', at + 1)) {
                        const prefix = codeLinkPrefix(source.slice(at));
                        if (prefix && index < at + prefix.length) { end = at + prefix.length; break; }
                    }
                    if (end < 0) return index;
                    offset = end;
                }
                return -1;
            };
            wrappedStarts.add(bounded);
            starts[i] = bounded;
        }
    }
    const serialize = manager.serialize.bind(manager);
    const marks = (node: JSONContent) => (node.marks ?? []).filter(m => m.type !== 'link')
        .sort((a, b) => Number(a.type === 'code') - Number(b.type === 'code'));
    const sameMark = (a: Mark | undefined, b: Mark | undefined) => JSON.stringify(a) === JSON.stringify(b);
    let literals = new Map<string, string>(), prefix = '';
    function renderRuns(nodes: JSONContent[], inTable: boolean): string {
        let output = '';
        for (let i = 0; i < nodes.length;) {
            const mark = nodes[i].marks?.[0];
            if (!mark) {
                output += (nodes[i].text ?? '').replace(/[\\`*_[\]<>~]/g, '\\$&');
                i++;
                continue;
            }
            let end = i + 1;
            while (end < nodes.length && sameMark(mark, nodes[end].marks?.[0]))
                end++;
            const children = nodes.slice(i, end).map(n => ({ ...n, marks: n.marks?.slice(1) }));
            if (mark.type === 'code') {
                const key = prefix + literals.size + '\uE001';
                const literal = codeSpan(children.map(n => n.text ?? '').join(''));
                literals.set(key, inTable ? literal.replace(/\|/g, '\\|') : literal);
                output += key;
            }
            else
                output += manager.renderNodeToMarkdown({ type: mark.type, attrs: mark.attrs,
                    content: [{ type: 'text', text: renderRuns(children, inTable) }] });
            i = end;
        }
        return output;
    }
    function prepare(node: JSONContent, inTable = false): JSONContent {
        inTable ||= node.type === 'table';
        if (!node.content)
            return node;
        const content: JSONContent[] = [];
        for (let i = 0; i < node.content.length;) {
            const child = node.content[i];
            const anchor = child.marks?.find(m => m.type === 'link');
            let end = i + 1;
            if (anchor && child.type === 'text') {
                while (end < node.content.length && node.content[end].type === 'text' &&
                    sameMark(anchor, node.content[end].marks?.find(m => m.type === 'link')))
                    end++;
            }
            const run = node.content.slice(i, end);
            if (run.some(n => n.type === 'text' && n.marks?.some(m => m.type === 'code'))) {
                const text = renderRuns(run.map(n => ({ ...n, marks: marks(n) })), inTable);
                const literal = anchor ? link(anchor, text) : text;
                content.push({ type: 'text', text: inTable ? literal.replace(/\|/g, '\\|') : literal });
            }
            else
                content.push(...run.map(n => prepare(n, inTable)));
            i = end;
        }
        return { ...node, content };
    }
    manager.serialize = (document: JSONContent) => {
        literals = new Map();
        prefix = '\uE000SoundinkCode:';
        const input = JSON.stringify(document);
        while (input.includes(prefix))
            prefix += ':';
        // Table rendering collapses whitespace and treats pipes as cell separators.
        // Protect code literals until block rendering is complete, then restore them.
        let output = serialize(prepare(document)).replace(/&nbsp;|&#160;/g, ' ');
        for (const [key, value] of literals)
            output = output.replaceAll(key, () => value);
        return output;
    };
}
