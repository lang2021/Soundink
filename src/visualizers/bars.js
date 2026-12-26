// FrequencyBarsRenderer — Canvas 2D mirrored frequency spectrum

export class FrequencyBarsRenderer {
  constructor(canvas, audioEngine, store) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d');
    this.audio = audioEngine;
    this.store = store;

    this.BAR_COUNT = 80;   // bars per side (160 total mirrored)
    this.peaks = new Float32Array(this.BAR_COUNT).fill(0);
    this.peakVel = new Float32Array(this.BAR_COUNT).fill(0);
  }

  draw() {
    const { canvas, ctx, store } = this;
    const W = canvas.width;
    const H = canvas.height;
    const theme = store.getTheme();

    // Fade background (creates motion blur / trail)
    ctx.globalAlpha = 0.25;
    ctx.fillStyle = theme.bg;
    ctx.fillRect(0, 0, W, H);
    ctx.globalAlpha = 1;

    const freqData = this.audio.getFrequencyData();
    const N = this.BAR_COUNT;

    // Bar dimensions — leave small gap in center
    const totalW = W * 0.96;
    const barW = (totalW / 2 / N) * 0.72;
    const gap = (totalW / 2 / N) * 0.28;
    const centerX = W / 2;
    const maxBarH = H * 0.75;
    const baseY = H - H * 0.08;

    for (let i = 0; i < N; i++) {
      // Sample frequency data: use first 60% of bins (most audio content there)
      const binIndex = Math.floor((i / N) * (freqData.length * 0.6));
      const rawValue = freqData[binIndex] / 255;
      // Slight logarithmic boost for visual impact
      const value = Math.pow(rawValue, 0.7);
      const barH = value * maxBarH;

      // Peak physics
      if (barH > this.peaks[i]) {
        this.peaks[i] = barH;
        this.peakVel[i] = 0;
      } else {
        this.peakVel[i] += 0.4;
        this.peaks[i] = Math.max(0, this.peaks[i] - this.peakVel[i]);
      }

      // Gradient from bottom to top
      const grad = ctx.createLinearGradient(0, baseY, 0, baseY - barH);
      grad.addColorStop(0, theme.secondary + 'bb');
      grad.addColorStop(0.5, theme.primary + 'ee');
      grad.addColorStop(1, theme.accent + 'ff');

      ctx.fillStyle = grad;

      // Glow effect
      ctx.shadowBlur = 8 + value * 16;
      ctx.shadowColor = theme.primary;

      // Right-side bar (offset from center)
      const rx = centerX + gap / 2 + i * (barW + gap);
      // Left-side bar (mirrored)
      const lx = centerX - gap / 2 - i * (barW + gap) - barW;

      // Rounded top bars
      this._roundedRect(rx, baseY - barH, barW, barH, 2);
      this._roundedRect(lx, baseY - barH, barW, barH, 2);

      // Peak indicator dot
      if (this.peaks[i] > 4) {
        ctx.shadowBlur = 12;
        ctx.shadowColor = theme.accent;
        ctx.fillStyle = theme.accent + 'ff';
        const peakY = baseY - this.peaks[i];
        ctx.fillRect(rx, peakY - 3, barW, 3);
        ctx.fillRect(lx, peakY - 3, barW, 3);
      }
    }

    ctx.shadowBlur = 0;

    // Center line decoration
    ctx.strokeStyle = theme.primary + '33';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(centerX, 0);
    ctx.lineTo(centerX, H);
    ctx.stroke();

    // Bottom baseline glow
    const baseGrad = ctx.createLinearGradient(0, 0, W, 0);
    baseGrad.addColorStop(0, 'transparent');
    baseGrad.addColorStop(0.3, theme.primary + '44');
    baseGrad.addColorStop(0.5, theme.accent + '88');
    baseGrad.addColorStop(0.7, theme.primary + '44');
    baseGrad.addColorStop(1, 'transparent');
    ctx.fillStyle = baseGrad;
    ctx.fillRect(0, baseY, W, 2);
  }

  _roundedRect(x, y, w, h, r) {
    const ctx = this.ctx;
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + w - r, y);
    ctx.quadraticCurveTo(x + w, y, x + w, y + r);
    ctx.lineTo(x + w, y + h);
    ctx.lineTo(x, y + h);
    ctx.lineTo(x, y + r);
    ctx.quadraticCurveTo(x, y, x + r, y);
    ctx.closePath();
    ctx.fill();
  }

  resize() {}
  destroy() {}
}
