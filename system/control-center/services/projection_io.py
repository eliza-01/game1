"""Atomic UTF-8 generated projections; identical text never triggers a file watcher."""
from pathlib import Path
from tempfile import NamedTemporaryFile
import os


def atomic_text(path: Path, text: str, *, newline: str | None = None) -> None:
    # Python's universal newlines preserve the existing LF/CRLF bytes for
    # unchanged content. Writers use their previous newline policy on changes.
    try:
        if path.read_text(encoding='utf-8') == text:
            return
    except (FileNotFoundError, UnicodeDecodeError):
        pass

    path.parent.mkdir(parents=True, exist_ok=True)
    temp = None
    try:
        with NamedTemporaryFile('w', encoding='utf-8', newline=newline, dir=path.parent,
                                prefix=f'.{path.stem}.', suffix='.tmp', delete=False) as handle:
            temp = Path(handle.name)
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        temp.replace(path)
    finally:
        if temp is not None:
            temp.unlink(missing_ok=True)
