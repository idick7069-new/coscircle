import gzip
import importlib.util
from pathlib import Path
import tempfile
import unittest


def module(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(name + '.py'))
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


class CompressionTest(unittest.TestCase):
    def test_roundtrip_and_redeployment_never_serve_stale_gzip(self):
        compress = module('precompress-public').compress
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / 'main.dart.js'
            for text in [b'const old = 1;\n', b'const current = 2;\n']:
                source = text * 1000
                script.write_bytes(source)
                compress(root)
                self.assertEqual(script.read_bytes(), source)
                self.assertEqual(gzip.decompress((root / 'main.dart.js.gz').read_bytes()), source)
                self.assertEqual(script.stat().st_mtime_ns, (root / 'main.dart.js.gz').stat().st_mtime_ns)
            (root / 'private.json').write_text('private ' * 1000)
            compress(root)
            self.assertFalse((root / 'private.json.gz').exists())

    def test_patch_preserves_private_routes(self):
        patch = module('enable-public-compression').patch
        template = Path(__file__).with_name('nginx-coscircle.conf').read_text()
        original = template.replace('    gzip_static on;\n', '').replace('    gzip_vary on;\n', '')
        original = original.replace(module('enable-public-compression').FONT_LOCATION.replace('    gzip_static on;\n', '').replace('    gzip_vary on;\n', ''), '')
        result = patch(original)
        self.assertIn('proxy_pass http://127.0.0.1:8080;', result)
        self.assertEqual(original.count('add_header Cache-Control "no-store" always;'), result.count('add_header Cache-Control "no-store" always;'))
        self.assertEqual(result.count('gzip_static on;'), 6)
        with self.assertRaises(ValueError):
            patch(result)


if __name__ == '__main__':
    unittest.main()
