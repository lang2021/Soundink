# SoundCanvas — 音频可视化软件开发计划

> 基于 GitHub 开源项目研究与技术调研，制定于 2026-03-04

---

## 一、项目概述

**SoundCanvas** 是一款实时音频可视化桌面应用。用户对着电脑麦克风说话或播放音乐，软件将声音实时转化为多种美观的视觉效果，支持多种可视化模式切换，界面风格现代暗黑系。

### 核心功能

| 功能 | 描述 |
|------|------|
| 麦克风实时采集 | 通过 Web Audio API 采集麦克风输入，不输出到扬声器（防止回声） |
| 多种可视化模式 | 频谱柱状图、波形图、圆形放射、3D 球体变形 |
| 模式切换动画 | 切换时带平滑过渡动画 |
| 参数调节面板 | 灵敏度、颜色主题、模式选择 |
| 全屏展示 | 支持全屏沉浸式体验 |

---

## 二、技术选型

### 技术栈（基于 GitHub 研究）

| 层级 | 技术 | 选择理由 |
|------|------|----------|
| 桌面壳 | **Tauri v2** (Rust + WebView) | 包体积小（~600KB vs Electron 数十MB），跨平台，性能好 |
| 前端框架 | **React 18 + TypeScript** | 组件化架构，生态完善 |
| 构建工具 | **Vite** | 极快的开发热重载，Tauri 官方推荐 |
| 样式系统 | **Tailwind CSS** | 暗黑模式优先，快速 UI 构建 |
| 2D 渲染 | **Canvas API**（原生，不用 SVG） | 60fps 无 GC 卡顿，SVG 在 1000+ 点时有性能问题 |
| 3D 渲染 | **Three.js** | IcosahedronGeometry、ShaderMaterial、粒子系统 |
| 动画系统 | **GSAP** | UI 过渡、相机移动、惯性拖拽 |
| 音频分析 | **Web Audio API AnalyserNode** | 原生浏览器支持，零依赖 |
| 频谱库 | **audioMotion-analyzer** | 240 频段，内置 Mel/Bark 频率刻度，径向模式，~20KB |

### 参考项目（GitHub 研究来源）

- [hvianna/audioMotion-analyzer](https://github.com/hvianna/audioMotion-analyzer) — 最完整的频谱分析库
- [jberg/butterchurn](https://github.com/jberg/butterchurn) — WebGL Milkdrop 风格视觉效果
- [SujalXplores/react-audio-visualizer-pro](https://github.com/SujalXplores/react-audio-visualizer-pro) — React 频谱/圆形组件
- [Codrops 3D Audio Visualizer 2025](https://tympanus.net/codrops/2025/06/18/coding-a-3d-audio-visualizer-with-three-js-gsap-web-audio-api/) — 最美的 Three.js 音频可视化教程
- [Siilwyn/three.js-gsap-audio-boilerplate](https://github.com/Siilwyn/three.js-gsap-audio-boilerplate) — Three.js + GSAP 音频模板

---

## 三、可视化模式设计

### 模式 1：频谱柱状图（Frequency Bars）

- 数据来源：`analyser.getByteFrequencyData()`，fftSize = 256，128 根柱子
- 渲染：Canvas 2D，柱子从底部向上，颜色渐变（底部深紫 → 顶部青蓝）
- 镜像效果：左右对称，视觉中心对齐
- 细节：柱子顶部添加下落的峰值指示条

### 模式 2：波形图（Waveform / Oscilloscope）

- 数据来源：`analyser.getByteTimeDomainData()`，fftSize = 2048
- 渲染：Canvas 2D 连续折线，带发光效果（shadowBlur + 多层描边）
- 风格：细线 + 外发光，背景深黑，线条青绿色

### 模式 3：圆形放射（Circular Radial）

- 数据来源：频率数据，绕中心点 360° 分布
- 渲染：Canvas 2D，每个频率 bin 映射为一根从圆心向外的线段
- 旋转动画：随 `frameCount` 缓慢旋转
- 风格：中心圆 + 放射线条，配合颜色渐变

### 模式 4：3D 球体变形（3D Icosahedron）★ 旗舰模式

- 渲染引擎：Three.js + GLSL Shader
- 几何体：`IcosahedronGeometry(1, 6)` — 高细分多面体
- 材质：`ShaderMaterial` + wireframe，顶点根据 FFT 数据 + Perlin 噪声位移
- 内发光球：稍大的 `SphereGeometry`，半透明 emissive 着色器，产生光晕
- 粒子系统：`THREE.Points` + `AdditiveBlending`，800 个粒子围绕球体漂浮
- 后处理：Bloom（发光泛光效果）
- 响应声音：音频幅值控制顶点位移强度、旋转速度、粒子扩散半径

---

## 四、UI/UX 设计规范

### 整体风格

- **暗黑沉浸式**：背景 `#0a0a0f`（近黑带微蓝），非纯黑
- **霓虹发光**：主色调青紫色系（`#00d2ff`, `#7b2ff7`, `#ff006e`），发光特效
- **玻璃态控制面板**：`backdrop-filter: blur(20px)`，半透明深色面板
- **最小化 UI**：可视化区域占全屏，控制面板默认隐藏，鼠标悬停显示

### 布局

```
┌─────────────────────────────────────────────────────┐
│  SoundCanvas                          [_][□][×]     │
├─────────────────────────────────────────────────────┤
│                                                     │
│                                                     │
│            [ 可视化画布区域 ]                         │
│           (全屏，Canvas/WebGL)                       │
│                                                     │
│                                                     │
│  ┌─────────────────────────────────────────────┐   │
│  │  [●] [〜] [◎] [⬡]   灵敏度: ━━━●──  🎨    │   │
│  │  柱状 波形 圆形 3D球体                        │   │
│  └─────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────┘
```

### 控制栏元素

| 元素 | 功能 |
|------|------|
| 模式切换按钮（4个图标） | 切换可视化模式，点击带 GSAP 过渡动画 |
| 灵敏度滑块 | 调节 `analyser.minDecibels`，影响响应灵敏度 |
| 颜色主题按钮 | 3套预设主题（青蓝/紫红/金绿） |
| 麦克风状态指示 | 绿点=采集中，红点=未授权 |
| 全屏按钮 | 进入全屏沉浸模式，隐藏所有 UI |

---

## 五、项目结构

```
SoundCanvas/
├── src-tauri/                    # Tauri Rust 后端（最小配置）
│   ├── src/main.rs
│   └── tauri.conf.json
├── src/                          # React 前端
│   ├── main.tsx                  # 入口
│   ├── App.tsx                   # 根组件，主题/状态管理
│   ├── audio/
│   │   ├── AudioEngine.ts        # Web Audio API 封装，麦克风管理
│   │   └── useAudioAnalyser.ts   # React Hook，暴露 analyserNode + audioData
│   ├── visualizers/
│   │   ├── VisualizerCanvas.tsx  # 可视化主画布容器，管理 rAF 循环
│   │   ├── FrequencyBars.ts      # 模式1：频谱柱状图渲染器
│   │   ├── Waveform.ts           # 模式2：波形图渲染器
│   │   ├── CircularRadial.ts     # 模式3：圆形放射渲染器
│   │   └── Icosahedron3D/        # 模式4：Three.js 3D 球体
│   │       ├── Scene.ts          # Three.js 场景初始化
│   │       ├── IcoSphere.ts      # 多面体 + ShaderMaterial
│   │       ├── Particles.ts      # 粒子系统
│   │       ├── vertex.glsl       # 顶点着色器（Perlin噪声 + 音频位移）
│   │       └── fragment.glsl     # 片段着色器（发光效果）
│   ├── ui/
│   │   ├── ControlBar.tsx        # 底部控制栏
│   │   ├── ModeButton.tsx        # 模式切换按钮
│   │   ├── SensitivitySlider.tsx # 灵敏度调节
│   │   └── ThemePicker.tsx       # 颜色主题选择
│   ├── store/
│   │   └── appStore.ts           # Zustand 状态管理（当前模式、主题、灵敏度）
│   └── styles/
│       ├── globals.css           # 全局样式，Tailwind 配置
│       └── themes.ts             # 颜色主题定义
├── public/
├── package.json
├── vite.config.ts
├── tailwind.config.ts
└── tsconfig.json
```

---

## 六、开发阶段计划

### 阶段 1：项目脚手架与音频引擎（第1-2天）

- [ ] `npm create tauri-app@latest` 初始化 Tauri + React + TypeScript + Vite 项目
- [ ] 安装依赖：Three.js、GSAP、audioMotion-analyzer、Zustand、Tailwind CSS
- [ ] 实现 `AudioEngine.ts`：`getUserMedia()` 麦克风权限请求、`AudioContext` + `AnalyserNode` 配置
- [ ] 实现 `useAudioAnalyser.ts` Hook：暴露实时频率数组和波形数组
- [ ] 测试：控制台打印实时音频数据，确认麦克风采集正常

**关键代码（AudioEngine.ts 核心）：**
```typescript
export async function initMicrophone() {
  const stream = await navigator.mediaDevices.getUserMedia({
    audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false }
  });
  const audioCtx = new AudioContext();
  const source = audioCtx.createMediaStreamSource(stream);
  const analyser = audioCtx.createAnalyser();
  analyser.fftSize = 2048;
  analyser.smoothingTimeConstant = 0.85;
  source.connect(analyser);
  // 注意：不连接到 destination，防止麦克风反馈回声
  return { audioCtx, analyser, stream };
}
```

### 阶段 2：基础 UI 框架（第2-3天）

- [ ] 搭建主布局：全屏画布 + 底部控制栏
- [ ] 实现暗黑主题基础样式（Tailwind + CSS 变量）
- [ ] 实现玻璃态控制栏（backdrop-filter + 半透明背景）
- [ ] 实现模式切换按钮组，Zustand 管理当前模式
- [ ] 实现 GSAP 切换动画（淡出/淡入过渡）

### 阶段 3：2D 可视化模式（第3-5天）

- [ ] **模式1 频谱柱状图**：Canvas 2D，128根柱子，左右镜像，渐变颜色，峰值条
- [ ] **模式2 波形图**：Canvas 2D，发光折线，shadowBlur 多层描边
- [ ] **模式3 圆形放射**：Canvas 2D，中心圆 + 360° 频率线段，缓慢旋转

### 阶段 4：3D 球体可视化（第5-8天）

- [ ] 初始化 Three.js 场景：相机、渲染器、OrbitControls
- [ ] 编写 GLSL 顶点着色器：Perlin 噪声 + 音频幅值顶点位移
- [ ] 编写 GLSL 片段着色器：发光颜色映射
- [ ] 实现内发光球（SphereGeometry + 半透明 emissive shader）
- [ ] 实现粒子系统（THREE.Points + AdditiveBlending）
- [ ] 接入音频数据：FFT 数组写入着色器 uniform，驱动形变
- [ ] 后处理：Bloom 发光效果（three/examples/jsm/postprocessing）

### 阶段 5：颜色主题与细节打磨（第8-10天）

- [ ] 实现 3 套颜色主题（青蓝极光、紫红霓虹、金绿星空）
- [ ] 灵敏度滑块与音频引擎联动
- [ ] 全屏模式（Tauri fullscreen API）
- [ ] 麦克风权限错误处理与提示 UI
- [ ] 窗口拖拽（Tauri draggable region）
- [ ] 最终视觉调优

---

## 七、依赖清单

```json
{
  "dependencies": {
    "react": "^18.3.0",
    "react-dom": "^18.3.0",
    "three": "^0.170.0",
    "gsap": "^3.12.5",
    "audiomotion-analyzer": "^4.6.1",
    "zustand": "^5.0.0",
    "@tauri-apps/api": "^2.0.0"
  },
  "devDependencies": {
    "@types/three": "^0.170.0",
    "tailwindcss": "^3.4.0",
    "typescript": "^5.6.0",
    "vite": "^6.0.0",
    "@vitejs/plugin-react": "^4.3.0"
  }
}
```

---

## 八、技术难点与解决方案

| 难点 | 解决方案 |
|------|----------|
| 3D 球体与音频同步延迟 | 使用 `Float32Array` 直接传入 GLSL uniform，避免 CPU↔GPU 数据拷贝 |
| Canvas 2D 60fps 性能 | 避免每帧 `clearRect` + 重绘全部，用 `fillRect` 带透明度叠加产生残影效果 |
| 麦克风权限在 Tauri 中的处理 | `tauri.conf.json` 配置 `dangerousRemoteUrlloadUrl` + capabilities 麦克风权限 |
| Perlin 噪声 GLSL | 引入 `glsl-noise` 或内联 Classic Perlin Noise GLSL 实现 |
| 模式切换时 Three.js 与 Canvas 2D 共存 | 条件渲染，切换时 dispose Three.js renderer，释放 WebGL context |
| 低音量时可视化无响应 | 降低 `analyser.minDecibels` 至 -100，增加软件增益倍乘 |

---

## 九、视觉风格参考

| 模式 | 参考风格 | 主色调 |
|------|----------|--------|
| 频谱柱状图 | Winamp 经典谱 + 现代磨砂 | `#00d2ff → #0099cc` 渐变 |
| 波形图 | 声纹 + 心电图 | `#00ff88` 发光线 |
| 圆形放射 | Spotify Canvas + p5.js radial | `#7b2ff7 → #ff006e` |
| 3D 球体 | Codrops 2025 Icosahedron | 蓝紫发光线框 + 青白粒子 |

---

*计划文档 v1.0 | SoundCanvas | 2026-03-04*
