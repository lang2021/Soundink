import assert from 'node:assert/strict';
import { PagedDocument, segments } from './pages.ts';
const header='| key | value |\n| --- | --- |\n';
const rows=Array.from({length:4418},(_,i)=>`| row${i} | [\`code${i}\`](https://example.com/${i}) \\| path |\n`);
const source='# Heading\r\n\r\n'+header+rows.join('')+'\nTail sentinel\n';
const doc=new PagedDocument(source);
assert(doc.enabled);assert.equal(doc.source,source);
for(let i=0;i<doc.parts.length;i++) {doc.select(i);assert(doc.text.split('\n').length<=103);assert.equal(doc.source,source);}
let index=doc.parts.findIndex(p=>p.row===1);doc.select(index);
const start=doc.source;const edit=doc.text.replace('row0','EDIT');doc.update(edit);
assert.equal(doc.source,start.replace('row0','EDIT'));
doc.update(edit.replace('EDIT','row0'));assert.equal(doc.source,source);
doc.select(doc.parts.findIndex(p=>p.row===401));const middle=doc.text;doc.update(middle.replace('row400','MIDDLE'));
assert.equal(doc.source,source.replace('row400','MIDDLE'));
assert(doc.source.includes('row4417'));assert(doc.source.includes('Tail sentinel'));
assert.throws(()=>doc.update('lost table'),/保留表格结构/);assert(doc.source.includes('MIDDLE'));
assert.equal(segments('ordinary **note**').length,0);
assert.equal(segments('```md\n'+header+rows.join('')+'```\n').length,0);
assert.equal(segments('<div>\n'+header+rows.join('')+'</div>').length,0);
const two=new PagedDocument(header+rows.slice(0,250).join('')+'\nBetween\n\n'+header+rows.slice(0,250).join(''));
assert(two.enabled);assert(two.parts.some(p=>two.source.slice(p.start,p.end).includes('Between')));
console.log('Segment integrity, no-op, first/middle edits, undo, fences/HTML, multiple tables and rejection passed');

assert.equal(segments(source+"\n[id]: https://example.com\n").length,0);
assert.equal(segments("| H |\n| - |\n"+"| a | extra |\n".repeat(300)).length,0);

const growth = new PagedDocument(header+rows.slice(0,201).join(''));growth.select(0);const oldCount=growth.parts.length;growth.update(growth.text+rows.slice(0,201).join(''));assert(growth.parts.length>oldCount);assert(growth.source.includes('row200'));

const shrink=new PagedDocument(header+rows.slice(0,201).join(''));shrink.select(0);shrink.update(header+rows[0]);assert(shrink.enabled);assert(shrink.source.includes('row200'));shrink.update((header+rows[0]).replace('row0','second edit'));assert(shrink.source.includes('row200'));shrink.select(0);assert.equal(shrink.text,shrink.source);
