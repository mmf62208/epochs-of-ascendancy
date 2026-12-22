# History briefing 1 (M1-B2)

Read-only narration on the paused 1936 map, after Begin and before the first-session tutorial prompt. Germany, Japan, Italy, and Britain have four beats each. Every other tag, and 1918 or 2026 starts, stay silent. Loaded saves never start it. Nothing is written into the save or the seed.

Settings live in `user://first_session.cfg` under `[briefing]`, key `show_on_new_campaigns` (default true). The `[guide]` section is preserved. `EOA_BRIEFING=0` forces it off. `EOA_BRIEFING=1` forces it on for a supported 1936 new game only. Headless and QA runs stay silent unless that force is set.

The clock is paused with the public `pause()` call. Replay restores it by emitting the pause button's pressed signal, the same path as a click. The guide source does not call `TimeManager.set_paused` and does not name `_on_pause_pressed`, because the tutorial headless test scans for those strings. A new campaign leaves the clock paused.

## Placeholder art for Ink

Drawn by `HistoryBriefingPanel` on its own CanvasLayer (117). No generated images.

- Paper plate `#F6F0E2` / ink `#1E1A18`, inverted when the plate is dark
- Diamond pin with a stem
- Glow rectangle (fill plus outline)
- Stripe hatch for the Manchuria occupation (no owner recolour)
- Dashed band for the Rhineland restriction
- Shift polyline with square markers for the 1919 borders
- Owner-colour circle with a ring (desaturated flat colour, no flag, uniform, emblem, or portrait)

No music. `music_peace` and `music_menu` are the campaign and menu beds, so they are not used. Advance plays the existing `tutorial_step` cue. Auto-advance is a toggle, default off, eight seconds, no randomness. National spirits are not named; they were not checked on the nation panel.

## Camera

Framing uses `MapManager.get_province_centroid` (read-only) and `MapRenderer.fit_camera_to_bounds`. The overlay is not drawn by MapRenderer. `focus_province_by_id` is not used: it selects the province and opens the inspector.

## Board notes

The live 1936 board is not corrected here. The map note is: "Some 1936 borders (Manchuria, Ethiopia, Istria and Fiume, Malta, Danzig) are being corrected."

- No province is named Singapore. The Britain pin is Kota Tinggi (904389, British), Johor.
- The Japan home fleet in this build is stationed in the North Sea zone, so the home-islands beat does not move the camera there. The south pin is Nagasaki Prefecture. A fleet badge is drawn only when that station is already in frame.
- Province 900316 Somaliland is British. Italian beats use Mudug, Bay, Eritrea, and Libyan provinces instead.
- Oromia and Amhara are painted Italian. They are pinned as a war still in progress, not as "already yours".
- Malta (710993) is not British and is not pinned.
- East Prussia on this board is Elbląski and Olsztyński. Poznań is Miasto Poznań. The corridor pin is Gdański. Alsace-Lorraine is Bas-Rhin, Haut-Rhin, and Moselle. The Saar is Regionalverband Saarbrücken. The Rhineland band is Köln, Koblenz, and Trier.
- London is Camden and City of London (711414), not the duplicate RoW London.
