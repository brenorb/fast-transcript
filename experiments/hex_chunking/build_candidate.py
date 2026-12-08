"""Build a reproducible experimental binary without unrelated working-tree edits."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BASE = 'fe1d0f4a5469b59ec0d0d6f9ec17314e2fa9ca21'


def fingerprint(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def provenance(binary, speaker, patch=None):
    return dict(source_base_commit=BASE, patch_sha256=fingerprint(patch or HERE / 'candidate.patch'),
                binary_sha256=fingerprint(binary), speaker_binary_sha256=fingerprint(speaker),
                adapter_sha256={str(p.relative_to(HERE)): fingerprint(p)
                                for folder in ('shim', 'native') for p in sorted((HERE / folder).glob('*.rs'))},
                rustc=subprocess.check_output(['rustc', '--version'], text=True).strip())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir', type=Path, required=True)
    parser.add_argument('--target-dir', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--speakers-binary', type=Path, required=True)
    parser.add_argument('--patch', type=Path, default=HERE / 'candidate.patch')
    args = parser.parse_args()
    args.source_dir.mkdir(parents=True, exist_ok=False)
    args.output_dir.mkdir(parents=True, exist_ok=False)
    archive = subprocess.check_output(['git', 'archive', BASE], cwd=ROOT)
    with tarfile.open(fileobj=io.BytesIO(archive)) as source:
        source.extractall(args.source_dir, filter='data')
    for name in ('shim', 'vendor', 'native'):
        shutil.copytree(HERE / name, args.source_dir / 'experiments/hex_chunking' / name)
    if args.patch.name == 'hybrid.patch':
        # Preserve the exact baseline implementation for differential checks;
        # omit only its own test module, not any implementation code.
        schedule = (args.source_dir / 'src/meetings/schedule.rs').read_text()
        (args.source_dir / 'src/meetings/canonical_control.rs').write_text(
            schedule.split('#[cfg(test)]\nmod tests {', 1)[0])
    subprocess.run(['git', 'apply', '--unidiff-zero', '--check', str(args.patch.resolve())], cwd=args.source_dir, check=True)
    subprocess.run(['git', 'apply', '--unidiff-zero', str(args.patch.resolve())], cwd=args.source_dir, check=True)
    env = dict(os.environ, CARGO_TARGET_DIR=str(args.target_dir.resolve()))
    subprocess.run(['cargo', 'test', '--locked', '--offline', '--lib', 'meetings::'],
                   cwd=args.source_dir, env=env, check=True)
    subprocess.run(['cargo', 'build', '--release', '--locked', '--offline'],
                   cwd=args.source_dir, env=env, check=True)
    binary = args.output_dir / 'fscript'
    speaker = args.output_dir / 'FastTranscriptSpeakers'
    shutil.copy2(args.target_dir / 'release/fscript', binary)
    shutil.copy2(args.speakers_binary, speaker)
    (args.output_dir / 'provenance.json').write_text(json.dumps(provenance(binary, speaker, args.patch), indent=2) + '\n')
    print(binary.resolve())


if __name__ == '__main__':
    main()
