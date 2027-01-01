# Modding (MODS-LOADER-1)

JSON overlays on base data. Engine code stays proprietary. No PCK loading, no Godot Mod Loader script hooks, no Steam Workshop in this slice.

Base files under `res://data/` are **never written**. With no mods enabled (the default, and all existing tests) every routed data read is the same parse as before.

## Folder layout

User-writable mods (the only location the loader reads):

```
user://mods/
  load_order.json
  my_mod/
    mod.json
    data/
      nations/nation_tags1.json
      production/production_line_rules.json
      ...
```

On Linux, `user://` is under `$XDG_DATA_HOME/godot/app_userdata/Epochs-of-Ascendancy/` (or `~/.local/share/...` when `XDG_DATA_HOME` is unset). Headless tests isolate this with fresh `XDG_DATA_HOME` / `XDG_CONFIG_HOME` / `XDG_CACHE_HOME` under `/tmp`.

`mods/` in this repo holds **bundled examples**. It is **not** loaded unless you copy a folder into `user://mods/` and enable it.

## Manifest (`mod.json`)

```json
{
  "id": "example_tooling_cap",
  "name": "Example: tooling cap",
  "version": "1.0.0",
  "dependencies": [],
  "load_after": []
}
```

- `id`, `name`, `version` are required fields (id is what load-order uses).
- `dependencies` / `load_after` are optional string arrays of other mod ids. They do **not** change who wins a field clash — listed order does. A missing dependency or a load-order cycle still skips that mod. **MODS-SCHEMA-1** skips overlays that fail schema / JSON / unknown-target checks (see `docs/MODDING_SCHEMAS.md`).

## Load order

`user://mods/load_order.json`:

```json
{
  "mods": [
    {"id": "example_tooling_cap", "enabled": true}
  ],
  "conflict_choices": {}
}
```

**Priority (MODS-PRIORITY-1):** the **first** listed enabled mod (top of this list) **wins** overlapping fields, like most mod managers. This is a change from the earlier last-listed-wins apply order.

- If the file is missing, **no mods apply** even if folders exist.
- Folders not listed are disabled.
- `"enabled": false` skips that mod.
- Listed order is priority: top of the list wins a same-field clash. Non-overlapping fields from several mods **merge** (both apply). `load_after` / `dependencies` do not reorder the list.
- Duplicate `id` values across folders skip that id with a clear error.
- A `load_order.json` row with a malformed `enabled` (not a boolean) skips that whole mod id for the load. A duplicate `id` row is skipped with a warning and the first entry is kept, including its enabled state and priority.
- Folder scan order is sorted. Symlinks under `user://mods/` that resolve outside that directory are refused (`DirAccess.is_link` / `read_link`; no `realpath` / `OS.execute`). A mod folder that is itself a symlink (including to another mod) is skipped. A `data/` folder that is a symlink is jailed the same way. Broken symlinks are reported as broken, not as "outside".
- Invalid JSON in any overlay file skips the **whole** mod (not just that file).

Startup prints `ModManager: no mods enabled (default)` or `ModManager: loaded N mod(s) in order: ...`.

## Merge rules

Overlays are JSON files whose path under `data/` matches `res://data/...`.

| Overlay shape | Result |
|---------------|--------|
| Object vs object | Deep-merge. Nested objects merge; scalars replace; arrays replace unless an op-dict is used. |
| Array vs array | **Replace** the whole array (top-of-list wins). |
| Scalar / type mismatch | Overlay replaces the base value. |

Op-dicts (the overlay value is an object that contains one of these keys):

| Key | Meaning |
|-----|---------|
| `_replace` | Use this value; ignore the base. |
| `_remove` | From an array: drop matching scalars, or objects whose `id` / `tag` / `leader_id` / `template_id` (or `_merge_by` key) matches. |
| `_append` | Append items. With `_merge_by`, upsert by that key (deep-merge existing objects). |
| `_patch` | Keyed upsert only. Uses `_merge_by` if set, otherwise `id` / `tag` / `leader_id` / `template_id` on each item. Existing objects are deep-merged; new keys are appended. Keyless or non-object items are dropped with a **warning** naming the mod and file (never appended as duplicates). If an item has more than one of those keys and they match **different** existing rows (e.g. `{tag: FRA, id: 1}` when FRA is not id 1), the item is dropped with the same warning — set `_merge_by` to pick one key. |
| `_merge_by` | `"id"` / `"tag"` / `"leader_id"` / `"template_id"` — keyed list merge. Required when a `_patch` item would otherwise match two different rows. |

Example — rename Germany in a `countries` array and add Italy, without replacing the rest:

```json
{
  "countries": {
    "_merge_by": "tag",
    "_append": [
      { "tag": "GER", "name": "German Reich" },
      { "tag": "ITA", "capital_province_id": 710963 }
    ]
  }
}
```

## Provenance

`ModManager.mods_that_touched(res_path)` returns the enabled mod ids that overlaid that file, in listed (priority) order.

## Conflicts and player choice

At load, `ModManager.get_conflicts()` lists every place two or more enabled mods write **different** values to the same file + record id (`_patch` / `_merge_by` keys) + **leaf** field (`file|record|a.b.c`, including nested fields inside keyed `_patch` items). Each row has `key`, a readable `label`, `mods` in priority order, per-mod value summaries, and the current `winner`. Applying a choice writes that leaf only; sibling fields from other mods stay.

Default winner is the top-of-list valid value (else the base game). A conflicting, invalid, or missing reference falls back the same way and is logged (`push_warning` plus the mod notice list, naming mod / file / path). Load always finishes. Whole-mod skip for invalid JSON/schema is unchanged.

`conflict_choices` in `load_order.json` maps a stable conflict key to a mod id. Choices survive restarts, reorders, and enable toggles. If the chosen mod is **uninstalled** or the conflict no longer exists, the choice is pruned from `load_order.json` (one warning). Installed-but-disabled choices are kept silently, excluded from the effective winner and from the save payload.

The AI and the player see the **same** resolved data (one resolution at load). Save files store the active mod list (ids, versions if present, order) and effective choices **only when at least one mod is enabled**. Leftover choices with nothing enabled still omit the `mods` key, so a no-mods save is byte-identical to main. On load, a different list or choices yields a non-blocking warning (`SaveLoadManager.mods_setup_mismatch`). A malformed `mods` field is reported unreadable (one warning). **Old saves without a `mods` key load as "no mods recorded" with no warning.**

Mod ids (load_order rows, `mod.json` id, choice values, save rows, `set_mod_enabled`) must match `^[a-z0-9_\\-]{1,64}$`. `..`, `/`, `\\`, absolute paths, empty values, and non-strings are skipped before any path join. `enabled` must be a JSON boolean.

## In-game UI (MODS-PRIORITY-1b)

Pause / Command Center **Settings** (not the title Main Menu) has a **MODS** block: listed order, enabled/disabled, and a Conflicts button. The conflict screen lets you pick the winner; that writes `conflict_choices`. After the loading screen finishes (never during it), a short notice lists skipped broken mods **with the reason** (mod, file, path, expected vs found) and the conflict count, with a link to that screen. This replaces the old loading-screen toast.

## Covered data families

Routed through `JsonDataLoader` (the choke point):

| Family | Paths / callers |
|--------|-----------------|
| Nations | `data/nations/` via any choke-point read (e.g. tests); nation catalog is small JSON |
| Scenarios | `data/scenarios/*.json` (`ScenarioLoader.load_scenario`, `ScenarioFactorySpawner`, `WarStateDomain`, SaveLoad tag names). **Not** province layers (blocked; see below). |
| Technology | `data/technology/trees/`, `data/technology/starting/` (`TechnologyManager`) |
| Units / equipment | `data/modules/`, `data/unit_templates/` (`DesignDataLoader`) |
| Leaders | `data/leaders/` traits, doctrine paths, historical rosters (`LeaderManager`) |
| Decisions | `data/decisions/opening_1936.json` (`OpeningDecisionsDomain`) |
| Production rules | `data/production/*.json` (`DesignDataLoader`, `ProductionManager`, `FactoryManager`, harvest/cost/retooling/starting queues) |
| Events-adjacent | `data/agents/mission_definitions.json`, `data/national/spirit_definitions.json` |
| Combat rules | `data/combat/combat_rules.json` (`CombatRules`, behind `EOA_COMBAT_RULES=1`). Same top-of-list-wins, field-level merge, and conflict map as every other family. |
| Research rules | `data/technology/research_rules.json` (`ResearchRules`, behind `EOA_RESEARCH_SLOTS=1`) |

### Research rules (RS-D1)

`data/technology/research_rules.json` is a schema-validated, default-off data family. Set `EOA_RESEARCH_SLOTS=1` to load it through the normal `JsonDataLoader` and `ModManager` priority chain; unset or clear the switch and `ResearchRules.rules()` returns an empty dictionary without loading or warning. Early-cost lookup precedence is node `research.early_extra_cost_by_year`, then the category band, then the global `early.extra_cost_by_year`. Mike-decided values are the two-year early window (+50% at one year and +150% at two years, locked and hidden beyond two years) and the 15% yearly agent cap; the other tuning values are proposals.

### Not yet covered

- New files that only exist in a mod (directory scans still list `res://data/...` only). Overlay **existing** files.
- `data/focus_trees/`, `data/campaign/`, `data/settings/`, `data/tutorial/`, `data/briefing/`, `data/map/`, peace `.dialogue` events
- `SystemTogglesDomain`, `TutorialGuideDomain`, `HistoryBriefingDomain`, `CampaignInkEndDomain`, `VictoryPathsDomain`, `DadBuild`, `AudioManager` manifests
- **Blocked (the mod is skipped, base value stays):** `use_province_data_dir` on scenario JSON — swapping it would load a different province set (`world_full` IDs). A root `_replace` on any `data/scenarios/*.json` file (it would drop `use_province_data_dir` if omitted). Province layers that carry province-ID keys, loaded through `ScenarioLoader._load_json_dict`: `province_adjacency.json`, `province_states.json`, `strategic_regions.json` / `strategic_regions_scaffold.json`, `province_economy_layer.json`, `hierarchy_scaffold.json`, `province_terrain_layer.json`, `province_city_layer.json`, `province_resources_layer.json`, `super_regions.json`, `project_sites.json`.
- Province **geometry** (`provinces_geometry.json`) is **not** overlayable: `ScenarioLoader.load_province_geometry` reads the file directly (not `JsonDataLoader`).
- `scripts/map/` loaders (`Factory.gd` rules duplicate, `MapTechnologyContext` gates) — left alone
- PCK / script hooks / Workshop (deferred)

## Tests

```bash
XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
  flock -n "$HOME/.eoa_godot.lock" \
  tools/run_godot.sh --headless --path . \
  -s res://scripts/core/HeadlessModsLoader1Test.gd
```

Wired on `tools/eoa_full_test_gates.sh --quick` as `headless_mods_loader1`.
