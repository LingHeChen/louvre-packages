#!/usr/bin/env python3
"""Regenerate third-party notices embedded in source and binary packages."""
import argparse
from collections import defaultdict
from functools import cache
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
TRIPLES = ("aarch64-apple-darwin", "x86_64-apple-darwin", "x86_64-pc-windows-gnu",
           "x86_64-pc-windows-msvc", "x86_64-unknown-linux-gnu")


def cargo(*args):
    return subprocess.check_output(["cargo", *args], encoding="utf-8", cwd=ROOT)


@cache
def packages(triple):
    data = json.loads(cargo("metadata", "--format-version", "1", "--locked", "--filter-platform", triple))
    return {(item["name"], "v" + item["version"]): item for item in data["packages"]}


def notices(name):
    included = {}
    for target in TRIPLES:
        index = packages(target)
        tree = cargo("tree", "--target", target, "--locked", "-p", "louvre-" + name,
                     "--prefix", "none", "--edges", "normal,build", "--format", "{p}")
        for line in tree.splitlines():
            key = tuple(line.split()[:2])
            item = index[key]
            if item["source"] or item["name"] == "qingban-sheet":
                included[key] = item

    output = [(ROOT / "LICENSE").read_text(encoding="utf-8").strip(), "",
              "Third-party notices for louvre-" + name,
              "Includes the dependencies of the macOS, Linux and Windows builds.",
              "Each dependency retains the terms listed with its own source.", ""]
    texts = {}
    credits = defaultdict(list)
    for key, item in sorted(included.items()):
        folder = Path(item["manifest_path"]).parent
        files = {f for f in folder.iterdir() if f.is_file() and
                 f.name.lower().startswith(("license", "licence", "copying", "copyright", "notice"))}
        if item["license_file"]:
            files.add((folder / item["license_file"]).resolve())
        refs = []
        for f in sorted(files):
            text = f.read_text(encoding="utf-8", errors="strict").strip()
            if not text:
                continue
            ref = texts.setdefault(text, len(texts)+1)
            refs.append(str(ref))
            credits[ref].append(key[0])
        if not refs:
            raise RuntimeError(f"Missing license text for {key}")
        url = item["repository"] or f"https://crates.io/crates/{key[0]}/{item['version']}"
        if key[0] == "louvre-native":
            # This SDK is a pinned Git dependency, not a crates.io release.
            revision = item["source"].split("#", 1)[1]
            url = f"https://github.com/LingHeChen/louvre-ui/tree/{revision}/crates/native-sdk"
        if key[0] == "qingban-sheet":
            url = "https://github.com/LingHeChen/qingban/tree/7d1843dab07bd9d4745a122fa0c11abae9789a09/engine"
        output.append(f"{' '.join(key)} | {item['license'] or 'see license file'} | {url} | {', '.join(refs)}")
    for text, ref in texts.items():
        output.extend(["", f"[{ref}] " + ", ".join(credits[ref]), "", text])
    blob = ("\n".join(output) + "\n").encode("utf8")
    if len(blob) > (512 << 10):
        raise RuntimeError(f"license too large for {name}")
    return blob


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for package in sorted(ROOT.glob("extensions/*/package/package.toml")):
        name = package.parent.parent.name
        data = notices(name)
        license_file = package.with_name("LICENSE")
        if args.check:
            if license_file.read_bytes() != data:
                raise SystemExit(f"{name} notices have changed")
        else:
            license_file.write_bytes(data)
        print(f"{name:12}{len(data):9,} bytes of license notices")
