import { useState } from "react";
import { CheckIcon, ClaudeIcon, CodexIcon, OpenCodeIcon, OllamaIcon } from "../components/icons";
import { Button } from "../components/ui";
import { type Props, divider } from "./shared";

const tools = [
  ["claude", "Claude Code", ClaudeIcon],
  ["codex", "OpenAI Codex", CodexIcon],
  ["opencode", "OpenCode", OpenCodeIcon],
  ["ollama", "Ollama", OllamaIcon],
] as const;
export function Integrations({ state, post, children }: Props) {
  const [remove, setRemove] = useState(false);
  return (
    <>
      <section>
        <h2>AI 服务</h2>
        <p className="hint">检测这台 Mac 上的命令行工具。SoundCanvas 的文字校对使用 Codex，录音不会自动发送。</p>
        <div className="space-y-2">
          {tools.map(([id, name, Icon]) => (
            <div key={id} className="row rounded-[10px] border border-border p-3">
              <span className="flex items-center gap-2.5">
                <Icon className="size-4.5 text-text-muted" />
                {name}
              </span>
              {state.providers.includes(id) ? (
                <span className="flex items-center gap-1.5 text-text-muted">
                  已安装
                  <span className="flex size-4.5 items-center justify-center rounded-full bg-bg-emphasis">
                    <CheckIcon className="size-3" />
                  </span>
                </span>
              ) : (
                <button className="hover:text-text-muted" onClick={() => post({ action: "link", value: id })}>
                  安装指南
                </button>
              )}
            </div>
          ))}
        </div>
      </section>
      {divider}
      <section>
        <h2>转录模型</h2>
        <p className="hint">下一次录音生效。中英文混说推荐 Whisper。Apple 语言资源不可用时，自动切回 Whisper。</p>
        <div className="row">
          <label htmlFor="engine">实时字幕</label>
          {children}
        </div>
      </section>
      {divider}
      <section>
        <h2>命令行工具</h2>
        <p className="hint">通过 soundcanvas 列出笔记、读取原文或按需校对。</p>
        <div className="space-y-3 rounded-[10px] border border-border p-4 mb-3">
          <div className="row">
            状态<span className="text-text-muted">{state.cli ? "已安装" : "未安装"}</span>
          </div>
          {state.cli && (
            <div className="row">
              路径
              <button
                className="max-w-[80%] truncate rounded-md bg-bg-muted px-2 py-1 font-mono text-xs text-text-muted"
                title="点击复制路径"
                onClick={() => post({ action: "copyCLI" })}
              >
                {state.cliPath}
              </button>
            </div>
          )}
          {divider}
          <pre className="select-text text-xs leading-6 text-text-muted">
            {"soundcanvas list\nsoundcanvas read <id>\nsoundcanvas correct <id>"}
          </pre>
        </div>
        {remove && state.cli ? (
          <div className="flex gap-2">
            <Button onClick={() => setRemove(false)}>取消</Button>
            <Button
              variant="outline"
              onClick={() => {
                post({ action: "toggleCLI" });
                setRemove(false);
              }}
            >
              确认移除命令行快捷方式
            </Button>
          </div>
        ) : (
          <Button variant="outline" onClick={() => (state.cli ? setRemove(true) : post({ action: "toggleCLI" }))}>
            {state.cli ? "卸载命令行工具" : "安装命令行工具"}
          </Button>
        )}
      </section>
    </>
  );
}
