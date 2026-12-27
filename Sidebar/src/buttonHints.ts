// Render in the host window. The format and document bars have no vertical
// space for a popup inside their WebKit viewports.
export function installButtonHints(bridge: {postMessage(message: object): void}) {
  let current: HTMLElement | null = null;
  const clear = () => {
    if (!current) return;
    current = null;
    bridge.postMessage({action: "buttonHint"});
  };
  document.addEventListener("pointerover", e => {
    const el = e.target instanceof Element ? e.target.closest<HTMLElement>("[data-hint]") : null;
    if (current === el || e.buttons || !el || el.matches(":disabled")) return;
    const text = el.getAttribute("aria-label");
    if (!text) return;
    current = el;
    const {x,y,width,height} = el.getBoundingClientRect();
    bridge.postMessage({action: "buttonHint", text, x, y, width, height});
  });
  document.addEventListener("pointerout", e => {
    if (current && !(e.relatedTarget instanceof Node && current.contains(e.relatedTarget))) clear();
  });
  document.addEventListener("pointerdown", clear, true);
  document.addEventListener("scroll", clear, true);
  window.addEventListener("blur", clear);
}
