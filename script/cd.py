#!/usr/bin/env python3
"""Release and install Soundink on the build Mac. No server or signing account."""
import argparse
import ctypes
import fcntl
import hashlib
import json
import os
import platform
import plistlib
import subprocess
import sys
import shutil
import zipfile
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "Soundink.app"
LEGACY = "SoundCanvas.app"
IDENTIFIER = "local.soundcanvas.diary"
BINARY = Path("Contents/MacOS/SoundCanvas")
STAMP = ROOT / ".build/cd-checked"
RENAME_SWAP, RENAME_EXCL = 2, 4  # Darwin sys/stdio.h


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args):
    subprocess.run(args, check=True)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def info(app):
    if app.is_symlink() or not app.is_dir():
        raise ValueError(f"不是可替换的应用目录 {app}")
    with (app / "Contents/Info.plist").open("rb") as stream:
        data = plistlib.load(stream)
    if data.get("CFBundleIdentifier") != IDENTIFIER or data.get("CFBundleExecutable") != BINARY.name:
        raise ValueError(f"目标不是 Soundink，已停止 {app}")
    return data


def label(app):
    if not app.exists():
        return "无"
    data = info(app)
    return version_label(data)


def version_label(data):
    return f"V{data['CFBundleShortVersionString']} ({data['CFBundleVersion']})"


def verify(app, revision=None):
    data = info(app)
    if revision and data.get("SoundCanvasRevision") != revision:
        raise ValueError("发布包与提交不符")
    run("codesign", "--verify", "--strict", app)
    resources = ["Sidebar.html", "Sidebar-Licenses.txt", "AppIcon.icns"]
    if int(data["CFBundleVersion"]) >= 53:
        resources.append("Manuscript.html")
    if int(data["CFBundleVersion"]) >= 58:
        resources.append("Mermaid.js")
    if int(data["CFBundleVersion"]) >= 72:
        resources.append("ReferenceWeb/production.html")
    for name in resources:
        if not (app / "Contents/Resources" / name).stat().st_size:
            raise ValueError(f"资源为空 {name}")
    # --help returns before the CLI touches the notes folder.
    if "soundcanvas list" not in output(app / BINARY, "--help"):
        raise ValueError("应用启动自检失败")
    return data


def exchange(src, dst, replace=True):
    # Atomic even when the destination already contains a non-empty .app.
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.renamex_np(os.fsencode(src), os.fsencode(dst), RENAME_SWAP if replace else RENAME_EXCL):
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err), str(dst))


def running():
    result = subprocess.run(["pgrep", "-x", "SoundCanvas"], stdout=subprocess.DEVNULL)
    if result.returncode not in (0, 1):
        raise RuntimeError("无法检查运行状态")
    return result.returncode == 0


def request_quit(app):
    # The app's delegate protects unsaved text and asks before finishing a recording.
    run("swift", "-e", """
        import AppKit
        let path = CommandLine.arguments.last!
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: "local.soundcanvas.diary")
            where app.bundleURL?.path == path { _ = app.terminate() }
    """, app)
    for _ in range(60):
        if not running():
            return
        time.sleep(.25)
    raise RuntimeError("应用仍在运行，未强制退出。保存并退出后再试。")


class Mac:
    def __init__(self, home):
        self.app = home / "Applications" / BUNDLE
        self.cli = home / ".local/bin/soundcanvas"
        self.state = home / "Library/Application Support/SoundCanvas-CD"
        self.legacy = self.app.with_name(LEGACY)
        self.previous = self.state / "previous.dat"
        self.old_backup = self.state / "previous.bundle"

    def installed(self):
        if os.path.lexists(self.legacy):
            if os.path.lexists(self.app):
                raise ValueError("同时发现新旧应用，请先核对安装路径。")
            return self.legacy
        return self.app

    def backup_info(self):
        if self.previous.is_symlink():
            raise ValueError("回退文件不能是符号链接")
        if not self.previous.exists():
            return None
        with zipfile.ZipFile(self.previous) as archive:
            data = plistlib.loads(archive.read(BUNDLE + "/Contents/Info.plist"))
        if data.get("CFBundleIdentifier") != IDENTIFIER or data.get("CFBundleExecutable") != BINARY.name:
            raise ValueError("回退文件不属于本应用")
        return data

    def rollback(self):
        if not self.backup_info():
            raise ValueError("找不到回退文件")
        with tempfile.TemporaryDirectory(dir=self.state) as folder:
            run("ditto", "-x", "-k", self.previous, folder)
            self.switch(Path(folder) / BUNDLE, rollback=True)

    def switch(self, source, automatic=False, rollback=False):
        if rollback:
            verify(source)
        target = self.installed()
        installed = os.path.lexists(target)
        if installed:
            verify(target)
        if os.path.lexists(self.old_backup):
            verify(self.old_backup)
        self.backup_info()
        if rollback and not installed:
            raise ValueError("未找到当前安装")
        self.app.parent.mkdir(parents=True, exist_ok=True)
        reopen = running()
        if reopen:
            if automatic:
                print("Soundink 正在运行，已保留发布包。运行 make deploy 可升级。")
                return False
            request_quit(target)
        if running():
            raise RuntimeError("应用仍在运行，停止替换")
        migrating = target != self.app
        migrate_cli = migrating and self.cli.is_symlink() and self.cli.resolve() == (target / BINARY).resolve()
        if migrating:
            exchange(target, self.app, False)
        swapped = False
        try:
            exchange(source, self.app, installed)
            swapped = True
            os.utime(self.app, None)  # Refresh Launch Services' icon cache.
            verify(self.app)
            if installed:
                # Save the signed bytes as a regular file outside Launch Services.
                with tempfile.TemporaryDirectory(dir=self.state) as temp:
                    folder = Path(temp)
                    old = folder / BUNDLE
                    run("ditto", source, old)
                    backup = folder / "previous.dat"
                    run("ditto", "-c", "-k", "--keepParent", old, backup)
                    with zipfile.ZipFile(backup) as archive:
                        if archive.testzip() is not None:
                            raise ValueError("回退数据校验失败")
                    if migrate_cli:
                        link = folder / "cli"
                        link.symlink_to(self.app / BINARY)
                        os.replace(link, self.cli)
                    os.replace(backup, self.previous)
        except BaseException:
            if swapped:
                exchange(self.app, source, installed)
            if migrating:
                exchange(self.app, target, False)
                if migrate_cli and self.cli.resolve() == (self.app / BINARY).resolve():
                    self.cli.unlink()
                    self.cli.symlink_to(target / BINARY)
            print("安装验证失败，已撤销本次替换。", file=sys.stderr)
            raise
        if self.old_backup.exists():
            shutil.rmtree(self.old_backup)
        if not installed and not os.path.lexists(self.cli):
            try:
                self.cli.parent.mkdir(parents=True, exist_ok=True)
                self.cli.symlink_to(self.app / BINARY)
            except OSError as error:
                print("应用已安装，无法创建 CLI 链接", error, file=sys.stderr)
        if reopen and os.environ.get("SOUNDCANVAS_NO_OPEN") != "1":
            run("open", self.app)
        print(f"已安装 {label(self.app)}")
        if installed:
            print("可回退到", version_label(self.backup_info()))
        return True

    def deploy(self, archive, revision, automatic=False):
        with tempfile.TemporaryDirectory(dir=self.state) as folder:
            staged = unpack(archive, Path(folder), revision)
            target = self.installed()
            if target.exists():
                current = info(target)
                if current.get("SoundCanvasRevision") == revision:
                    verify(target, revision)
                    print(f"已是当前版本 {label(target)}")
                    return
                if int(current["CFBundleVersion"]) >= int(info(staged)["CFBundleVersion"]):
                    raise ValueError("构建号没有递增，已保留现有应用。请核对 macBuild 或使用 make rollback。")
            self.switch(staged, automatic)


def unpack(archive, folder, revision):
    manifest = json.loads((archive.parent / "manifest.json").read_text())
    if manifest["commit"] != revision or manifest["sha256"] != sha256(archive):
        raise ValueError(f"发布包校验失败，未安装 {archive}")
    run("ditto", "-x", "-k", archive, folder)
    app = folder / BUNDLE
    data = verify(app, revision)
    if data["CFBundleShortVersionString"] != manifest["version"] or data["CFBundleVersion"] != manifest["build"]:
        raise ValueError("应用版本与发布清单不符")
    return app


def clean_head():
    if output("git", "status", "--porcelain", "--untracked-files=normal"):
        raise ValueError("发布需要可追溯的提交。开发预览可直接运行 ./script/build_and_run.sh")
    return output("git", "rev-parse", "HEAD")


def release_path():
    return ROOT / "dist/releases/current/Soundink.zip"


def is_current(archive, head):
    manifest = archive.parent / "manifest.json"
    return archive.is_file() and manifest.is_file() and json.loads(manifest.read_text())["commit"] == head


def publish(out, archive):
    # Only replace a directory owned by the publisher, after the new ZIP passes verification.
    target = archive.parent
    if target.is_symlink() or target.parent.is_symlink():
        raise ValueError("发布目录不能是符号链接")
    if target.exists():
        if {p.name for p in target.iterdir()} - {archive.name, "manifest.json", ".DS_Store"}:
            raise ValueError("发布目录含有其他文件")
        if archive.is_symlink() or (target / "manifest.json").is_symlink():
            raise ValueError("发布文件不能是符号链接")
        if not (target / "manifest.json").is_file() or not archive.is_file():
            raise ValueError("发布目录不完整")
    exchange(out, target, target.exists())
    for folder in target.parent.glob("SoundCanvas-V*"):
        if folder.is_symlink() or not folder.is_dir():
            continue
        old_zip = folder / (folder.name + ".zip")
        manifest = folder / "manifest.json"
        if not old_zip.is_file() or not manifest.is_file() or old_zip.is_symlink() or manifest.is_symlink():
            continue
        data = json.loads(manifest.read_text())
        if data["sha256"] == sha256(old_zip) and data["commit"][:12] in folder.name:
            old_zip.unlink()
            manifest.unlink()
            if not any(folder.iterdir()):
                folder.rmdir()


def checks_for(head):
    parent = output("git", "rev-parse", head + "^1")
    tree = output("git", "rev-parse", head + "^{tree}")
    gate = ["./script/quality_gate.sh"]
    stamp = STAMP.read_text().splitlines() if STAMP.is_file() else []
    if stamp and stamp[0] == f"{parent} {tree}":
        print("已复用合并前通过的同一份代码检查。")
        checks = output(*gate, "--plan", "--base", parent)
        assets = ["Sidebar/dist/Sidebar.html", "Sidebar/dist/Manuscript.html", "Sidebar/dist/Mermaid.js", "Sidebar/dist/Sidebar-Licenses.txt"]
        assets += sorted(str(p) for p in Path("Sidebar/dist/reference").rglob("*") if p.is_file())
        reuse = ("ui" in checks.split() and all(Path(x).is_file() for x in assets)
                 and stamp[1:] == output("git", "hash-object", *assets).splitlines())
        return checks, reuse
    # Manual builds and fast-forwards can span several commits.
    base = subprocess.run(["git", "describe", "--tags", "--match", "V[0-9]*", "--abbrev=0", parent],
                          capture_output=True, text=True)
    args = ["--base", base.stdout.strip()] if base.returncode == 0 else ["--full"]
    run(*gate, *args)
    checks = output(*gate, "--plan", *args)
    return checks, "ui" in checks.split()


def package(head, installing=False):
    if output("git", "branch", "--show-current") != "main":
        raise ValueError("请在主仓库 main 上打包，开发分支使用临时预览。")
    archive = release_path()
    if is_current(archive, head):
        if not installing:  # deploy() validates the extracted copy before use.
            with tempfile.TemporaryDirectory(dir=ROOT / ".build") as folder:
                unpack(archive, Path(folder), head)
        print("复用已校验的发布包", archive)
        return archive
    checks, reuse_sidebar = checks_for(head)
    run("./script/prepare_vad.sh")
    if not reuse_sidebar:
        run("./script/build_sidebar.sh")
    run("swift", "build", "-c", "release")
    exe = Path(output("swift", "build", "-c", "release", "--show-bin-path")) / BINARY.name
    archive.parent.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / ".build") as tmp:
        folder = Path(tmp)
        app = folder / BUNDLE
        run("./script/package_app.sh", app, exe, head)
        data = verify(app, head)
        out = folder / "release"
        out.mkdir()
        zip_path = out / archive.name
        run("ditto", "-c", "-k", "--keepParent", app, zip_path)
        manifest = dict(version=data["CFBundleShortVersionString"], build=data["CFBundleVersion"],
                        commit=head, arch=platform.machine(), sha256=sha256(zip_path),
                        checks=checks, configuration="release")
        (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        unpack(zip_path, folder / "check", head)
        if clean_head() != head:
            raise ValueError("构建期间提交变化，请重新打包")
        publish(out, archive)
    print("发布包", archive)
    return archive


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["status", "package", "deploy", "rollback", "auto"])
    action = parser.parse_args().action
    os.chdir(ROOT)
    mac = Mac(Path.home())
    if action == "status":
        revision = output("git", "rev-parse", "HEAD")
        archive = release_path()
        active = subprocess.run(["git", "config", "--local", "--bool", "soundcanvas.autodeploy"],
                                capture_output=True, text=True).stdout.strip() == "true"
        hooks = subprocess.run(["git", "config", "--get", "core.hooksPath"],
                               capture_output=True, text=True).stdout.strip()
        enabled = active and hooks == ".githooks" and os.access(".githooks/post-merge", os.X_OK)
        print("合并后自动部署", "开启" if enabled else "关闭")
        print("已安装", label(mac.installed()), mac.installed())
        previous = mac.backup_info()
        print("上一版", version_label(previous) if previous else label(mac.old_backup))
        print("当前提交发布包", archive if is_current(archive, revision) else "尚未打包")
        return
    mac.state.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (mac.state / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if action == "rollback":
            mac.rollback()
            return
        (ROOT / ".build").mkdir(exist_ok=True)
        head = clean_head()
        if action == "auto":
            if output("git", "branch", "--show-current") != "main":
                return
            plan = output("./script/quality_gate.sh", "--plan", "--base", "ORIG_HEAD")
            if "swift" not in plan.split():
                return
        archive = package(head, installing=action != "package")
        if action != "package":
            if clean_head() != head:
                raise ValueError("提交变化，未安装")
            mac.deploy(archive, head, automatic=action == "auto")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.CalledProcessError) as error:
        print("Soundink CD 失败", error, file=sys.stderr)
        sys.exit(1)
