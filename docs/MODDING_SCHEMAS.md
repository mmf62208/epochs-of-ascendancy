# Data schemas (MODS-SCHEMA-1)

JSON Schema subset shipped as `data/schemas/*.json`, validated in GDScript (`ModSchema.gd`) with no extra dependencies. Engine code stays proprietary.

A broken mod is **skipped** (the game stays playable). The log and an in-game notice name the mod, file, JSON path, and expected vs found.

## Overlay vs base

| Mode | When | Required keys | Extra keys | Op-dicts |
|------|------|---------------|------------|----------|
| Overlay | every mod file, before apply | not enforced (partial patch) | allowed unless the schema sets `additionalProperties: false` | `_replace` / `_remove` / `_append` / `_patch` / `_merge_by` allowed where an **array** is expected. `_append` / `_patch` / `_remove` on an object is a type-change error (the mod is skipped). |
| Base | `HeadlessModsSchema1Test` only (not every startup) | enforced | extra keys allowed on these families | n/a |

Keys that start with `_` are treated as metadata (except as op-dict **values**).

## Families

| Family | Schema id | Typical paths | Root | Notes |
|--------|-----------|---------------|------|--------|
| Manifest | `mod_manifest` | `mod.json` | object | required `id`, `name`, `version`; optional `dependencies`, `load_after` |
| Load order | `load_order` | `user://mods/load_order.json` | object | Applied at scan. `mods[]` with `id` + optional `enabled`. Optional `conflict_choices` map (conflict key → chosen mod id). Invalid schema → no mods enabled. A non-boolean `enabled` skips that entry only (other mods still load). First listed enabled mod wins overlapping fields. |
| Nations | `nations` | `data/nations/*.json` | object | `tags[]` of `{tag, name, color, flag}` |
| Scenarios | `scenario` | `data/scenarios/*.json` | object | `name`, `start_date`, `countries[]`. `use_province_data_dir` is **forbidden on overlays** (`x-mod-forbidden`; swapping it would change the province ID set). Base files may still contain it. |
| Campaign rules | `campaign_rules` | `data/scenarios/campaign_rules_1936.json` | object | war/peace knobs + `tag_names` |
| Technology trees | `technology_tree` | `data/technology/trees/*.json` | object | keys are tech ids |
| Starting tech | `technology_starting` | `data/technology/starting/*.json` | object | `defaults` + `countries` |
| Modules | `module` | `data/modules/*.json` | object | required `id`, `name` |
| Unit templates | `unit_template` | `data/unit_templates/*.json` | object | required `id`, `name` |
| Leaders | `leaders` | `data/leaders/historical_*.json` | object | `leaders[]` with `leader_id` |
| Traits | `leader_traits` | `data/leaders/traits.json` | object | keys are trait ids |
| Doctrine paths | `doctrine_paths` | `data/leaders/doctrine_training_paths.json` | object | keys are path ids |
| Decisions | `decisions` | `data/decisions/opening_1936.json` | object | `countries.<TAG>.choices[]` |
| Production | `production` | `data/production/*.json` | object | including `tooling.max_efficiency` |
| Combat rules | `combat_rules` | `data/combat/combat_rules.json` | object | strict: unknown keys are rejected; terrain maps hold numbers. Same first-listed-wins / `conflict_choices` as other families. |
| Research rules | `technology_research_rules` | `data/technology/research_rules.json` | object | strict fixed objects and semantic checks; enabled only by `EOA_RESEARCH_SLOTS=1` |
| Missions | `missions` | `data/agents/mission_definitions.json` | object | keys are mission ids |
| Spirits | `spirits` | `data/national/spirit_definitions.json` | object | keys are spirit ids |

Not covered (same list as `docs/MODDING.md`): focus trees, campaign Ink, settings, tutorial, briefing, map geometry loaders, PCK / script hooks / Workshop.

Research-rules overlays are partial patches, but the merged result is validated. When `EOA_RESEARCH_SLOTS=1`, cumulative candidates are checked from highest priority to lowest, with higher-priority mods retaining their field values; a later invalid candidate skips that whole mod. The usual listed load order remains authoritative, so the first valid same-field overlay wins. New technology-tree checks are selected only while the switch is enabled; legacy validation remains unchanged when it is off.

## Errors the loader reports

| Problem | Skip message contains |
|---------|------------------------|
| Invalid overlay JSON | `invalid JSON` |
| Type mismatch | JSON path + `expected` type + `found` |
| Unknown target path | `unknown target file` |
| Missing `mod.json` id/name/version | `missing` / `name` / `version` |
| Missing dependency | `missing dependency '<id>'` (a skipped dependency counts as missing, transitively) |
| Load-order cycle | `load-order cycle:` |
| Invalid `load_order.json` schema | `load_order.json schema:` — no mods enabled |
| Overlay `use_province_data_dir` | `use_province_data_dir` / `mods cannot change` |
| Operator on an object (`_append` / `_patch` onto e.g. `tooling`) | `operator _append is not allowed on object` |
| Keyless, non-object, or ambiguous `_patch` | `keyless` / `non-object` / `ambiguous` — the mod is skipped |

## Example overlay (valid)

`user://mods/schema_ok/mod.json`:

```json
{
  "id": "schema_ok",
  "name": "Schema OK",
  "version": "1.0.0"
}
```

`user://mods/schema_ok/data/production/production_line_rules.json`:

```json
{
  "tooling": {
    "max_efficiency": 77
  }
}
```

A type error (`"max_efficiency": "hot"`) skips the whole mod, names `$.tooling.max_efficiency`, expected `number`, found `string "hot"`.
