import { useText } from "./language";
import { useState } from "react";
import { Button, Select, ToolbarButton } from "./components/ui";
import * as I from "./components/icons";

// Scratch Editor.tsx / FormatBar: same commands, grouping, sequence and icon components.
// The host applies Markdown edits to the native selection and owns undo.
const groups = [
  [["bold", "粗体", I.BoldIcon], ["italic", "斜体", I.ItalicIcon], ["strike", "删除线", I.StrikethroughIcon]],
  [["h1", "一级标题", I.Heading1Icon], ["h2", "二级标题", I.Heading2Icon],
   ["h3", "三级标题", I.Heading3Icon], ["h4", "四级标题", I.Heading4Icon]],
  [["bullet", "无序列表", I.ListIcon], ["ordered", "有序列表", I.ListOrderedIcon],
   ["task", "任务清单", I.CheckSquareIcon], ["quote", "引用", I.QuoteIcon],
   ["code", "行内代码", I.InlineCodeIcon], ["block", "代码块", I.CodeIcon],
   ["math", "块公式", I.BlockMathIcon], ["rule", "分割线", I.SeparatorIcon]],
  [["link", "插入链接", I.LinkIcon], ["wiki", "双链", I.BracketsIcon],
   ["image", "插入图片引用", I.ImageIcon], ["table", "插入表格", I.TableIcon]]
] as const;

export function FormatBar({ active, send }: { active: string[]; send: (action: object) => void }) {
  const t = useText();
  const [table, setTable] = useState(false);
  const [rows, setRows] = useState(3);
  const [cols, setCols] = useState(3);
  const dimension = (name: string, value: number, set: (n: number) => void) =>
    <Select className="h-7 py-0" aria-label={name} value={value} onChange={e => set(Number(e.target.value))}>
      {[1, 2, 3, 4, 5].map(n => <option value={n} key={n}>{n} {name}</option>)}
    </Select>;
  return <div className="format-bar overflow-x-auto scrollbar-none" role="toolbar" aria-label={t("Markdown 格式")}>
    {table ? <>
      <div className="grid grid-cols-5 gap-0.5" style={{gridTemplateRows:"repeat(5,4px)"}}>
        {Array.from({length:25},(_,i) => {
          const r = Math.floor(i/5)+1, c = i%5+1;
          return <button key={i} aria-label={r+" × "+c} style={{width:6,height:4,background:r<=rows && c<=cols ? "var(--color-text)" : "var(--color-bg-emphasis)"}}
            onMouseEnter={() => { setRows(r); setCols(c); }}
            onClick={() => { send({key:"table",rows:r,cols:c}); setTable(false); }}/>;
        })}
      </div>
      {dimension(t("行"), rows, setRows)}
      {dimension(t("列"), cols, setCols)}
      <Button size="sm" onClick={() => { send({ key: "table", rows, cols }); setTable(false); }}>{t("插入表格")}</Button>
      <Button size="sm" variant="ghost" onClick={() => setTable(false)}>{t("取消")}</Button>
    </> : groups.map(group =>
      <div className="format-group" key={group[0][0]}>
        {group.map(([key, label, Icon]) =>
          <ToolbarButton key={key} tabIndex={0} aria-label={t(label)} isActive={active.includes(key)}
                         aria-pressed={active.includes(key)} onMouseDown={e => e.preventDefault()}
                         onClick={() => key === "table" ? setTable(true) : send({ key })}>
            <span title={t(label)} className="flex size-full items-center justify-center">
              <Icon className="w-4.5 h-4.5 stroke-[1.5]"/>
            </span>
          </ToolbarButton>)}
      </div>)}
  </div>;
}
