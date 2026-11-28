# RNG-DRIFT-C1 (#220 option C, slice 1)

Round 1 of a 3-round cap. Draft `MERGE: HOLD`. Seed pin is allowed to move.

## Fix

Option **1**: local `RandomNumberGenerator` inside `ProvinceInsight.get_battle_preview`.

Every `randf()` in the preview now draws from a stream seeded with

`hash([attacker.id, defender.id, day, run_seed])`

where `day` is `TimeManager.get_total_days_elapsed()` (0 if TimeManager is missing). Draw order is the same as before: encircled, sabotage fallback, leader_imp, counter, air_factors string, marine modifier. `encircled` / `leader_imp` / `counter` stay locals and are still not returned. CAS / Marines flavour lines keep the same thresholds, so the rough on-screen frequency is unchanged; a given pair is stable within a day.

Option 2 (drop the `can_assault_province` preview call) was not taken. `CombatResolver.get_province_battle_preview` is UI-only, but option 1 also covers MapRenderer hover, inspector blocks, and the assault gate in one place and never touches the global stream.

`TimeManager.gd` comment at `run_seed` was updated. No other manager `randf` / `randi` moved onto a dedicated sim RNG.

## Harness

`scripts/core/HeadlessRngDriftTwin1Test.gd` + `tools/eoa_rng_drift_twin1.sh`.

Boot and wipe match `HeadlessStrMd5Drift1Test` (supply deployments / registry / attrition + `FormationMovement` marches). Live-F5 day loop, AI production lines on, GER declares on POL. Each day gathers `SaveLoadManager._gather_save_data()` and `SaveStateHash.section_hashes`. First diverging day/section plus `SaveStateHash.first_diff` on that section.

- `control`: two in-process runs, same seed. Tip must print `first_div_day=NONE`.
- `preview`: run B calls `get_battle_preview` on a fixed list of K adjacent pairs every day before the tick (player hover). On this board that extra global `randf` is consumed but does not change section hashes: base and tip both print `NONE`. The #220 d30 controller-map split is `HeadlessSeedInvar1Test` seeds 1/2/3 (`run_seed` 1/2/3), which still differ after this fix with the same three `ctrl_md5` values. Remaining `run_seed` coupling is a later slice.
- Seeds 1/2/3 at d30: `HeadlessSeedInvar1Test` (or `RNG_TWIN_MODE=seeds`).

Not wired into `tools/eoa_full_test_gates.sh`.

## Pins

Perf4 seed pin **unchanged**: `20fe9063de285f19d4f9b8a105abfd31` on base `c38559c4` and on this tip. The hashed `multi_ai_decisions=` payload has no `randf`, and this 5-day path does not couple preview draws into that line. No pin files edited.

Identity / twin / trace (`d22b87cf` / `7abd07c2`, mutants `4a9c21e5` / `43e14082`) MATCH. Those pins were not edited.

## Measured (slice 1)

| Check | Base `c38559c4` | Tip |
|---|---|---|
| Twin control | first_div NONE, RESULT=PASS, ctrl_md5 `2d960fd8…` | same NONE, PASS, same ctrl_md5 |
| Twin preview (360 extra `get_battle_preview` calls) | RNG consumed on base; section hashes NONE; same ctrl_md5 | NONE, PASS, 360 calls, same ctrl_md5 |
| Seeds 1/2/3 at d30 | `2d960fd8…` / `c62ea066…` / `ea1339dc…`, SEED_VARIANCE=differs | identical three hashes, still differs |

Hover-before-tick on `run_seed=0` does not reproduce #220. The d30 controller-map split is other global `randf` after `seed(hash([run_seed, day]))` when `run_seed != 0`. Preview values never write the controller map. Named for slices 2–3; not fixed here.
