import {useState} from "react";
import {Button, Input} from "../components/ui";
import {divider, type Props} from "./shared";

export function Glossary({state,post}:Props) {
  const [query,setQuery]=useState("");
  const [pending,confirm]=useState("");
  const [records,showRecords]=useState(false);
  const t=(zh:string,en:string)=>state.language==="en"?en:zh;
  const {words,history,automatic,remember}=state.dictionary;
  const send=(value:string,id?:string)=>post({action:"glossary",value,id:id??""});
  const toggle=(key:string,on:boolean,id?:string)=>(
    <Button size="sm" variant={on?"secondary":"ghost"} aria-pressed={on} onClick={()=>send(key,id)}>
      {on?t("已开启","On"):t("已关闭","Off")}
    </Button>
  );
  const remove=(key:string,id:string,label:string)=>pending===id?
    <div className="flex gap-1">
      <Button size="sm" variant="outline" onClick={()=>{send(key,id);confirm("")}}>{t("确认删除","Confirm")}</Button>
      <Button size="sm" variant="ghost" onClick={()=>confirm("")}>{t("取消","Cancel")}</Button>
    </div>:
    <Button size="sm" variant="ghost" onClick={()=>confirm(id)}>{label}</Button>;
  const match=(s:string)=>s.toLowerCase().includes(query.toLowerCase().trim());
  const filtered=words.filter(w=>[w.term,...w.aliases].some(match));
  const events=history.filter(h=>match(h.before)||match(h.after));
  return <>
    <section data-section="glossary">
      <h2>{t("个人术语库","Personal glossary")}</h2>
      <p className="hint">{t("录音结束后先保存原稿，校对建议确认后才写入笔记。也可点笔记顶部的校对图标。","Recording saves first. Confirm suggestions to update a note, or use Local review in the toolbar.")}</p>
      <div className="space-y-3 rounded-[10px] border border-border p-4">
        <div className="row">Qwen3-ASR-Refiner 0.6B <span className="text-text-muted">{state.refinerReady?t("本机已就绪","Ready locally"):t("未安装本地模型","Not installed")}</span></div>
        {divider}
        <div className="row">{t("录音后自动生成建议","Suggest edits after recording")}{toggle("auto",automatic)}</div>
        {divider}
        <div className="row">{t("在本机保留最近 100 段已采用的修改","Keep the last 100 accepted edits locally")}{toggle("remember",remember)}</div>
      </div>
    </section>
    <section>
      <div className="mb-3 flex flex-wrap items-center gap-2">
        <Button size="sm" variant={!records?"secondary":"ghost"} onClick={()=>{showRecords(false);setQuery("");confirm("")}}>{t("词条","Terms")} · {words.length}</Button>
        <Button size="sm" variant={records?"secondary":"ghost"} onClick={()=>{showRecords(true);setQuery("");confirm("")}}>{t("纠错记录","Corrections")} · {history.length}</Button>
        <div className="flex-1"/>
        {records ? history.length>0 && remove("clear","all",t("清空记录","Clear history")) : <>
          <Button size="sm" variant="ghost" onClick={()=>send("import")}>{t("导入","Import")}</Button>
          <Button size="sm" variant="ghost" onClick={()=>send("export")}>{t("导出","Export")}</Button>
          <Button id="new-term" size="sm" variant="outline" onClick={()=>send("new")}>{t("新增词条","Add term")}</Button>
        </>}
      </div>
      <Input value={query} onChange={e=>setQuery(e.target.value)} placeholder={records?t("搜索纠错记录","Search corrections"):t("搜索标准写法或常见误识别","Search terms or aliases")} />
      <p className="mt-3 text-xs text-text-muted">{records?t("删除记录不会改动笔记。如需撤销，请打开对应笔记的历史。","Deleting a record keeps the note. Restore from its history to undo."):t("选中正文中的词语，右击即可添加。只填标准写法可保护已有拼写。","Right-click selected text to add it. A term without aliases protects its spelling.")}</p>
      {!records && filtered.map(w=><div key={w.id} className="flex flex-wrap items-center gap-2 border-b border-border py-3">
        <button className="min-w-0 flex-1 text-left" onClick={()=>send("edit",w.id)}>
          <div className="truncate font-medium">{w.term}</div>
          <div className="truncate text-xs text-text-muted">{w.aliases.join(" · ")||t("仅保护","Protect only")}</div>
        </button>
        {toggle("toggle",w.enabled,w.id)}
        <Button size="sm" variant="ghost" onClick={()=>send("edit",w.id)}>{t("编辑","Edit")}</Button>
        {remove("delete",w.id,t("删除","Delete"))}
      </div>)}
      {records && events.map(h=><div key={h.id} className="space-y-1 border-b border-border py-3 select-text">
        <div className="row text-xs text-text-muted">{new Date((h.date+978307200)*1000).toLocaleString()}<div className="flex gap-1"><Button size="sm" variant="ghost" onClick={()=>send("learn",h.id)}>{t("存为词条","Save as term")}</Button>{remove("forget",h.id,t("删除","Delete"))}</div></div>
        <div className="text-text-muted break-words">{h.before}</div><div className="break-words">{h.after}</div>
      </div>)}
      {(records?!events.length:!filtered.length)&&<p className="hint mt-5">{query?t("无匹配结果","No matches"):records?t("尚未采用校对建议","No accepted edits yet"):t("添加一个常用词开始使用","Add a frequently used term to begin")}</p>}
    </section>
  </>;
}
