"""Local CD integration. All destinations and archives live under a test home."""
import json
import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "script"))
import cd


class DeploymentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = Path(os.environ["SOUNDCANVAS_TEST_APP"]).resolve()
        cls.workspace = tempfile.TemporaryDirectory(dir=cd.ROOT / ".build")
        cls.addClassCleanup(cls.workspace.cleanup)
        root = Path(cls.workspace.name)
        cls.revision = "a" * 40
        cls.archive = root / "test.zip"
        app = root / cd.BUNDLE
        cd.run("ditto", cls.fixture, app)
        plist = app / "Contents/Info.plist"
        data = cd.info(app)
        data.update(CFBundleVersion="5000", SoundCanvasRevision=cls.revision)
        plist.write_bytes(plistlib.dumps(data))
        cd.run("codesign", "--force", "--sign", "-", app)
        cd.run("ditto", "-c", "-k", "--keepParent", app, cls.archive)
        manifest = dict(commit=cls.revision, sha256=cd.sha256(cls.archive),
                        version=data["CFBundleShortVersionString"], build="5000")
        (root / "manifest.json").write_text(json.dumps(manifest))

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(dir=self.workspace.name)
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.mac = cd.Mac(self.home)
        self.mac.state.mkdir(parents=True)
        self.mac.app.parent.mkdir()
        for name, value in [("running", False), ("request_quit", None)]:
            mocked = patch.object(cd, name, return_value=value)
            setattr(self, name, mocked.start())
            self.addCleanup(mocked.stop)

    def install_old(self):
        cd.run("ditto", self.fixture, self.mac.app)
        return cd.info(self.mac.app)

    def test_finder_markdown_document_type(self):
        data = cd.info(self.fixture)
        self.assertEqual(data["CFBundleDisplayName"], "Soundink")
        uti = "net.daringfireball.markdown"
        doc = next(d for d in data["CFBundleDocumentTypes"] if uti in d["LSItemContentTypes"])
        self.assertEqual(doc["CFBundleTypeRole"], "Editor")
        self.assertEqual(doc["LSHandlerRank"], "Alternate")
        imported = next(d for d in data["UTImportedTypeDeclarations"] if d["UTTypeIdentifier"] == uti)
        self.assertIn("public.plain-text", imported["UTTypeConformsTo"])
        self.assertTrue({"md", "markdown"} <= set(imported["UTTypeTagSpecification"]["public.filename-extension"]))

    def test_launch_services_returns_freed_large_allocations(self):
        self.assertEqual(cd.info(self.fixture)["LSEnvironment"]["MallocLargeCache"], "0")

    def test_install_upgrade_repeat_and_rollback(self):
        old = self.install_old()
        note = self.home / "example.md"
        note.write_text("do not edit")
        self.mac.deploy(self.archive, self.revision)
        self.assertEqual(self.mac.backup_info(), old)
        self.assertEqual(cd.info(self.mac.app)["SoundCanvasRevision"], self.revision)
        self.mac.deploy(self.archive, self.revision)
        self.assertEqual(self.mac.backup_info(), old)
        self.mac.rollback()
        self.assertEqual(cd.info(self.mac.app), old)
        self.assertEqual(self.mac.backup_info()["SoundCanvasRevision"], self.revision)
        self.assertEqual(note.read_text(), "do not edit")
        self.assertFalse(self.mac.cli.exists())  # A deliberately disabled link stays disabled.

    def test_legacy_name_migration_keeps_only_one_app(self):
        old = self.install_old()
        self.mac.app.rename(self.mac.legacy)
        self.mac.cli.parent.mkdir(parents=True)
        self.mac.cli.symlink_to(self.mac.legacy / cd.BINARY)
        cd.run("ditto", self.fixture, self.mac.old_backup)
        self.mac.deploy(self.archive, self.revision)
        self.assertEqual(list(self.mac.app.parent.glob("*.app")), [self.mac.app])
        self.assertEqual(self.mac.cli.resolve(), self.mac.app / cd.BINARY)
        self.assertFalse(self.mac.old_backup.exists())
        self.assertTrue(self.mac.previous.is_file())
        self.assertEqual(self.mac.backup_info(), old)
        self.mac.rollback()
        self.assertEqual(cd.verify(self.mac.app), old)

    def test_release_replaces_only_owned_archives(self):
        releases = self.home / "releases"
        legacy = releases / "SoundCanvas-V0.1-arm64-abcdef012345"
        legacy.mkdir(parents=True)
        old = legacy / (legacy.name + ".zip")
        old.write_bytes(b"old")
        (legacy / "manifest.json").write_text(json.dumps(dict(commit="abcdef012345", sha256=cd.sha256(old))))
        foreign = releases / "other.zip"
        foreign.write_bytes(b"keep")
        target = releases / "current/Soundink.zip"
        for name in ("one", "two"):
            out = self.home / name
            out.mkdir()
            (out / target.name).write_text(name)
            (out / "manifest.json").write_text(json.dumps(dict(commit=name)))
            cd.publish(out, target)
            self.assertTrue(cd.is_current(target, name))
        self.assertEqual(target.read_text(), "two")
        self.assertEqual(list(releases.rglob("*.zip")), [foreign, target])
        self.assertEqual(foreign.read_bytes(), b"keep")

    def test_first_install_and_cli(self):
        self.mac.deploy(self.archive, self.revision)
        self.assertTrue(self.mac.cli.is_symlink())
        self.assertIn("soundcanvas list", cd.output(self.mac.cli, "--help"))
        self.assertFalse(self.mac.previous.exists())

    def test_never_overwrite_an_unrelated_cli(self):
        self.mac.cli.parent.mkdir(parents=True)
        self.mac.cli.write_text("custom")
        self.mac.deploy(self.archive, self.revision)
        self.assertEqual(self.mac.cli.read_text(), "custom")

    def test_running_app_defers_auto_and_cancel_blocks_manual(self):
        old = self.install_old()
        self.running.return_value = True
        self.mac.deploy(self.archive, self.revision, automatic=True)
        self.request_quit.assert_not_called()
        with self.assertRaises(RuntimeError):
            self.mac.deploy(self.archive, self.revision)
        self.request_quit.assert_called_once_with(self.mac.app)
        self.assertEqual(cd.info(self.mac.app), old)
        self.assertFalse(self.mac.previous.exists())

    def test_corrupt_zip_or_wrong_revision_cannot_replace_app(self):
        old = self.install_old()
        broken = self.archive.parent / "broken.zip"
        broken.write_bytes(self.archive.read_bytes()[:1024])
        for archive, revision in [(broken, self.revision), (self.archive, "b" * 40)]:
            with self.assertRaises(ValueError):
                self.mac.deploy(archive, revision)
        self.assertEqual(cd.info(self.mac.app), old)

    def test_failed_post_install_verification_restores_old_app(self):
        old = self.install_old()
        real = cd.verify

        def fail(app, revision=None):
            if app == self.mac.app and cd.info(app).get("SoundCanvasRevision") == self.revision:
                raise ValueError("installed app smoke test failed")
            return real(app, revision)

        with patch.object(cd, "verify", side_effect=fail), self.assertRaisesRegex(ValueError, "smoke"):
            self.mac.deploy(self.archive, self.revision)
        self.assertEqual(cd.verify(self.mac.app), old)

    def test_foreign_or_linked_install_target_is_preserved(self):
        self.mac.app.symlink_to(self.fixture)
        with self.assertRaises(ValueError):
            self.mac.deploy(self.archive, self.revision)
        self.assertTrue(self.mac.app.is_symlink())

    def test_no_implicit_downgrade(self):
        self.mac.deploy(self.archive, self.revision)
        with patch.object(cd, "unpack", return_value=self.fixture), self.assertRaisesRegex(ValueError, "构建号"):
            self.mac.deploy(self.archive, "b" * 40)
        self.assertEqual(cd.info(self.mac.app)["CFBundleVersion"], "5000")


if __name__ == "__main__":
    unittest.main()
