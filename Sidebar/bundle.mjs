import { readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
const read = path => readFileSync(path, "utf8");
function bundle(directory, name) {
  const script = read(directory + "/sidebar.js");
  const style = read(directory + "/sidebar.css");
  if (/<\/script/i.test(script) || /<\/style/i.test(style)) throw Error("Invalid inline bundle");
  const hash = createHash("sha256").update(script).digest("base64");
  writeFileSync("dist/" + name + ".html", [
    '<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">',
    `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; script-src 'sha256-${hash}'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">`,
    "<style>", style, "</style></head><body><div id='root'></div><script>",
    script, "</script></body></html>",
  ].join(""));
}
bundle("dist", "Sidebar");
bundle("dist/manuscript", "Manuscript");
writeFileSync("dist/Mermaid.js", read("dist/diagram/sidebar.js"));
writeFileSync("dist/Sidebar-Licenses.txt",
  ["LICENSE", "src/components/icons/LICENSE", "dist/.vite/license.md", "dist/manuscript/.vite/license.md", "dist/diagram/.vite/license.md"].map(read).join("\n\n"));
