from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "script"))
from quality_plan import RETIRED_WEB_PATHS, changed, plan


class QualityPlanTests(unittest.TestCase):
    def test_docs_and_no_changes(self):
        self.assertEqual(plan(["AGENTS.md", "docs/修改记录.md", "docs/acceptance.png"]), "none")
        self.assertEqual(plan([]), "none")

    def test_ui_does_not_run_models(self):
        paths = ["Sources/SoundCanvas/ButtonHint.swift", "Sources/SoundCanvas/HybridEditor.swift", "Sources/SoundCanvas/SlimScroller.swift", "Sources/SoundCanvas/AudioPanel.swift", "Sources/SoundCanvas/Waveform.swift",
                 "Sources/SoundCanvas/RecordingPlayback.swift", "Sources/SoundCanvas/DocumentTools.swift", "Sources/SoundCanvas/DiaryView.swift",
                 "Tests/SoundCanvasTests/ReadingTests.swift"]
        self.assertEqual(plan(paths), "journal node swift ui")

    def test_markdown_parser_changes_run_editor_regressions(self):
        for path in ["Sidebar/src/editor/Editor.ts", "Sidebar/src/editor/TextMarks.ts",
                     "Tests/SoundCanvasTests/ReadingTests.swift"]:
            self.assertEqual(plan([path]), "journal node swift ui")

    def test_clipboard_repairs_and_audit_replay_use_ui_checks(self):
        for path in ["Tests/SoundCanvasTests/ClipboardTests.swift", "research/interaction-audit-V1.0/InteractionAuditTests.swift",
                     "research/interaction-audit-V1.0/run.sh", "research/interaction-audit-V1.0/check_results.py"]:
            self.assertEqual(plan([path]), "journal node swift ui")

    def test_bundle_includes_ui_without_audio_models(self):
        for path in ["Assets/AppIcon.svg", "Assets/AppIcon.icns"]:
            self.assertEqual(plan([path]), "bundle journal node swift ui")

    def test_local_deployment_uses_an_isolated_bundle_without_models(self):
        for path in ["Makefile", "Soundink.command", "SoundCanvas.command", "script/build_and_run.sh", "script/package_app.sh", ".githooks/post-merge", "script/cd.py", "Tests/cd_test.py"]:
            self.assertEqual(plan([path]), "bundle cd gate journal node swift ui")

    def test_journal_and_subtitle_tests_do_not_require_frontend(self):
        self.assertEqual(plan(["Sources/SoundCanvas/JournalPage.swift"]), "journal swift")
        self.assertEqual(plan(["Tests/SoundCanvasTests/TranscriptTests.swift"]), "swift transcript")

    def test_git_history_has_storage_regressions(self):
        self.assertEqual(plan(["Tests/SoundCanvasTests/GitHistoryTests.swift"]), "journal swift")
        self.assertEqual(plan(["Sources/SoundCanvas/GitHistory.swift"]), "audio cli journal model swift transcript")

    def test_manual_versions_use_scoped_storage_and_ui_checks(self):
        self.assertEqual(plan(["Sources/SoundCanvas/FolderVersions.swift", "Tests/SoundCanvasTests/FolderVersionsTests.swift"]), "journal swift")
        self.assertEqual(plan(["Sources/SoundCanvas/FolderVersionModel.swift", "Sources/SoundCanvas/FolderVersionPanel.swift", "Tests/SoundCanvasTests/FolderVersionUITests.swift"]), "journal node swift ui")
        self.assertNotIn("refiner", plan(["Sources/SoundCanvas/FolderVersions.swift"]))

    def test_mixed_work_keeps_replay(self):
        scope = plan(["Sidebar/src/theme.css", "Sources/SoundCanvas/AudioCapture.swift"])
        self.assertEqual(scope, "audio journal model node swift transcript ui")

    def test_cli_and_shared_storage(self):
        self.assertEqual(plan(["Tests/cli.py"]), "cli model swift")
        self.assertEqual(plan(["Sources/SoundCanvas/Diary.swift"]), "audio cli journal model swift transcript")
        self.assertEqual(plan(["Sources/SoundCanvas/AudioReference.swift"]), "audio cli journal model swift transcript")
        self.assertIn("audio", plan(["Sources/WhisperBridge/WhisperBridge.c"]))

    def test_refiner(self):
        for f in ["Refiner/refine.py", "Sources/SoundCanvas/LocalProof.swift", "Tests/refiner_test.py"]:
            self.assertEqual(plan([f]), "bundle journal node refiner swift ui")

    def test_isolated_scratch_preview_scope(self):
        for path in ["ScratchPreview/Preview.tsx", "ScratchPreview/PreviewHost.swift", "script/scratch_preview.sh", "Tests/scratch_preview_test.py"]:
            self.assertEqual(plan([path]), "gate preview")
        self.assertNotIn("preview", plan(["Sidebar/src/editor/Editor.ts"]))

    def test_reference_editor_dependencies_cover_production_and_preview(self):
        for path in ["ScratchPreview/Production.tsx", "ScratchPreview/production/shell.css", "ScratchPreview/production/clipboard.ts", "ScratchPreview/host/core.ts", "ScratchPreview/upstream/src/components/editor/Editor.tsx", "ScratchPreview/package.json", "ScratchPreview/package-lock.json"]:
            self.assertEqual(plan([path]), "gate journal node preview swift ui")
        for path in ["Sources/SoundCanvas/ReferenceServices.swift", "Tests/SoundCanvasTests/ReferenceEditorTests.swift"]:
            self.assertEqual(plan([path]), "journal node swift ui")

    def test_gate_changes(self):
        self.assertEqual(plan([".github/workflows/quality.yml", "script/quality_gate.sh"]), "gate")

    def test_retired_web_roots_use_desktop_checks(self):
        for path in ["src/main.js", "public/css/styles.css", "index.html", "package.json", "package-lock.json", "vite.config.js"]:
            self.assertEqual(plan([path]), "gate journal node swift ui")

    def test_frontend_has_one_package_owner(self):
        root = Path(__file__).resolve().parents[1]
        self.assertTrue((root / "Sidebar/package.json").is_file())
        files = subprocess.check_output(
            ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
            cwd=root,
        )
        for path in files.decode(errors="surrogateescape").split("\0"):
            self.assertNotIn(path.split("/", 1)[0], RETIRED_WEB_PATHS, path)

    def test_unknown_code_and_explicit_full(self):
        for paths in [["Package.swift"], ["Sources/SoundCanvas/New.swift"], ["Tests/new.py"]]:
            self.assertEqual(plan(paths), plan([], full=True))
        self.assertEqual(plan(["README.md"], full=True), "audio bundle cd cli full gate journal model node preview refiner swift transcript ui")

    @patch("quality_plan.subprocess.run")
    @patch("quality_plan.git")
    def test_merge_checks_index_and_both_sides_of_renames(self, git, run):
        git.return_value = b"Sources/SoundCanvas/AudioCapture.swift\0docs/old name.md\0"
        self.assertEqual(plan(["Sources/SoundCanvas/AudioReference.swift"]), "audio cli journal model swift transcript")
        self.assertIn("audio", plan(changed(staged=True)))
        git.assert_called_once_with("diff", "--name-only", "--no-renames", "-z", "--cached", "--")
        run.assert_called_once_with(["git", "diff", "--check", "--cached", "--"], check=True)


if __name__ == "__main__":
    unittest.main()
