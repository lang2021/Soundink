declare global {
  interface Window { webkit: {messageHandlers:{preview:{postMessage(message:object):Promise<unknown>}}}; previewFont?:(family:"system-sans"|"serif"|"monospace")=>Promise<void>; previewChineseFont?:(family:string)=>Promise<void>; previewFlush?:()=>Promise<void>; previewLoad?:(path:string)=>Promise<void>; previewEditor?: import('@tiptap/react').Editor | null; }
}
export async function invoke<T>(command:string,args:Record<string,unknown> = {}):Promise<T> {
  return await window.webkit.messageHandlers.preview.postMessage({command,args}) as T;
}
export function convertFileSrc(path:string) { return 'trial://asset?path='+encodeURIComponent(path); }
