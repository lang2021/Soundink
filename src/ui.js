// UIController — builds and manages the glassmorphism control bar

export class UIController {
  constructor(store, onModeChange, onSensitivityChange, onThemeChange, onFullscreen) {
    this.store = store;
    this.onModeChange = onModeChange;
    this.onSensitivityChange = onSensitivityChange;
    this.onThemeChange = onThemeChange;
    this.onFullscreen = onFullscreen;

    this.bar = null;
    this.micDot = null;
    this._hideTimer = null;
  }

  build() {
    // ── Mic permission overlay ──────────────────────────────────────────────
    this.overlay = document.getElementById('overlay');

    // ── Control bar ─────────────────────────────────────────────────────────
    this.bar = document.getElementById('control-bar');

    // Mode buttons
    const modeButtons = this.bar.querySelectorAll('[data-mode]');
    modeButtons.forEach((btn) => {
      btn.addEventListener('click', () => {
        const mode = btn.dataset.mode;
        modeButtons.forEach((b) => b.classList.remove('active'));
        btn.classList.add('active');
        this.onModeChange(mode);
      });
    });

    // Sensitivity slider
    const slider = document.getElementById('sensitivity');
    slider.addEventListener('input', () => {
      this.onSensitivityChange(Number(slider.value));
    });

    // Theme buttons
    const themeButtons = this.bar.querySelectorAll('[data-theme]');
    themeButtons.forEach((btn) => {
      btn.addEventListener('click', () => {
        const theme = btn.dataset.theme;
        themeButtons.forEach((b) => b.classList.remove('active'));
        btn.classList.add('active');
        this.onThemeChange(theme);
      });
    });

    // Fullscreen button
    const fsBtn = document.getElementById('fullscreen-btn');
    fsBtn.addEventListener('click', () => this.onFullscreen());

    // Mic status dot
    this.micDot = document.getElementById('mic-dot');

    // Auto-hide control bar
    this._setupAutoHide();
  }

  _setupAutoHide() {
    const bar = this.bar;
    const show = () => {
      bar.classList.remove('bar-hidden');
      clearTimeout(this._hideTimer);
      this._hideTimer = setTimeout(() => bar.classList.add('bar-hidden'), 3500);
    };
    document.addEventListener('mousemove', show);
    document.addEventListener('touchstart', show);
    bar.addEventListener('mouseenter', () => clearTimeout(this._hideTimer));
    bar.addEventListener('mouseleave', () => {
      this._hideTimer = setTimeout(() => bar.classList.add('bar-hidden'), 2000);
    });
    // Initially show, then hide
    setTimeout(() => bar.classList.add('bar-hidden'), 4000);
  }

  setMicStatus(active, error = false) {
    if (!this.micDot) return;
    this.micDot.className = 'mic-dot ' + (error ? 'error' : active ? 'active' : '');
    document.getElementById('mic-label').textContent = error
      ? '麦克风错误'
      : active
      ? '采集中'
      : '未连接';
  }

  showOverlay(show) {
    if (this.overlay) {
      this.overlay.style.display = show ? 'flex' : 'none';
    }
  }

  setMode(mode) {
    const btns = this.bar?.querySelectorAll('[data-mode]');
    btns?.forEach((b) => {
      b.classList.toggle('active', b.dataset.mode === mode);
    });
  }

  // Update CSS variables for the current theme colors
  applyTheme(theme) {
    const root = document.documentElement;
    root.style.setProperty('--color-primary', theme.primary);
    root.style.setProperty('--color-accent', theme.accent);
    root.style.setProperty('--color-secondary', theme.secondary);
    root.style.setProperty('--color-bg', theme.bg);
  }
}
