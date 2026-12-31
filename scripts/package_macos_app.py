#!/usr/bin/env python3
"""Build, verify, and archive Fast Transcript with its matching CLI.

Default: an explicitly named developer archive. A notarized distribution additionally
requires an existing Developer ID identity and notarytool keychain profile.
"""
import argparse
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

from macos_bundle import check_bundle, run, sha256

ROOT = Path(__file__).resolve().parents[1]


def source_state(root):
    try:
        revision = run(['git', '-C', root, 'rev-parse', 'HEAD'], text=True).stdout.strip()
        dirty = bool(run(['git', '-C', root, 'status', '--porcelain'], text=True).stdout.strip())
        return dict(revision=revision, dirty=dirty)
    except subprocess.CalledProcessError:
        return dict(revision=None, dirty=None)


def archive(app, destination):
    run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', app, destination])


def notarize(app, submission, profile, *, execute=run, assessment="execute"):
    response = execute(['xcrun', 'notarytool', 'submit', submission, '--keychain-profile', profile,
                        '--wait', '--timeout', '20m', '--output-format', 'json'], text=True)
    receipt = json.loads(response.stdout)
    if receipt.get('status') != 'Accepted' or not receipt.get('id'):
        raise ValueError(f"Notarization was not accepted (submission {receipt.get('id', 'unknown')}, status {receipt.get('status', 'unknown')}); no distribution archive was produced")
    execute(['xcrun', 'stapler', 'staple', app])
    execute(['xcrun', 'stapler', 'validate', app])
    extra = ["--context", "context:primary-signature"] if assessment == "open" else []
    execute(['spctl', '--assess', '--type', assessment, *extra, '--verbose=4', app])
    return dict(id=receipt['id'], status=receipt['status'])


def disk_image(app, scratch, destination, identity=None, profile=None):
    source = scratch / "volume"
    source.mkdir()
    run(["ditto", app, source / app.name])
    (source / "Applications").symlink_to("/Applications")
    (source / "Getting started.txt").write_text(
        "Fast Transcript for Mac\n\n"
        "Quit Fast Transcript before updating. Drag Fast Transcript into Applications. "
        "Open it there, then eject this disk. Your library stays in Application Support.\n\n"
        "Start with Transcribe to choose an audio file. The first use of a speech model "
        "can require a download. Meetings use the microphone and Mac audio. "
        "Grant access when prompted and let participants know before recording.\n\n"
        "Hold Control-Shift-Space to dictate. Use Command-K to search. "
        "Agent features may share text with your chosen provider. "
        "Check for updates from the Fast Transcript menu.\n", encoding="utf-8")
    run(["hdiutil", "create", "-quiet", "-fs", "HFS+", "-format", "UDZO", "-volname",
         "Fast Transcript", "-srcfolder", source, destination])
    receipt = None
    if profile:
        run(["codesign", "--sign", identity, "--timestamp", destination])
        receipt = notarize(destination, destination, profile, assessment="open")
    run(["hdiutil", "verify", "-quiet", destination])
    mount = scratch / "mounted"
    mount.mkdir()
    run(["hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, destination])
    try:
        if os.readlink(mount / "Applications") != "/Applications":
            raise ValueError("Installer destination is not Applications")
        if check_bundle(mount / app.name, ROOT) != check_bundle(app, ROOT):
            raise ValueError("Mounted disk image differs from the validated app")
    finally:
        run(["hdiutil", "detach", "-quiet", mount])
    checksum = sha256(destination)
    destination.with_suffix(".dmg.sha256").write_text(f"{checksum}  {destination.name}\n")
    return dict(filename=destination.name, sha256=checksum, notarization=receipt)


def package(args):
    if platform.system() != 'Darwin':
        raise ValueError('macOS app packaging requires macOS and Xcode developer tools')
    if args.notary_profile and args.sign_identity == '-':
        raise ValueError('--notary-profile requires --sign-identity with an existing Developer ID Application certificate')
    if args.notary_profile and args.debug:
        raise ValueError('notarized distribution requires a release build; omit --debug')
    if args.local_identity:
        if args.sign_identity != '-' or args.notary_profile:
            raise ValueError("A local identity cannot be combined with a release identity or notarization")
        pin = Path.home() / "Library/Application Support/fast-transcript/local-signing-identity"
        if not pin.is_file() or pin.is_symlink():
            raise ValueError("Missing pinned local identity")
    source = source_state(ROOT)
    output = args.output_dir.absolute()
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.fscript-package-', dir=output) as temporary:
        scratch = Path(temporary)
        app = scratch / 'Fast Transcript.app'
        command = ['bash', ROOT / 'scripts/build_macos_app.sh', '--output', app]
        if not args.local_identity:
            command.extend(['--sign-identity', args.sign_identity])
        if args.debug:
            command.append('--debug')
        if args.hardened_runtime:
            command.append('--hardened-runtime')
        # Build diagnostics stay on stderr; successful stdout is one artifact path.
        env = dict(os.environ)
        if args.local_identity:
            env.pop("FSCRIPT_SIGNING_IDENTITY", None)
        subprocess.run(list(map(str, command)), env=env, stdin=subprocess.DEVNULL, stdout=sys.stderr, check=True)
        info = check_bundle(app, ROOT, require_hardened=args.hardened_runtime or args.sign_identity != '-')
        if args.local_identity and not all(r['signature']['kind'] == 'certificate' for r in info['executables']):
            raise ValueError('Missing local certificate signature')
        notarization = None
        if args.notary_profile:
            if not all(record['signature']['developer_id'] for record in info['executables']):
                raise ValueError('notarization requires Developer ID Application signatures on app and CLI')
            submission = scratch / 'submission.zip'
            archive(app, submission)
            notarization = notarize(app, submission, args.notary_profile)
            # Stapling changes the bundle; inspect the final delivered code again.
            info = check_bundle(app, ROOT, require_hardened=True)
        kind = 'distribution' if notarization else 'developer'
        suffix = '' if notarization else '-developer'
        stem = f"fast-transcript-{info['app_version']}-macos-{info['architecture']}{suffix}"
        destination = output / stem
        if destination.exists():
            raise ValueError(f'artifact already exists: {destination}; choose another --output-dir or a new version')
        staged = scratch / 'artifact'
        staged.mkdir()
        zipped = staged / (stem + '.zip')
        archive(app, zipped)
        # Validate the delivered archive, not merely the source build directory.
        extracted = scratch / 'roundtrip'
        run(['ditto', '-x', '-k', zipped, extracted])
        recovered = check_bundle(extracted / app.name, ROOT,
                                 require_hardened=args.hardened_runtime or args.sign_identity != '-')
        if recovered != info:
            raise ValueError('Archive roundtrip changed app metadata, signatures, or executable bytes')
        checksum = sha256(zipped)
        (staged / (zipped.name + '.sha256')).write_text(f'{checksum}  {zipped.name}\n')
        manifest = dict(version=1, kind=kind, configuration='debug' if args.debug else 'release',
                        source=source, app=info, archive=dict(filename=zipped.name, sha256=checksum),
                        notarization=notarization)
        if args.disk_image:
            manifest["disk_image"] = disk_image(app, scratch, staged / (stem + ".dmg"),
                                                 args.sign_identity, args.notary_profile)
        (staged / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
        os.rename(staged, destination)
    return destination


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output-dir', type=Path, default=ROOT / 'dist-macos', help='Artifact parent directory (default: dist-macos)')
    parser.add_argument('--disk-image', action='store_true', help='Also make and verify a drag-to-Applications installer')
    parser.add_argument('--local-identity', action='store_true', help='Require the pinned development certificate for a local update')
    parser.add_argument('--debug', action='store_true', help='Build a development debug app instead of release')
    parser.add_argument('--sign-identity', default=os.environ.get('FSCRIPT_SIGNING_IDENTITY', '-'),
                        help='Existing codesign identity; default is ad-hoc (-), or FSCRIPT_SIGNING_IDENTITY')
    parser.add_argument('--hardened-runtime', action='store_true', help='Also test hardened runtime with an ad-hoc development identity; certificate signing enables it automatically')
    parser.add_argument('--notary-profile', default=os.environ.get('FSCRIPT_NOTARY_PROFILE'),
                        help='Existing notarytool keychain profile; submit, staple, assess, then archive')
    args = parser.parse_args(argv)
    try:
        artifact = package(args)
    except (ValueError, OSError, subprocess.CalledProcessError, json.JSONDecodeError) as error:
        parser.exit(1, f'error: {error}\n')
    print(artifact)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
