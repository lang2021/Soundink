declare global {
  interface Window { webkit: {messageHandlers:{preview?:{postMessage(message:object):Promise<unknown>}; reference?:{postMessage(message:object):Promise<unknown>}; manuscript?:{postMessage(message:object):void}}}; previewFont?:(family:"system-sans"|"serif"|"monospace")=>Promise<void>; previewChineseFont?:(family:string)=>Promise<void>; previewFlush?:()=>Promise<void>; previewLoad?:(path:string)=>Promise<void>; previewEditor?: import('@tiptap/react').Editor | null; }
}
export async function invoke<T>(command:string,args:Record<string,unknown> = {}):Promise<T> {
  return await (window.webkit.messageHandlers.reference ?? window.webkit.messageHandlers.preview)!.postMessage({command,args}) as T;
}
export function convertFileSrc(path:string) { return (window.webkit.messageHandlers.reference ? 'reference' : 'trial')+'://asset?path='+encodeURIComponent(path); }
