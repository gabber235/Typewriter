"""Embed the example realm the Kotlin writer made from the real definitions as Dart."""
import argparse
import base64
import gzip
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("directory", type=Path)
args = parser.parse_args()
target = Path(__file__).resolve().parents[1] / "lib/src/authoring/example_realm_data.dart"
lines = [
    "/// The example realm as its Realm sent it, as gzip in Base64: written from the Kotlin definitions",
    "/// by `cargo xtask generate` (generator example-realm); never edit or commit it.",
    "library;",
    "",
]
for name, file_name in [
    ("exampleRealmCatalog", "catalog.bin"),
    ("exampleRealmState", "state.bin"),
    ("exampleRealmLargeState", "large-state.bin"),
    ("exampleRealmValuesState", "values-state.bin"),
    ("exampleRealmTroubledState", "troubled-state.bin"),
    ("exampleRealmTroubledReview", "troubled-review.bin"),
    ("exampleRealmStarts", "starts.bin"),
    ("exampleRealmAnswers", "answers.json"),
    ("exampleRealmSources", "sources.json"),
    ("exampleRealmConformanceCatalog", "conformance-catalog.bin"),
    ("exampleRealmConformanceState", "conformance-state.bin"),
    ("exampleRealmConformanceStarts", "conformance-starts.bin"),
    ("exampleRealmConformanceAnswers", "conformance-answers.json"),
    ("exampleRealmConformanceSources", "conformance-sources.json"),
]:
    # Every test compiles and loads this file, so its size is time for each of them.
    content = gzip.compress((args.directory / file_name).read_bytes(), 9, mtime=0)
    data = base64.b64encode(content).decode()
    lines += [f"const {name} =", f'    "{data}";', ""]
target.write_text("\n".join(lines))
