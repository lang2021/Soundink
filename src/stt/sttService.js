export class STTService {
  constructor() {
    this.worker = null;
    this.isReady = false;
    this.onPartial = null;
    this.onFinal = null;
    this.onError = null;
  }

  async init(modelPath = '/models/ggml-tiny.bin') {
    this.worker = new Worker(
      new URL('./stt.worker.js', import.meta.url),
      { type: 'module' }
    );

    this.worker.onmessage = (e) => {
      const { type, text, message } = e.data;

      switch (type) {
        case 'ready':
          this.isReady = true;
          console.log('[STT] Ready');
          break;
        case 'result':
          if (e.data.partial) {
            this.onPartial?.(text);
          } else {
            this.onFinal?.(text);
          }
          break;
        case 'error':
          console.error('[STT] Error:', message);
          this.onError?.(message);
          break;
        case 'status':
          console.log('[STT]', message);
          break;
      }
    };

    this.worker.onerror = (err) => {
      console.error('[STT] Worker error:', err);
      this.onError?.(err.message);
    };

    this.worker.postMessage({ type: 'load', modelPath });
  }

  transcribe(audioBuffer, text = '[Simulated transcription]') {
    if (!this.isReady) {
      console.warn('[STT] Not ready yet');
      return;
    }
    this.worker.postMessage({ type: 'transcribe', audioBuffer, text, partial: true });
  }

  destroy() {
    this.worker?.terminate();
    this.worker = null;
    this.isReady = false;
  }
}
