/** Source slices, never a replacement document. Only oversized GFM tables activate paging. */
export type Segment = { start: number; end: number; headerStart?: number; headerEnd?: number; row?: number };
type Line = { start: number; end: number; text: string };
function lines(source: string): Line[] {
    const result: Line[] = [];
    const regex = /[^\n]*\n|[^\n]+$/g;
    for (const match of source.matchAll(regex))
        result.push({ start: match.index!, end: match.index! + match[0].length, text: match[0].replace(/\r?\n$/, '') });
    return result;
}
function cells(line: string): string[] {
    return line.trim().replace(/^\|/, '').replace(/\|$/, '').split(/(?<!\\)\|/);
}
function separator(line: string): boolean {
    return line.includes('|') && cells(line).every(cell => /^\s*:?-{1,}:?\s*$/.test(cell));
}
function tables(source: string) {
    const input = lines(source), result: { header: Line; divider: Line; rows: Line[] }[] = [];
    let fence = '', html = false;
    for (let i = 0; i < input.length; i++) {
        const line = input[i].text;
        const token = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
        if (token) {
            if (!fence) fence = token[1];
            else if (token[1][0] === fence[0] && token[1].length >= fence.length && !token[2].trim()) fence = '';
            continue;
        }
        if (fence) continue;
        if (/^ {0,3}<(?:[A-Za-z!/?])/.test(line)) html = true;
        if (!line.trim()) html = false;
        if (html || /^[ \t>]/.test(line) || !line.includes('|') || !input[i + 1] || !separator(input[i + 1].text)) continue;
        const header = input[i], divider = input[++i], rows: Line[] = [];
        while (input[i + 1]?.text.includes('|') && input[i + 1].text.trim() && !/^\s*(`{3}|~{3}|>)/.test(input[i + 1].text)) rows.push(input[++i]);
        if (rows.length && rows.every(row => cells(row.text).length === cells(header.text).length)) result.push({ header, divider, rows });
    }
    return result;
}
export function segments(source: string): Segment[] {
    // Reference definitions and block containers can span segment boundaries.
    // Keep their existing whole-document semantics until a bounded context model exists.
    if (/^ {0,3}\[[^\]\n]+\]:/m.test(source)) return [];
    const large = tables(source).filter(t => t.rows.length > 200 || t.rows.at(-1)!.end - t.header.start > 128 * 1024);
    if (!large.length) return [];
    const result: Segment[] = [];
    let offset = 0;
    for (const table of large) {
        if (table.header.start > offset) result.push({ start: offset, end: table.header.start });
        for (let row = 0; row < table.rows.length;) {
            let end = row + 1;
            while (end < table.rows.length && end - row < 100 && table.rows[end].end - table.rows[row].start < 32 * 1024) end++;
            result.push({ start: table.rows[row].start, end: table.rows[end - 1].end,
                headerStart: table.header.start, headerEnd: table.divider.end, row: row + 1 });
            row = end;
        }
        offset = table.rows.at(-1)!.end;
    }
    if (offset < source.length) result.push({ start: offset, end: source.length });
    return result;
}
export class PagedDocument {
    source: string;
    parts: Segment[];
    private readonly segmented: boolean;
    index = 0;
    current: Segment;
    constructor(source: string) {
        this.source = source;
        this.parts = segments(source);
        this.segmented = this.parts.length > 0;
        this.current = this.parts[0] ?? { start: 0, end: source.length };
    }
    get enabled() { return this.segmented; }
    get text() {
        const p = this.current;
        return (p.headerStart === undefined ? '' : this.source.slice(p.headerStart, p.headerEnd)) + this.source.slice(p.start, p.end);
    }
    select(index: number) {
        this.parts = segments(this.source);
        if (this.segmented && !this.parts.length) this.parts = [{start:0,end:this.source.length}];
        this.index = Math.max(0, Math.min(this.parts.length - 1, index));
        this.current = this.parts[this.index] ?? { start: 0, end: this.source.length };
        return this.text;
    }
    update(text: string): string {
        const p = this.current;
        if (text === this.text) return this.source;
        if (p.headerStart === undefined) {
            this.source = this.source.slice(0, p.start) + text + this.source.slice(p.end);
            this.current = { ...p, end: p.start + text.length };
        } else {
            const table = tables(text);
            if (table.length !== 1 || text.slice(0, table[0].header.start).trim() || text.slice(table[0].rows.at(-1)!.end).trim())
                throw new Error('大表格分段编辑需保留表格结构；跨段删除或改结构请使用源码编辑。');
            const t = table[0], header = text.slice(t.header.start, t.divider.end);
            const body = text.slice(t.rows[0].start, t.rows.at(-1)!.end);
            // Ensure a following, unchanged row cannot be joined to the last edited row.
            const rows = body.endsWith('\n') ? body : body + '\n';
            const delta = header.length - (p.headerEnd! - p.headerStart);
            this.source = this.source.slice(0, p.headerStart) + header + this.source.slice(p.headerEnd, p.start) + rows + this.source.slice(p.end);
            this.current = { ...p, start: p.start + delta, end: p.start + delta + rows.length, headerEnd: p.headerEnd! + delta };
        }
        this.parts = segments(this.source);
        if (this.segmented && !this.parts.length) this.parts = [{start:0,end:this.source.length}];
        return this.source;
    }
}
