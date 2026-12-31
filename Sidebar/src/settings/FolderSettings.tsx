import { useText } from "../language";
import { useState } from "react";
import { FolderIcon, FoldersIcon, XIcon } from "../components/icons";
import { Button, Input, SettingsSelect } from "../components/ui";
import { type Props, divider, chevron } from "./shared";

function nameTokens(counter: number) {
  const d = new Date();
  const fmt = (n: number) => String(n).padStart(2, "0");
  const year = String(d.getFullYear()),
    month = fmt(d.getMonth() + 1),
    day = fmt(d.getDate());
  const suffix = [11, 12, 13].includes(+day) ? "th" : ["th", "st", "nd", "rd"][+day % 10] || "th";
  return {
    timestamp: String(Math.floor(d.getTime() / 1000)),
    date: [year, month, day].join("-"),
    time: [d.getHours(), d.getMinutes(), d.getSeconds()].map(fmt).join("-"),
    year,
    month,
    day,
    monthName: d.toLocaleString("en-US", { month: "long" }),
    monthShort: d.toLocaleString("en-US", { month: "short" }),
    weekday: d.toLocaleString("en-US", { weekday: "long" }),
    weekdayShort: d.toLocaleString("en-US", { weekday: "short" }),
    dayOrdinal: +day + suffix,
    counter: String(counter),
  };
}

export function FolderSettings({ state, post }: Props) {
  const t = useText();
  const [template, setTemplate] = useState(state.template);
  const [pattern, setPattern] = useState("");
  const tokens = nameTokens(state.counter);
  const preview = Object.entries(tokens).reduce(
    (v, [tag, val]) => v.replaceAll("{" + tag + "}", val),
    template.trim(),
  );
  const name = pattern.trim();
  const invalid = /[/\\]/.test(name)
    ? t("只需填写文件夹名，不要包含路径。")
    : state.ignored.includes(name)
      ? t("已在忽略列表中。")
      : "";
  function add() {
    if (!name || invalid || !state.canSwitch) return;
    post({ action: "addIgnore", value: name });
    setPattern("");
  }
  return (
    <>
      <section>
        <h2>{t("文件夹位置")}</h2>
        <p className="hint">{t("录音和 Markdown 笔记保存在此处。更换文件夹不会移动原有文件。")}</p>
        <div className="flex items-center gap-2.5 rounded-[10px] border border-border p-2.5 mb-2.5">
          <div className="rounded-md bg-bg-muted p-2">
            <FolderIcon className="size-4.5 stroke-[1.5] text-text-muted" />
          </div>
          <p className="min-w-0 truncate select-text text-text-muted" title={state.folder}>
            {state.folder}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-1">
          <Button
            variant="outline"
            className="gap-1.5"
            disabled={!state.canSwitch}
            onClick={() => post({ action: "chooseFolder" })}
          >
            <FoldersIcon className="size-4.5 stroke-[1.5]" />
            {t("更换文件夹")}
          </Button>
          <Button variant="ghost" className="text-text" onClick={() => post({ action: "folder" })}>
            {t("打开文件夹")}
          </Button>
          <Button variant="ghost" disabled={!state.canSwitch} onClick={() => post({ action: "defaultFolder" })}>
            {t("恢复默认位置")}
          </Button>
        </div>
        {!state.canSwitch && (
          <p className="mt-2 text-text-muted">{t("录音未结束或使用指定目录时，暂时不能切换文件夹。")}</p>
        )}
      </section>
      {divider}
      <section className="pb-2 flex flex-col gap-4">
        <div className="flex items-center justify-between gap-6">
          <div className="flex flex-col gap-0.75">
            <h2 id="version-control-title">{t("版本控制")}</h2>
            <p className="text-sm text-text-muted max-w-lg">{t("仅控制当前文件夹的版本管理，笔记自动历史继续保留。")}</p>
          </div>
          <div role="group" aria-labelledby="version-control-title" className="flex gap-1 p-1 rounded-[10px] border border-border shrink-0">
            {[false, true].map(enabled => <Button key={String(enabled)} size="xs"
              aria-pressed={enabled === !!state.git?.enabled} disabled={!state.git?.root || state.git.busy}
              variant={enabled === !!state.git?.enabled ? "primary" : "ghost"}
              onClick={() => post({ action: "gitEnabled", value: enabled, root: state.git?.root })}>{t(enabled ? "开" : "关")}</Button>)}
          </div>
        </div>
        {state.git?.enabled && !state.git.initialized && <Button variant="outline" className="self-start"
          disabled={state.git.busy} onClick={() => post({ action: "gitInitialize", root: state.git?.root })}>{t("初始化本地版本")}</Button>}
        {state.git?.enabled && state.git.initialized && <p className="text-sm text-text-muted">{t("本地版本已就绪，可从侧栏底部查看和提交。")}</p>}
        {!!state.git?.error && <p className="text-sm text-red-500">{state.git.error}</p>}
      </section>
      {divider}
      <section className="flex items-center justify-between gap-6">
        <div className="flex flex-col gap-0.75">
          <h2 id="folder-tree-title">{t("显示文件夹树")}</h2>
          <p className="text-sm text-text-muted max-w-lg">
            {t("开启后可将笔记拖入文件夹。关闭后，所有笔记平铺显示。")}
          </p>
        </div>
        <div role="group" aria-labelledby="folder-tree-title" className="flex gap-1 p-1 rounded-[10px] border border-border shrink-0">
          {[false, true].map((enabled) => (
            <Button
              key={String(enabled)}
              onClick={() => post({ action: "foldersEnabled", value: enabled })}
              variant={enabled === state.foldersEnabled ? "primary" : "ghost"}
              aria-pressed={enabled === state.foldersEnabled}
              size="xs"
            >
              {t(enabled ? "开" : "关")}
            </Button>
          ))}
        </div>
      </section>
      {divider}
      <section>
        <h2>{t("笔记排序")}</h2>
        <p className="hint">{t("置顶笔记优先。开启文件夹树时，每个文件夹单独排序。最近打开仍按打开顺序排列。")}</p>
        <div className="flex flex-wrap gap-2">
          <SettingsSelect aria-label={t("排序依据")} value={state.noteSort}
                  onChange={value => post({ action: "noteSort", value })}>
            <option value="modified">{t("修改时间")}</option>
            <option value="created">{t("创建时间")}</option>
            <option value="filename">{t("文件名")}</option>
          </SettingsSelect>
          <SettingsSelect aria-label={t("排序方向")} value={state.noteDirection}
                  onChange={value => post({ action: "noteDirection", value })}>
            <option value="ascending">{t("升序")}</option>
            <option value="descending">{t("降序")}</option>
          </SettingsSelect>
        </div>
      </section>
      {divider}
      <section>
        <h2>{t("默认笔记名称")}</h2>
        <p className="hint">{t("留空时，新笔记使用「未命名」，新录音使用转录首句。")}</p>
        <Input
          id="template"
          aria-label={t("默认笔记名称")}
          placeholder={t("例如  复盘 {date} · {counter}")}
          value={template}
          maxLength={120}
          onChange={(e) => {
            setTemplate(e.target.value);
            post({ action: "template", value: e.target.value });
          }}
        />
        <p className="my-2 rounded-md bg-bg-muted p-2 font-mono text-2xs text-text-muted break-all">
          {t("预览")}　{preview || t("未命名")}
        </p>
        <details>
          <summary>{chevron}{t("插入日期、时间或序号")}</summary>
          <div className="mt-3 grid grid-cols-2 gap-1">
            {Object.entries(tokens).map(([tag, value]) => (
              <Button
                key={tag}
                variant="ghost"
                className="justify-between font-mono text-xs"
                onClick={() => {
                  const next = template + "{" + tag + "}";
                  if (next.length <= 120) {
                    setTemplate(next);
                    post({ action: "template", value: next });
                  }
                }}
              >
                {"{" + tag + "}"}
                <span>{value}</span>
              </Button>
            ))}
          </div>
        </details>
      </section>
      {divider}
      <section>
        <h2>{t("忽略文件夹")}</h2>
        <p className="hint">{t("同名文件夹中的笔记不会出现在列表和搜索中。磁盘上的文件保持原样。")}</p>
        <div className="flex flex-wrap gap-1.5">
          {state.ignored.map((folder) => (
            <span
              key={folder}
              className="inline-flex max-w-full items-center gap-1 rounded-md bg-bg-muted pl-2 pr-1 py-0.75 text-2xs font-mono"
            >
              <span className="truncate">{folder}</span>
              <button
                className="rounded p-0.5 text-text-muted hover:text-text"
                aria-label={t("移除") + " " + folder}
                disabled={!state.canSwitch}
                onClick={() => post({ action: "removeIgnore", value: folder })}
              >
                <XIcon className="size-3" />
              </button>
            </span>
          ))}
        </div>
        <div className="mt-3 flex gap-2">
          <Input
            value={pattern}
            maxLength={255}
            placeholder={t("添加文件夹名称…")}
            aria-label={t("忽略文件夹名称")}
            disabled={!state.canSwitch}
            onChange={(e) => setPattern(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.nativeEvent.isComposing) add();
            }}
          />
          <Button
            variant="outline"
            className="h-10"
            disabled={!name || !!invalid || !state.canSwitch}
            onClick={add}
          >
            {t("添加")}
          </Button>
        </div>
        {invalid && <p className="mt-2 text-text-muted">{invalid}</p>}
        <Button
          size="sm"
          className="mt-2"
          disabled={!state.canSwitch}
          variant="ghost"
          onClick={() => post({ action: "resetIgnored" })}
        >
          {t("恢复默认列表")}
        </Button>
      </section>
    </>
  );
}
