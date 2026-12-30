import {invoke} from './core';
export async function openUrl(url:string) { await invoke('open_url',{url}); }
