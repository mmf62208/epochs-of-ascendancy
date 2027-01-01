# Bundled example mods

This folder is **not loaded**. The game only reads `user://mods/` (see `docs/MODDING.md`).

Copy an example into your user mods directory and enable it in `load_order.json` to try an overlay.

The **first** listed enabled mod wins overlapping fields (top of the load-order list). Distinct fields from several mods merge.

```
user://mods/load_order.json
user://mods/<mod_id>/mod.json
user://mods/<mod_id>/data/...   # same paths as res://data/
```
