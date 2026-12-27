import { useText } from "../language";
import { useState } from "react";
import { EyeIcon, MinusIcon, PlusIcon } from "../components/icons";
import { Button, Input, SettingsSelect, ToolbarButton } from "../components/ui";
import { type Props, divider, chevron } from "./shared";

function PointControl({
  id,
  label,
  value,
  min,
  max,
  step,
  change,
  unit = "pt",
}: {
  unit?: string;
  id: string;
  label: string;
  value: number;
  min: number;
  max: number;
  step: number;
  change: (value: number) => void;
}) {
  const t = useText();
  const [draft, setDraft] = useState<string | null>(null);
  const commit = (n: number) => {
    if (!Number.isFinite(n)) return;
    const next = Math.max(min, Math.min(max, Number((Math.round(n / step) * step).toFixed(2))));
    if (next !== value) change(next);
  };
  function button(up: boolean) {
    const Icon = up ? PlusIcon : MinusIcon;
    return (
      <ToolbarButton
        tabIndex={0}
        aria-label={t(up ? "增大" : "减小") + t(label)}
        className="disabled:opacity-30"
        disabled={up ? value >= max : value <= min}
        onClick={() => commit(value + (up ? step : -step))}
      >
        <Icon className="size-4" />
      </ToolbarButton>
    );
  }
  return (
    <div className="flex items-center justify-between">
      <label htmlFor={id}>{t(label)}</label>
      <div className="flex h-9 w-40 items-center justify-between rounded-md border border-border px-1">
        {button(false)}
        <Input
          id={id}
          type="number"
          min={min}
          max={max}
          step={step}
          aria-label={t(label)}
          value={draft ?? value}
          onChange={(e) => setDraft(e.target.value)}
          onFocus={(e) => e.currentTarget.select()}
          onBlur={(e) => {
            commit(e.currentTarget.valueAsNumber);
            setDraft(null);
          }}
          onKeyDown={(e) => {
            if (e.key === "Enter") e.currentTarget.blur();
            if (e.key === "Escape") {
              e.stopPropagation();
              e.currentTarget.value = String(value);
              e.currentTarget.blur();
            }
          }}
          className="h-7 w-12 border-0 bg-transparent p-0 text-center tabular-nums focus-visible:bg-bg-muted [&::-webkit-inner-spin-button]:appearance-none"
        />
        <span className="mr-2 text-xs text-text-muted">{t(unit)}</span>
        {button(true)}
      </div>
    </div>
  );
}

const palette = [
  ["bg", "背景", "#ffffff", "#161413"],
  ["bg-secondary", "侧栏", "#fafaf9", "#0e0c0b"],
  ["bg-muted", "悬停与浅填充", "#f1f1f1", "#1f1e1e"],
  ["bg-emphasis", "强调填充", "#eaeaea", "#282727"],
  ["text", "正文", "#1c1917", "#fafaf9"],
  ["text-muted", "次要文字", "#78716c", "#a8a29e"],
  ["accent", "主色与按钮", "#1c1917", "#fafaf9"],
  ["border", "边框", "#ededed", "#292827"],
  ["selection", "选中高亮", "#facc15", "#fde047"],
];
export function Appearance({ state, post, children }: Props) {
  const t = useText();
  const style = state.style;
  const change = (key: string, value: string | number) => post({ action: "reading", key, value: String(value) });
  const picker = (key: keyof typeof style, label: string, options: (readonly [string, string])[]) => (
    <div className="row">
      <label htmlFor={key}>{t(label)}</label>
      <SettingsSelect id={key} value={style[key]} className="w-40" onChange={value => change(key, value)}>
        {options.map(([value, name]) => (
          <option key={value} value={value}>
            {t(name)}
          </option>
        ))}
      </SettingsSelect>
    </div>
  );
  const family = {
    "system-sans": "-apple-system",
    serif: "ui-serif,Georgia,serif",
    monospace: "ui-monospace,monospace",
  }[style.family];
  return (
    <>
      <section>
        <div className="row mb-6">
          <label htmlFor="language">{t("界面语言")}</label>
          <SettingsSelect id="language" className="w-40" value={state.language}
                  onChange={value => post({ action: "language", value })}>
            <option value="zh">简体中文</option>
            <option value="en">English</option>
          </SettingsSelect>
        </div>
        <h2>{t("主题")}</h2>
        <div className="mt-3 flex gap-2 rounded-[10px] border border-border p-1" id="theme">
          {state.themes.map((theme) => (
            <Button
              key={t(theme)}
              variant={state.theme === theme ? "primary" : "ghost"}
              className="flex-1"
              aria-pressed={state.theme === theme}
              onClick={() => post({ action: "theme", value: theme })}
            >
              {t(theme)}
            </Button>
          ))}
        </div>
        {["light", "dark"]
          .filter((mode) => state.theme === "跟随系统" || state.dark === (mode === "dark"))
          .map((mode) => (
            <details className="mt-4" key={mode}>
              <summary>
                {chevron}{t(mode === "dark" ? "自定义深色配色" : "自定义浅色配色")}
              </summary>
              <div className="mt-3 space-y-2 rounded-[10px] border border-border p-4">
                {palette.map(([key, label, light, dark]) => {
                  const custom = state.colors[mode + ":" + key];
                  const value = custom || (mode === "dark" ? dark : light);
                  return (
                    <div className="row" key={key}>
                      <label htmlFor={mode + key}>{t(label)}</label>
                      <div className="flex items-center gap-2">
                        {custom && (
                          <Button
                            size="xs"
                            variant="ghost"
                            onClick={() => post({ action: "color", mode, key, value: "" })}
                          >
                            {t("还原")}
                          </Button>
                        )}
                        <code className="text-xs text-text-muted">{value}</code>
                        <input
                          id={mode + key}
                          type="color"
                          className="h-6 w-9"
                          value={value}
                          onChange={(e) => post({ action: "color", mode, key, value: e.target.value })}
                        />
                      </div>
                    </div>
                  );
                })}
                <Button size="sm" variant="ghost" onClick={() => post({ action: "color", mode, key: "reset" })}>
                  {t("还原这套配色")}
                </Button>
              </div>
            </details>
          ))}
      </section>
      {divider}
      <section className="space-y-4">
        <div className="row">
          <h2>{t("排版")}</h2>
          <Button size="sm" variant="ghost" onClick={() => change("reset", "")}>
            {t("恢复默认")}
          </Button>
        </div>
        <p className="text-xs text-text-muted">{t("默认排版 · 系统无衬线 · 15 号 · 1.6 倍行距 · 标准宽度")}</p>
        {picker("family", "字体", [
          ["system-sans", "无衬线"],
          ["serif", "衬线"],
          ["monospace", "等宽"],
        ])}
        {picker("chinese", "中文字体", [["", "跟随系统"], ...state.fonts.map((f) => [f.name, f.label] as const)])}
        <PointControl
          id="size"
          label="正文字号"
          value={state.size}
          min={12}
          max={24}
          step={1}
          change={(value) => post({ action: "size", value })}
        />
        <PointControl
          id="letterSpacing"
          label="字间距"
          value={state.letterSpacing}
          min={-1}
          max={4}
          step={0.5}
          change={(value) => post({ action: "letterSpacing", value })}
        />
        {picker(
          "weight",
          "标题字重",
          (
            [
              ["500", "中等"],
              ["600", "半粗"],
              ["700", "粗体"],
              ["800", "特粗"],
            ] as const
          ).filter(([n]) => style.family !== "monospace" || n !== "500"),
        )}
        <PointControl
          id="lineHeight"
          label="行距"
          value={style.lineHeight}
          min={1}
          max={2.5}
          step={0.1}
          change={(n) => change("lineHeight", n)}
          unit="倍"
        />
        {picker("direction", "文字方向", [
          ["auto", "自动"],
          ["ltr", "从左到右"],
          ["rtl", "从右到左"],
        ])}
        {picker("width", "正文宽度", [
          ["narrow", "窄"],
          ["normal", "标准"],
          ["wide", "宽"],
          ["full", "全宽"],
          ["custom", "自定义"],
        ])}
        {style.width === "custom" && (
          <PointControl
            id="customWidth"
            label="自定义宽度"
            value={style.customWidth}
            min={480}
            max={3840}
            step={10}
            change={(n) => change("customWidth", n)}
            unit="px"
          />
        )}
        <PointControl
          id="zoom"
          label="界面缩放"
          value={style.zoom}
          min={70}
          max={150}
          step={5}
          change={(n) => change("zoom", n)}
          unit="%"
        />
        <div className="rounded-[10px] bg-bg-secondary p-4">
          <div className="flex items-center gap-1.5 text-xs text-text-muted mb-3">
            <EyeIcon />
            {t("预览")}
          </div>
          <div
            aria-label={t("正文预览")}
            dir={style.direction}
            style={{
              fontSize: state.size,
              letterSpacing: state.letterSpacing || "normal",
              fontFamily: style.chinese ? '"' + style.chinese + '", ' + family : family,
              lineHeight: style.lineHeight,
            }}
          >
            <strong className="block mb-[0.35em] text-[2.25em] leading-[1.2]" style={{ fontWeight: style.weight }}>
              {t("傍晚的海岸线")}
            </strong>
            {t("傍晚沿着海边散步，听见潮水漫过石阶。")}
            <br />A quiet walk along the coast.
          </div>
        </div>
      </section>
      {divider}
      <section className="space-y-4">
        <h2>{t("声音与侧栏")}</h2>
        <div className="row">
          <label htmlFor="waveform">{t("声波样式")}</label>
          {children}
        </div>
        <label className="row">
          {t("使用侧栏")}
          <input
            type="checkbox"
            checked={state.scratch}
            className="size-4 accent-accent"
            onChange={(e) => post({ action: "scratch", value: e.target.checked })}
          />
        </label>
      </section>
    </>
  );
}
