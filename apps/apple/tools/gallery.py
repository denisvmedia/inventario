"""Extract the named XCUITest pictures, checking them against the Android gallery."""

import json
from pathlib import Path
import re
import shutil
import struct
import sys


REFERENCE = Path(__file__).resolve().parents[2] / "android/screenshots/README.md"
ATTACHMENT = re.compile(r"gallery-(\d{2}-[a-z0-9-]+)_\d+_[0-9A-Fa-f-]{36}\.png")


def scenes(folder):
    pattern = rf"\({re.escape(folder)}/(\d{{2}}-[a-z0-9-]+)\.webp\)"
    names = set(re.findall(pattern, REFERENCE.read_text(encoding="utf-8")))
    if len(names) != 29:
        raise ValueError(f"{folder} has {len(names)} reference scenes, expected 29")
    return names


def check_picture(source, landscape):
    with source.open("rb") as picture:
        header = picture.read(24)
    if len(header) != 24 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise ValueError(f"Invalid PNG attachment {source.name}")
    width, height = struct.unpack(">II", header[16:24])
    if not width or not height or width == height or (width > height) != landscape:
        raise ValueError(f"Unexpected size {width} × {height} in {source.name}")


def export(output, directories):
    expected = scenes(output.name)
    files = {}
    for directory in directories:
        manifest = json.loads((directory / "manifest.json").read_text(encoding="utf-8"))
        for test in manifest:
            for attachment in test["attachments"]:
                match = ATTACHMENT.fullmatch(attachment.get("suggestedHumanReadableName") or "")
                if not match:
                    continue
                name = match[1]
                if name in files:
                    raise ValueError(f"Duplicate scene {name}")
                path = directory / attachment["exportedFileName"]
                if path.resolve().parent != directory.resolve():
                    raise ValueError(f"Invalid attachment path for {name}")
                check_picture(path, "landscape" in output.name)
                files[name] = path

    if files.keys() != expected:
        raise ValueError(f"Missing {sorted(expected - files.keys())}, extra {sorted(files.keys() - expected)}")
    output.mkdir(parents=True)
    for name, path in files.items():
        shutil.copyfile(path, output / f"{name}.png")
    print(f"{output.name} has all {len(expected)} scenes")


def verify(root):
    forms = ("phone-portrait", "tablet-portrait", "tablet-landscape")
    expected = {f"{form}-{theme}" for form in forms for theme in ("light", "dark")}
    actual = {entry.name for entry in root.iterdir()}
    if expected != actual:
        raise ValueError(f"Missing folders {sorted(expected - actual)}, extra {sorted(actual - expected)}")
    for folder in sorted(expected):
        directory = root / folder
        names = {name + ".png" for name in scenes(folder)}
        found = {entry.name for entry in directory.iterdir()}
        if names != found:
            raise ValueError(f"{folder} missing {sorted(names - found)}, extra {sorted(found - names)}")
        for name in names:
            check_picture(directory / name, "landscape" in folder)
        print(f"Verified {folder} ({len(names)} pictures)")


if __name__ == "__main__":
    if sys.argv[1] == "--verify":
        verify(Path(sys.argv[2]))
    else:
        export(Path(sys.argv[1]), [Path(arg) for arg in sys.argv[2:]])
