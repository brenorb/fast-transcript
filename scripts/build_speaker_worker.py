#!/usr/bin/env python3
"""Build the private speaker worker once for app, CLI archives and macOS wheels."""
import argparse
from pathlib import Path
import platform
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def build(configuration='release'):
    if platform.system() != 'Darwin':
        raise RuntimeError('The native speaker worker requires macOS')
    arguments = ['swift', 'build', '--package-path', str(ROOT / 'speakers'),
                 '--scratch-path', str(ROOT / 'target/speakers-build'),
                 '--configuration', configuration, '--product', 'FastTranscriptSpeakers']
    subprocess.run(arguments, check=True, stdout=sys.stderr)
    directory = Path(subprocess.check_output(arguments + ['--show-bin-path'], text=True).strip())
    binary = directory / 'FastTranscriptSpeakers'
    version = subprocess.check_output([str(binary), '--version'], text=True).strip()
    if version != 'FastTranscriptSpeakers protocol 1':
        raise RuntimeError('Speaker worker does not match the shared CLI protocol')
    return binary


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--configuration', choices=['debug', 'release'], default='release')
    print(build(parser.parse_args().configuration))
