#!/usr/bin/env python3
"""Exercise native compass on an explicitly chosen device, then restore the normal APK."""
import argparse
import json
import os
import re
import shutil
import sys
from pathlib import Path
import subprocess
import time
import uuid

parser=argparse.ArgumentParser()
parser.add_argument('--device', required=True)
parser.add_argument('--restore-apk', required=True)
parser.add_argument('--output', required=True)
args=parser.parse_args()
root=Path(__file__).resolve().parents[2]
output=(root/args.output).resolve()
output.relative_to(root/'build')
output.mkdir(parents=True,exist_ok=True)
restore=(root/args.restore_apk).resolve(strict=True)
if restore.is_relative_to(root/'build/app') or restore==output/'installed-before.apk':
    raise ValueError('Keep the normal restore APK outside Flutter build output paths')
sdk=Path(os.environ.get('ANDROID_SDK_ROOT','/Users/frank/Library/Android/sdk'))
adb=[str(sdk/'platform-tools/adb'),'-s',args.device]
# Refuse a signature mismatch/downgrade before Flutter's installer is involved.
signer=sorted(sdk.glob('build-tools/*/apksigner'))[-1]
aapt=signer.parent/'aapt'
installed_path=subprocess.check_output(adb+['shell','pm','path','com.hikakineame.coscircle'],text=True,timeout=15).splitlines()[0].removeprefix('package:')
installed=output/'installed-before.apk'
subprocess.run(adb+['pull',installed_path,str(installed)],capture_output=True,check=True,timeout=30)
def certificate(apk):
    result=subprocess.check_output([str(signer),'verify','--print-certs',str(apk)],text=True,timeout=30)
    return re.findall(r'certificate SHA-256 digest: ([a-f0-9]+)',result)
if certificate(installed)!=certificate(restore): raise RuntimeError('Signature mismatch; no app was uninstalled or replaced')
badging=subprocess.check_output([str(aapt),'dump','badging',str(restore)],text=True,timeout=15)
restore_version=int(re.search(r"versionCode='(\d+)'",badging).group(1))
package=subprocess.check_output(adb+['shell','dumpsys','package','com.hikakineame.coscircle'],text=True,timeout=15)
installed_version=int(re.search(r'versionCode=(\d+)',package).group(1))
if restore_version<installed_version: raise RuntimeError('Refusing a version downgrade')
files=['app_flutter/compass-probe-stage.txt','app_flutter/compass-probe-result.json']
subprocess.run(adb+['shell','run-as','com.hikakineame.coscircle','rm','-f',*files],capture_output=True,check=True,timeout=15)
sentinel='app_flutter/compass-retain-'+uuid.uuid4().hex
subprocess.run(adb+['shell','run-as','com.hikakineame.coscircle','mkdir',sentinel],capture_output=True,check=True,timeout=15)
# flutter test uninstalls the application on teardown. Drive must explicitly keep it.
command=[str(root.parent/'flutter/bin/flutter'),'drive','--keep-app-running',
 '--driver=test_driver/compass_driver.dart','--target=integration_test/android_compass_test.dart','-d',args.device,
 '--dart-define=API_BASE_URL=https://coscircle.app/api']
first_install=re.search(r'firstInstallTime=([^\n]+)',package).group(1).strip()
stay_on=subprocess.check_output(adb+['shell','settings','get','global','stay_on_while_plugged_in'],text=True,timeout=15).strip()
process=None
backgrounded=False
try:
    subprocess.run(adb+['shell','svc','power','stayon','usb'],capture_output=True,check=True,timeout=15)
    with (output/'device-test.log').open('w') as log:
        process=subprocess.Popen(command,cwd=root,stdout=log,stderr=subprocess.STDOUT)
        deadline=time.monotonic()+360
        while process.poll() is None:
            if time.monotonic()>deadline: raise TimeoutError('Compass test exceeded six minutes')
            state=subprocess.run(adb+['shell','run-as','com.hikakineame.coscircle','cat',files[0]],capture_output=True,text=True,timeout=15).stdout.strip()
            if state=='background-ready' and not backgrounded:
                subprocess.run(adb+['shell','input','keyevent','KEYCODE_HOME'],capture_output=True,check=True,timeout=15)
                time.sleep(1)
                subprocess.run(adb+['shell','am','start','-n','com.hikakineame.coscircle/.MainActivity'],capture_output=True,check=True,timeout=15)
                backgrounded=True
            time.sleep(0.25)
        raw=subprocess.check_output(adb+['shell','run-as','com.hikakineame.coscircle','cat',files[1]],timeout=15,text=True)
        report=json.loads(raw)
        report.update(exitCode=process.returncode,realActivityResume=backgrounded)
        (output/'result.json').write_text(json.dumps(report,ensure_ascii=False,indent=2))
        print(json.dumps(report,ensure_ascii=False),flush=True)
        if process.returncode or not backgrounded or not report.get('resumed'): raise RuntimeError('Compass verification failed')
finally:
    if process is not None and process.poll() is None:
        process.terminate()
        try: process.wait(timeout=10)
        except subprocess.TimeoutExpired: process.kill();process.wait(timeout=5)
    # The drive runner keeps the package; only use replacement installation here.
    setting_command=['delete','global','stay_on_while_plugged_in'] if stay_on=='null' else ['put','global','stay_on_while_plugged_in',stay_on]
    subprocess.run(adb+['shell','settings',*setting_command],capture_output=True,check=True,timeout=15)
    result=subprocess.run(adb+['install','-r',str(restore)],capture_output=True,text=True,timeout=120)
    (output/'restore-install.log').write_text(result.stdout+result.stderr)
    if result.returncode: raise RuntimeError('Restoring normal APK failed; app data was not erased')
    subprocess.run(adb+['shell','run-as','com.hikakineame.coscircle','rm','-f',*files],capture_output=True,check=True,timeout=15)
    subprocess.run(adb+['shell','am','start','-n','com.hikakineame.coscircle/.MainActivity'],capture_output=True,check=True,timeout=15)
    destination=root/'build/app/outputs/flutter-apk/app-debug.apk'
    temporary=destination.with_name('app-debug-restored.apk')
    temporary.unlink(missing_ok=True)
    if sys.platform=='darwin':
        subprocess.run(['cp','-c',str(restore),str(temporary)],check=True)
    else:
        shutil.copy2(restore,temporary)
    temporary.replace(destination)
    installed.unlink(missing_ok=True)
    current_package=subprocess.check_output(adb+['shell','dumpsys','package','com.hikakineame.coscircle'],text=True,timeout=15)
    if re.search(r'firstInstallTime=([^\n]+)',current_package).group(1).strip()!=first_install:
        raise RuntimeError('Unexpected package removal detected; do not reuse this test runner')
    subprocess.run(adb+['shell','run-as','com.hikakineame.coscircle','test','-d',sentinel],capture_output=True,check=True,timeout=15)
    subprocess.run(adb+['shell','run-as','com.hikakineame.coscircle','rmdir',sentinel],capture_output=True,check=True,timeout=15)
    (output/'retention.json').write_text(json.dumps({'firstInstallTimeUnchanged':True,'privateDataSentinelRetained':True,'runner':'drive --keep-app-running'}))
    print('Normal App restored; original installation and private data sentinel retained.',flush=True)
