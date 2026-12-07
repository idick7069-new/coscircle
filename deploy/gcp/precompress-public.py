#!/usr/bin/env python3
"""Build verified gzip siblings of public static files, without editing originals."""
import gzip
import os
from pathlib import Path
import sys

SUFFIXES = {'.js', '.css', '.svg', '.ttf', '.otf'}


def compress(root):
    before = after = count = 0
    for source in root.rglob('*'):
        if source.is_symlink() or not source.is_file() or source.suffix not in SUFFIXES:
            continue
        if any(part.startswith('.') for part in source.relative_to(root).parts):
            continue
        raw = source.read_bytes()
        target = source.with_name(source.name + '.gz')
        packed = gzip.compress(raw, compresslevel=6, mtime=0)
        if len(raw) < 1024 or len(packed) >= len(raw):
            target.unlink(missing_ok=True)
            continue
        assert gzip.decompress(packed) == raw
        temporary = target.with_name(target.name + '.tmp')
        temporary.write_bytes(packed)
        temporary.chmod(0o644)
        timestamp = source.stat().st_mtime_ns
        os.utime(temporary, ns=(timestamp, timestamp))
        temporary.replace(target)
        before += len(raw)
        after += len(packed)
        count += 1
    return {'files': count, 'original_bytes': before, 'gzip_bytes': after}


if __name__ == '__main__':
    print(compress(Path(sys.argv[1]).resolve(strict=True)))
