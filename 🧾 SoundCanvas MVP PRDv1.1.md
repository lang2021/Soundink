# 🧾 SoundCanvas MVP PRD（极简版）

## 🎯 目标

让用户说话时：

> **看到实时字幕 + 现有可视化正常运行（且支持离线）**

------

## 🧩 功能范围（只做这3个）

### 1️⃣ Three.js 本地化

- 去掉 CDN
- 使用 npm + Vite
- **结果：断网可用**

------

### 2️⃣ 本地语音转文字（STT）

- 使用本地小模型（如 Whisper.cpp）
- Web Worker 运行（不阻塞 UI）
- 输出：
  - `partial`（实时）
  - `final`（最终）

------

### 3️⃣ 字幕显示（Overlay）

#### 行为

- 实时显示 `partial`
- 用 `final` 覆盖

#### 默认样式

- 位置：底部居中
- 白字 + 半透明黑底
- 自动换行

#### 基础配置（可调）

```ts
{
  position: "bottom",
  fontSize: 16,
  color: "#fff",
  background: true
}
```

------

## ⚙️ 数据流（核心）

```text
Mic → Audio → STT(Worker) → text(partial/final) → Subtitle UI
                ↓
            Visualizer（原有）
```

------

## ⚡ 性能要求

- 可视化 ≥ 30 FPS
- STT 不阻塞主线程
- 字幕延迟 ≈ 1s 内

------

## ❌ 不做（严格限制）

- 插件系统
- 语音控制
- NLP/意图识别
- 多模型切换
- 云服务

------

## ✅ 验收标准

1. 断网可运行 3D
2. 说话能出字幕
3. 字幕基本同步（≈1s）
4. 页面不卡

------

## 🚀 开发顺序（3步）

1. 上 Vite + three 本地化
2. 接 STT（先 console 输出）
3. 做字幕 overlay

