"""Technology-tree prerequisite integrity.

Loads every real tree the way TechnologyManager._load_all_trees does
(skip ``*.example.json``) and reports undefined prerequisites and cycles.
No allowlist. Last file in sorted order wins when two files define the same id,
matching a deterministic stand-in for DirAccess last-write-wins.
"""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Set, Tuple

ROOT = Path(__file__).resolve().parents[3]
TREES_DIR = ROOT / "data" / "technology" / "trees"
STARTING_1936 = ROOT / "data" / "technology" / "starting" / "1936.json"

# TechnologyManager.EPOCH_UNLOCK_YEAR. Epochs absent from this map are not year-locked.
EPOCH_UNLOCK_YEAR = {
    "cold_war": 1945,
    "modern": 1970,
    "information": 1990,
    "near_future": 2020,
    "far_future": 2040,
}

# Techs SIM-19 found permanently blocked, plus the three later blocked nodes.
BLOCKED_TARGETS = (
    "airframe_1936",
    "tactical_bomber_1936",
    "strategic_bombing_program_1935",
    "advanced_piston_aviation_1935",
    "naval_aviation_modules_1935",
    "heavy_breakthrough_armor",
    "self_sealing_fuel_tanks_1939",
    "superlight_aluminum_1940",
    "rocketry_foundations",
    "german_jet_early_1938",
    "jet_engine_foundations_1944",
    "modern_mbt_program",
    "life_support_systems_1965",
    "electric_hydraulic_alt_1960",
)

# Stubs that must be visible in 1936 so the air and heavy-armor chains can start.
VISIBLE_IN_1936 = (
    "aircraft_industry_ii_1935",
    "high_octane_aviation_fuel_1938",
    "infantry_support_tank_doctrine",
    "tank_plant_i",
    "airframe_1936",
    "tactical_bomber_1936",
    "strategic_bombing_program_1935",
    "advanced_piston_aviation_1935",
    "naval_aviation_modules_1935",
    "heavy_breakthrough_armor",
    "self_sealing_fuel_tanks_1939",
)

AIRCRAFT_INDUSTRY_GRANT_TAGS = ("GER", "ENG", "USA", "ITA", "FRA", "SOV")


def _is_example(name: str) -> bool:
    return ".example." in name


def _node_from_item(key: str, raw: Any) -> Optional[Tuple[str, Dict[str, Any]]]:
    if not isinstance(raw, dict):
        return None
    if str(key).startswith("_"):
        return None
    tech_id = str(raw.get("id", key)).strip()
    if not tech_id:
        return None
    return tech_id, raw


def iter_tree_files(trees_dir: Path) -> List[Path]:
    files = [
        path
        for path in trees_dir.glob("*.json")
        if path.is_file() and not _is_example(path.name)
    ]
    files.sort(key=lambda path: path.name)
    return files


def load_tree_file(path: Path) -> List[Tuple[str, Dict[str, Any]]]:
    parsed = json.loads(path.read_text(encoding="utf-8"))
    items: List[Tuple[str, Dict[str, Any]]] = []
    if isinstance(parsed, dict) and isinstance(parsed.get("nodes"), list):
        for raw in parsed["nodes"]:
            if isinstance(raw, dict):
                pair = _node_from_item(str(raw.get("id", "")), raw)
                if pair is not None:
                    items.append(pair)
        return items
    if isinstance(parsed, dict):
        for key, raw in parsed.items():
            pair = _node_from_item(str(key), raw)
            if pair is not None:
                items.append(pair)
    return items


def load_technology_nodes(trees_dir: Path) -> Dict[str, Any]:
    """Merge every real tree. Sorted filename order; last file wins on duplicate ids."""
    nodes: Dict[str, Dict[str, Any]] = {}
    sources: Dict[str, str] = {}
    references: List[Dict[str, str]] = []
    duplicates: List[Dict[str, str]] = []
    files: List[str] = []
    for path in iter_tree_files(trees_dir):
        files.append(path.name)
        for tech_id, node in load_tree_file(path):
            if tech_id in nodes:
                duplicates.append(
                    {
                        "id": tech_id,
                        "first": sources[tech_id],
                        "last": path.name,
                    }
                )
            nodes[tech_id] = node
            sources[tech_id] = path.name
            for prereq in _prereq_ids(node):
                references.append(
                    {
                        "tree": path.name,
                        "node": tech_id,
                        "prereq": prereq,
                    }
                )
    return {
        "nodes": nodes,
        "sources": sources,
        "references": references,
        "duplicates": duplicates,
        "files": files,
    }


def _prereq_ids(node: Mapping[str, Any]) -> List[str]:
    raw = node.get("prerequisites") or []
    if not isinstance(raw, list):
        return []
    out: List[str] = []
    for item in raw:
        text = str(item).strip()
        if text:
            out.append(text)
    return out


def undefined_prerequisites(
    nodes: Mapping[str, Mapping[str, Any]],
    references: Sequence[Mapping[str, str]],
) -> List[Dict[str, str]]:
    """Every prerequisite id that no tree defines. One row per reference."""
    defined = set(nodes)
    missing: List[Dict[str, str]] = []
    for ref in references:
        prereq = str(ref.get("prereq", "")).strip()
        if not prereq or prereq in defined:
            continue
        missing.append(
            {
                "tree": str(ref.get("tree", "")),
                "node": str(ref.get("node", "")),
                "missing_id": prereq,
            }
        )
    missing.sort(key=lambda row: (row["missing_id"], row["tree"], row["node"]))
    return missing


def format_undefined(row: Mapping[str, str]) -> str:
    return (
        f"{row['tree']} node {row['node']} missing prerequisite {row['missing_id']}"
    )


def find_cycles(nodes: Mapping[str, Mapping[str, Any]]) -> List[List[str]]:
    """Prerequisite cycles. An edge tech -> prereq means tech depends on prereq."""
    graph: Dict[str, List[str]] = {}
    for tech_id, node in nodes.items():
        graph[str(tech_id)] = [prereq for prereq in _prereq_ids(node) if prereq in nodes]
    white, gray, black = 0, 1, 2
    color = {tech_id: white for tech_id in graph}
    cycles: List[List[str]] = []

    def walk(tech_id: str, stack: List[str]) -> None:
        color[tech_id] = gray
        stack.append(tech_id)
        for prereq in graph.get(tech_id, []):
            if prereq not in color:
                continue
            if color[prereq] == gray:
                start = stack.index(prereq)
                cycles.append(stack[start:] + [prereq])
            elif color[prereq] == white:
                walk(prereq, stack)
        stack.pop()
        color[tech_id] = black

    for tech_id in sorted(graph):
        if color[tech_id] == white:
            walk(tech_id, [])
    return cycles


def research_closure(nodes: Mapping[str, Mapping[str, Any]]) -> Set[str]:
    """Techs that can be completed if every defined prerequisite is researched first.

    A missing prerequisite or a cycle keeps the tech out of the set.
    """
    done: Set[str] = set()
    changed = True
    while changed:
        changed = False
        for tech_id, node in nodes.items():
            if tech_id in done:
                continue
            prereqs = _prereq_ids(node)
            if any(prereq not in nodes for prereq in prereqs):
                continue
            if all(prereq in done for prereq in prereqs):
                done.add(str(tech_id))
                changed = True
    return done


def visible_in_year(node: Mapping[str, Any], year: int) -> bool:
    era_min = int(node.get("era_min") or 0)
    if era_min > year:
        return False
    epoch = str(node.get("epoch") or "").strip().lower()
    unlock = EPOCH_UNLOCK_YEAR.get(epoch)
    if unlock is not None and year < unlock:
        return False
    return True


def check_technology_trees(trees_dir: Path) -> Dict[str, Any]:
    loaded = load_technology_nodes(trees_dir)
    nodes: Dict[str, Dict[str, Any]] = loaded["nodes"]
    missing = undefined_prerequisites(nodes, loaded["references"])
    cycles = find_cycles(nodes)
    messages = [format_undefined(row) for row in missing]
    for cycle in cycles:
        messages.append("cycle " + " -> ".join(cycle))
    return {
        "ok": not missing and not cycles,
        "nodes": nodes,
        "sources": loaded["sources"],
        "duplicates": loaded["duplicates"],
        "files": loaded["files"],
        "undefined": missing,
        "cycles": cycles,
        "messages": messages,
        "closure": research_closure(nodes),
    }


def completed_ids(entry: Mapping[str, Any]) -> List[str]:
    raw = entry.get("completed") or []
    if not isinstance(raw, list):
        return []
    return [str(item).strip() for item in raw if str(item).strip()]


def load_starting_1936(path: Path = STARTING_1936) -> Dict[str, Any]:
    parsed = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(parsed, dict):
        return {}
    return parsed
