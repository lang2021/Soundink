export class SubtitleOverlay {
  constructor(container, options = {}) {
    this.options = {
      position: 'bottom',
      fontSize: 16,
      color: '#fff',
      background: true,
      ...options
    };

    this.container = typeof container === 'string'
      ? document.querySelector(container)
      : container;

    this.element = document.createElement('div');
    this.element.className = 'subtitle-overlay';
    this.applyStyles();
    this.container.appendChild(this.element);
  }

  applyStyles() {
    const { position, fontSize, color, background } = this.options;

    this.element.style.cssText = `
      position: fixed;
      ${position}: 20px;
      left: 50%;
      transform: translateX(-50%);
      font-size: ${fontSize}px;
      color: ${color};
      background: ${background ? 'rgba(0, 0, 0, 0.7)' : 'transparent'};
      padding: 12px 24px;
      border-radius: 8px;
      max-width: 80%;
      text-align: center;
      font-family: system-ui, sans-serif;
      z-index: 1000;
      pointer-events: none;
      transition: opacity 0.2s ease;
      white-space: pre-wrap;
      word-break: break-word;
    `;
  }

  showPartial(text) {
    this.element.textContent = text;
    this.element.style.opacity = '1';
  }

  showFinal(text) {
    this.element.textContent = text;
    this.element.style.opacity = '1';
    // 延迟淡出
    if (this.fadeTimeout) {
      clearTimeout(this.fadeTimeout);
    }
    this.fadeTimeout = setTimeout(() => {
      this.element.style.opacity = '0';
    }, 3000);
  }

  hide() {
    this.element.style.opacity = '0';
  }

  updateOptions(options) {
    this.options = { ...this.options, ...options };
    this.applyStyles();
  }

  destroy() {
    if (this.fadeTimeout) {
      clearTimeout(this.fadeTimeout);
    }
    this.element.remove();
  }
}
