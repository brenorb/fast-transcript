"""Validate native CLI metadata without opening devices or requesting access."""
import plistlib
import re
import subprocess


def deployment_target(binary, commands=None):
    commands = commands if commands is not None else subprocess.check_output(['otool', '-l', str(binary)], text=True)
    deployment = re.search(r'\bminos ([0-9.]+)', commands)
    if not deployment:
        raise ValueError(f'Mach-O deployment target is missing: {binary}')
    return deployment[1]


def wheel_platform(binaries):
    versions = [tuple(map(int, deployment_target(binary).split('.'))) for binary in binaries]
    architectures = [subprocess.check_output(['lipo', '-archs', str(binary)], text=True).split() for binary in binaries]
    if not architectures or len(architectures[0]) != 1 or any(a != architectures[0] for a in architectures):
        raise ValueError('Wheel native binaries must share one architecture')
    major, *rest = max(versions)
    minor = rest[0] if rest else 0
    # packaging.tags.mac_platforms only emits major_0 tags for macOS >= 11.
    # Round up rather than advertise compatibility below a native point release.
    if major >= 11:
        major += int(any(rest))
        minor = 0
    return f'macosx_{major}_{minor}_{architectures[0][0]}'


def check_cli_permissions(binary, template):
    commands = subprocess.check_output(['otool', '-l', str(binary)], text=True)
    sections = re.findall(r'sectname __info_plist\s+segname __TEXT\s+addr \S+\s+size (0x[0-9a-fA-F]+)\s+offset ([0-9]+)', commands)
    if len(sections) != 1:
        raise AssertionError('Expected one embedded Info.plist in the native CLI test binary')
    deployment = deployment_target(binary, commands)
    if tuple(map(int, deployment.split('.')[:2])) < (14, 2):
        raise AssertionError('CLI deployment target must match its macOS 14.2 Core Audio imports')
    size, offset = sections[0]
    with binary.open('rb') as source:
        source.seek(int(offset))
        info = plistlib.loads(source.read(int(size, 16)))
    version = subprocess.check_output([str(binary), '--version'], text=True).strip().split()[1]
    expected = plistlib.loads(template.read_bytes())
    for key in ('NSMicrophoneUsageDescription', 'NSAudioCaptureUsageDescription', 'NSCalendarsFullAccessUsageDescription', 'CFBundleIdentifier'):
        if not info.get(key) or info[key] != expected[key]:
            raise AssertionError(f'CLI metadata does not match the shared template: {key}')
    if info.get('CFBundleVersion') != version or info.get('CFBundleShortVersionString') != version:
        raise AssertionError('CLI embedded metadata does not match its executable version')
    return deployment
