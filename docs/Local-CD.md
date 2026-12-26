# SoundCanvas 本机 CD

适用目标为当前这台 Mac。双击主仓库的 [SoundCanvas.command](../SoundCanvas.command)，先查看已安装版本、上一版和当前提交的发布包，再按数字选择操作。也可以在仓库根目录使用 Make。

| 操作 | 命令 | 结果 |
| --- | --- | --- |
| 查看状态 | `make status` | 显示自动部署开关、当前安装、回退点及包路径 |
| 仅打包 | `make package` | 创建或验证本地 Release ZIP 和 manifest.json，不退出应用 |
| 安装或升级 | `make deploy` | 先检查发布包，必要时请求应用正常退出，替换后重新打开原先运行的应用 |
| 回退 | `make rollback` | 交换当前应用与上一版，再次调用可切回。无需重新构建 |
| 开启自动部署 | `make cd-on` | 本仓库使用 .githooks 并写入本地 Git 开关 |
| 关闭自动部署 | `make cd-off` | 保留合并前质量门禁，仅关闭自动发布 |

## 什么时候自动发布

开启后，正常合并进本地 main 且包含桌面改动时，post-merge 触发打包。只改文档或旧网站时跳过。应用关闭时自动升级，运行中只准备包，之后可使用菜单的「安装或升级」。若用户取消退出、录音未结束或 15 秒内没有正常退出，手动升级会停止。没有强退步骤。

手工解决合并冲突后用 git commit 收尾、直接提交和其他没有触发 post-merge 的场景可运行 `make deploy`。若合并后发布失败，Git 已有的提交保留，按终端错误修复后重试。始终用 `make status` 看实际安装版本。

## 版本与产物

1. 在 [Sidebar/package.json](../Sidebar/package.json) 设置 version 和严格递增的 macBuild，更新 package-lock.json 中的项目版本。发布前提交代码，避免将未提交的修改混入带提交号的包。临时调试使用 `./script/build_and_run.sh`。
2. 仅当合并前检查的父提交、结果文件树一致时复用质量门禁。界面构建结果还需匹配记录的文件哈希。缺少门禁记录时从父提交可达的上个版本标签按差异检查，找不到基线时才运行全套。
3. 用 Swift Release 配置构建，签名后执行 `--help` 检查动态库加载，在 `dist/releases/` 中按版本、架构和提交号存放 ZIP 与含 SHA-256 的清单。相同提交重复执行时验证并复用已有包。包损坏时移动该版本产物目录留作排查，再次打包。
4. 升级先校验 ZIP、应用标识、提交号、签名、资源与 CLI。安装目标是 `~/Applications/SoundCanvas.app`。在同一文件系统内原子交换目录，安装后自检失败会换回原版。上一版保存在 `~/Library/Application Support/SoundCanvas-CD/previous.bundle`。回退仅交换程序，不恢复或覆盖笔记、录音、偏好和模型。
5. 首次安装仅在 CLI 路径空闲时创建 `~/.local/bin/soundcanvas`。升级不会重新启用已关闭的 CLI。旧的 `./script/build_and_run.sh --install` 同样经过部署检查，默认打开应用。

## 本机条件

沿用[开发依赖](../VoiceDiary.md)和本机模型，使用 macOS 自带的 ditto、codesign、iconutil、plutil。构建和依赖准备可能需要联网。应用采用本地临时签名，依赖本机 Homebrew 的 whisper.cpp 和 ggml。归档中不包含模型、笔记、录音或 Apple 开发者凭据。没有远程上传、云端签名或跨机器分发步骤。
