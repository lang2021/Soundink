"""Select the same checks for a local diff, a merge index, and a PR merge tree."""
import argparse
from pathlib import Path
import subprocess


UI = {
    "App", "ButtonHint", "CloseGuard", "DiaryView", "DocumentTools", "LibrarySidebar",
    "HybridEditor", "LocalWebBridge", "ReferenceServices", "ReferenceEditorTests", "ManuscriptMarks", "ManuscriptView", "MarkdownAction",
    "PageSearch", "AudioPanel", "RecordingPlayback", "Waveform", "ReadingStyle", "RevisionSheet", "ScratchSidebar", "SettingsPage",
    "FolderVersionModel", "FolderVersionPanel", "FolderVersionUITests", "SlimScroller", "TypographyWeb", "ReadingTests", "SidebarTests", "ClipboardTests",
}
JOURNAL = {"JournalPage", "JournalTools", "JournalToolsTests", "JournalTests", "RevisionTests", "GitHistoryTests", "FolderVersions", "FolderVersionsTests"}
AUDIO = {"AppleCaptions", "AudioCapture", "Captions", "LiveTranscriber", "SpeechWindows",
         "FinishTests", "ReplayTests"}
GATE = {"script/quality_gate.sh", "script/quality_plan.py", "Tests/quality_plan_test.py",
        ".github/workflows/quality.yml", ".githooks/pre-merge-commit"}
CD = {"Soundink.command", "SoundCanvas.command", "script/cd.py", "script/build_and_run.sh", "script/package_app.sh", "Tests/cd_test.py", "Makefile", ".githooks/post-merge"}
FULL = {"preview", "refiner", "cd", "full", "gate", "bundle", "ui", "journal", "audio", "cli", "transcript"}
RETIRED_WEB_PATHS = {"src", "public", "package.json", "package-lock.json", "index.html", "vite.config.js"}


def groups_for(name):
    path = Path(name)
    if name.startswith("docs/") or path.suffix == ".md" or name in {"LICENSE", "Sidebar/LICENSE"}:
        return set()
    if name.startswith("ScratchPreview/production") or name in {"ScratchPreview/Production.tsx", "ScratchPreview/vite.config.ts", "ScratchPreview/tsconfig.json", "ScratchPreview/package.json", "ScratchPreview/package-lock.json"} or name.startswith("ScratchPreview/upstream/") or name.startswith("ScratchPreview/host/"):
        return {"preview", "gate", "ui"}
    if name.startswith("ScratchPreview/") or name in {"script/scratch_preview.sh", "Tests/scratch_preview_test.py"}:
        return {"preview", "gate"}
    if name.startswith("Refiner/") or name in {"Tests/refiner_test.py", "script/install_refiner.sh",
            "Sources/SoundCanvas/LocalProof.swift", "Sources/SoundCanvas/ProofViews.swift",
            "Tests/SoundCanvasTests/LocalProofTests.swift"}:
        return {"refiner", "ui", "bundle"}
    if name.startswith("research/interaction-audit-V1.0/"):
        return {"ui"}
    if name in CD:
        return {"cd", "gate", "bundle", "ui"}
    if name in GATE:
        return {"gate"}
    if name.split("/", 1)[0] in RETIRED_WEB_PATHS:
        return {"gate", "ui"}
    if name in {"Assets/AppIcon.icns", "Assets/AppIcon.svg"}:
        return {"bundle", "ui"}
    if name.startswith("Sidebar/") or name == "script/build_sidebar.sh":
        return {"ui"}
    if name.startswith("Sources/WhisperBridge/") or name in {"script/prepare_vad.sh", "Tests/fixture.py"}:
        return {"audio", "cli"}
    if name == "Tests/cli.py":
        return {"cli"}
    if path.suffix == ".swift" and str(path.parent) in {"Sources/SoundCanvas", "Tests/SoundCanvasTests"}:
        stem = path.stem
        if stem in UI:
            return {"ui"}
        if stem in JOURNAL:
            return {"journal"}
        if stem == "Command":
            return {"cli"}
        if stem in {"Diary", "AudioReference", "GitHistory"}:
            return {"journal", "cli", "audio"}
        if stem == "Recorder":
            return {"ui", "audio", "cli"}
        if stem == "SubtitleView":
            return {"ui", "transcript"}
        if stem == "TranscriptTests":
            return {"transcript"}
        if stem in AUDIO:
            return {"audio"}
    # Unmapped code or shared build configuration must not silently lose coverage.
    return FULL


def plan(paths, full=False):
    groups = set(FULL) if full else set()
    for path in paths:
        groups.update(groups_for(path))
    if "ui" in groups:
        groups.add("journal")
    if "audio" in groups:
        groups.add("transcript")
    if groups & {"journal", "transcript", "cli"}:
        groups.add("swift")
    if groups & {"audio", "cli"}:
        groups.add("model")
    if "ui" in groups:
        groups.add("node")
    return " ".join(sorted(groups)) or "none"


def git(*args):
    return subprocess.check_output(["git", *args])


def changed(staged=False, base=None):
    if staged:
        revision = ["--cached"]
    elif base:
        revision = [git("rev-parse", "--verify", "--end-of-options", base + "^{commit}").strip().decode(), "HEAD"]
    else:
        # Include committed changes on topic branches, unstaged files and new files.
        revision = [git("merge-base", "HEAD", "main").strip().decode()]
    subprocess.run(["git", "diff", "--check", *revision, "--"], check=True)
    data = git("diff", "--name-only", "--no-renames", "-z", *revision, "--")
    if not staged and not base:
        data += git("ls-files", "--others", "--exclude-standard", "-z")
    return [p.decode(errors="surrogateescape") for p in data.split(b"\0") if p]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--base", metavar="REV", help="compare REV with HEAD")
    source.add_argument("--staged", action="store_true", help="inspect the pending merge index")
    parser.add_argument("--full", action="store_true", help="run all desktop checks")
    args = parser.parse_args()
    print(plan(changed(args.staged, args.base), args.full))
