"""Generated files keep real timestamps on no-op rerenders, on Windows and POSIX."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main, mock
import os
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.projection_io import atomic_text


class ProjectionIo(TestCase):
    def test_equal_text_preserves_old_bytes_and_timestamp(self):
        with TemporaryDirectory() as working:
            p = Path(working) / 'projection.luau'
            for eol in (b'\n', b'\r\n'):
                before = b'first' + eol + b'second' + eol
                p.write_bytes(before)
                os.utime(p, (1234567890, 1234567890))
                stamp = p.stat().st_mtime_ns
                with mock.patch.object(Path, 'replace', side_effect=AssertionError('unexpected replace')):
                    atomic_text(p, 'first\nsecond\n')
                self.assertEqual(p.read_bytes(), before)
                self.assertEqual(p.stat().st_mtime_ns, stamp)

    def test_change_matches_previous_writer_newline_and_repairs_invalid_utf8(self):
        with TemporaryDirectory() as working:
            root = Path(working)
            for i, policy in enumerate((None, '\n')):
                p = root / 'nested' / f'projection-{i}.json'
                p.parent.mkdir(exist_ok=True)
                p.write_bytes(b'\xffbad')
                control = root / 'legacy-control.txt'
                control.write_text('a\nchanged\n', encoding='utf-8', newline=policy)
                atomic_text(p, 'a\nchanged\n', newline=policy)
                self.assertEqual(p.read_bytes(), control.read_bytes())
                self.assertEqual(list(p.parent.glob('*.tmp')), [])

    def test_failed_replace_preserves_previous_file_and_cleans_temp(self):
        with TemporaryDirectory() as working:
            p = Path(working) / 'projection.luau'
            p.write_text('old', encoding='utf-8')
            with mock.patch.object(Path, 'replace', side_effect=PermissionError('locked')):
                with self.assertRaises(PermissionError):
                    atomic_text(p, 'new')
            self.assertEqual(p.read_bytes(), b'old')
            self.assertEqual(list(p.parent.glob('*.tmp')), [])


if __name__ == '__main__':
    main()
