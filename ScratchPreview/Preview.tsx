import {useState,useEffect,useCallback,useRef} from 'react';
import {createRoot} from 'react-dom/client';
import {Toaster} from 'sonner';
import {Editor} from './upstream/src/components/editor/Editor';
import {ThemeProvider,useTheme} from './upstream/src/context/ThemeContext';
import {AppearanceSettingsSection} from './upstream/src/components/settings/EditorSettingsSection';
import {TooltipProvider} from './upstream/src/components/ui';
import {invoke} from './host/core';
import {installCodeLinkSerialization} from './host/markdown';
import './upstream/src/App.css';
import 'katex/dist/katex.min.css';
import 'tippy.js/dist/tippy.css';
import './preview.css';
type Copy={path:string;title:string};
function signature(doc:import('@tiptap/pm/model').Node) {
 const text:string[]=[],links:string[]=[];
 doc.descendants(n=>{
  if(n.isTextblock){const t=n.type.spec.code?n.textContent:n.textContent.replaceAll(String.fromCharCode(160),' ').trim();if(t)text.push(t)}
  n.marks.forEach(m=>{if(m.type.name==='link')links.push(m.attrs.href)});
 });
 return JSON.stringify([text,[...new Set(links)].sort()]);
}
function Preview() {
 const theme=useTheme();
 window.previewFont=async(family)=>{await theme.setEditorFontSetting("baseFontFamily",family);};
 window.previewChineseFont=async(family)=>{await theme.setEditorFontSetting("chineseFontFamily",family);};
 const [files,setFiles]=useState<Copy[]>([]),[selected,setSelected]=useState('');
 const [note,setNote]=useState<{content:string;path:string;title:string;modified:number}|null>(null);
 const [settings,setSettings]=useState(false),[error,setError]=useState('');
 const saving=useRef<Promise<unknown>>(Promise.resolve());
 const loaded=useRef({path:"",json:""});
 const activePath=useRef('');
 const loadEpoch=useRef(0);
 const load=useCallback(async(path:string)=>{
   const epoch=++loadEpoch.current;
   await window.previewFlush?.();
   await saving.current;
   const data=await invoke<{content:string;path:string;title:string;modified:number}>('preview_read',{path});
   if(epoch!==loadEpoch.current)return;
   activePath.current=path;setError('');setNote(data);setSelected(path);
   await new Promise<void>(resolve=>requestAnimationFrame(()=>requestAnimationFrame(()=>resolve())));
   if(epoch!==loadEpoch.current)return;
   loaded.current={path,json:JSON.stringify(window.previewEditor?.getJSON())};
 },[]);
 useEffect(()=>{invoke<Copy[]>('preview_list').then(async list=>{setFiles(list);if(list[0])await load(list[0].path);}).catch(e=>setError(String(e)))},[load]);
 const save=useCallback(async(content:string)=>{
   if(!note || activePath.current!==note.path)return;
   const path=note.path;
   const editor=window.previewEditor;
   if(editor && !document.querySelector('[data-editor-content-area] textarea'))content=editor.storage.markdown.manager.serialize(editor.getJSON());
   if(editor && loaded.current.path===path && !document.querySelector('[data-editor-content-area] textarea')) {
    const parsed=editor.schema.nodeFromJSON(editor.storage.markdown.manager.parse(content));
    if(signature(editor.state.doc)!==signature(parsed)){
     const message='参考编辑器保存会改变正文或链接目标，已阻止写入副本。可撤销修改后继续切换。';
     setError(message);throw Error(message);
    }
   }
   const task=saving.current.then(()=>invoke('preview_save',{path,content}));
   saving.current=task.catch(()=>{});
   await task;
   if(editor && loaded.current.path===path)loaded.current.json=JSON.stringify(editor.getJSON());
 },[note?.path]);
 window.previewLoad=load;
 window.previewFlush=async()=>{
   const editor=window.previewEditor;
   if(note && editor){
     const source=document.querySelector<HTMLTextAreaElement>('[data-editor-content-area] textarea');
     if(!source && loaded.current.path===note.path && loaded.current.json===JSON.stringify(editor.getJSON()))return;
     const content=source?.value ??editor.storage.markdown.manager.serialize(editor.getJSON());
     await save(content);
   }
   await saving.current;
 };
 async function add(){try{const list=await invoke<Copy[]>('preview_import');setFiles(list);if(list[list.length-1])await load(list[list.length-1]!.path)}catch(e){setError(String(e))}}
 return <div className="preview-shell">
  <div className="preview-banner"><strong>Scratch 原版正文 · 独立预览</strong><span>只编辑副本 · 正式版保持不变</span><button onClick={add}>添加笔记副本</button><button onClick={()=>setSettings(v=>!v)}>{settings?'返回正文':'字体与外观'}</button></div>
  <div className="preview-body"><aside className="preview-files">{files.map(file=><button key={file.path} data-current={file.path===selected} onClick={()=>load(file.path).catch(e=>setError(String(e)))}>{file.title}</button>)}</aside>
   <main>{error&&<div role="alert">{error}</div>}{settings&&<div className="preview-settings"><AppearanceSettingsSection/></div>}<div style={{display:settings?'none':'flex',flex:1,minHeight:0,flexDirection:'column'}}><Editor previewMode={{content:note?.content??null,title:note?.title??'',filePath:note?.path??'',modified:note?.modified??0,hasExternalChanges:false,reloadVersion:0,save,reload:async()=>{if(note)await load(note.path)}}} onEditorReady={editor=>{if(editor)installCodeLinkSerialization(editor);window.previewEditor=editor;}}/></div></main>
  </div><Toaster/></div>;
}
createRoot(document.getElementById('root')!).render(<ThemeProvider><TooltipProvider><Preview/></TooltipProvider></ThemeProvider>);
