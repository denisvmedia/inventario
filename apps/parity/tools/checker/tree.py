"""The files the checker reads, as text in memory.

Every rule reads a Tree and never the disk, so the self-test can change a file and run the same rules again.
"""

from __future__ import annotations

import os
from collections.abc import Iterable, Mapping
from pathlib import Path

from .problem import ToolError

PARITY = "apps/parity"
CONFIG = f"{PARITY}/parity.toml"
CAPABILITIES = f"{PARITY}/capabilities"
STRINGS = f"{PARITY}/strings.toml"
SCENARIOS = f"{PARITY}/scenarios.toml"
ORACLE = f"{PARITY}/tools/oracle.py"
VECTORS = f"{PARITY}/vectors"
MANIFEST = f"{VECTORS}/manifest.json"
SWAGGER = "go/docs/swagger.json"

_SUFFIXES = (".kt", ".java", ".swift", ".xcstrings", ".strings", ".stringsdict", ".xml", ".toml")
_BUILT = frozenset({"build", "DerivedData"})  # output of a build, which a checkout in CI does not have


class Tree:
    def __init__(self, files: Mapping[str, str]):
        self.files = dict(sorted(files.items()))

    @classmethod
    def load(cls, root: Path, directories: Iterable[str]) -> Tree:
        """Reads the files under the directories. A directory that does not exist is empty."""
        files = {SWAGGER: (root / SWAGGER).read_text("utf-8")}
        for directory in (PARITY, *directories):
            for folder, inner, names in os.walk(root / directory):
                inner[:] = [name for name in inner if not name.startswith(".") and name not in _BUILT]
                for name in names:
                    path = Path(folder, name)
                    place = path.relative_to(root).as_posix()
                    wanted = path.suffix in _SUFFIXES or path.suffix == ".json" and place.startswith(f"{VECTORS}/")
                    if place == ORACLE or wanted and not place.startswith(f"{PARITY}/tools/"):
                        try:
                            files[place] = path.read_text("utf-8")
                        except UnicodeDecodeError as error:
                            raise ToolError(f"{place} is not UTF-8. Save it in UTF-8.") from error
        return cls(files)

    def under(self, directories: Iterable[str], suffix: str) -> list[str]:
        prefixes = tuple(directory.rstrip("/") + "/" for directory in directories)
        return [name for name in self.files if name.startswith(prefixes) and name.endswith(suffix)] if prefixes else []

    def edited(self, changes: Mapping[str, str]) -> Tree:
        return Tree({**self.files, **changes})


def inside(name: str, directories: Iterable[str]) -> bool:
    return any(name.startswith(directory.rstrip("/") + "/") for directory in directories)
