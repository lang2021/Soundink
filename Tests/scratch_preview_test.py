from pathlib import Path
import importlib.util
import json
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('prepare', ROOT/'ScratchPreview/prepare.py')
prepare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(prepare)


class PreviewCopiesTests(unittest.TestCase):
    def test_original_and_relative_attachment_are_independent(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            source = base/'source'; source.mkdir()
            (source/'image.png').write_bytes(b'fake image bytes')
            note = source/'note.md'; note.write_text('# Original\n\n![image](image.png)\n')
            root = base/'trial'
            copies = prepare.prepare(root, [note])
            copy = Path(copies[-1]['path'])
            self.assertEqual(copy.read_text(), note.read_text())
            self.assertEqual((copy.parent/'image.png').read_bytes(), b'fake image bytes')
            copy.write_text('# Edited copy')
            prepare.verify(root)
            self.assertEqual(note.read_text(), '# Original\n\n![image](image.png)\n')

    def test_absolute_attachment_is_redirected_inside_copy(self):
        with tempfile.TemporaryDirectory() as temp:
            base=Path(temp); image=base/'image.png'; image.write_bytes(b'bytes')
            note=base/'note.md'; note.write_text(f'![image]({image})')
            root=base/'trial'; copies=prepare.prepare(root,[note]); copy=Path(copies[-1]['path'])
            self.assertEqual(copy.read_text(),'![image](attachments/image.png)')
            prepare.verify(root)
            self.assertEqual(len(json.loads((root/'originals.json').read_text())[0]['attachment_reference_changes']),1)

    def test_non_trial_directory_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            base=Path(temp); (base/'original.md').write_text('unchanged')
            with self.assertRaises(ValueError): prepare.prepare(base,[])
            self.assertEqual((base/'original.md').read_text(),'unchanged')

    def test_provenance_manifest(self):
        import subprocess
        subprocess.run(['python3','-B',str(ROOT/'ScratchPreview/verify.py')],check=True)


if __name__ == '__main__': unittest.main()
