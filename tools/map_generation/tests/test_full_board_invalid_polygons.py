#!/usr/bin/env python3
"""Full-board invalid-polygon ceiling. Not a --quick step.

``count_invalid_polygons(board)`` with no ``only_ids`` walks every ring.
On 3d5f59fa the world_accurate board has 58 self-crosses (sha256 of the
sorted id/kind rows: 45c838ffcd5446aacc6f718edbdc21d7c27a85ac3b2fbd8081b0f1aec49c01a7).

A count above 58, a scan exception, or a count that disagrees with the
id rows fails. A lower count, or the same count with a different id/kind
set, prints a warning and still passes, so a real map fix is not blocked.
The warning names the new count and the rows that left (and any that arrived).
"""
from __future__ import annotations

import hashlib
import inspect
import sys
import unittest
from pathlib import Path
from typing import Callable, Iterable, NamedTuple, Sequence

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from canada_hole_measure import count_invalid_polygons  # noqa: E402

BOARD = ROOT / "data" / "provinces_world_accurate"
INVALID_POLYGON_CEILING = 58
# Sorted id/kind rows measured on 3d5f59fa. Kind is "cross" for every row.
BASELINE_SHA256 = "45c838ffcd5446aacc6f718edbdc21d7c27a85ac3b2fbd8081b0f1aec49c01a7"
BASELINE_ROWS: tuple[tuple[int, str], ...] = (
    (711040, "cross"),
    (902487, "cross"),
    (902491, "cross"),
    (902493, "cross"),
    (902496, "cross"),
    (902504, "cross"),
    (902505, "cross"),
    (902514, "cross"),
    (902521, "cross"),
    (902534, "cross"),
    (902544, "cross"),
    (902564, "cross"),
    (902566, "cross"),
    (902569, "cross"),
    (902590, "cross"),
    (902601, "cross"),
    (902789, "cross"),
    (902801, "cross"),
    (902815, "cross"),
    (902821, "cross"),
    (902849, "cross"),
    (902850, "cross"),
    (902856, "cross"),
    (902871, "cross"),
    (902883, "cross"),
    (903048, "cross"),
    (903052, "cross"),
    (903298, "cross"),
    (903303, "cross"),
    (903307, "cross"),
    (903330, "cross"),
    (903334, "cross"),
    (903838, "cross"),
    (904661, "cross"),
    (904677, "cross"),
    (904707, "cross"),
    (905066, "cross"),
    (905644, "cross"),
    (905792, "cross"),
    (905795, "cross"),
    (905796, "cross"),
    (905814, "cross"),
    (905815, "cross"),
    (905838, "cross"),
    (905843, "cross"),
    (906001, "cross"),
    (906004, "cross"),
    (906006, "cross"),
    (906014, "cross"),
    (906016, "cross"),
    (906018, "cross"),
    (906102, "cross"),
    (950006, "cross"),
    (950075, "cross"),
    (950077, "cross"),
    (950078, "cross"),
    (950096, "cross"),
    (950179, "cross"),
)


class ScanJudgment(NamedTuple):
    status: str
    count: int
    ceiling: int
    left: tuple[tuple[int, str], ...]
    arrived: tuple[tuple[int, str], ...]
    message: str


def baseline_row_sha256(rows: Iterable[tuple[int, str]]) -> str:
    """Stable hash of sorted ``id<TAB>kind`` lines, including the trailing newline."""
    norm = sorted((int(i), str(k)) for i, k in rows)
    blob = "\n".join("%d\t%s" % pair for pair in norm)
    if norm:
        blob += "\n"
    return hashlib.sha256(blob.encode()).hexdigest()


def _fmt_rows(rows: Sequence[tuple[int, str]]) -> str:
    return ",".join("%d:%s" % (int(i), str(k)) for i, k in rows)


def judge_invalid_polygon_count(
    measured_rows: Iterable[tuple[int, str]],
    baseline: Sequence[tuple[int, str]] = BASELINE_ROWS,
    ceiling: int = INVALID_POLYGON_CEILING,
) -> ScanJudgment:
    """Judge a full-board scan against the pinned ceiling.

    ``fail`` when the row count is above ``ceiling``. ``warn`` when the
    count is lower, or when the count holds but the id/kind set changed.
    ``pass`` when the rows match the pin. A warning is a message only.
    """
    measured = tuple(sorted((int(i), str(k)) for i, k in measured_rows))
    base = tuple(sorted((int(i), str(k)) for i, k in baseline))
    left = tuple(sorted(set(base) - set(measured)))
    arrived = tuple(sorted(set(measured) - set(base)))
    count = len(measured)
    if count > ceiling:
        parts = ["invalid polygon count %d > ceiling %d" % (count, ceiling)]
        if arrived:
            parts.append("arrived=%s" % _fmt_rows(arrived))
        if left:
            parts.append("left=%s" % _fmt_rows(left))
        return ScanJudgment("fail", count, ceiling, left, arrived, " ".join(parts))
    if count < ceiling or left or arrived:
        parts = [
            "POLY-SCAN-NIGHTLY WARN invalid_polygons count=%d ceiling=%d" % (count, ceiling)
        ]
        if left:
            parts.append("left=%s" % _fmt_rows(left))
        if arrived:
            parts.append("arrived=%s" % _fmt_rows(arrived))
        return ScanJudgment("warn", count, ceiling, left, arrived, " ".join(parts))
    return ScanJudgment("pass", count, ceiling, (), (), "")


def rows_from_scan(payload: dict) -> tuple[tuple[int, str], ...]:
    raw = payload.get("ids") or []
    rows = []
    for row in raw:
        rows.append((int(row["id"]), str(row.get("kind") or "")))
    return tuple(sorted(rows))


def enforce_scan(
    payload: dict,
    baseline: Sequence[tuple[int, str]] = BASELINE_ROWS,
    ceiling: int = INVALID_POLYGON_CEILING,
) -> ScanJudgment:
    """Apply the ceiling to a ``count_invalid_polygons`` payload.

    A count that does not match the id rows fails closed (broken scan).
    """
    count = int(payload["count"])
    rows = rows_from_scan(payload)
    if count != len(rows):
        return ScanJudgment(
            "fail",
            count,
            ceiling,
            (),
            (),
            "invalid polygon scan count %d != id rows %d" % (count, len(rows)),
        )
    return judge_invalid_polygon_count(rows, baseline, ceiling)


def raise_if_fail(judgment: ScanJudgment) -> None:
    """Turn a ceiling failure into ``AssertionError``. Warnings return."""
    if judgment.status == "fail":
        raise AssertionError(judgment.message)


def scan_full_board(
    board: Path,
    scanner: Callable[[Path], dict] = count_invalid_polygons,
) -> dict:
    """Scan the whole board. Exceptions propagate so a crash fails the test.

    The default scanner is called with the board only, so ``only_ids`` stays
    omitted and every ring is walked.
    """
    return scanner(board)


class FullBoardInvalidPolygonsTest(unittest.TestCase):
    def test_only_ids_default_is_full_board(self) -> None:
        default = inspect.signature(count_invalid_polygons).parameters["only_ids"].default
        self.assertIsNone(default)

    def test_baseline_pin_is_58_crosses(self) -> None:
        self.assertEqual(len(BASELINE_ROWS), INVALID_POLYGON_CEILING)
        self.assertEqual(len({row[0] for row in BASELINE_ROWS}), INVALID_POLYGON_CEILING)
        self.assertTrue(all(kind == "cross" for _pid, kind in BASELINE_ROWS))
        self.assertEqual(baseline_row_sha256(BASELINE_ROWS), BASELINE_SHA256)

    def test_rise_above_ceiling_fails(self) -> None:
        extra = (999999001, "cross")
        judgment = judge_invalid_polygon_count(list(BASELINE_ROWS) + [extra])
        self.assertEqual(judgment.status, "fail")
        self.assertEqual(judgment.count, INVALID_POLYGON_CEILING + 1)
        self.assertIn(extra, judgment.arrived)
        with self.assertRaises(AssertionError) as caught:
            raise_if_fail(judgment)
        message = str(caught.exception)
        self.assertIn("59", message)
        self.assertIn("999999001", message)

    def test_drop_warns_and_does_not_fail(self) -> None:
        dropped = BASELINE_ROWS[0]
        judgment = judge_invalid_polygon_count(list(BASELINE_ROWS[1:]))
        self.assertEqual(judgment.status, "warn")
        self.assertEqual(judgment.count, INVALID_POLYGON_CEILING - 1)
        self.assertEqual(judgment.left, (dropped,))
        self.assertEqual(judgment.arrived, ())
        raise_if_fail(judgment)
        self.assertLessEqual(judgment.count, INVALID_POLYGON_CEILING)
        self.assertIn("count=57", judgment.message)
        self.assertIn("left=%d:cross" % dropped[0], judgment.message)
        self.assertNotIn("arrived=", judgment.message)

    def test_same_count_swap_warns_and_does_not_fail(self) -> None:
        dropped = BASELINE_ROWS[0]
        extra = (999999001, "cross")
        judgment = judge_invalid_polygon_count(list(BASELINE_ROWS[1:]) + [extra])
        self.assertEqual(judgment.count, INVALID_POLYGON_CEILING)
        self.assertEqual(judgment.status, "warn")
        raise_if_fail(judgment)
        self.assertIn("left=%d:cross" % dropped[0], judgment.message)
        self.assertIn("arrived=%d:cross" % extra[0], judgment.message)

    def test_count_row_mismatch_fails(self) -> None:
        payload = {
            "count": INVALID_POLYGON_CEILING - 1,
            "ids": [{"id": pid, "kind": kind} for pid, kind in BASELINE_ROWS],
        }
        judgment = enforce_scan(payload)
        self.assertEqual(judgment.status, "fail")
        self.assertIn("!=", judgment.message)
        with self.assertRaises(AssertionError):
            raise_if_fail(judgment)

    def test_scan_crash_propagates(self) -> None:
        def boom(_board: Path) -> dict:
            raise RuntimeError("invalid-polygon scan crashed")

        with self.assertRaises(RuntimeError) as caught:
            scan_full_board(BOARD, scanner=boom)
        self.assertIn("crashed", str(caught.exception))

    def test_live_board_count_not_above_ceiling(self) -> None:
        payload = scan_full_board(BOARD)
        judgment = enforce_scan(payload)
        if judgment.status == "warn":
            print(judgment.message)
        elif judgment.status == "pass":
            print(
                "POLY-SCAN-NIGHTLY PASS invalid_polygons count=%d ceiling=%d"
                % (judgment.count, judgment.ceiling)
            )
        else:
            self.fail(judgment.message)
        self.assertLessEqual(int(payload["count"]), INVALID_POLYGON_CEILING)
        self.assertNotEqual(judgment.status, "fail")


if __name__ == "__main__":
    unittest.main()
