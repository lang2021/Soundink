// STT Worker using Whisper.cpp
// 接收音频数据，返回 partial/final 文字

let model = null;

// TODO: 集成 whisper.cpp WASM
// 推荐使用 @hppr/whisper-web 包
// import whisper from '@hppr/whisper-web';

async function loadModel(modelPath) {
  self.postMessage({ type: 'status', message: 'Loading model...' });

  try {
    // TODO: 实际加载 whisper 模型
    // model = await whisper.loadModel(modelPath);
    // 模拟加载延迟
    await new Promise(resolve => setTimeout(resolve, 1000));
    model = { ready: true };

    self.postMessage({ type: 'ready' });
  } catch (err) {
    self.postMessage({ type: 'error', message: `Failed to load model: ${err.message}` });
  }
}

self.onmessage = async function(e) {
  const { type, modelPath, data } = e.data;

  switch (type) {
    case 'load':
      await loadModel(modelPath);
      break;

    case 'transcribe':
      if (!model || !model.ready) {
        self.postMessage({ type: 'error', message: 'Model not loaded' });
        return;
      }
      try {
        // TODO: 实际执行转写
        // const result = await model.transcribe(data.audioBuffer, {
        //   language: 'en',
        //   verbose: false,
        //   partial: true
        // });

        // 模拟转写结果
        const simulatedText = data.text || '[Transcribed text]';
        self.postMessage({
          type: 'result',
          text: simulatedText,
          partial: data.partial || false
        });
      } catch (err) {
        self.postMessage({ type: 'error', message: err.message });
      }
      break;
  }
};
