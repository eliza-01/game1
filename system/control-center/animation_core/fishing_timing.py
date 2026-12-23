"""Published fishing clip lengths, measured from exact RBXM keyframes, not gameplay timers."""
import hashlib
import json
import math
from pathlib import Path
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from services.animation_native import rojo_binary


def duration_ms(source):
    source = Path(source).resolve()
    if source.stat().st_size > 20 * 1024 * 1024:
        return None
    # Roblox binary is decoded using the same installed Rojo parser as the asset pipeline.
    raw = source.read_bytes()
    if raw.startswith(b'<roblox!'):
        with tempfile.TemporaryDirectory(prefix='fishing-timing-') as tmp:
            tmp = Path(tmp)
            project = tmp / 'clip.project.json'
            project.write_text(json.dumps({'name':'fishing_clip','tree':{'$path':str(source)}}), encoding='utf-8')
            target = tmp / 'clip.rbxmx'
            result = subprocess.run([rojo_binary(), 'build', str(project), '-o', str(target)],
                capture_output=True, timeout=30, creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
            if result.returncode or not target.is_file():
                return None
            raw = target.read_bytes()
    if b'<!DOCTYPE' in raw.upper() or b'<!ENTITY' in raw.upper():
        return None
    try:
        xml = ET.fromstring(raw)
        seqs = [x for x in xml.iter('Item') if x.get('class') == 'KeyframeSequence']
        if xml.tag != 'roblox' or len(seqs) != 1:
            return None
        times = [float(node.text) for frame in seqs[0].findall('Item') if frame.get('class')=='Keyframe'
                 for node in frame.findall('./Properties/float[@name="Time"]')]
        if not times or any(not math.isfinite(t) or t<0 for t in times):
            return None
        duration = math.ceil(max(times)*1000)
        return duration if 0 < duration <= 60000 else None
    except (ValueError,TypeError,ET.ParseError):
        return None


def published_durations(root, clips, bindings):
    """The prior manifest is a derived cache keyed by exact published asset and SHA.
    A changed draft never takes its new duration into the old published clip.
    """
    root = Path(root).resolve()
    try:
        previous = json.loads((root/'assets/manifests/character-animations.json').read_text(encoding='utf-8'))
    except (OSError,ValueError):
        previous = {}
    prior = {row['id']:row for row in previous.get('clips',[]) if isinstance(row,dict) and 'id' in row}
    wanted = {b['clip_id'] for b in bindings if b['scope']=='fishing'}
    result = {}
    for clip in clips:
        ident = clip['id']
        if ident not in wanted: continue
        asset = str(clip.get('asset_id') or '')
        published = str(clip.get('published_sha256') or '')
        if not asset.isdigit() or not published: continue
        old = prior.get(ident,{})
        cached = old.get('durationMs')
        if old.get('assetId')==asset and old.get('publishedSha256')==published and type(cached) is int and 0<cached<=60000:
            result[ident] = cached
            continue
        if clip.get('sha256')!=published: continue
        path = (root/str(clip.get('prepared_path') or clip.get('source_path') or '')).resolve()
        try:
            if not path.is_relative_to(root) or not path.is_file() or path.suffix.lower() not in {'.rbxm','.rbxmx'} or path.stat().st_size>20*1024*1024: continue
            if hashlib.sha256(path.read_bytes()).hexdigest()!=published: continue
            duration = duration_ms(path)
            if duration: result[ident]=duration
        except (OSError,ValueError,subprocess.SubprocessError):
            continue  # clip without verified timing is not playable by fishing plan
    return result
