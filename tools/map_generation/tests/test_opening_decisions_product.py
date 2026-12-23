#!/usr/bin/env python3
from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from opening_decisions_product import (  # noqa: E402
    GUIDE_MD5,
    SUPPORTED,
    build_opening_decisions_product,
    guide_md5,
)


class TestOpeningDecisionsProduct(unittest.TestCase):
    def test_catalog_ok(self) -> None:
        p = build_opening_decisions_product()
        self.assertTrue(p.get("ok"), p.get("issues"))
        self.assertEqual(int(p.get("choice_n", 0)), 9)
        self.assertEqual(int(p.get("id_n", 0)), 9)
        self.assertEqual(list(p.get("supported") or []), list(SUPPORTED))

    def test_guide_untouched(self) -> None:
        self.assertEqual(guide_md5(), GUIDE_MD5)
        self.assertEqual(build_opening_decisions_product().get("guide_md5"), GUIDE_MD5)


if __name__ == "__main__":
    unittest.main()
