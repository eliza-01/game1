"""Temporary model publication staging; no persistence or upload ownership."""
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import tempfile
from blender_runtime import blender_executable, background_process_options


@contextmanager
def staged_model(project_root: Path, source: Path, *, texture_mode: str = "embedded", report_receiver: dict | None = None):
    """Stage a Model. Location uses geometry_only; existing Weapon keeps embedded."""
    if texture_mode not in ("embedded", "geometry_only"):
        raise ValueError("unsupported model publication texture mode")
    source = source.resolve()
    if not source.is_file() or source.suffix.lower() != '.fbx':
        raise ValueError('model publication requires an FBX file')
    with tempfile.TemporaryDirectory(prefix='game1-model-publication-') as directory:
        output = Path(directory) / source.name
        report = Path(directory) / 'report.json'
        script = project_root / 'system/asset-manager/prepare_model_publication_fbx.py'
        command = [str(blender_executable()), '--background', '--factory-startup',
                   '--python-exit-code', '1', '--python', str(script), '--',
                   str(source), str(output), str(report)]
        if texture_mode != 'embedded':
            command.append(texture_mode)
        completed = subprocess.run(
            command,
            capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=240,
            **background_process_options(directory),
        )
        if completed.returncode or not output.is_file() or not report.is_file():
            detail = (completed.stderr or completed.stdout or 'missing output').strip()
            raise ValueError('Model publication preparation failed: ' + detail[-1500:])
        result = json.loads(report.read_text(encoding='utf-8'))
        if result.get('schemaVersion') != (2 if texture_mode == 'geometry_only' else 1) or result.get('restTransformsChanged') is not False:
            raise ValueError('Invalid model publication preparation report')
        if texture_mode == 'geometry_only' and (
            result.get('textureMode') != 'geometry_only' or
            result.get('materialSlots') != 0
        ):
            raise ValueError('Geometry-only publication did not prove texture-free FBX; upload aborted')
        if texture_mode == 'geometry_only':
            manifest = result.get('locationRigManifest')
            if not isinstance(manifest, dict) or manifest.get('schemaVersion') != 2 or not manifest.get('structuralHash'):
                raise ValueError('Location publication has no verified static/skinned FBX manifest')
        if report_receiver is not None:
            report_receiver.update(result)
        yield output
