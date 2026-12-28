import mermaid from "mermaid";

mermaid.initialize({
  startOnLoad: false,
  securityLevel: "strict",
  theme: "base",
  fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif',
  themeVariables: {
    background: "#ffffff",
    primaryColor: "#f4f4f3",
    primaryTextColor: "#27272a",
    primaryBorderColor: "#a1a1aa",
    secondaryColor: "#e8e8e6",
    tertiaryColor: "#fafaf9",
    lineColor: "#71717a",
    textColor: "#27272a",
    mainBkg: "#f4f4f3",
    nodeBorder: "#a1a1aa",
    clusterBkg: "#fafaf9",
    clusterBorder: "#d4d4d8",
    edgeLabelBackground: "#ffffff",
    actorBkg: "#f4f4f3",
    actorBorder: "#a1a1aa",
    actorTextColor: "#27272a",
    signalColor: "#71717a",
    signalTextColor: "#3f3f46",
    labelBoxBkgColor: "#f4f4f3",
    labelBoxBorderColor: "#d4d4d8",
    labelTextColor: "#3f3f46",
    noteBkgColor: "#f4f4f3",
    noteBorderColor: "#d4d4d8",
    noteTextColor: "#3f3f46",
    fontSize: "14px",
  },
  flowchart: { htmlLabels: false, curve: "basis", nodeSpacing: 42, rankSpacing: 54, padding: 18, diagramPadding: 28 },
  sequence: { actorMargin: 64, messageMargin: 40, boxMargin: 16, diagramMarginX: 28, diagramMarginY: 28 },
  themeCSS: `
    .node rect, .actor { rx: 9px; ry: 9px; }
    .cluster rect { rx: 12px; ry: 12px; }
    .node rect, .node polygon, .node circle, .actor { stroke-width: 1px; }
    .flowchart-link { stroke-width: 1.4px; }
    .edgeLabel { font-size: 12px; }
  `,
});
window.soundinkMermaid = mermaid;
