import {defineConfig} from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import {fileURLToPath} from 'node:url';
const shim=(name:string)=>fileURLToPath(new URL('./host/'+name+'.ts',import.meta.url));
export default defineConfig({base:'./',plugins:[react(),tailwindcss()],resolve:{alias:{
  '@tauri-apps/api/core':shim('core'),'@tauri-apps/api/path':shim('path'),
  '@tauri-apps/api/event':shim('event'),'@tauri-apps/api/menu':shim('menu'),
  '@tauri-apps/plugin-dialog':shim('dialog'),'@tauri-apps/plugin-opener':shim('opener'),
}},build:{outDir:'dist',emptyOutDir:true,license:true}});
