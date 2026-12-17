#!/usr/bin/env python3
"""Read approved, non-test event cards from production. Never fetch sources locally."""
from pathlib import Path
import json, subprocess, tarfile, tempfile
from PIL import Image
ROOT=Path(__file__).resolve().parents[2]
GCLOUD=['--zone','us-west1-b','--project','cos-circle','--account','idick7069@gmail.com']
with tempfile.TemporaryDirectory() as tmp:
    archive=Path(tmp)/'events.tar.gz'
    remote="sudo bash -c 'set -a; source /etc/coscircle/api.env; set +a; node --input-type=module'"
    result=subprocess.run(['gcloud','compute','ssh','coscircle-free-vm',*GCLOUD,'--command',remote],input=(Path(__file__).with_name('export-public-events.mjs')).read_text(),capture_output=True,text=True,check=True)
    subprocess.run(['gcloud','compute','scp','coscircle-free-vm:/tmp/coscircle-official-events.tar.gz',str(archive),*GCLOUD],check=True)
    with tarfile.open(archive) as bundle:bundle.extractall(tmp,filter='data')
    data=json.loads((Path(tmp)/'events.json').read_text())
    assets=ROOT/'web/official/assets/events-preview';assets.mkdir(exist_ok=True)
    for event in data['events']:
        original=event['imageUrl'];image=Image.open(Path(tmp)/f"{int(event['id'])}.image").convert('RGB');image.thumbnail((600,600))
        image.save(assets/f"{int(event['id'])}.webp",quality=84,method=6)
        event['sourceImageUrl']=original;event['imageUrl']=f"/official/assets/events-preview/{int(event['id'])}.webp"
    (ROOT/'web/official/events-preview.json').write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
    print(f"Published snapshot: {len(data['events'])} public event cards; no DB changes.")
subprocess.run(['python3',str(Path(__file__).with_name('render-event-cards.py'))],check=True)
