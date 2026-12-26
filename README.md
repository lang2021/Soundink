# SoundCanvas

[macOS 语音日记](VoiceDiary.md) · [本机打包、部署与回退](docs/Local-CD.md) · [桌面版构建和启动](script/build_and_run.sh)

以下为原网页版说明。

# SoundCanvas 项目文档

> 实时音频可视化 Web 应用 | 更新日期：2026-03-19

---

## 一、项目概述

**SoundCanvas** 是一款实时音频可视化 Web 应用。用户通过麦克风输入声音，应用将其实时转化为多种美观的视觉效果。

### 核心功能

| 功能 | 描述 |
|------|------|
| 麦克风实时采集 | 通过 Web Audio API 采集麦克风输入，不输出到扬声器（防止回声） |
| 多种可视化模式 | 频谱柱状图、波形图、圆形放射、3D 球体变形 |
| 模式切换 | 带平滑过渡动画 |
| 参数调节面板 | 灵敏度、颜色主题、模式选择 |
| 全屏展示 | 支持全屏沉浸式体验 |

---

## 二、技术栈

### 核心技术

| 技术类别 | 技术名称 | 版本 | 说明 |
|---------|---------|------|------|
| 前端框架 | 原生 JavaScript | ES6+ | 无需 React/Vue，直接使用原生 JS |
| 3D 渲染 | Three.js | 0.170.0 | 通过 CDN 加载，用于 3D 球体可视化 |
| 音频处理 | Web Audio API | 原生 | AnalyserNode 进行频谱分析 |
| 样式系统 | CSS3 | - | 使用 CSS 变量、玻璃态效果 |
| 模块化 | ES Modules | - | 原生模块系统，动态导入 |

### 外部依赖（通过 CDN）

- **Three.js**: `https://cdn.jsdelivr.net/npm/three@0.170.0/build/three.module.js`
- **Three.js 插件**: EffectComposer, RenderPass, UnrealBloomPass (后处理)

---

## 三、目录结构

```
SoundCanvas/
├── index.html          # 主入口文件（含内联 CSS 和 JS）
├── PLAN.md             # 项目计划文档
├── LICENSE             # 开源许可证
├── css/
│   └── styles.css      # 完整样式表 (374行)
└── js/
    ├── app.js          # 主应用程序类 (209行)
    ├── audio.js        # 音频引擎类 (134行)
    ├── store.js        # 状态管理（轻量 pub/sub, 60行）
    ├── ui.js           # UI 控制器 (111行)
    └── visualizers/
        ├── bars.js     # 频谱柱状图 (125行)
        ├── waveform.js  # 波形图 (119行)
        ├── radial.js   # 圆形放射 (132行)
        └── sphere.js   # 3D 球体 (403行)
```

---

## 四、主要模块

### 1. 音频引擎 (AudioEngine)

**文件**: `js/audio.js`

核心功能：
- 麦克风实时采集 (`getUserMedia`)
- Web Audio API 配置:
  - `fftSize = 2048` (频率数据点数)
  - `smoothingTimeConstant = 0.82`
  - 禁用回声消除、降噪、自动增益
- 获取频率数据 `getFrequencyData()`
- 获取时域数据 `getTimeDomainData()`
- 灵敏度调节 `setSensitivity(value)`
- 频段分析: `getBass()`, `getMid()`, `getTreble()`

### 2. 状态管理 (Store)

**文件**: `js/store.js`

```javascript
{
  mode: 'bars',        // 当前可视化模式
  theme: 'cyan',      // 颜色主题
  sensitivity: 50,    // 灵敏度 (0-100)
  isActive: false,    // 麦克风状态
  themes: { ... }     // 3 套预设主题
}
```

### 3. UI 控制器

**文件**: `js/ui.js`

功能：
- 麦克风权限遮罩层
- 玻璃态控制栏
- 模式切换按钮
- 灵敏度滑块
- 主题选择器
- 全屏按钮
- 控制栏自动隐藏/显示

---

## 五、可视化模式

### 模式 1：频谱柱状图 (Frequency Bars)

- 80 根柱子，左右镜像
- 峰值下落物理效果
- 渐变色填充 + 发光效果

### 模式 2：波形图 (Waveform)

- 时域数据渲染
- 多层发光描边 (4层 Pass)
- 网格线 + 中心脉冲

### 模式 3：圆形放射 (Radial)

- 200 条放射线
- 随音频旋转
- 中心发光圆环

### 模式 4：3D 球体 (Icosahedron) — 旗舰功能

- Three.js IcosahedronGeometry (细分级别 6)
- GLSL 顶点着色器 + Perlin 噪声
- 音频驱动顶点位移
- 内发光球体
- 900 个粒子系统
- Bloom 后处理效果

---

## 六、颜色主题

| 主题名称 | 主色调 | 副色调 | 强调色 | 背景色 |
|---------|--------|--------|--------|--------|
| **Aurora (青色)** | #00d2ff | #0077aa | #00ff88 | #0a0a0f |
| **Neon (紫色)** | #aa44ff | #ff006e | #ff88cc | #0a000f |
| **Ember (金色)** | #ffaa00 | #ff4400 | #ffdd44 | #0a0800 |

---

## 七、入口文件

**主入口**: `index.html`

这是一个**单文件应用** (Single HTML File Application)：
- 所有 CSS 内联在 `<style>` 标签中
- 所有 JavaScript 内联在 `<script type="module">` 标签中
- 无需构建工具，直接在浏览器中打开即可运行

### 入口流程

1. 页面加载 → 显示麦克风权限遮罩层
2. 用户点击"开始可视化" → 请求麦克风权限
3. 权限获准 → 初始化 AudioEngine
4. 进入默认模式 (频谱柱状图) → 开始渲染循环
5. 用户可通过控制栏切换模式、调整灵敏度、切换主题

### HTML 中的 importmap

```html
<script type="importmap">
{
  "imports": {
    "three": "https://cdn.jsdelivr.net/npm/three@0.170.0/build/three.module.js",
    "three/addons/": "https://cdn.jsdelivr.net/npm/three@0.170.0/examples/jsm/"
  }
}
</script>
```

---

## 八、技术亮点

1. **无依赖构建**: 纯原生 JS，无 npm/webpack，可直接在浏览器打开
2. **CDN 动态加载**: Three.js 仅在用户切换到 3D 模式时才加载
3. **高性能渲染**: Canvas 2D 使用 `globalAlpha` 叠加实现残影效果，避免每帧重绘
4. **GLSL 着色器**: 3D 球体使用自定义顶点/片段着色器
5. **响应式设计**: 窗口大小改变时自动调整画布尺寸
6. **音频安全**: 麦克风音频不输出到扬声器，防止回声

---

## 九、注意事项

1. **CORS 限制**: 由于使用 ES Modules，直接用 `file://` 协议打开可能受限，需要本地服务器 (如 `npx serve` 或 VS Code Live Server)
2. **麦克风权限**: 必须通过 HTTPS 或 localhost 访问才能获取麦克风权限
3. **网络要求**: 3D 模式需要网络连接以加载 Three.js CDN

---

## 十、与原计划对比

| 计划 (PLAN.md) | 实际实现 |
|----------------|----------|
| Tauri v2 桌面应用 | 纯 Web 应用（无需 Tauri） |
| React 18 + TypeScript | 原生 JavaScript |
| Tailwind CSS | 原生 CSS |
| GSAP 动画 | 无额外动画库 |
| Zustand 状态管理 | 自定义轻量 pub/sub |
| audioMotion-analyzer | 自定义音频分析 |

> 注：项目当前实现为纯前端 Web 版本，未采用原计划的 Tauri 桌面应用架构。

---

*文档版本：1.0 | SoundCanvas | 2026-03-19*
