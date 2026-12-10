#!/usr/bin/env python3
"""Run the real Maps fixture on an emulator, capture SDK/UI images, exercise Activity resume."""
import argparse
from collections import Counter
from io import BytesIO
import json
import os
from pathlib import Path
import subprocess
import time
from PIL import Image

parser = argparse.ArgumentParser()
parser.add_argument('--device', required=True)
parser.add_argument('--output', required=True)
parser.add_argument('--hybrid', action='store_true')
parser.add_argument('--themes', action='store_true', help='Exercise all three themes and pixel markers')
args = parser.parse_args()
if not args.device.startswith('emulator-'):
    parser.error('Use a dedicated emulator; this runner installs a test entry point.')
root = Path(__file__).resolve().parents[2]
sdk = Path(os.environ.get('ANDROID_SDK_ROOT', '/Users/frank/Library/Android/sdk'))
adb = [str(sdk / 'platform-tools/adb'), '-s', args.device]
output = (root / args.output).resolve()
output.relative_to(root / 'build')
output.mkdir(parents=True, exist_ok=True)
command = [str(root.parent / 'flutter/bin/flutter'), 'test',
           'integration_test/onsite_map_render_test.dart', '-d', args.device,
           '--dart-define=API_BASE_URL=https://coscircle.app/api',
           '--dart-define=MAP_PROBE_HYBRID=' + str(args.hybrid).lower(),
           '--dart-define=MAP_PROBE_THEMES=' + str(args.themes).lower(),
           '--reporter', 'expanded']
# A previous run's stage file must never count as evidence for this run.
subprocess.run(adb + ['shell', 'run-as', 'com.hikakineame.coscircle', 'rm', '-f',
                      'app_flutter/map-probe-stage.txt'], capture_output=True, timeout=15)
expected_stages = {'initial', 'tab-return', 'resume'} | ({'cool', 'daylight'} if args.themes else set())
captured = set()
screen_stats = {}
backgrounded = False

with (output / 'run.log').open('w') as log:
    process = subprocess.Popen(command, cwd=root, stdout=log, stderr=subprocess.STDOUT)
    try:
        deadline = time.monotonic() + 480
        while process.poll() is None and time.monotonic() < deadline:
            state = subprocess.run(adb + ['shell', 'run-as', 'com.hikakineame.coscircle',
                                         'cat', 'app_flutter/map-probe-stage.txt'],
                                   capture_output=True, text=True, timeout=15).stdout.strip()
            if state in expected_stages and state not in captured:
                screen = subprocess.check_output(adb + ['exec-out', 'screencap', '-p'], timeout=15)
                native = subprocess.check_output(adb + ['exec-out', 'run-as', 'com.hikakineame.coscircle',
                                                        'cat', f'app_flutter/map-probe-{state}.png'], timeout=15)
                (output / f'composed-{state}.png').write_bytes(screen)
                (output / f'native-{state}.png').write_bytes(native)
                with Image.open(BytesIO(screen)) as image:
                    width, height = image.size
                    rgb = image.convert('RGB').crop((width//4, height//4, width*3//4, height*3//5))
                    pixels = rgb.resize((128,128), Image.Resampling.NEAREST).tobytes()
                    colors = Counter((pixels[i]>>4, pixels[i+1]>>4, pixels[i+2]>>4)
                                     for i in range(0,len(pixels),3))
                    screen_stats[state] = {'colorBins':len(colors),
                                           'dominantFraction':max(colors.values())/sum(colors.values())}
                captured.add(state)
                print('Captured ' + state, flush=True)
            if state == 'background-ready' and not backgrounded:
                backgrounded = True
                subprocess.run(adb + ['shell', 'input', 'keyevent', 'KEYCODE_HOME'], check=True, timeout=15)
                time.sleep(2)
                subprocess.run(adb + ['shell', 'am', 'start', '-n', 'com.hikakineame.coscircle/.MainActivity'],
                               check=True, stdout=subprocess.DEVNULL, timeout=20)
                print('Activity backgrounded and restored', flush=True)
            time.sleep(.5)
        if process.poll() is None:
            raise TimeoutError('Native map test did not finish within eight minutes')
        result = {'hybrid':args.hybrid,'exitCode':process.returncode,
                  'captured':sorted(captured),'realActivityResume':backgrounded,
                  'screenStats':screen_stats,
                  'screensNotBlank':len(screen_stats)==len(expected_stages) and all(v['dominantFraction']<.98 for v in screen_stats.values())}
        (output / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
        print(json.dumps(result), flush=True)
        if process.returncode or captured != expected_stages or not backgrounded or not result['screensNotBlank']:
            raise SystemExit(1)
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
