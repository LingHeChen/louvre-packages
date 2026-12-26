#!/usr/bin/env python3
"""Type-check implementations and consumer definitions using the installed SDK."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLI = os.environ.get("LOUVRE", "louvre")
ANALYZER = os.environ.get("LUAU_ANALYZE", "luau-analyze")


def check():
    with tempfile.TemporaryDirectory(prefix="louvre-types-") as directory:
        temp = Path(directory)
        subprocess.run([CLI, "sdk", str(temp)], check=True)
        files = []
        libraries = [*ROOT.glob("packages/*/package.toml"), *ROOT.glob("extensions/*/package/package.toml")]
        for manifest in sorted(libraries):
            pkg = manifest.parent
            for source in [pkg / "types.luau", *sorted(pkg.glob("src/**/*.luau"))]:
                text = source.read_text(encoding="utf-8")
                if not text.startswith("--!strict\n"):
                    raise ValueError(f"{source} needs strict type checking")
                # Match louvre check --types. Globals are implicit at runtime.
                for name in ("async", "await"):
                    if re.search(r"\b" + name + r"\b", text):
                        text = text.replace("--!strict\n",
                            f'--!strict\nlocal {name}=require("@sdk/globals").{name};local _={name};', 1)
                path = source.relative_to(ROOT)
                (temp / path).parent.mkdir(parents=True, exist_ok=True)
                (temp / path).write_text(text, encoding="utf-8")
                files.append(str(path))
        subprocess.run([ANALYZER, *files], cwd=temp, check=True)
        print(f"Checked {len(files)} Luau implementation and type files")


if __name__ == "__main__":
    check()
