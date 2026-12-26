// AudioEngine — Web Audio API microphone capture
// Note: source is NOT connected to destination, preventing speaker feedback

export class AudioEngine {
  constructor() {
    this.audioCtx = null;
    this.analyser = null;
    this.gainNode = null;
    this.stream = null;
    this.freqData = null;
    this.timeData = null;
    this.isActive = false;
    // MediaRecorder for STT
    this.mediaRecorder = null;
    this.audioChunks = [];
    this.sttCallback = null;
  }

  async init() {
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({
        audio: {
          echoCancellation: false,
          noiseSuppression: false,
          autoGainControl: false,
          // Note: sampleRate constraint removed — not supported on all devices/browsers
        },
      });

      this.audioCtx = new AudioContext();
      const source = this.audioCtx.createMediaStreamSource(this.stream);

      this.gainNode = this.audioCtx.createGain();
      this.gainNode.gain.value = 1.5;

      this.analyser = this.audioCtx.createAnalyser();
      this.analyser.fftSize = 2048;
      this.analyser.smoothingTimeConstant = 0.82;
      this.analyser.minDecibels = -90;
      this.analyser.maxDecibels = -10;

      source.connect(this.gainNode);
      this.gainNode.connect(this.analyser);
      // NOT connected to audioCtx.destination — no speaker feedback

      this.freqData = new Uint8Array(this.analyser.frequencyBinCount);
      this.timeData = new Uint8Array(this.analyser.fftSize);
      this.isActive = true;
      return true;
    } catch (err) {
      console.error('Microphone init failed:', err);
      throw err;
    }
  }

  getFrequencyData() {
    if (!this.analyser) return new Uint8Array(0);
    this.analyser.getByteFrequencyData(this.freqData);
    return this.freqData;
  }

  getTimeDomainData() {
    if (!this.analyser) return new Uint8Array(0);
    this.analyser.getByteTimeDomainData(this.timeData);
    return this.timeData;
  }

  // sensitivity: 0–100 slider value
  setSensitivity(value) {
    if (!this.analyser) return;
    // Map 0–100 → minDecibels: -100 to -30
    this.analyser.minDecibels = -100 + value * 0.7;
    // Also adjust gain: 0.5x to 3x
    if (this.gainNode) {
      this.gainNode.gain.value = 0.5 + (value / 100) * 2.5;
    }
  }

  // Returns 0–1 average amplitude
  getAverageAmplitude() {
    if (!this.freqData || this.freqData.length === 0) return 0;
    let sum = 0;
    for (let i = 0; i < this.freqData.length; i++) sum += this.freqData[i];
    return sum / this.freqData.length / 255;
  }

  // Returns 0–1 bass energy (20–250 Hz range)
  getBass() {
    if (!this.analyser || !this.freqData) return 0;
    const rate = this.audioCtx.sampleRate;
    const binHz = rate / this.analyser.fftSize;
    const start = Math.floor(20 / binHz);
    const end = Math.floor(250 / binHz);
    let sum = 0;
    for (let i = start; i <= end && i < this.freqData.length; i++) sum += this.freqData[i];
    return sum / ((end - start + 1) * 255);
  }

  // Returns 0–1 mid energy (250–4000 Hz)
  getMid() {
    if (!this.analyser || !this.freqData) return 0;
    const rate = this.audioCtx.sampleRate;
    const binHz = rate / this.analyser.fftSize;
    const start = Math.floor(250 / binHz);
    const end = Math.floor(4000 / binHz);
    let sum = 0;
    for (let i = start; i <= end && i < this.freqData.length; i++) sum += this.freqData[i];
    return sum / ((end - start + 1) * 255);
  }

  // Returns 0–1 treble energy (4000–20000 Hz)
  getTreble() {
    if (!this.analyser || !this.freqData) return 0;
    const rate = this.audioCtx.sampleRate;
    const binHz = rate / this.analyser.fftSize;
    const start = Math.floor(4000 / binHz);
    const end = Math.min(Math.floor(20000 / binHz), this.freqData.length - 1);
    let sum = 0;
    for (let i = start; i <= end; i++) sum += this.freqData[i];
    return sum / ((end - start + 1) * 255);
  }

  // Start MediaRecorder for STT audio capture
  startRecording(onAudioChunk) {
    this.sttCallback = onAudioChunk;
    this.mediaRecorder = new MediaRecorder(this.stream);
    this.audioChunks = [];

    this.mediaRecorder.ondataavailable = (e) => {
      if (e.data.size > 0) {
        this.audioChunks.push(e.data);
        // Real-time callback for audio chunks
        if (this.sttCallback) {
          this.sttCallback(e.data, false); // false = not complete
        }
      }
    };

    this.mediaRecorder.onstop = () => {
      const audioBlob = new Blob(this.audioChunks, { type: 'audio/webm' });
      this.audioChunks = [];
      // Return complete audio blob
      if (this.sttCallback) {
        this.sttCallback(audioBlob, true); // true = complete
      }
    };

    // Start recording with 100ms time slices for real-time chunks
    this.mediaRecorder.start(100);
  }

  stopRecording() {
    if (this.mediaRecorder && this.mediaRecorder.state !== 'inactive') {
      this.mediaRecorder.stop();
    }
  }

  destroy() {
    this.isActive = false;
    this.stopRecording();
    if (this.stream) {
      this.stream.getTracks().forEach((t) => t.stop());
      this.stream = null;
    }
    if (this.audioCtx) {
      this.audioCtx.close();
      this.audioCtx = null;
    }
    this.analyser = null;
    this.freqData = null;
    this.timeData = null;
  }
}
