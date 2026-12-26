import { defineConfig } from "vite";
import tailwind from "@tailwindcss/vite";

export default defineConfig({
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
    license: true,
    lib: {
      entry: "src/main.tsx", name: "Sidebar", formats: ["iife"],
      fileName: () => "sidebar.js", cssFileName: "sidebar",
    },
  },
});
