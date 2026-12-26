// RadialRenderer — Canvas 2D circular frequency visualizer with rotation

export class RadialRenderer {
  constructor(canvas, audioEngine, store) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d');
    this.audio = audioEngine;
    this.store = store;
    this.rotation = 0;
    this.frameCount = 0;
  }

  draw() {
    const { canvas, ctx, store } = this;
    const W = canvas.width;
    const H = canvas.height;
    const theme = store.getTheme();
    const cx = W / 2;
    const cy = H / 2;
    const minDim = Math.min(W, H);
    const innerR = minDim * 0.12;
    const maxLen = minDim * 0.32;

    // Background fade
    ctx.globalAlpha = 0.18;
    ctx.fillStyle = theme.bg;
    ctx.fillRect(0, 0, W, H);
    ctx.globalAlpha = 1;

    const freqData = this.audio.getFrequencyData();
    const amp = this.audio.getAverageAmplitude();

    // Slow base rotation + audio-reactive speed boost
    this.rotation += 0.004 + amp * 0.03;

    ctx.save();
    ctx.translate(cx, cy);
    ctx.rotate(this.rotation);

    const COUNT = 200; // number of radial lines

    for (let i = 0; i < COUNT; i++) {
      const angle = (i / COUNT) * Math.PI * 2;
      const binIndex = Math.floor((i / COUNT) * (freqData.length * 0.7));
      const value = Math.pow(freqData[binIndex] / 255, 0.8);

      const lineLen = innerR + value * maxLen;
      const x1 = Math.cos(angle) * innerR;
      const y1 = Math.sin(angle) * innerR;
      const x2 = Math.cos(angle) * lineLen;
      const y2 = Math.sin(angle) * lineLen;

      // Hue cycles around the circle
      const hue = (i / COUNT) * 360;
      const lightness = 55 + value * 30;
      ctx.strokeStyle = `hsla(${hue}, 100%, ${lightness}%, ${0.4 + value * 0.6})`;
      ctx.shadowColor = `hsla(${hue}, 100%, 70%, 0.9)`;
      ctx.shadowBlur = 6 + value * 10;
      ctx.lineWidth = 1 + value * 2;

      ctx.beginPath();
      ctx.moveTo(x1, y1);
      ctx.lineTo(x2, y2);
      ctx.stroke();

      // Outer dot at peak
      if (value > 0.4) {
        ctx.fillStyle = `hsla(${hue}, 100%, 80%, ${value})`;
        ctx.shadowBlur = 12;
        ctx.beginPath();
        ctx.arc(x2, y2, value * 3, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    ctx.shadowBlur = 0;

    // Inner glow circle — pulses with amplitude
    const pulseR = innerR * (1 + amp * 0.4);
    const innerGrad = ctx.createRadialGradient(0, 0, 0, 0, 0, pulseR);
    innerGrad.addColorStop(0, theme.accent + 'cc');
    innerGrad.addColorStop(0.5, theme.primary + '66');
    innerGrad.addColorStop(1, theme.primary + '00');
    ctx.fillStyle = innerGrad;
    ctx.shadowBlur = 20 + amp * 30;
    ctx.shadowColor = theme.primary;
    ctx.beginPath();
    ctx.arc(0, 0, pulseR, 0, Math.PI * 2);
    ctx.fill();

    // Inner ring
    ctx.strokeStyle = theme.primary + 'cc';
    ctx.lineWidth = 1.5;
    ctx.shadowBlur = 15;
    ctx.beginPath();
    ctx.arc(0, 0, innerR, 0, Math.PI * 2);
    ctx.stroke();

    ctx.restore();
    ctx.shadowBlur = 0;

    // Second counter-rotating ring (subtle)
    ctx.save();
    ctx.translate(cx, cy);
    ctx.rotate(-this.rotation * 0.4);

    const outerR = innerR + maxLen * 1.05;
    ctx.strokeStyle = theme.secondary + '22';
    ctx.lineWidth = 1;
    ctx.shadowBlur = 0;
    ctx.beginPath();
    ctx.arc(0, 0, outerR, 0, Math.PI * 2);
    ctx.stroke();

    // Tick marks on outer ring
    for (let i = 0; i < 12; i++) {
      const a = (i / 12) * Math.PI * 2;
      ctx.strokeStyle = theme.primary + '44';
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(Math.cos(a) * (outerR - 8), Math.sin(a) * (outerR - 8));
      ctx.lineTo(Math.cos(a) * outerR, Math.sin(a) * outerR);
      ctx.stroke();
    }

    ctx.restore();
    this.frameCount++;
  }

  destroy() {}
}
