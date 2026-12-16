"""Check bounded fscript flows. Reuse the pinned, isolated TLC runner."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / ".cursor/skills"
RUNNER = ROOT / "scripts/check-cli-state-machine.sh"


def tlc(spec, config, expected=None):
    result = subprocess.run(["sh", RUNNER, spec, config], text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    output = result.stdout
    if expected:
        if not result.returncode or f"Invariant {expected} is violated." not in output:
            raise RuntimeError(f"Expected violation of {expected}\n{output}")
        return expected
    match = re.search(r"([0-9,]+) distinct states found", output)
    if result.returncode or "No error has been found" not in output or not match:
        raise RuntimeError(output)
    return match[1] + " states"


def check_source(directory, source, binding):
    """Only two reviewed variants are mapped. Every other edit needs a human."""
    name = binding["module"]
    spec = directory / (name + ".tla")
    cfg = directory / (name + ".cfg")
    data = source.read_bytes()
    old = binding["guard"].encode()
    new = binding["mutation"].encode()
    if hashlib.sha256(data).hexdigest() == binding["sha256"] and data.count(old) == 1:
        return tlc(spec, cfg)
    original = any(
        hashlib.sha256(data[:m.start()] + old + data[m.end():]).hexdigest() == binding["sha256"]
        for m in re.finditer(re.escape(new), data)
    )
    if not original:
        raise RuntimeError(f"{binding['source']} changed. Review model correspondence before updating source.json.")
    with tempfile.TemporaryDirectory() as tmp:
        mutant = Path(tmp) / "broken.cfg"
        mutant.write_text(cfg.read_text().replace("GuardPresent = TRUE", "GuardPresent = FALSE"))
        return "violation " + tlc(spec, mutant, name + "Safety")


def verify(directory, mutate):
    binding = json.loads((directory / "source.json").read_text())
    source = ROOT / binding["source"]
    before = check_source(directory, source, binding)
    if before.startswith("violation"):
        raise RuntimeError(before)
    if not mutate:
        return before
    with tempfile.TemporaryDirectory() as tmp:
        scratch = Path(tmp) / source.name
        scratch.write_bytes(source.read_bytes().replace(binding["guard"].encode(),
                                                        binding["mutation"].encode(), 1))
        negative = check_source(directory, scratch, binding)
        if not negative.startswith("violation"):
            raise RuntimeError("mutation survived")
    if check_source(directory, source, binding) != before:
        raise RuntimeError("clean rerun changed")
    return f"{before}, scratch {negative}, clean rerun passed"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*", help="flow names, default all source-bound flows")
    parser.add_argument("--mutate", action="store_true", help="also check each declared source mutation")
    parser.add_argument("--legacy", action="store_true", help="also replay 27 inherited defaults and the wheel name case, expecting three known findings")
    args = parser.parse_args()
    dirs = {p.parent.name.removeprefix("verify-fscript-"): p.parent
            for p in SKILLS.glob("verify-fscript-*/source.json")}
    if not dirs or set(args.names) - dirs.keys():
        parser.error("available: " + ", ".join(sorted(dirs)))
    jobs = [(name, dirs[name]) for name in args.names or sorted(dirs)]
    if args.legacy:
        jobs.extend((str(p.relative_to(SKILLS)), p) for p in sorted(SKILLS.glob("*/*.tla"))
                    if p.parent not in dirs.values())
        jobs.append(("verify-fscript-python-package/Wheel-name.cfg",
                     SKILLS / "verify-fscript-python-package/Wheel.tla"))

    def run(job):
        label, path = job
        try:
            if path.is_dir():
                message = verify(path, args.mutate)
            else:
                finding = {"verify-fscript-rendering/Turns.tla": "TimestampFromFirstSegment",
                           "verify-fscript-benchmark-reporting/ValidationCoverage.tla": "ValidationHasCases",
                           "verify-fscript-python-package/Wheel-name.cfg": "BuiltWheelHasLauncher"}.get(label)
                config = SKILLS / label if label.endswith(".cfg") else path.with_suffix(".cfg")
                message = ("KNOWN VIOLATION " if finding else "") + tlc(path, config, finding)
            print(label, message, flush=True)
            return True
        except (OSError, RuntimeError, ValueError) as error:
            print(label, "ERROR", error, flush=True)
            return False

    with ThreadPoolExecutor(max_workers=3) as pool:
        return int(not all(list(pool.map(run, jobs))))


if __name__ == "__main__":
    raise SystemExit(main())
