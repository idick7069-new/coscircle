#!/usr/bin/env python3
"""Package only the public Flutter tool, excluding copied marketing recursion."""
from pathlib import Path
import hashlib,shutil
root=Path(__file__).resolve().parents[2];source=root/'build/web';target=root/'web/official/creator'
assert (source/'main.dart.js').is_file()
if target.exists():shutil.rmtree(target)
shutil.copytree(source,target,ignore=lambda directory,names:['official'] if Path(directory)==source else [])
main_hash=hashlib.sha256((target/'main.dart.js').read_bytes()).hexdigest()[:16]
bootstrap=target/'flutter_bootstrap.js';s=bootstrap.read_text();assert '"mainJsPath":"main.dart.js"' in s
bootstrap.write_text(s.replace('"mainJsPath":"main.dart.js"',f'"mainJsPath":"main.dart.js?v={main_hash}"'))
boot_hash=hashlib.sha256(bootstrap.read_bytes()).hexdigest()[:16]
p=target/'index.html';s=p.read_text().replace('<script src="maps-loader.js"></script>','').replace('<title>CosCircle</title>','<title>CosCircle 免登入預定圖製作</title>').replace('src="flutter_bootstrap.js"',f'src="flutter_bootstrap.js?v={boot_hash}"');p.write_text(s)
for name in ['maps-loader.js','maps-config.json']:(target/name).unlink(missing_ok=True)
print('Packaged public creator without nested official-site files; versioned bootstrap and entrypoint.')
