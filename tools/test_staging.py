"""Exercise failed publication using small synthetic files in empty temp roots."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import staging


class StagedPublication(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='motion-build-test-')
        self.addCleanup(temp.cleanup)
        root = self.root = Path(temp.name).resolve()
        override = patch.object(staging, 'ROOT', root)
        override.start()
        self.addCleanup(override.stop)
        self.run = root/'build/staging'/('9'*32)
        for name in ('assets/inputs.sha256', 'godot/project.godot', 'godot/main.gd',
                     'godot/library/traversal.json', 'godot/library/std_cells.json', 'godot/library/motions/expressions.json',
                     'skeleton/profiles.json', 'skeleton/rig.py'):
            self.write(root/name, b'')
        self.write(root/'skeleton/profiles.json', b'{"woman":{}}')
        self.write(root/'feedback/note.json', b'untouched')

    @staticmethod
    def write(path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def stage(self, mode='build'):
        self.files = staging.generated(mode)
        for name in staging.generated('build'):
            self.write(self.root/name, b'original')
        staging.prepare(self.run, mode)
        for name in self.files:
            self.write(self.run/name, b'candidate')
        self.write(self.run/'build/validation/surface_report.json',
                   json.dumps([dict(profile='woman')]).encode())

    def test_nested_controller_sources(self):
        sources = ['godot/library/movement/motor.gd', 'godot/library/movement/motor.gd.uid',
                   'godot/library/movement/perception.gd', 'godot/library/links/terrain.gd']
        for name in sources:
            self.write(self.root/name, b'source')
        self.write(self.root/'godot/.godot/cache.gd', b'not a runtime source')
        self.stage('motions')
        for name in sources:
            self.assertEqual((self.run/name).read_bytes(), b'source')
        self.assertFalse((self.run/'godot/.godot/cache.gd').exists())
        self.write(self.root/sources[0], b'edited during build')
        with self.assertRaisesRegex(ValueError, 'Changed during the build'):
            staging.publish(self.run, 'motions')
        self.assertEqual((self.root/'godot/library/motions/woman.res').read_bytes(), b'original')

    def test_motion_only(self):
        self.stage('motions')
        staging.publish(self.run, 'motions')
        self.assertEqual((self.root/'godot/library/creatures/humanoid/woman.glb').read_bytes(), b'original')
        self.assertEqual((self.root/'godot/library/motions/woman.res').read_bytes(), b'candidate')
        self.assertEqual((self.root/'feedback/note.json').read_bytes(), b'untouched')
        self.assertFalse(self.run.exists())

    def test_missing_result_does_not_touch_library(self):
        self.stage()
        (self.run/self.files[-1]).unlink()
        with self.assertRaises(FileNotFoundError):
            staging.publish(self.run, 'build')
        self.assertTrue(all((self.root/k).read_bytes()==b'original' for k in self.files))

    def test_changed_user_file(self):
        self.stage()
        source = self.root/'godot/main.gd'
        source.write_bytes(b'edited')
        with self.assertRaises(ValueError):
            staging.publish(self.run, 'build')
        self.assertEqual(source.read_bytes(), b'edited')
        source.write_bytes(b'')
        model = self.root/'skeleton/blend/models/woman.blend'
        model.write_bytes(b'manual edit')
        with self.assertRaises(ValueError):
            staging.publish(self.run, 'build')
        self.assertEqual(model.read_bytes(), b'manual edit')
        self.assertEqual((self.root/self.files[0]).read_bytes(), b'original')

    def test_permission_error_restores_previous_files(self):
        self.stage()
        replace = Path.replace
        def deny_one_file(path, target):
            if path == self.run/self.files[-1]:
                raise PermissionError('simulated locked file')
            return replace(path, target)
        with patch.object(Path, 'replace', deny_one_file), self.assertRaises(PermissionError):
            staging.publish(self.run, 'build')
        self.assertTrue(all((self.root/k).read_bytes()==b'original' for k in self.files))
        self.assertTrue(all((self.run/k).read_bytes()==b'candidate' for k in self.files))
        self.assertEqual((self.root/'feedback/note.json').read_bytes(), b'untouched')


if __name__ == '__main__':
    unittest.main()
