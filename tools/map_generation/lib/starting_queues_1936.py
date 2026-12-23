#!/usr/bin/env python3
"""1936 default factory queues — nation/era validation + free-factory reservation.

Pure product used by tests. Mirrors scripts/core/StartingQueues1936.gd.
"""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parents[3]
QUEUES_PATH = ROOT / "data" / "production" / "starting_queues_1936.json"
TEMPLATES_DIR = ROOT / "data" / "unit_templates"
TUTORIAL_PATH = ROOT / "data" / "tutorial" / "first_session_1936.json"
TUTORIAL_MD5 = "1435ed36498cb4fb41dcca67043e124a"

MAJORS = ("GER", "ITA", "JAP", "ENG", "FRA", "USA", "SOV")
FOCUS_TAGS = ("ITA", "GER", "JAP")

# Tokens that must NOT appear on another nation's 1936 queue.
NATION_FAMILY_TOKENS: Dict[str, Tuple[str, ...]] = {
    "GER": ("german", "germany", "ger_", "panzer", "deutschland", "type_vii", "k98"),
    "ITA": ("italian", "italy", "ita_", "cv33", "zara", "navigatori", "vittorio", "carcano"),
    "JAP": ("japanese", "japan", "jap_", "fubuki", "kongo", "mogami", "akagi", "arisaka", "type38"),
    "ENG": ("uk_", "british", "england", "eng_", "tribal", "queen_elizabeth", "lee_enfield", "county_class"),
    "FRA": ("french", "france", "fra_", "dunkerque", "fantasque", "mas36", "somua", "renault"),
    "USA": ("us_", "usa_", "american", "springfield", "lexington", "northampton", "colorado", "fletcher_precursor"),
    "SOV": ("soviet", "sov_", "mosin", "kirov", "shchuka", "bt-7", "bt7"),
    "POL": ("polish", "pol_", "wz98", "grom", "pzl"),
}

FOREIGN_RIFLE_BANS: Dict[str, Tuple[str, ...]] = {
    "ITA": ("infantry_k98_bolt_action", "infantry_m1_garand"),
    "JAP": ("infantry_k98_bolt_action", "infantry_m1_garand"),
    "GER": ("infantry_m1_garand", "infantry_carcano_m91", "infantry_type38_arisaka"),
    "ENG": ("infantry_k98_bolt_action", "infantry_m1_garand"),
    "FRA": ("infantry_k98_bolt_action", "infantry_m1_garand"),
    "USA": ("infantry_k98_bolt_action", "infantry_m1_garand"),
    "SOV": ("infantry_k98_bolt_action", "infantry_m1_garand"),
    "POL": ("infantry_k98_bolt_action", "infantry_m1_garand"),
}

ANACHRONISTIC_YEAR_RE = ("1939", "1940", "1941", "1942", "1943", "1944", "1945", "1946", "1947", "1948", "1949")
ALLOWED_ERAS = frozenset({"interwar", "ww1", "great_war", "ww2", ""})


def load_queues(path: Optional[Path] = None) -> Dict[str, Any]:
    p = path or QUEUES_PATH
    return json.loads(p.read_text(encoding="utf-8"))


def country_block(doc: Dict[str, Any], tag: str) -> Dict[str, Any]:
    countries = doc.get("countries") or {}
    if not isinstance(countries, dict):
        return {}
    raw = countries.get(str(tag).upper()) or {}
    return raw if isinstance(raw, dict) else {}


def designs_for(doc: Dict[str, Any], tag: str, group: str) -> List[str]:
    block = country_block(doc, tag)
    arr = block.get(group) or []
    if not isinstance(arr, list):
        return []
    out: List[str] = []
    for d in arr:
        s = str(d).strip()
        if s and s not in out:
            out.append(s)
    return out


def infantry_design_for(doc: Dict[str, Any], tag: str) -> str:
    block = country_block(doc, tag)
    return str(block.get("infantry_design") or "").strip()


def all_queued_designs(doc: Dict[str, Any], tag: str) -> List[str]:
    out: List[str] = []
    for group in ("military", "naval"):
        for d in designs_for(doc, tag, group):
            if d not in out:
                out.append(d)
    inf = infantry_design_for(doc, tag)
    if inf and inf not in out:
        out.insert(0, inf)
    return out


def banned_set(doc: Dict[str, Any]) -> set[str]:
    raw = doc.get("banned_designs") or []
    if not isinstance(raw, list):
        return set()
    return {str(x).strip() for x in raw if str(x).strip()}


def template_path_for(design_id: str) -> Optional[Path]:
    did = str(design_id).strip()
    if not did:
        return None
    direct = TEMPLATES_DIR / f"{did}.json"
    if direct.is_file():
        return direct
    inf = TEMPLATES_DIR / "infantry_equipment" / f"{did}.json"
    if inf.is_file():
        return inf
    # Recursive fallback (nested folders)
    matches = list(TEMPLATES_DIR.rglob(f"{did}.json"))
    return matches[0] if matches else None


def load_template(design_id: str) -> Dict[str, Any]:
    path = template_path_for(design_id)
    if path is None:
        return {}
    parsed = json.loads(path.read_text(encoding="utf-8"))
    return parsed if isinstance(parsed, dict) else {}


def _haystack(design_id: str, template: Dict[str, Any]) -> str:
    family = str(template.get("design_family") or "")
    nation = str(template.get("design_nation") or template.get("nation") or "")
    owners = template.get("owner_countries") or []
    owner_s = " ".join(str(x) for x in owners) if isinstance(owners, list) else str(owners)
    unlocks = template.get("unlock_tech") or []
    unlock_s = " ".join(str(x) for x in unlocks) if isinstance(unlocks, list) else str(unlocks)
    name = str(template.get("name") or "")
    return " ".join([design_id, family, nation, owner_s, unlock_s, name]).lower()


def design_belongs_to_nation(tag: str, design_id: str, template: Dict[str, Any]) -> bool:
    t = str(tag).upper()
    did = str(design_id).strip()
    if not did:
        return False
    nation = str(template.get("design_nation") or template.get("nation") or "").strip().upper()
    if nation and nation not in ("ALL", "GENERIC") and nation != t:
        return False
    owners = template.get("owner_countries") or []
    if isinstance(owners, list) and owners:
        own = {str(x).strip().upper() for x in owners if str(x).strip()}
        own.discard("ALL")
        if own and t not in own:
            return False
    hay = _haystack(did, template)
    # Reject explicit foreign-nation tokens
    for other, tokens in NATION_FAMILY_TOKENS.items():
        if other == t:
            continue
        for tok in tokens:
            if tok and tok.lower() in hay:
                # Allow shared generic words only if this nation's tokens also match
                mine = NATION_FAMILY_TOKENS.get(t, ())
                if any(m.lower() in hay for m in mine):
                    continue
                return False
    return True


def design_era_ok(template: Dict[str, Any], banned_from_year: int = 1937) -> bool:
    era = str(template.get("era") or template.get("production_era") or "").strip().lower()
    if era and era not in ALLOWED_ERAS and era not in {"wwii", "inter-war"}:
        if era in {"modern", "cold_war", "2026", "future"}:
            return False
    year = int(template.get("unlock_year") or 0)
    if year > 0 and year >= int(banned_from_year):
        return False
    unlocks = template.get("unlock_tech") or []
    blob = " ".join(str(x) for x in unlocks) if isinstance(unlocks, list) else str(unlocks)
    blob_l = blob.lower()
    for y in ANACHRONISTIC_YEAR_RE:
        if y in blob_l:
            return False
    return True


def free_factory_count(
    total: int,
    target_free_fraction: float = 0.30,
    min_free: int = 2,
) -> int:
    """How many factories to leave unassigned. Always leaves ≥1 producing when total ≥ 1
    and ≥1 free when total ≥ 2.
    """
    n = int(total)
    if n <= 0:
        return 0
    if n == 1:
        return 0
    want = int(round(float(n) * float(target_free_fraction)))
    want = max(want, int(min_free))
    return max(1, min(want, n - 1))


def assignable_count(
    total: int,
    target_free_fraction: float = 0.30,
    min_free: int = 2,
) -> int:
    n = int(total)
    return max(0, n - free_factory_count(n, target_free_fraction, min_free))


def expected_military_factory_count(tag: str, country: Dict[str, Any]) -> int:
    """Mirror ScenarioFactorySpawner._base_factory_count (no plants/shipyards)."""
    t = str(tag).upper()
    industrial_weight = max(int(country.get("industrial_weight") or 1), 1)
    is_major = bool(country.get("major_power", t in ("USA", "GER", "ENG", "SOV", "JAP")))
    base = 6 if is_major else 2
    if t in ("USA", "GER", "ENG", "SOV", "JAP"):
        base += 3
    return base * industrial_weight


def validate_country_queues(
    doc: Dict[str, Any],
    tag: str,
    *,
    factory_total: Optional[int] = None,
) -> List[str]:
    """Return a list of error strings (empty = ok)."""
    t = str(tag).upper()
    errs: List[str] = []
    block = country_block(doc, t)
    if not block:
        errs.append(f"{t}: missing countries.{t} in starting_queues_1936.json")
        return errs
    banned = banned_set(doc)
    banned_from = int(doc.get("banned_unlock_years_from") or 1937)
    queued = all_queued_designs(doc, t)
    if not queued:
        errs.append(f"{t}: empty 1936 queue")
    inf = infantry_design_for(doc, t)
    if not inf:
        errs.append(f"{t}: missing infantry_design")
    for banned_rifle in FOREIGN_RIFLE_BANS.get(t, ()):
        if banned_rifle in queued:
            errs.append(f"{t}: foreign/anachronistic rifle queued: {banned_rifle}")
    for did in queued:
        if did in banned:
            errs.append(f"{t}: banned anachronistic design queued: {did}")
        tpl = load_template(did)
        if not tpl:
            errs.append(f"{t}: template missing for {did}")
            continue
        if not design_era_ok(tpl, banned_from):
            errs.append(f"{t}: out-of-era design {did} era={tpl.get('era')} unlock_year={tpl.get('unlock_year')}")
        if not design_belongs_to_nation(t, did, tpl):
            errs.append(f"{t}: design {did} is not nation-appropriate (family={tpl.get('design_family')})")
    mil = designs_for(doc, t, "military")
    nav = designs_for(doc, t, "naval")
    if t in FOCUS_TAGS or t in MAJORS:
        if not mil:
            errs.append(f"{t}: no military queue")
        if factory_total is not None:
            free_n = free_factory_count(
                int(factory_total),
                float(doc.get("target_free_fraction") or 0.30),
                int(doc.get("min_free_military") or 2),
            )
            assigned = int(factory_total) - free_n
            if assigned <= 0:
                errs.append(f"{t}: assigned factories would be 0")
            if free_n <= 0 and int(factory_total) >= 2:
                errs.append(f"{t}: no free factories reserved")
            if int(factory_total) > 0 and assigned >= int(factory_total):
                errs.append(f"{t}: queued factories not less than total")
        if t in FOCUS_TAGS and not nav:
            errs.append(f"{t}: naval major missing naval queue")
    return errs


def design_in_country_recipe(doc: Dict[str, Any], tag: str, design_id: str) -> bool:
    did = str(design_id).strip()
    if not did:
        return False
    if infantry_design_for(doc, tag) == did:
        return True
    return did in designs_for(doc, tag, "military") or did in designs_for(doc, tag, "naval")


def boot_design_allowed(
    doc: Dict[str, Any],
    tag: str,
    design_id: str,
) -> Tuple[bool, str]:
    """Mirror StartingQueues1936.boot_design_allowed (pure, no Godot)."""
    t = str(tag).upper()
    did = str(design_id).strip()
    if not did:
        return False, "empty_design"
    if did in banned_set(doc):
        return False, "banned_anachronism"
    if did in FOREIGN_RIFLE_BANS.get(t, ()):
        return False, "foreign_rifle"
    tpl = load_template(did)
    year = int(tpl.get("unlock_year") or 0) if tpl else 0
    era = str(tpl.get("era") or tpl.get("production_era") or "").strip().lower()
    if year > 1936:
        return False, "unlock_year_%d" % year
    if era in {"modern", "future", "cold_war", "early_cold_war", "late_cold_war"}:
        return False, "era_%s" % era
    in_recipe = design_in_country_recipe(doc, t, did)
    if era in {"ww2", "world_war_2"} and not in_recipe:
        return False, "era_ww2"
    nation = str(tpl.get("design_nation") or tpl.get("nation") or "").strip().upper()
    if nation and nation not in {"ALL", "GENERIC"} and nation != t:
        return False, "nation_%s" % nation
    owners = tpl.get("owner_countries") or []
    if isinstance(owners, list) and owners:
        own = {str(x).strip().upper() for x in owners if str(x).strip()}
        own.discard("ALL")
        if own and t not in own:
            return False, "owner_countries"
    if not design_era_ok(tpl, int(doc.get("banned_unlock_years_from") or 1937)) and not in_recipe:
        return False, "out_of_era"
    if tpl and not design_belongs_to_nation(t, did, tpl) and not in_recipe:
        return False, "nation_family"
    return True, ""


def file_md5(path: Path) -> str:
    import hashlib

    return hashlib.md5(path.read_bytes()).hexdigest()
