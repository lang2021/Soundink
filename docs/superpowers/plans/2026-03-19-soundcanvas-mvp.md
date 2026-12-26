# SoundCanvas MVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现离线3D可视化 + 实时语音转字幕功能

**Architecture:**
- 使用 Vite 作为构建工具，替代当前的单HTML文件架构
- Three.js 通过 npm 本地安装，移除CDN依赖
- Whisper.cpp 通过 Web Worker 运行，不阻塞主线程
- 字幕 Overlay 作为独立 UI 组件，接收 STT 输出

**Tech Stack:** Vite, Three.js, Whisper.cpp (via Web Worker), Web Audio API

---

## 📁 文件结构变更

### 新建文件
```
├── package.json                    # npm 配置
├── vite.config.js                  # Vite 配置
├── index.html                      # 入口 HTML
├── src/
│   ├── main.js                     # 应用入口
│   ├── app.js                      # 主应用类（重构自原 js/app.js）
│   ├── audio.js                    # 音频引擎（重构自原 js/audio.js）
│   ├── store.js                    # 状态管理（保留）
│   ├── ui.js                       # UI控制器（重构自原 js/ui.js）
│   ├── visualizers/
│   │   ├── bars.js                 # 频谱柱状图
│   │   ├── waveform.js             # 波形图
│   │   ├── radial.js               # 径向图
│   │   └── sphere.js               # 3D球体（Three.js）
│   ├── stt/
│   │   ├── stt.worker.js           # Whisper Web Worker
│   │   └── sttService.js           # STT 服务封装
│   └── components/
│       └── SubtitleOverlay.js      # 字幕Overlay组件
├── public/
│   └── models/                      # Whisper模型文件目录
├── css/
│   └── styles.css                  # 样式（重构自原 css/styles.css）
└── docs/superpowers/plans/          # 计划文档目录
```

### 删除/归档文件
```
├── index.html (原，单HTML文件架构) → 归档到 archive/
├── js/ (原目录) → 归档到 archive/
├── css/ (原目录) → 归档到 archive/
```

---

## 🗂️ 阶段一：Vite + Three.js 本地化

### Task 1: 初始化 Vite 项目

**Files:**
- Create: `package.json`
- Create: `vite.config.js`
- Create: `index.html`
- Create: `src/main.js`
- Archive: `index.html (原)`, `js/`, `css/`

- [ ] **Step 1: 创建 package.json**

```json
{
  "name": "soundcanvas",
  "private": true,
  "version": "1.0.0",
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "three": "^0.170.0"
  },
  "devDependencies": {
    "vite": "^5.4.0"
  }
}
```

- [ ] **Step 2: 创建 vite.config.js**

```js
import { defineConfig } from 'vite';

export default defineConfig({
  server: {
    port: 3000,
    open: true
  },
  build: {
    outDir: 'dist',
    sourcemap: true
  }
});
```

- [ ] **Step 3: 创建 index.html**

```html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>SoundCanvas</title>
  <link rel="stylesheet" href="/css/styles.css">
</head>
<body>
  <div id="app"></div>
  <script type="module" src="/src/main.js"></script>
</body>
</html>
```

- [ ] **Step 4: 创建 src/main.js**

```js
import { App } from './app.js';

const app = new App('#app');
app.init();
```

- [ ] **Step 5: 创建 src/app.js (从原 js/app.js 重构)**

将原 `js/app.js` 内容移动到此文件，保留核心逻辑：
- 可视化模式切换
- 音频引擎初始化
- UI 控制栏

- [ ] **Step 6: 归档原文件到 archive/**

```bash
mkdir archive
mv index.html js/ css/ archive/
```

- [ ] **Step 7: 验证构建**

Run: `npm install && npm run dev`
Expected: Vite 开发服务器启动，无报错

- [ ] **Step 8: 提交**

```bash
git add package.json vite.config.js index.html src/
git commit -m "feat: migrate to Vite + npm build system"
```

---

### Task 2: Three.js 本地化

**Files:**
- Modify: `src/visualizers/sphere.js` (移除 importmap 依赖)
- Modify: `package.json` (确认 three 依赖已安装)

- [ ] **Step 1: 验证 Three.js 已本地安装**

确认 `node_modules/three` 存在

- [ ] **Step 2: 更新 sphere.js import**

原代码使用 importmap:
```js
import * as THREE from 'three';
```

现已通过 npm 安装，直接 import 即可，Vite 会自动处理

- [ ] **Step 3: 测试 3D 模式离线可用**

1. 启动开发服务器: `npm run dev`
2. 打开浏览器开发者工具 → Network → Offline
3. 切换到 3D 球体模式
4. 验证 Three.js 场景正常渲染

- [ ] **Step 4: 提交**

```bash
git add src/visualizers/sphere.js
git commit -m "feat: three.js local npm package"
```

---

## 🗂️ 阶段二：STT (语音转文字)

### Task 3: 创建 STT Web Worker

**Files:**
- Create: `src/stt/stt.worker.js`
- Create: `src/stt/sttService.js`
- Create: `public/models/` ( Whisper 模型存放目录)

> **⚠️ TODO: Whisper.cpp 集成细节**
> 实际的 whisper.cpp WASM 集成取决于选择的 binding：
> - `@hppr/whisper-web` (已封装好的 npm 包)
> - `whisper.cpp` 官方 WASM build
> - `hf-whisper` (需要在 Worker 中加载 TensorFlow.js)
>
> 推荐：先用 `@hppr/whisper-web` 快速验证，后续可替换实现

> **⚠️ TODO: 音频流对接**
> Task 5（阶段四）是阶段三的子步骤，因为字幕依赖于音频数据流。
> PRD 第3步"字幕 overlay"隐含包含了"让字幕有数据可显示"。
> 如果不需要字幕功能，可以跳过 Task 5。

- [ ] **Step 1: 创建 stt.worker.js**

```js
// STT Worker using Whisper.cpp
// 接收音频数据，返回 partial/final 文字

let model = null;

async function loadModel(modelPath) {
  // 初始化 Whisper 模型
  // 此处需要根据 whisper.cpp wasm 版本调整
  self.postMessage({ type: 'status', message: 'Loading model...' });
}

self.onmessage = async function(e) {
  const { type, data } = e.data;

  switch (type) {
    case 'load':
      await loadModel(data.modelPath);
      self.postMessage({ type: 'ready' });
      break;

    case 'transcribe':
      if (!model) {
        self.postMessage({ type: 'error', message: 'Model not loaded' });
        return;
      }
      try {
        // 执行转写
        const result = await model.transcribe(data.audioBuffer);
        self.postMessage({
          type: 'result',
          text: result.text,
          partial: result.partial
        });
      } catch (err) {
        self.postMessage({ type: 'error', message: err.message });
      }
      break;
  }
};
```

- [ ] **Step 2: 创建 sttService.js**

```js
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
      }
    };

    this.worker.onerror = (err) => {
      console.error('[STT] Worker error:', err);
      this.onError?.(err.message);
    };

    this.worker.postMessage({ type: 'load', modelPath });
  }

  transcribe(audioBuffer) {
    if (!this.isReady) {
      console.warn('[STT] Not ready yet');
      return;
    }
    this.worker.postMessage({ type: 'transcribe', audioBuffer });
  }

  destroy() {
    this.worker?.terminate();
    this.worker = null;
    this.isReady = false;
  }
}
```

- [ ] **Step 3: 集成到 App (console.log 输出测试)**

Modify: `src/app.js`

添加临时测试代码：
```js
import { STTService } from './stt/sttService.js';

// 在 App 类中添加
async initSTT() {
  this.stt = new STTService();
  this.stt.onPartial = (text) => console.log('[STT Partial]:', text);
  this.stt.onFinal = (text) => console.log('[STT Final]:', text);
  await this.stt.init();
}
```

- [ ] **Step 4: 验证 Worker 加载**

Run: `npm run dev`
Expected: 控制台输出 `[STT] Ready`

- [ ] **Step 5: 提交**

```bash
git add src/stt/
git commit -m "feat: add STT worker framework"
```

---

## 🗂️ 阶段三：字幕 Overlay

### Task 4: 创建 SubtitleOverlay 组件

**Files:**
- Create: `src/components/SubtitleOverlay.js`
- Create: `src/components/subtitle.css`
- Modify: `src/app.js` (集成字幕组件)
- Modify: `css/styles.css` (添加字幕样式)

- [ ] **Step 1: 创建 SubtitleOverlay.js**

```js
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
    // 延迟淡出
    setTimeout(() => {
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
    this.element.remove();
  }
}
```

- [ ] **Step 2: 添加字幕样式到 css/styles.css**

```css
/* Subtitle Overlay */
.subtitle-overlay {
  opacity: 0;
}
```

- [ ] **Step 3: 集成到 App**

Modify: `src/app.js`

```js
import { SubtitleOverlay } from './components/SubtitleOverlay.js';

// 在 App 构造函数或 init 中
this.subtitle = new SubtitleOverlay('#app', {
  position: 'bottom',
  fontSize: 18,
  color: '#ffffff',
  background: true
});

// 连接 STT 到字幕
this.stt.onPartial = (text) => this.subtitle.showPartial(text);
this.stt.onFinal = (text) => this.subtitle.showFinal(text);
```

- [ ] **Step 4: 测试字幕显示**

1. Run: `npm run dev`
2. 打开麦克风
3. 说话
4. 验证字幕出现在屏幕底部

- [ ] **Step 5: 提交**

```bash
git add src/components/SubtitleOverlay.js css/styles.css
git commit -m "feat: add subtitle overlay component"
```

---

## 🗂️ 阶段四：音频数据流对接

### Task 5: 连接麦克风到 STT

**Files:**
- Modify: `src/audio.js` (添加音频捕获)
- Modify: `src/stt/stt.worker.js` (处理音频数据)
- Modify: `src/app.js` (连接音频到 STT)

- [ ] **Step 1: 修改 audio.js 添加原始音频获取**

Modify: `src/audio.js`

添加方法：
```js
getRawAudioBuffer() {
  // 返回可用于 STT 的音频数据
  // 需要将 frequency/time domain data 转换回原始 PCM
}
```

**注意:** Web Audio API 的 AnalyserNode 不直接输出 PCM，需要：
1. 使用 MediaRecorder 捕获原始音频流
2. 或使用 ScriptProcessorNode/AudioWorklet

建议使用 MediaRecorder：
```js
startRecording() {
  this.mediaRecorder = new MediaRecorder(this.stream);
  this.audioChunks = [];

  this.mediaRecorder.ondataavailable = (e) => {
    this.audioChunks.push(e.data);
  };

  this.mediaRecorder.onstop = () => {
    const audioBlob = new Blob(this.audioChunks);
    // 发送到 STT worker
    this.audioChunks = [];
  };

  this.mediaRecorder.start();
}

stopRecording() {
  this.mediaRecorder?.stop();
}
```

- [ ] **Step 2: 连接音频到 STT**

Modify: `src/app.js`

```js
// 启动录音时
this.audio.startRecording();

// 定期发送音频到 STT (例如每 5 秒或根据配置)
setInterval(() => {
  const audioData = this.audio.getAudioBlob();
  if (audioData) {
    this.stt.transcribe(audioData);
  }
}, 5000);
```

- [ ] **Step 3: 测试完整数据流**

1. 启动应用
2. 点击"开始说话"
3. 验证控制台输出 STT 结果
4. 验证字幕显示

- [ ] **Step 4: 提交**

```bash
git add src/audio.js src/app.js
git commit -m "feat: connect microphone to STT pipeline"
```

---

## ✅ 验收标准测试

### 测试清单

| 测试 | 通过标准 | 失败标准 |
|------|----------|----------|
| **断网3D测试** | 禁用网络后，3D球体模式正常渲染 | 页面报错或空白 |
| **全流程测试** | 麦克风输入 → 1秒内字幕出现 | 字幕不出现或延迟 > 2s |
| **性能测试** | 可视化保持 ≥ 30 FPS | FPS < 25 持续超过 5 秒 |
| **字幕样式测试** | 底部居中、白字、黑底半透明 | 样式不符合配置 |

### 完整流程测试步骤

1. `npm run dev` 启动应用
2. 点击麦克风授权（如拒绝，验证错误提示）
3. 说话，观察字幕
4. 计时：说话开始 → 字幕出现 应 ≤ 1秒
5. 停止说话，字幕应在 3 秒后淡出

### 错误处理测试

- [ ] **麦克风拒绝**: 验证弹出明确错误提示
- [ ] **模型加载失败**: 验证错误提示，STT 功能降级
- [ ] **网络断开**: 仅影响 STT（STT 模型预加载后可离线），3D 可视化不受影响

### 性能测试命令

```bash
# Chrome DevTools → Performance → 录制 10 秒交互
# 目标: FPS 图表始终 ≥ 30

# 或使用 Chrome Console:
# setInterval(() => console.log('FPS:', 1 / (performance.now() - lastFrame) * 1000), 1000)
```

---

## 📝 附录：Whisper.cpp 模型说明

| 模型 | 大小 | 速度 | 精度 |
|------|------|------|------|
| tiny | ~75MB | 最快 | 较低 |
| base | ~140MB | 快 | 中等 |
| small | ~450MB | 中等 | 较高 |

推荐使用 `tiny` 或 `base` 用于 MVP。

模型下载: https://huggingface.co/ggerganov/whisper.cpp/tree/master

---

**Plan created:** 2026-03-19
**Last updated:** 2026-03-19 (v1.1 - 添加错误处理和验收标准细节)
