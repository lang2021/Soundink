import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import { fileURLToPath } from 'node:url';
const shim = (name: string) => fileURLToPath(new URL('./host/' + name + '.ts', import.meta.url));
export default defineConfig(({ mode }) => ({ base: './', plugins: [react(), tailwindcss()], resolve: { alias: {
            '@tauri-apps/api/core': shim('core'), '@tauri-apps/api/path': shim('path'),
            '@tauri-apps/api/event': shim('event'), '@tauri-apps/api/menu': shim('menu'),
            '@tauri-apps/plugin-dialog': shim('dialog'), '@tauri-apps/plugin-opener': shim('opener'),
        } }, build: { outDir: mode === 'desktop' ? '../Sidebar/dist/reference' : 'dist', emptyOutDir: true, license: true, rollupOptions: { input: mode === 'desktop' ? 'production.html' : 'index.html', output: { inlineDynamicImports: true } } } }));
