"""Fresh-process fscript comparison on a contiguous unified-v2 recording."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import subprocess
import time
import unicodedata
import wave


def words(s):
    return "".join(c for c in s.lower() if not unicodedata.category(c).startswith("P")).split()


def errors(reference, hypothesis):
    row = list(range(len(hypothesis) + 1))
    for i, a in enumerate(reference, 1):
        new = [i]
        for j, b in enumerate(hypothesis, 1):
            new.append(min(row[j]+1, new[-1]+1, row[j-1]+(a != b)))
        row = new
    return row[-1]


def verify(audio, manifest):
    ends = []
    with wave.open(str(audio)) as w:
        assert w.getparams()[:3] == (1, 2, 16000)
        for u in manifest["utterances"]:
            for p in u["parts"]:
                size = p["end_sample"] - p["start_sample"]
                buf = io.BytesIO()
                with wave.open(buf, "wb") as part:
                    part.setparams(w.getparams())
                    part.writeframes(w.readframes(size))
                assert hashlib.sha256(buf.getvalue()).hexdigest() == p["sha256"], p["path"]
                ends.append(w.tell())
        assert w.tell() == w.getnframes() == round(manifest["audio_seconds"] * 16000)
    return ends


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("audio", type=Path)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--binary", type=Path, default=Path("build/fscript"))
    parser.add_argument("--model", choices=["onnx", "whisper-base.en", "whisper-small.en"], default="onnx")
    parser.add_argument("--model-dir", type=Path)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    if args.runs <= 0 or (args.baseline and args.model != "onnx"):
        parser.error("use positive runs and reserve --baseline for ONNX")
    manifest = json.loads(args.manifest.read_text())
    ends = verify(args.audio, manifest)
    reference = words(" ".join(u["text"] for u in manifest["utterances"]))
    assert len(reference) == manifest["reference_words"]
    device = subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip()
    arms = [(args.binary, n) for n in (1, 8)]
    if args.baseline:
        arms.insert(0, (args.baseline, None))
    for trial in range(args.runs):
        shift = trial % len(arms)
        for binary, lanes in arms[shift:] + arms[:shift]:
            cmd = [binary, args.audio, "--model", args.model, "-D", "--json", "--quiet", "--stdout"]
            if lanes:
                cmd.extend(["--lanes", str(lanes)])
            if args.model_dir:
                cmd.extend(["--model-dir", args.model_dir])
            start = time.perf_counter()
            p = subprocess.run(["/usr/bin/time", "-l", *cmd], capture_output=True, text=True)
            wall = time.perf_counter() - start
            if p.returncode:
                raise RuntimeError(p.stderr)
            d = json.loads(p.stdout)
            assert abs(d["audio_seconds"] - manifest["audio_seconds"]) < 1/16000
            assert all(0 <= s["start_s"] <= s["end_s"] <= d["audio_seconds"]+1/16000
                       for s in d["segments"])
            assert d["chunks"][0]["start_s"] == 0
            assert abs(d["chunks"][-1]["end_s"] - d["audio_seconds"]) < 1/16000
            assert d["text"] == " ".join(s["text"] for s in d["segments"])
            batches = [c["batch"] for c in d["chunks"] if "batch" in c]
            if lanes:
                assert len(batches) == d["chunk_count"]
                assert all(1 <= len(b["lane_ends_s"]) <= lanes for b in batches)
                assert all(a["end_s"] == b["start_s"] for a, b in zip(d["chunks"], d["chunks"][1:]))
            if lanes and args.model == "onnx":
                assert [round(t*16000) for b in batches for t in b["lane_ends_s"]] == ends
            hyp = words(d["text"])
            count = errors(reference, hyp)
            row = dict(case=manifest["case"], device=device, model=args.model, lanes=lanes,
                       trial=trial+1, audio_s=d["audio_seconds"], wall_s=wall,
                       load_s=d["load_seconds"], transcribe_s=d["transcribe_seconds"],
                       rtfx=d["audio_seconds"]/wall, reference_words=len(reference),
                       words=len(hyp), errors=count, wer=count/len(reference),
                       text_sha256=hashlib.sha256(d["text"].encode()).hexdigest())
            if batches:
                row["decoder_s"] = sum(b["decoder_seconds"] for b in batches)
                if args.model == "onnx":
                    row["joint_calls"] = sum(b["joint_calls"] for b in batches)
                else:
                    row["warnings"] = [line for line in p.stderr.splitlines() if line.startswith("warning:")]
            print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
