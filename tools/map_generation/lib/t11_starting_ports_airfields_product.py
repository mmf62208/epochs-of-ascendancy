"""T1-1: historically grounded 1936 starting ports and airfields.

Seeds `port_level` / `airfield_level` on the playable `world_accurate` economy
layer (the source of truth for F5 / 1936 boot). Ports are never placed on
inland capitals. Coastal check = sea/strait adjacency (not lake) OR an
explicit maritime-port pid whose centroid matches a real 1936 naval/commercial
harbour (North Sea / Baltic / Adriatic sea polygons are sparse on this board).

Does not renumber province IDs. Does not touch FAC-1a Rhineland project_sites.
"""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Dict, Iterable, List, Mapping, Sequence, Set, Tuple

ROOT = Path(__file__).resolve().parents[3]
ACCURATE = ROOT / "data" / "provinces_world_accurate"
ECON_PATH = ACCURATE / "province_economy_layer.json"
CITY_PATH = ACCURATE / "province_city_layer.json"
OWN_PATH = ACCURATE / "province_ownership_1936.json"
ADJ_PATH = ACCURATE / "province_adjacency.json"
TERRAIN_PATH = ACCURATE / "province_terrain_layer.json"
GEO_PATH = ACCURATE / "provinces_geometry.json"
LOADER_GD = ROOT / "scripts" / "core" / "ScenarioLoader.gd"

PORT_LEVEL_MIN = 0
PORT_LEVEL_MAX = 3  # port_tier_2 / port_tier_3 (no port_tier_1 definition)
AIRFIELD_LEVEL_MIN = 0
AIRFIELD_LEVEL_MAX = 4  # airfield_tier_1 .. airfield_tier_4
WATER_DOMAINS = frozenset({"sea", "ocean", "strait"})
LAKE_DOMAINS = frozenset({"lake"})

# FAC-1a visual demo airfields — do not stack a second AIRFIELD site here.
FAC1A_AIRFIELD_PIDS: Tuple[int, ...] = (710430, 710434, 710423, 710451)

# Inland capitals / hubs that must never receive a starting port.
INLAND_FORBIDDEN_PORT_PIDS: Tuple[int, ...] = (
    710300,  # Berlin
    710205,  # Munich
    710220,  # Munich Landkreis
    710417,  # Cologne
    710323,  # Frankfurt am Main
    710707,  # Paris
    710792,  # Lyon
    710743,  # Marne / Reims
    710739,  # Strasbourg / Bas-Rhin
    710882,  # Milan
    710859,  # Turin
    711112,  # Warsaw
    711048,  # Krakow
    710643,  # Madrid
    711276,  # Ankara
    903534,  # Moscow
    906000,  # Kiev
    906002,  # Kharkiv
    800792,  # Washington DC
    800130,  # Illinois North (Chicago hinterland)
    711391,  # Birmingham
    711414,  # London (inland Camden; Thames port is Kent Gateway)
)

# (pid, name, owner, port_level, airfield_level)
# port_level 0 = airfield only. airfield_level 0 = port only.
SEED_ROWS: Tuple[Tuple[int, str, str, int, int], ...] = (
    # --- Italy ---
    (710895, "Taranto", "ITA", 3, 0),
    (710871, "La Spezia", "ITA", 3, 0),
    (710892, "Naples", "ITA", 3, 2),
    (710870, "Genova", "ITA", 3, 0),
    (710928, "Venezia", "ITA", 2, 0),
    (710934, "Trieste", "ITA", 2, 0),
    (710909, "Palermo", "ITA", 2, 2),
    (710910, "Messina", "ITA", 2, 0),
    (710949, "Livorno", "ITA", 2, 0),
    (710963, "Rome", "ITA", 0, 3),
    (710882, "Milan", "ITA", 0, 3),
    (710859, "Torino", "ITA", 0, 2),
    (710914, "Catania", "ITA", 0, 2),
    (904202, "LBY West", "ITA", 2, 2),  # Tripoli
    (904206, "LBY East", "ITA", 2, 2),  # Benghazi / Tobruk
    # --- Germany ---
    (710524, "Kiel", "GER", 3, 0),
    (710388, "Wilhelmshaven", "GER", 3, 0),
    (710321, "Hamburg", "GER", 3, 2),
    (711086, "Elbląski", "GER", 2, 2),  # Königsberg / East Prussia
    (711068, "Miasto Szczecin", "GER", 2, 0),  # Stettin
    (710320, "Bremerhaven", "GER", 2, 0),
    (710300, "Berlin", "GER", 0, 3),
    (710205, "Munich", "GER", 0, 3),
    (710417, "Cologne", "GER", 0, 2),
    (710323, "Frankfurt", "GER", 0, 2),
    # --- France ---
    (710799, "Var", "FRA", 3, 0),  # Toulon
    (710755, "Finistère", "FRA", 3, 0),  # Brest
    (710730, "Manche", "FRA", 2, 0),  # Cherbourg
    (710798, "Marseille", "FRA", 3, 2),
    (710735, "Pas-de-Calais", "FRA", 2, 0),  # Dunkirk
    (710759, "Gironde", "FRA", 2, 2),  # Bordeaux
    (710797, "Alpes-Maritimes", "FRA", 2, 0),
    (904135, "DZA East", "FRA", 2, 2),  # Algiers
    (904130, "DZA West", "FRA", 2, 0),  # Oran
    (710707, "Paris", "FRA", 0, 3),
    (710792, "Lyon", "FRA", 0, 2),
    (710743, "Marne", "FRA", 0, 2),  # Reims
    (710739, "Bas-Rhin", "FRA", 0, 2),  # Strasbourg
    # --- United Kingdom ---
    (711445, "Portsmouth", "ENG", 3, 0),
    (711465, "Plymouth", "ENG", 3, 0),
    (711485, "Orkney Islands", "ENG", 3, 0),  # Scapa Flow
    (711488, "Clackmannanshire and Fife", "ENG", 2, 0),  # Rosyth
    (711359, "Liverpool", "ENG", 3, 0),
    (711452, "Kent Thames Gateway", "ENG", 3, 0),  # London / Thames
    (711520, "Gibraltar", "ENG", 3, 0),
    (710993, "Malta", "MLT", 3, 2),  # British fortress; board tag is MLT
    (905844, "Hong Kong", "ENG", 3, 0),
    (902453, "Singapore", "ENG", 3, 2),
    (903364, "EGY North", "ENG", 3, 2),  # Alexandria
    (711414, "London", "ENG", 0, 3),
    (711453, "East Kent", "ENG", 0, 2),
    (711391, "Birmingham", "ENG", 0, 2),
    (711490, "Edinburgh", "ENG", 0, 2),
    (711344, "Manchester", "ENG", 0, 2),
    # --- United States ---
    (800600, "Virginia East", "USA", 3, 0),  # Norfolk
    (802049, "Los Angeles", "USA", 2, 3),  # San Diego / LA
    (800023, "Alameda", "USA", 3, 0),  # San Francisco Bay
    (800094, "Hawaii", "USA", 3, 2),  # Pearl Harbor
    (802754, "New York East", "USA", 3, 2),
    (800626, "Washington West", "USA", 2, 0),  # Seattle
    (800282, "Massachusetts", "USA", 2, 0),  # Boston
    (904687, "Manila", "USA", 3, 2),
    (800792, "Washington", "USA", 0, 3),
    (800527, "Texas East", "USA", 0, 2),
    (800130, "Illinois North", "USA", 0, 2),  # Chicago hinterland
    # --- Soviet Union ---
    (903532, "Leningrad", "SOV", 3, 3),
    (906004, "Crimean ASSR", "SOV", 3, 2),  # Sevastopol
    (903528, "RUS East", "SOV", 3, 2),  # Vladivostok
    (903498, "RUS North", "SOV", 3, 0),  # Murmansk / Archangel
    (906001, "Odessa", "SOV", 3, 0),
    (903534, "Moscow", "SOV", 0, 3),
    (906000, "Kiev", "SOV", 0, 2),
    (906002, "Kharkiv", "SOV", 0, 2),
    # --- Japan ---
    (903995, "Tokyo", "JAP", 3, 3),  # Yokosuka / Tokyo
    (904010, "Tokyo Bay", "JAP", 3, 0),  # Yokosuka
    (904011, "Kure", "JAP", 3, 0),
    (904002, "Sasebo", "JAP", 3, 2),  # Sasebo / Nagasaki / Kyushu
    (903986, "Osaka", "JAP", 2, 3),
    (904024, "Maizuru", "JAP", 2, 0),
    (904000, "Ominato", "JAP", 2, 0),
    (904031, "Hokkaido", "JAP", 0, 2),
    (903981, "Formosa", "JAP", 2, 0),
    (903971, "Takao", "JAP", 2, 2),  # Taiwan
    (903922, "Busan", "JAP", 2, 0),
    (903942, "Seoul", "JAP", 0, 2),
    (903951, "Manchuria", "JAP", 0, 2),
    # --- Secondary powers ---
    (710629, "A Coruña", "SPA", 3, 0),  # Ferrol
    (710678, "Murcia", "SPA", 2, 0),  # Cartagena
    (710671, "Cádiz", "SPA", 3, 0),
    (710643, "Madrid", "SPA", 0, 3),
    (710677, "Sevilla", "SPA", 0, 2),
    (711025, "Groot-Rijnmond", "NLD", 3, 0),  # Rotterdam
    (711013, "Kop van Noord-Holland", "NLD", 2, 0),  # Den Helder
    (711019, "Amsterdam", "NLD", 0, 2),
    (902787, "Batavia", "NLD", 2, 0),
    (711089, "Trójmiejski", "POL", 3, 0),  # Gdynia
    (711112, "Warsaw", "POL", 0, 3),
    (711048, "Krakow", "POL", 0, 2),
    (710583, "Πειραιάς", "GRE", 3, 0),  # Piraeus
    (710579, "Κεντρικός Τομέας Αθηνών", "GRE", 0, 3),
    (711254, "İstanbul", "TUR", 3, 0),
    (711260, "İzmir", "TUR", 2, 0),
    (711276, "Ankara", "TUR", 0, 3),
    (711213, "Stockholm", "SWE", 2, 2),
    (903089, "AUS East", "ENG", 2, 2),  # Sydney theater (sparse RoW)
    (903021, "Halifax", "ENG", 2, 0),
    (903078, "Vancouver", "ENG", 2, 0),
    (902969, "BRA South", "BRA", 2, 0),  # Rio de Janeiro theater
    (903418, "ARG East", "ARG", 2, 0),  # Buenos Aires theater
    (906124, "Shanghai", "CHI", 3, 0),
    (906014, "Guangzhou", "CHI", 2, 0),  # Canton
    (902590, "Nanking", "CHI", 0, 2),
)

MAJOR_TAGS: Tuple[str, ...] = ("ITA", "GER", "FRA", "ENG", "USA", "SOV", "JAP")

ITA_PORT_NEEDLES: Tuple[str, ...] = (
    "taranto",
    "la spezia",
    "naples",
    "genova",
    "venezia",
    "trieste",
)
ITA_AIR_NEEDLES: Tuple[str, ...] = (
    "rome",
    "milan",
    "torino",
    "palermo",
    "catania",
    "lby west",
    "lby east",
)


def _load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def load_owners(path: Path = OWN_PATH) -> Dict[str, str]:
    raw = _load_json(path)
    owners = raw.get("owners", raw)
    if not isinstance(owners, dict):
        return {}
    return {str(k): str(v) for k, v in owners.items() if str(k).isdigit()}


def load_adjacency(path: Path = ADJ_PATH) -> Dict[str, List[int]]:
    raw = _load_json(path)
    adj = raw.get("adjacency", raw)
    out: Dict[str, List[int]] = {}
    if not isinstance(adj, dict):
        return out
    for k, v in adj.items():
        if not isinstance(v, list):
            continue
        out[str(k)] = [int(n) for n in v]
    return out


def sea_and_lake_ids(path: Path = TERRAIN_PATH) -> Tuple[Set[int], Set[int]]:
    raw = _load_json(path)
    provs = raw.get("provinces", raw)
    sea: Set[int] = set()
    lake: Set[int] = set()
    if not isinstance(provs, dict):
        return sea, lake
    for pid_s, row in provs.items():
        if not str(pid_s).isdigit() or not isinstance(row, dict):
            continue
        pid = int(pid_s)
        dom = str(row.get("domain", "")).strip().lower()
        terr = str(row.get("terrain", "")).strip().lower()
        if pid >= 950000 or dom in WATER_DOMAINS or terr in WATER_DOMAINS:
            if dom in LAKE_DOMAINS:
                lake.add(pid)
            else:
                sea.add(pid)
        elif dom in LAKE_DOMAINS or terr in LAKE_DOMAINS:
            lake.add(pid)
    return sea, lake


def is_sea_adjacent(
    pid: int,
    adjacency: Mapping[str, Sequence[int]],
    sea_ids: Set[int],
) -> bool:
    if int(pid) in sea_ids or int(pid) >= 950000:
        return False
    for n in adjacency.get(str(int(pid)), []):
        if int(n) in sea_ids:
            return True
    return False


def maritime_port_pids() -> Set[int]:
    return {int(pid) for pid, _n, _o, port, _air in SEED_ROWS if int(port) > 0}


def inland_forbidden_port_pids() -> Set[int]:
    return set(int(p) for p in INLAND_FORBIDDEN_PORT_PIDS)


def is_port_coastal_allowed(
    pid: int,
    adjacency: Mapping[str, Sequence[int]],
    sea_ids: Set[int],
) -> bool:
    pid_i = int(pid)
    if pid_i in inland_forbidden_port_pids():
        return False
    if pid_i in sea_ids or pid_i >= 950000:
        return False
    if is_sea_adjacent(pid_i, adjacency, sea_ids):
        return True
    return pid_i in maritime_port_pids()


def clamp_port_level(level: int) -> int:
    return max(PORT_LEVEL_MIN, min(PORT_LEVEL_MAX, int(level)))


def clamp_airfield_level(level: int) -> int:
    return max(AIRFIELD_LEVEL_MIN, min(AIRFIELD_LEVEL_MAX, int(level)))


def merged_seed_levels() -> Dict[int, Dict[str, int]]:
    out: Dict[int, Dict[str, int]] = {}
    for pid, _name, _owner, port, air in SEED_ROWS:
        rec = out.setdefault(int(pid), {"port_level": 0, "airfield_level": 0})
        rec["port_level"] = max(int(rec["port_level"]), clamp_port_level(port))
        rec["airfield_level"] = max(int(rec["airfield_level"]), clamp_airfield_level(air))
    return out


def geometry_ids(path: Path = GEO_PATH) -> Set[int]:
    raw = _load_json(path)
    provs = raw.get("provinces", [])
    ids: Set[int] = set()
    if isinstance(provs, list):
        for p in provs:
            if isinstance(p, dict) and "id" in p:
                ids.add(int(p["id"]))
    elif isinstance(provs, dict):
        for k in provs.keys():
            if str(k).isdigit():
                ids.add(int(k))
    return ids


def economy_provinces(path: Path = ECON_PATH) -> Dict[str, Dict[str, Any]]:
    raw = _load_json(path)
    provs = raw.get("provinces", {})
    if not isinstance(provs, dict):
        return {}
    return provs


def city_names(path: Path = CITY_PATH) -> Dict[int, str]:
    raw = _load_json(path)
    provs = raw.get("provinces", {})
    out: Dict[int, str] = {}
    if not isinstance(provs, dict):
        return out
    for k, row in provs.items():
        if not str(k).isdigit() or not isinstance(row, dict):
            continue
        name = str(row.get("city_name") or row.get("name") or "").strip()
        if name:
            out[int(k)] = name
    return out


def apply_seeds_to_economy(
    write: bool = False,
    econ_path: Path = ECON_PATH,
) -> Dict[str, Any]:
    raw = _load_json(econ_path)
    provs = raw.get("provinces", {})
    if not isinstance(provs, dict):
        raise ValueError("economy layer missing provinces dict")
    seeds = merged_seed_levels()
    geo_ids = geometry_ids()
    owners = load_owners()
    adj = load_adjacency()
    sea_ids, _lakes = sea_and_lake_ids()
    missing: List[int] = []
    landlocked: List[int] = []
    patched = 0
    for pid, levels in seeds.items():
        key = str(pid)
        if key not in provs or pid not in geo_ids:
            missing.append(pid)
            continue
        port_lv = int(levels["port_level"])
        air_lv = int(levels["airfield_level"])
        if port_lv > 0 and not is_port_coastal_allowed(pid, adj, sea_ids):
            landlocked.append(pid)
            continue
        if pid in FAC1A_AIRFIELD_PIDS:
            air_lv = 0
        row = provs[key]
        if not isinstance(row, dict):
            continue
        if port_lv > 0:
            row["port_level"] = port_lv
        elif "port_level" in row:
            del row["port_level"]
        if air_lv > 0:
            row["airfield_level"] = air_lv
        elif "airfield_level" in row:
            del row["airfield_level"]
        patched += 1
    if write:
        econ_path.write_text(
            json.dumps(raw, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
    return {
        "ok": not missing and not landlocked,
        "patched": patched,
        "missing": missing,
        "landlocked": landlocked,
        "wrote": bool(write),
        "path": str(econ_path),
    }


def count_seeded_from_economy(provs: Mapping[str, Any]) -> Dict[str, Any]:
    ports = 0
    airs = 0
    port_pids: List[int] = []
    air_pids: List[int] = []
    by_tag_ports: Dict[str, int] = {}
    by_tag_airs: Dict[str, int] = {}
    owners = load_owners()
    for k, row in provs.items():
        if not str(k).isdigit() or not isinstance(row, dict):
            continue
        pid = int(k)
        tag = owners.get(str(pid), "")
        pl = clamp_port_level(int(row.get("port_level", row.get("ports", 0)) or 0))
        al = clamp_airfield_level(
            int(row.get("airfield_level", row.get("airport_level", row.get("airfields", 0))) or 0)
        )
        if pl > 0:
            ports += 1
            port_pids.append(pid)
            by_tag_ports[tag] = by_tag_ports.get(tag, 0) + 1
        if al > 0:
            airs += 1
            air_pids.append(pid)
            by_tag_airs[tag] = by_tag_airs.get(tag, 0) + 1
    return {
        "port_n": ports,
        "airfield_n": airs,
        "port_pids": port_pids,
        "airfield_pids": air_pids,
        "ports_by_tag": by_tag_ports,
        "airfields_by_tag": by_tag_airs,
    }


def named_hits(needles: Iterable[str], names: Mapping[int, str]) -> Dict[str, List[int]]:
    out: Dict[str, List[int]] = {}
    for needle in needles:
        nlow = needle.strip().lower()
        hits: List[int] = []
        for pid, name in names.items():
            if nlow in name.lower():
                hits.append(pid)
        out[needle] = hits
    return out


def validate_seeded_layer(
    econ_path: Path = ECON_PATH,
) -> Dict[str, Any]:
    provs = economy_provinces(econ_path)
    geo_ids = geometry_ids()
    adj = load_adjacency()
    sea_ids, _lakes = sea_and_lake_ids()
    names = city_names()
    counts = count_seeded_from_economy(provs)
    reasons: List[str] = []
    landlocked: List[int] = []
    oob: List[int] = []
    missing_ids: List[int] = []
    cap_fail: List[str] = []
    for pid in counts["port_pids"]:
        key = str(pid)
        if key not in provs or pid not in geo_ids:
            missing_ids.append(pid)
            continue
        row = provs[key]
        pl = int(row.get("port_level", 0) or 0)
        if pl < 1 or pl > PORT_LEVEL_MAX:
            cap_fail.append("port %d lv=%d" % (pid, pl))
        if not is_port_coastal_allowed(pid, adj, sea_ids):
            landlocked.append(pid)
    for pid in counts["airfield_pids"]:
        key = str(pid)
        if key not in provs or pid not in geo_ids:
            missing_ids.append(pid)
            continue
        row = provs[key]
        al = int(row.get("airfield_level", 0) or 0)
        if al < 1 or al > AIRFIELD_LEVEL_MAX:
            cap_fail.append("airfield %d lv=%d" % (pid, al))
        if pid >= 950000 or pid in sea_ids:
            oob.append(pid)
    if counts["port_n"] <= 0:
        reasons.append("global_ports_zero")
    if counts["airfield_n"] <= 0:
        reasons.append("global_airfields_zero")
    owners = load_owners()
    by_tag_p = counts["ports_by_tag"]
    by_tag_a = counts["airfields_by_tag"]
    # Malta is MLT on this board; ENG still needs home/empire ports.
    for tag in MAJOR_TAGS:
        if int(by_tag_p.get(tag, 0)) <= 0:
            reasons.append("major_ports_zero_%s" % tag)
        if int(by_tag_a.get(tag, 0)) <= 0:
            reasons.append("major_airfields_zero_%s" % tag)
    ita_ports = named_hits(ITA_PORT_NEEDLES, names)
    for needle, hits in ita_ports.items():
        seeded = [p for p in hits if p in counts["port_pids"]]
        if not seeded:
            reasons.append("ita_port_missing_%s" % needle.replace(" ", "_"))
    ita_air = named_hits(("rome", "milan", "torino", "palermo"), names)
    for needle, hits in ita_air.items():
        seeded = [p for p in hits if p in counts["airfield_pids"]]
        if not seeded:
            reasons.append("ita_air_missing_%s" % needle)
    libya_air = [
        p
        for p in counts["airfield_pids"]
        if owners.get(str(p), "") == "ITA" and p >= 900000
    ]
    if not libya_air:
        reasons.append("ita_air_missing_libya")
    if landlocked:
        reasons.append("landlocked_ports=%s" % landlocked)
    if missing_ids:
        reasons.append("missing_ids=%s" % missing_ids)
    if cap_fail:
        reasons.append("cap_fail=%s" % cap_fail)
    if oob:
        reasons.append("sea_airfields=%s" % oob)
    loader = LOADER_GD.read_text(encoding="utf-8") if LOADER_GD.is_file() else ""
    if "port_level" not in loader or "airfield_level" not in loader:
        reasons.append("loader_missing_economy_port_airfield")
    if "_apply_economy_facilities_to_province" not in loader:
        reasons.append("loader_missing_apply_economy_facilities")
    ok = not reasons
    return {
        "ok": ok,
        "reasons": reasons,
        "counts": counts,
        "landlocked": landlocked,
        "ita_ports": ita_ports,
        "owners_sample": {t: by_tag_p.get(t, 0) for t in MAJOR_TAGS},
        "air_sample": {t: by_tag_a.get(t, 0) for t in MAJOR_TAGS},
    }


def build_t11_starting_ports_airfields_product(write: bool = False) -> Dict[str, Any]:
    applied = apply_seeds_to_economy(write=write)
    report = validate_seeded_layer()
    return {
        "ok": bool(applied.get("ok") and report.get("ok")),
        "status": "PASS" if applied.get("ok") and report.get("ok") else "FAIL",
        "applied": applied,
        "report": report,
        "port_cap": PORT_LEVEL_MAX,
        "airfield_cap": AIRFIELD_LEVEL_MAX,
        "seed_rows": len(SEED_ROWS),
    }
