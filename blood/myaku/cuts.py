"""Time the actual pause search on native Blood with PCM already in memory."""

import hashlib
import json
import statistics
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

MAIN = """
pub fn main() -> u8 {
    provide { std.sys.Host } {
        let pcm = std.sys.Fs.read("input.pcm") catch { std.sys.IoError { .. } => return 1 }
        for i in 0u64..101 {
            let first = lane_cuts(pcm,8)
            let at = first[first.len()-1]
            let count = 0u64
            let start = std.sys.Clock.now()
            while at < pcm.len() {
                let cuts = lane_cuts(pcm[at..pcm.len()],8)
                at += cuts[cuts.len()-1]
                count += 1
            }
            let ns = std.sys.Clock.now()-start
            std.sys.Stdio.write_out("$i $at $count $ns\\n") ?? ()
        }
        0
    }
}
"""


def main():
    with tempfile.TemporaryDirectory() as dirname:
        tmp = Path(dirname)
        src = Path("lanes.blood").read_text().split("priv fn fill_audio(")[0]
        (tmp / "cuts.blood").write_text(src + MAIN)
        (tmp / "package.blood").write_text(
            'Package { name: "fscript", entry: "fscript.main" }\n'
        )
        subprocess.run(
            ["blood", "build", "--release", "-o", "cuts"],
            cwd=tmp,
            check=True,
            stdout=sys.stderr,
        )
        for path in map(Path, sys.argv[1:]):
            with wave.open(str(path)) as f:
                assert f.getparams()[:3] == (1, 2, 16000)
                pcm = f.readframes(f.getnframes())
            (tmp / "input.pcm").write_bytes(pcm)
            lines = subprocess.check_output(["./cuts"], cwd=tmp, text=True).splitlines()
            samples = []
            for i, line in enumerate(lines):
                index, end, batches, ns = map(int, line.split())
                assert i == index and end == len(pcm)
                if i:
                    samples.append(ns)
            assert len(samples) == 100
            print(
                json.dumps(
                    {
                        "case": path.stem,
                        "audio_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                        "prefetches": batches,
                        "median_ms": statistics.median(samples) / 1e6,
                        "samples_ns": samples,
                    }
                )
            )


if __name__ == "__main__":
    main()
