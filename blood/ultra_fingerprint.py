"""Compare local Ultra Q4 tensors independent of safetensors serialization."""

import hashlib
import json
import sys
from pathlib import Path


def digest(path):
    with path.open("rb") as f:
        size = int.from_bytes(f.read(8), "little")
        if not 0 < size <= 2**20:
            raise ValueError("invalid header")
        meta = json.loads(f.read(size))
        meta.pop("__metadata__", None)
        if "position" not in meta:
            raise ValueError("expected Ultra Q4 position tensor")
        records = []
        end = f.seek(0, 2) - 8 - size
        offset = 0
        for a, b in sorted(item["data_offsets"] for item in meta.values()):
            if not a == offset < b <= end:
                raise ValueError("invalid tensor offsets")
            offset = b
        if offset != end:
            raise ValueError("incomplete tensor coverage")
        for name in sorted(meta):
            entry = meta[name]
            a, b = entry["data_offsets"]
            f.seek(8 + size + a)
            value = hashlib.sha256(f.read(b - a)).hexdigest()
            records.append([name, entry["dtype"], entry["shape"], value])

    def fingerprint(rows):
        return hashlib.sha256(
            json.dumps(rows, separators=(",", ":")).encode("utf-8")
        ).hexdigest()

    return {
        "count": len(records),
        "all": fingerprint(records),
        "without_position": fingerprint([r for r in records if r[0] != "position"]),
        "position": next(r[3] for r in records if r[0] == "position"),
    }


if __name__ == "__main__":
    print(json.dumps(digest(Path(sys.argv[1])), indent=2))
