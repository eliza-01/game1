"""Bounded RIFF/WAVE PCM ingestion; no external decoder or runtime dependency."""
import io
import math
import struct
import wave

MAX_BYTES = 20 * 1024 * 1024


def normalize_wav(raw):
    """Return (canonical bytes, conversion description). Preserve accepted legacy bytes."""
    if not 0 < len(raw) <= MAX_BYTES:
        raise ValueError('WAV must be non-empty and at most 20 MiB')
    if len(raw) < 12 or raw[:4] != b'RIFF' or raw[8:12] != b'WAVE':
        raise ValueError('Not a RIFF/WAVE file. Export as WAV PCM or IEEE float, not renamed MP3/OGG.')
    end = 8 + struct.unpack_from('<I', raw, 4)[0]
    if end > len(raw) or end < 12:
        raise ValueError('Truncated WAV container')
    chunks = {}
    pos = 12
    while pos < end:
        if pos + 8 > end:
            raise ValueError('Truncated WAV chunk header')
        ident, size = struct.unpack_from('<4sI', raw, pos)
        start = pos + 8
        if start + size > end:
            raise ValueError('Truncated WAV chunk data')
        if ident in (b'fmt ', b'data'):
            if ident in chunks:
                raise ValueError('Multiple WAV format/data chunks are unsupported')
            chunks[ident] = memoryview(raw)[start:start+size]
        pos = start + size + (size & 1)
    fmt, samples = chunks.get(b'fmt '), chunks.get(b'data')
    if fmt is None or len(fmt) < 16 or samples is None:
        raise ValueError('WAV is missing format or audio data')
    codec, channels, rate, byte_rate, align, bits = struct.unpack_from('<HHIIHH', fmt)
    if codec == 0xfffe:
        if len(fmt) < 40 or struct.unpack_from('<H', fmt, 16)[0] < 22:
            raise ValueError('Invalid WAV extensible format header')
        valid = struct.unpack_from('<H', fmt, 18)[0]
        guid = bytes(fmt[24:40])
        if guid[4:] != bytes.fromhex('00001000800000aa00389b71'):
            raise ValueError('Unsupported WAV extensible codec')
        codec = struct.unpack_from('<I', guid)[0]
        if not 0 < valid <= bits or (codec == 3 and valid != bits):
            raise ValueError('Invalid WAV valid bits')
    if codec not in (1, 3) or bits not in ((8,16,24,32) if codec == 1 else (32,64)):
        raise ValueError(f'Unsupported WAV encoding (codec {codec}, {bits}-bit). Export PCM or IEEE float WAV.')
    if channels not in (1,2):
        raise ValueError(f'WAV has {channels} channels; export mono or stereo.')
    if not 8000 <= rate <= 48000:
        raise ValueError(f'WAV sample rate {rate} Hz is outside 8–48 kHz. Export at 44100 or 48000 Hz.')
    width = bits // 8
    if align != channels * width or byte_rate != rate * align or len(samples) % align:
        raise ValueError('Invalid WAV sample alignment or incomplete audio frame')
    frames = len(samples) // align
    if not 0 < frames <= rate * 60:
        raise ValueError('WAV must contain audio and be at most 60 seconds')
    # Preserve pre-M749 IDs and publication hashes for already acceptable PCM files.
    if codec == 1 and bits == 16 and channels == 1:
        try:
            with wave.open(io.BytesIO(raw), 'rb') as w:
                if w.getnframes() == frames and w.getsampwidth() == 2 and w.getnchannels() == 1:
                    return raw, ''
        except (wave.Error, EOFError, OSError):
            pass
    if codec == 3:
        values = (v[0] for v in struct.iter_unpack('<f' if bits == 32 else '<d', samples))
    elif bits == 8:
        values = ((v - 128) / 128 for v in samples)
    elif bits == 24:
        values = (int.from_bytes(samples[i:i+3], 'little', signed=True)/8388608 for i in range(0,len(samples),3))
    else:
        scale = 2 ** (bits - 1)
        values = (v[0]/scale for v in struct.iter_unpack('<h' if bits == 16 else '<i', samples))
    pcm = bytearray(frames * 2)
    for i in range(frames):
        value = next(values)
        if channels == 2:
            other = next(values)
            if not math.isfinite(other):
                raise ValueError('WAV contains non-finite float samples')
            value = value * .5 + other * .5
        if not math.isfinite(value):
            raise ValueError('WAV contains non-finite float samples')
        struct.pack_into('<h', pcm, i*2, round(max(-1., min(32767/32768, value))*32768))
    out = io.BytesIO()
    with wave.open(out, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate); w.writeframes(pcm)
    return out.getvalue(), f'{"Stereo" if channels == 2 else "Mono"} {bits}-bit {"float" if codec == 3 else "PCM"} → mono PCM 16-bit'
