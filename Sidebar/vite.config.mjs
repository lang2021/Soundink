import { defineConfig } from "vite";
import tailwind from "@tailwindcss/vite";

export default defineConfig(({ mode }) => ({
  plugins: [
    tailwind(),
    {
      name: "standalone-sidebar",
      enforce: "pre",
      resolveId(id) {
        if (id.startsWith("@tauri-apps/")) throw Error("Unexpected desktop API: " + id);
      },
    },
  ],
  define: { "process.env.NODE_ENV": JSON.stringify("production") },
  build: {
    outDir: mode === "diagram" ? "dist/diagram" : mode === "manuscript" ? "dist/manuscript" : "dist",
    license: true,
    rollupOptions: { output: { inlineDynamicImports: true } },
    lib: {
      entry: mode === "diagram" ? "src/diagram.ts" : mode === "manuscript" ? "src/manuscript.ts" : "src/main.tsx", name: "Sidebar", formats: ["iife"],
      fileName: () => "sidebar.js", cssFileName: "sidebar",
    },
  },
}));
