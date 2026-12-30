"""Stage a Linux Ultra-only package from the actual Blood CLI sources."""

import shutil
import sys
from pathlib import Path

source, dest = map(Path, sys.argv[1:])
dest.mkdir(exist_ok=True)
for f in source.glob("*.blood"):
    shutil.copyfile(f, dest / f.name)

# This experiment only uses the Ultra worker. Reject ONNX, whose native
# bundle in this checkout targets macOS.
decoder = dest / "decoder.blood"
text = decoder.read_text()
text = text[: text.index("priv struct Problem")].replace("extern service", "service")
for symbol in ("close", "load", "encode", "step"):
    text = text.replace(f' = "ft_{symbol}"', "")
text += """priv layer Disabled: Graphs {
    fn close() {}
    fn load(path: [u8]) -> i64 { let _ = path; -1 }
    fn encode(pcm: [u8], lane: u64) -> i64 { let _ = (pcm,lane); -1 }
    fn step(frames: [u64], previous: [i32], accepted: [u8], mut scores: [f32]) -> i64 {
        let _ = (frames,previous,accepted,scores.len())
        -1
    }
}

""" + decoder.read_text()[decoder.read_text().index("priv struct Problem") :]
decoder.write_text(text)
main = dest / "main.blood"
text = main.read_text().replace("std.sys.Host, Graphs,", "std.sys.Host, Disabled,")
marker = "                run(o,mut seq)?"
assert text.count(marker) == 1
main.write_text(
    text.replace(
        marker,
        marker
        + """
                let stats = std.tasks.runtime_stats()
                std.sys.Stdio.eprintln("MYAKU ${std.tasks.layer()} ${stats.forks} ${stats.trapped} ${stats.alive}")""",
    )
)

# Blood 0.0.19 needs a typed range start in the original quiet-cut test.
lanes = dest / "lanes.blood"
lanes.write_text(
    lanes.read_text().replace(
        "27*32000-3200..27*32000+3200", "27u64*32000-3200..27u64*32000+3200"
    )
)
