#!/usr/bin/env python3
"""Collect only Maps-relevant app logs and device/build facts; never account data or GPS."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import subprocess

PACKAGE = 'com.hikakineame.coscircle'


def redact(text):
    text = re.sub(r'AIza[A-Za-z0-9_-]{35}', '[redacted-api-key]', text)
    text = re.sub(r'(?i)Bearer\s+\S+', 'Bearer [redacted]', text)
    text = re.sub(r'https?://[^\s]+', '[redacted-url]', text)
    text = re.sub(r'-?\d{1,3}\.\d+', '[redacted-decimal]', text)
    return text


def collect(adb):
    def call(*arguments):
        result = subprocess.run(adb + list(arguments), capture_output=True, text=True, timeout=20)
        if result.returncode:
            raise RuntimeError('ADB request failed; verify the selected device is unlocked and authorized')
        return result.stdout.strip()

    def package_version(package):
        details = call('shell', 'dumpsys', 'package', package)
        name = re.search(r'\bversionName=(\S+)', details)
        code = re.search(r'\bversionCode=(\d+)', details)
        return details, {'name': name.group(1) if name else None, 'code': code.group(1) if code else None}

    pid = call('shell', 'pidof', PACKAGE).split()[0]
    if not pid.isdigit():
        raise RuntimeError('Open CosCircle on the onsite page first')
    details, app_version = package_version(PACKAGE)
    _, services_version = package_version('com.google.android.gms')
    permissions = {}
    for permission in ('FINE', 'COARSE'):
        match = re.search(r'android\.permission\.ACCESS_' + permission + r'_LOCATION: granted=(true|false)', details)
        permissions[permission.lower()] = match.group(1) == 'true' if match else None
    logs = call('logcat', '-d', '--pid=' + pid, '-t', '1000')
    patterns = re.compile(r'Google Maps Android API|GoogleMaps|MapsInitializer|GoogleApiManager|ImageReaderSurfaceProducer|SurfaceProducer|BufferQueue|\[map-probe\]|impeller', re.I)
    sensitive = re.compile(r'latitude|longitude|lat/lng|latlng|coordinate|position|token|email|account', re.I)
    selected = [redact(line) for line in logs.splitlines()
                if patterns.search(line) and not sensitive.search(line)][-120:]
    return {
        'capturedAtUtc': datetime.now(timezone.utc).isoformat(),
        'brand': call('shell', 'getprop', 'ro.product.manufacturer'),
        'model': call('shell', 'getprop', 'ro.product.model'),
        'android': call('shell', 'getprop', 'ro.build.version.release'),
        'androidApi': call('shell', 'getprop', 'ro.build.version.sdk'),
        'appVersion': app_version,
        'googlePlayServicesVersion': services_version,
        'runtimeLocationPermissionEntries': permissions,
        'permissionEntryNote': 'null means no explicit entry found; it does not mean permission granted',
        'globalLocationMode': call('shell', 'settings', 'get', 'secure', 'location_mode'),
        'mapLogs': selected,
        'note': 'Logs are diagnostic evidence, not a confirmed root cause. No account, exact position, Android ID or serial is collected.',
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', required=True)
    parser.add_argument('--adb', default='/Users/frank/Library/Android/sdk/platform-tools/adb')
    args = parser.parse_args()
    output = Path(args.output).resolve()
    root = Path(__file__).resolve().parents[2]
    output.relative_to(root / 'build')
    report = collect([args.adb, '-s', args.device])
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    output.chmod(0o600)
    print('Saved redacted Maps diagnostics: ' + str(output))


if __name__ == '__main__':
    main()
