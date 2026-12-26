"""Pure opening-decision catalog checks (ITA / GER / JAP 1936)."""
from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Any, Dict, List, Mapping

ROOT = Path(__file__).resolve().parents[3]
CATALOG_PATH = ROOT / "data" / "decisions" / "opening_1936.json"
GUIDE_PATH = ROOT / "data" / "tutorial" / "first_session_1936.json"
GUIDE_MD5 = "1435ed36498cb4fb41dcca67043e124a"
SUPPORTED = ("ITA", "GER", "JAP")
FOCUSES = ("industry", "military", "diplomacy")
MIN_PERCENT_BUFF = 0.10


def _load_catalog() -> Dict[str, Any]:
    return json.loads(CATALOG_PATH.read_text(encoding="utf-8"))


def guide_md5() -> str:
    return hashlib.md5(GUIDE_PATH.read_bytes()).hexdigest()


def _percent_buff_issues(tag: str, cid: str, choice: Mapping[str, Any]) -> List[str]:
    issues: List[str] = []
    mods = choice.get("modifiers") or {}
    if isinstance(mods, Mapping):
        for key, raw in mods.items():
            if str(key) == "stability":
                continue
            val = float(raw)
            if val > 0.0 and abs(val) < 1.0 and val + 1e-9 < MIN_PERCENT_BUFF:
                issues.append(
                    "%s %s %s %+d%% is below +10%% floor"
                    % (tag, cid, key, int(round(val * 100.0)))
                )
    tooltip = str(choice.get("tooltip") or "")
    for m in re.finditer(r"\+(\d+(?:\.\d+)?)%", tooltip):
        pct = float(m.group(1))
        if pct + 1e-9 < 10.0:
            issues.append("%s %s tooltip %+g%% is below +10%% floor" % (tag, cid, pct))
    return issues


def _choice_has_effect(choice: Mapping[str, Any]) -> bool:
    mods = choice.get("modifiers") or {}
    pillars = choice.get("pillars") or {}
    equipment = choice.get("equipment") or {}
    relations = choice.get("relations") or []
    factories = int(choice.get("factories") or 0)
    return bool(mods) or bool(pillars) or bool(equipment) or bool(relations) or factories > 0


def _required_fragments(choice: Mapping[str, Any], months: int) -> List[str]:
    frags: List[str] = []
    labels = {
        "factory_output": "Factory output",
        "army_org_factor": "Army organization",
        "training_efficiency": "Training efficiency",
        "attack_factor": "Attack factor",
        "stability": "Stability",
        "industrial_base": "Industrial base",
        "mandate": "Mandate",
        "ascendancy": "Ascendancy",
        "infantry_equipment": "Infantry equipment",
        "GER": "Germany",
        "ITA": "Italy",
        "JAP": "Japan",
        "ENG": "United Kingdom",
    }
    mods = choice.get("modifiers") or {}
    if isinstance(mods, Mapping):
        for key, raw in mods.items():
            val = float(raw)
            if key == "stability":
                frags.append("Stability %+d for %d months" % (int(val), months))
            elif abs(val) < 1.0 and val != 0.0:
                frags.append(
                    "%s %+d%% for %d months"
                    % (labels.get(str(key), str(key)), int(round(val * 100.0)), months)
                )
            else:
                frags.append(
                    "%s %+d for %d months"
                    % (labels.get(str(key), str(key)), int(val), months)
                )
    pillars = choice.get("pillars") or {}
    if isinstance(pillars, Mapping):
        for key, raw in pillars.items():
            frags.append("%s %+d" % (labels.get(str(key), str(key)), int(raw)))
    equipment = choice.get("equipment") or {}
    if isinstance(equipment, Mapping):
        for key, raw in equipment.items():
            frags.append(
                "%s stockpile %+d"
                % (labels.get(str(key), str(key)), int(raw))
            )
    relations = choice.get("relations") or []
    if isinstance(relations, list):
        for row in relations:
            if not isinstance(row, Mapping):
                continue
            other = str(row.get("other", "")).strip().upper()
            deltas = row.get("deltas") or {}
            if not other or not isinstance(deltas, Mapping):
                continue
            bits = [
                "%s %+d" % (str(dk), int(dv)) for dk, dv in deltas.items()
            ]
            frags.append(
                "Relations with %s: %s"
                % (labels.get(other, other), ", ".join(bits))
            )
    factories = int(choice.get("factories") or 0)
    if factories > 0:
        frags.append("Civilian factories %+d" % factories)
    return frags


def build_opening_decisions_product() -> Dict[str, Any]:
    issues: List[str] = []
    cat = _load_catalog()
    if int(cat.get("year", 0)) != 1936:
        issues.append("year must be 1936")
    months = int(cat.get("duration_months", 0))
    if months < 1:
        issues.append("duration_months must be >= 1")
    countries = cat.get("countries") or {}
    seen_ids: Dict[str, str] = {}
    choice_n = 0
    for tag in SUPPORTED:
        doc = countries.get(tag) or {}
        rows = doc.get("choices") or []
        if not isinstance(rows, list) or len(rows) != 3:
            issues.append("%s must have exactly 3 choices" % tag)
            continue
        focuses: Dict[str, bool] = {}
        for row in rows:
            if not isinstance(row, Mapping):
                issues.append("%s has a non-object choice" % tag)
                continue
            choice_n += 1
            cid = str(row.get("id", "")).strip()
            if not cid:
                issues.append("%s empty choice id" % tag)
                continue
            if cid in seen_ids:
                issues.append("duplicate id %s" % cid)
            seen_ids[cid] = tag
            focus = str(row.get("focus", "")).strip().lower()
            if focus not in FOCUSES:
                issues.append("%s %s bad focus" % (tag, cid))
            if focus in focuses:
                issues.append("%s repeats focus %s" % (tag, focus))
            focuses[focus] = True
            title = str(row.get("title", "")).strip()
            summary = str(row.get("summary", "")).strip()
            tooltip = str(row.get("tooltip", "")).strip()
            if not title or not summary or not tooltip:
                issues.append("%s %s missing copy" % (tag, cid))
            if not _choice_has_effect(row):
                issues.append("%s %s has no mechanical effects" % (tag, cid))
            for frag in _required_fragments(row, months):
                if frag not in tooltip:
                    issues.append("%s %s tooltip missing %r" % (tag, cid, frag))
            issues.extend(_percent_buff_issues(tag, cid, row))
    gm = guide_md5()
    if gm != GUIDE_MD5:
        issues.append("first_session_1936.json md5 %s != %s" % (gm, GUIDE_MD5))
    return {
        "ok": not issues,
        "issues": issues,
        "choice_n": choice_n,
        "id_n": len(seen_ids),
        "supported": list(SUPPORTED),
        "guide_md5": gm,
        "catalog": str(CATALOG_PATH.relative_to(ROOT)),
        "empty": choice_n == 0,
    }
