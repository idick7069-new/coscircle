#!/usr/bin/env python3
"""Patch only static-resource locations; preserve TLS, proxy and invite settings."""
from pathlib import Path
import sys

FONT_LOCATION = r'''  location ~* \.(?:ttf|otf)$ {
    gzip_static on;
    gzip_vary on;
    try_files $uri =404;
    add_header Cache-Control "public, no-cache";
  }

'''


def patch(value):
    if 'gzip_static on;' in value:
        raise ValueError('Compression is already configured; review the active config')
    output = []
    main = static = 0
    for line in value.splitlines(keepends=True):
        if line.strip().startswith('location ~*'):
            if 'woff2?' in line:
                output.append(FONT_LOCATION)
                output.extend([line, '    gzip_static on;\n    gzip_vary on;\n'])
                static += 1
                continue
            if 'flutter_service_worker' in line:
                output.extend([line, '    gzip_static on;\n    gzip_vary on;\n'])
                main += 1
                continue
        output.append(line)
    if main != static or main not in (1, 2):
        raise ValueError('Unexpected static locations')
    return ''.join(output)


if __name__ == '__main__':
    for name in sys.argv[1:]:
        target = Path(name).resolve(strict=True)
        target.write_text(patch(target.read_text()))
