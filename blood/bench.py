"""Compare cold CLI launches, keeping compilation and model downloads separate."""
import argparse
import json
import statistics
import subprocess
import time
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("audio", type=Path)
parser.add_argument("--rust", type=Path)
parser.add_argument("--runs", type=int, default=3)
args = parser.parse_args()
commands = {"blood": Path(__file__).parent / "build/fscript"}
if args.rust:
    commands["rust"] = args.rust
rows = {name: [] for name in commands}
for trial in range(args.runs):
    order = list(commands.items())[::1 if trial % 2 == 0 else -1]
    texts = []
    for name, binary in order:
        cmd = [binary, args.audio, "--model", "onnx", "--no-diarization",
               "--json", "--quiet", "--stdout"]
        start = time.perf_counter()
        raw = subprocess.check_output(cmd)
        wall = time.perf_counter() - start
        result = json.loads(raw)
        texts.append([c["text"] for c in result["chunks"]])
        rows[name].append(dict(wall_s=wall, load_s=result["load_seconds"],
                               inference_s=result["transcribe_seconds"],
                               speed=result["audio_seconds"] / wall))
    if len(texts) > 1:
        assert texts[0] == texts[1], "raw chunk text differs"
print(json.dumps(dict(input=args.audio.name, seconds=result["audio_seconds"],
                      device=subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip(),
                      trials=rows, median={k: statistics.median(r["wall_s"] for r in v)
                                          for k, v in rows.items()}), indent=2))
