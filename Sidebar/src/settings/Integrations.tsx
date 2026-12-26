import { useText } from "../language";
import { useState } from "react";
import { Button } from "../components/ui";
import { type Props, divider } from "./shared";

export function Integrations({ state, post, children }: Props) {
  const t = useText();
  const [remove, setRemove] = useState(false);
  return (
    <>
      <section>
        <h2>{t("转录模型")}</h2>
        <p className="hint">{t("下一次录音生效。中英文混说推荐 Whisper。Apple 语言资源不可用时，自动切回 Whisper。")}</p>
        <div className="row">
          <label htmlFor="engine">{t("实时字幕")}</label>
          {children}
        </div>
      </section>
      {divider}
      <section>
        <h2>{t("命令行工具")}</h2>
        <p className="hint">{t("通过 soundcanvas 列出笔记、读取原文或按需校对。")}</p>
        <div className="space-y-3 rounded-[10px] border border-border p-4 mb-3">
          <div className="row">
            {t("状态")}<span className="text-text-muted">{state.cli ? t("已安装") : t("未安装")}</span>
          </div>
          {state.cli && (
            <div className="row">
              {t("路径")}
              <button
                className="max-w-[80%] truncate rounded-md bg-bg-muted px-2 py-1 font-mono text-xs text-text-muted"
                title={t("点击复制路径")}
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
            <Button onClick={() => setRemove(false)}>{t("取消")}</Button>
            <Button
              variant="outline"
              onClick={() => {
                post({ action: "toggleCLI" });
                setRemove(false);
              }}
            >
              {t("确认移除命令行快捷方式")}
            </Button>
          </div>
        ) : (
          <Button variant="outline" onClick={() => (state.cli ? setRemove(true) : post({ action: "toggleCLI" }))}>
            {state.cli ? t("卸载命令行工具") : t("安装命令行工具")}
          </Button>
        )}
      </section>
    </>
  );
}
