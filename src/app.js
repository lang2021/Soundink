// app.js — Main application: wires audio engine, visualizers, and UI together

import { AudioEngine } from './audio.js';
import { store } from './store.js';
import { FrequencyBarsRenderer } from './visualizers/bars.js';
import { WaveformRenderer } from './visualizers/waveform.js';
import { RadialRenderer } from './visualizers/radial.js';
// SphereRenderer is loaded dynamically in _startSphere() to isolate Three.js CDN dependency.
// A CDN failure here must NOT break the entire app module graph.
import { UIController } from './ui.js';
import { STTService } from './stt/sttService.js';
import { SubtitleOverlay } from './components/SubtitleOverlay.js';

export class App {
  constructor(selector = '#app') {
    this.root = document.querySelector(selector);
    this.audio = new AudioEngine();
    this.canvas = document.getElementById('main-canvas');
    this.sphereContainer = document.getElementById('sphere-container');

    this.renderers = {};        // cached renderer instances
    this.activeRenderer = null;
    this.activeSphere = null;
    this.rafId = null;
    this.stt = null;

    this.subtitle = new SubtitleOverlay('#app', {
      position: 'bottom',
      fontSize: 18,
      color: '#ffffff',
      background: true
    });

    this.ui = new UIController(
      store,
      (mode) => this.switchMode(mode),
      (v)    => this.setSensitivity(v),
      (t)    => this.setTheme(t),
      ()     => this.toggleFullscreen()
    );
  }

  init() {
    this.ui.build();
    this.ui.applyTheme(store.getTheme());

    // Show mic permission overlay first
    this.ui.showOverlay(true);

    const startBtn = document.getElementById('start-btn');
    startBtn.addEventListener('click', () => this._initAudio());

    this.initSTT();
  }

  async _initAudio() {
    const startBtn = document.getElementById('start-btn');
    startBtn.textContent = '正在请求权限...';
    startBtn.disabled = true;

    try {
      await this.audio.init();
      this.ui.showOverlay(false);
      this.ui.setMicStatus(true);
      store.set('isActive', true);

      // Start recording audio for STT
      this.audio.startRecording((audioData, isComplete) => {
        if (isComplete) {
          this.stt.transcribe(audioData);
        }
      });

      this._startVisualization();
    } catch (err) {
      this.ui.setMicStatus(false, true);
      startBtn.textContent = '重试';
      startBtn.disabled = false;
      document.getElementById('overlay-error').textContent =
        err.name === 'NotAllowedError'
          ? '麦克风权限被拒绝，请在浏览器设置中允许访问。'
          : `错误：${err.message}`;
    }
  }

  _startVisualization() {
    this.switchMode(store.mode);
    window.addEventListener('resize', () => this._onResize());
  }

  switchMode(mode) {
    // GSAP fade transition via CSS class
    const canvas = this.canvas;
    const sphereContainer = this.sphereContainer;

    canvas.classList.add('fade-out');
    sphereContainer.classList.add('fade-out');

    setTimeout(() => {
      this._destroyActive();
      store.set('mode', mode);
      this.ui.setMode(mode);

      if (mode === 'sphere') {
        canvas.style.display = 'none';
        sphereContainer.style.display = 'block';
        this._startSphere();
      } else {
        canvas.style.display = 'block';
        sphereContainer.style.display = 'none';
        this._start2D(mode);
      }

      canvas.classList.remove('fade-out');
      sphereContainer.classList.remove('fade-out');
    }, 250);
  }

  _start2D(mode) {
    // Resize canvas to window
    this._resizeCanvas();

    // Reuse cached renderer or create new
    if (!this.renderers[mode]) {
      if (mode === 'bars')     this.renderers[mode] = new FrequencyBarsRenderer(this.canvas, this.audio, store);
      if (mode === 'waveform') this.renderers[mode] = new WaveformRenderer(this.canvas, this.audio, store);
      if (mode === 'radial')   this.renderers[mode] = new RadialRenderer(this.canvas, this.audio, store);
    }
    this.activeRenderer = this.renderers[mode];

    // Fill background once
    const ctx = this.canvas.getContext('2d');
    ctx.fillStyle = store.getTheme().bg;
    ctx.fillRect(0, 0, this.canvas.width, this.canvas.height);

    this._loop2D();
  }

  _loop2D() {
    if (!this.activeRenderer) return;
    this.rafId = requestAnimationFrame(() => this._loop2D());
    this.activeRenderer.draw();
  }

  async _startSphere() {
    try {
      // Dynamic import — Three.js CDN only fetched when user selects 3D mode
      const { SphereRenderer } = await import('./visualizers/sphere.js');
      this.activeSphere = new SphereRenderer(this.sphereContainer, this.audio, store);
      this.activeSphere.init();
    } catch (err) {
      console.error('3D sphere failed to load:', err);
      this.sphereContainer.innerHTML =
        `<div style="display:flex;flex-direction:column;align-items:center;justify-content:center;height:100%;color:#ff6b6b;font-size:14px;text-align:center;padding:32px">
          3D 模式加载失败（需要网络连接 Three.js CDN）<br>
          <small style="opacity:0.5;margin-top:8px;display:block">${err.message}</small>
        </div>`;
    }
  }

  _destroyActive() {
    if (this.rafId) {
      cancelAnimationFrame(this.rafId);
      this.rafId = null;
    }
    if (this.activeSphere) {
      this.activeSphere.destroy();
      this.activeSphere = null;
    }
    this.activeRenderer = null;
    // Clear canvas
    const ctx = this.canvas.getContext('2d');
    ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);
  }

  setSensitivity(value) {
    store.set('sensitivity', value);
    this.audio.setSensitivity(value);
  }

  setTheme(themeName) {
    store.set('theme', themeName);
    const theme = store.getTheme();
    this.ui.applyTheme(theme);

    // Update 3D sphere theme if active
    if (this.activeSphere) {
      this.activeSphere.updateTheme(theme);
    }

    // Reset canvas background for 2D modes
    if (store.mode !== 'sphere') {
      const ctx = this.canvas.getContext('2d');
      ctx.fillStyle = theme.bg;
      ctx.fillRect(0, 0, this.canvas.width, this.canvas.height);
    }

    // Update cached 2D renderers (they read from store directly)
    // No extra action needed — store.getTheme() is called each frame
  }

  toggleFullscreen() {
    if (!document.fullscreenElement) {
      document.documentElement.requestFullscreen?.();
    } else {
      document.exitFullscreen?.();
    }
  }

  async initSTT() {
    this.stt = new STTService();
    this.stt.onPartial = (text) => this.subtitle.showPartial(text);
    this.stt.onFinal = (text) => this.subtitle.showFinal(text);
    this.stt.onError = (err) => console.error('[STT Error]:', err);
    await this.stt.init();
  }

  _resizeCanvas() {
    this.canvas.width  = window.innerWidth;
    this.canvas.height = window.innerHeight;
  }

  _onResize() {
    this._resizeCanvas();
    if (this.activeSphere) {
      this.activeSphere.resize(window.innerWidth, window.innerHeight);
    }
    // For 2D renderers, just update canvas size — they re-read dimensions each frame
    if (this.activeRenderer?.resize) {
      this.activeRenderer.resize();
    }
  }

  destroy() {
    this.audio.stopRecording();
    this._destroyActive();
  }
}
