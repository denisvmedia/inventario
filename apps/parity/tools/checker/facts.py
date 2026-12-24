"""Everything the checker reads from a tree, once per tree."""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date

from .android_calls import Calls, read_android_calls
from .config import Capability, Catalog, Config, Platform, read_catalog, read_config
from .routes import Route, Routes, android_routes, apple_routes
from .server import nearest
from .swift import read_apple_calls
from .texts import Texts, android_texts, apple_texts
from .tree import CONFIG, Tree
from .vectors import Vectors, read_vectors


@dataclass(frozen=True)
class Facts:
    tree: Tree
    config: Config
    catalog: Catalog
    today: date
    calls: dict[str, Calls]
    routes: dict[str, Routes]
    texts: dict[str, Texts]
    vectors: Vectors

    @property
    def platforms(self) -> tuple[Platform, Platform]:
        return self.config.android, self.config.apple

    def with_status(self, platform: str, *statuses: str) -> list[Capability]:
        return [c for c in self.catalog.capabilities if platform in c.sides and c.sides[platform].status in statuses]

    def claiming(self, platform: Platform) -> list[Capability]:
        """The capabilities that account for what the code of a platform has.

        While a platform is being built, a pending capability accounts for code too, because its operations and its
        placeholder screen can land before the issue that finishes it.
        """
        return self.with_status(platform.name, "done", *([] if platform.complete else ["pending"]))

    def closest(self, operations: Iterable[str]) -> list[Capability]:
        """Up to three capabilities whose operations share the longest start of the path."""
        wanted = list(operations)
        ranked = [(max(nearest(o, c.operations) for o in wanted), c) for c in self.catalog.capabilities if c.operations]
        best = max((score for score, _ in ranked), default=0)
        return [c for score, c in ranked if score == best][:3] if best > 1 else []

    def counts(self, platform: str) -> dict[str, int]:
        return {
            "call_sites": len(self.calls[platform].sites),
            "operations": len(self.calls[platform].operations),
            "texts": self.texts[platform].count(),
            "routes": len(self.routes[platform].routes),
        }

    def unclaimed_routes(self, platform: Platform) -> list[Route]:
        claimed = {(app, route) for c in self.claiming(platform) for app in c.apps for route in c.sides[platform.name].routes}
        return [r for r in self.routes[platform.name].routes if (r.app, r.name) not in claimed]


def gather(tree: Tree, today: date) -> Facts:
    config = read_config(tree.files.get(CONFIG, ""))
    return Facts(
        tree, config, read_catalog(tree), today,
        {"android": read_android_calls(tree, config), "apple": read_apple_calls(tree, config)},
        {"android": android_routes(tree, config), "apple": apple_routes(tree, config)},
        {"android": android_texts(tree, config), "apple": apple_texts(tree, config)},
        read_vectors(tree, config),
    )
