// WaveformRenderer — Canvas 2D oscilloscope with neon glow

export class WaveformRenderer {
  constructor(canvas, audioEngine, store) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d');
    this.audio = audioEngine;
    this.store = store;
    this.frameCount = 0;
  }

  draw() {
    const { canvas, ctx, store } = this;
    const W = canvas.width;
    const H = canvas.height;
    const theme = store.getTheme();

    // Background — semi-transparent for trail
    ctx.globalAlpha = 0.2;
    ctx.fillStyle = theme.bg;
    ctx.fillRect(0, 0, W, H);
    ctx.globalAlpha = 1;

    const timeData = this.audio.getTimeDomainData();
    if (timeData.length === 0) return;

    const centerY = H / 2;
    const amplitude = H * 0.38;
    const sliceW = W / timeData.length;

    // Draw grid lines (subtle)
    ctx.strokeStyle = theme.primary + '11';
    ctx.lineWidth = 1;
    for (let i = 1; i < 4; i++) {
      ctx.beginPath();
      ctx.moveTo(0, (H / 4) * i);
      ctx.lineTo(W, (H / 4) * i);
      ctx.stroke();
    }

    // Draw waveform with multiple glow passes
    const passes = [
      { blur: 28, alpha: '22', width: 8 },
      { blur: 14, alpha: '55', width: 4 },
      { blur: 6,  alpha: 'aa', width: 2 },
      { blur: 2,  alpha: 'ff', width: 1.5 },
    ];

    for (const pass of passes) {
      ctx.beginPath();
      ctx.shadowBlur = pass.blur;
      ctx.shadowColor = theme.primary;
      ctx.strokeStyle = theme.accent + pass.alpha;
      ctx.lineWidth = pass.width;
      ctx.lineJoin = 'round';
      ctx.lineCap = 'round';

      let x = 0;
      for (let i = 0; i < timeData.length; i++) {
        const v = (timeData[i] / 128.0 - 1.0);
        const y = centerY + v * amplitude;
        if (i === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
        x += sliceW;
      }
      ctx.stroke();
    }

    ctx.shadowBlur = 0;

    // Second waveform — frequency data as a subtle mirrored lower wave
    const freqData = this.audio.getFrequencyData();
    const freqSliceW = W / freqData.length;

    ctx.beginPath();
    ctx.shadowBlur = 8;
    ctx.shadowColor = theme.secondary;
    ctx.strokeStyle = theme.secondary + '44';
    ctx.lineWidth = 1;

    for (let i = 0; i < freqData.length; i++) {
      const v = freqData[i] / 255;
      const y = centerY + amplitude * 0.5 + v * H * 0.12;
      if (i === 0) ctx.moveTo(0, y);
      else ctx.lineTo(i * freqSliceW, y);
    }
    ctx.stroke();

    // Mirror
    ctx.beginPath();
    ctx.strokeStyle = theme.secondary + '33';
    for (let i = 0; i < freqData.length; i++) {
      const v = freqData[i] / 255;
      const y = centerY - amplitude * 0.5 - v * H * 0.12;
      if (i === 0) ctx.moveTo(0, y);
      else ctx.lineTo(i * freqSliceW, y);
    }
    ctx.stroke();

    ctx.shadowBlur = 0;

    // Center line pulse
    const amp = this.audio.getAverageAmplitude();
    ctx.strokeStyle = theme.primary + Math.floor(30 + amp * 100).toString(16).padStart(2, '0');
    ctx.lineWidth = 1;
    ctx.shadowBlur = amp * 20;
    ctx.shadowColor = theme.primary;
    ctx.beginPath();
    ctx.moveTo(0, centerY);
    ctx.lineTo(W, centerY);
    ctx.stroke();
    ctx.shadowBlur = 0;

    this.frameCount++;
  }

  destroy() {}
}
