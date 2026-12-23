# scripts/ui/map/MapModeToolbar.gd
## Player-facing map mode toolbar (Political, Strain, Vitality, Development, Supply, Loyalty, Infra, Naval).
extends PanelContainer

const _HudIcons = preload("res://scripts/ui/HudIconLibrary.gd")
const _WxIcons = preload("res://scripts/ui/WeatherIconLibrary.gd")

signal mode_changed(mode: String)
signal layout_changed()

const MODES: Array[String] = [
	"political", "strain", "vitality", "development", "supply", "munitions", "loyalty", "infra", "naval", "weather", "resources", "states", "terrain"
]

const MODE_LABELS: Dictionary = {
	"political": "Political",
	"strain": "Strain",
	"vitality": "Vitality",
	"development": "Development",
	"supply": "Supply",
	"munitions": "Munitions",
	"loyalty": "Loyalty",
	"infra": "Infra",
	"naval": "Naval",
	"weather": "Weather",
	"resources": "Resources",
	"states": "States",
	"terrain": "Terrain",
}

const MODE_HINTS: Dictionary = {
	"political": "Clean country colors (default) · Highways: Supply/Infra view · Toggle highways: L",
	"strain": "Welfare / cultural strain (red-gray)",
	"vitality": "Settlement vitality (cyan-green)",
	"development": "Development level lighten",
	"supply": "Supply routes overlay · Toggle highways: L",
	"munitions": "Per-depot munitions stockpile heatmap (blue full → red empty)",
	"loyalty": "Foreign military loyalty tint",
	"infra": "Roads, rails, built infrastructure · Toggle highways: L",
	"naval": "Sea-zone theaters, chokepoints, coastal rims",
	"weather": "Ground state: dry / mud / snow / storm fills",
	"resources": "Strategic goods: oil / rubber / steel / coal (F9)",
	"states": "V3-style state fills from hierarchy membership (Shift+F9)",
	"terrain": "Clean terrain fills: plains / forest / mountains / desert (Ctrl+F9) · Highways: Supply/Infra view · Toggle highways: L",
}

## Weather legend hint appended for naval/supply mapmodes (weather expand surface).
const WEATHER_LEGEND_HINT := "Weather: dry·mud·snow/storm affect move/supply/spot (see inspector chip)"

## Pass 14/15: one-click mapmode preset bundles (mode + optional stack flags).
## stack flags: "supply" force supply overlay, "weather" force weather particles, "naval" secondary tint note.
const PRESETS: Array[Dictionary] = [
	{"id": "overview", "label": "Overview", "mode": "political", "stack": [], "hint": "Clean political colors"},
	{"id": "logistics", "label": "Logistics", "mode": "supply", "stack": [], "hint": "Supply routes + depots"},
	{"id": "corridor", "label": "Corridor", "mode": "supply", "stack": [], "hint": "Capital→front corridor (select province, press G)"},
	{"id": "fronts", "label": "Fronts", "mode": "political", "stack": ["live_fronts"], "hint": "Live multi-front border assault targets (press B)"},
	{"id": "war_loop", "label": "WarLoop", "mode": "political", "stack": ["war_loop"], "hint": "First-session war path: flow+fronts+assault brief (Shift+I)"},
	{"id": "theater", "label": "Theater", "mode": "naval", "stack": [], "hint": "Sea zones + chokepoints"},
	{"id": "climate", "label": "Climate", "mode": "weather", "stack": [], "hint": "Ground weather + particles"},
	{"id": "build", "label": "Build", "mode": "infra", "stack": [], "hint": "Roads / rails / infra density"},
	{"id": "resources", "label": "Resources", "mode": "resources", "stack": [], "hint": "Oil / rubber / steel / coal strategic map"},
	{"id": "states", "label": "States", "mode": "states", "stack": [], "hint": "V3-style state membership fills"},
	{"id": "terrain", "label": "Terrain", "mode": "terrain", "stack": [], "hint": "Clean plains/forest/mountain terrain view"},
	# Pass 15 multi-mode stacks
	{"id": "warpath", "label": "Warpath", "mode": "naval", "stack": ["supply"], "hint": "Naval theater + supply routes"},
	{"id": "stormops", "label": "StormOps", "mode": "weather", "stack": ["supply"], "hint": "Weather fills + supply overlay"},
	{"id": "buildnet", "label": "BuildNet", "mode": "infra", "stack": ["supply"], "hint": "Infra density + supply routes"},
	# Pass 16
	{"id": "society", "label": "Society", "mode": "vitality", "stack": ["strain"], "hint": "Settlement vitality + welfare strain"},
	{"id": "sealanes", "label": "SeaLanes", "mode": "supply", "stack": ["convoy_minimap", "naval"], "hint": "Supply routes + convoy minimap pips"},
	# Pass 17 multi-secondary
	{"id": "home_front", "label": "HomeFront", "mode": "vitality", "stack": ["strain", "loyalty"], "hint": "Vitality + strain + loyalty secondaries"},
	{"id": "econ_pulse", "label": "EconPulse", "mode": "development", "stack": ["strain", "vitality"], "hint": "Development + strain + vitality"},
	# Pass 22
	{"id": "ammo", "label": "Ammo", "mode": "munitions", "stack": ["supply"], "hint": "Depot munitions heatmap + supply routes"},
	{"id": "repair_ops", "label": "RepairOps", "mode": "infra", "stack": ["supply"], "hint": "Infra view + supply (use Repair queue chip)"},
	# Pass 28 munitions pack variants
	{"id": "ammo_occ", "label": "AmmoOcc", "mode": "munitions", "stack": ["supply", "munitions_occupied"], "hint": "Munitions focus: occupied depots only + supply"},
	{"id": "ammo_mine", "label": "AmmoMine", "mode": "munitions", "stack": ["supply", "munitions_mine"], "hint": "Munitions focus: player-controlled depots + supply"},
	{"id": "ammo_pack", "label": "AmmoPack", "mode": "munitions", "stack": ["supply", "convoy_minimap", "munitions_all"], "hint": "Full munitions pack: heatmap + supply + convoy pips"},
]

const COLLAPSED_HEIGHT := 28.0
const COLLAPSED_WIDTH := 148.0
const EXPANDED_HEIGHT := 56.0
## Pass 9: slightly taller when weather icon strip is shown.
const EXPANDED_HEIGHT_WX := 72.0
const EXPANDED_HEIGHT_PRESETS := 88.0

var _map_renderer: Node = null
var _buttons: Dictionary = {}
## Exclusive group so only the live mapmode chip stays pressed (F-keys + click).
var _mode_group: ButtonGroup = null
var _legend: Label = null
var _body: VBoxContainer = null
var _collapse_btn: Button = null
var _wx_row: HBoxContainer = null
var _wx_filter_btns: Dictionary = {}  # key -> Button
var _wx_filter_key: String = ""
var _preset_row: HFlowContainer = null
## Pass 18: chips showing active secondary mapmode tints from stacked presets.
var _secondary_row: HFlowContainer = null
var _mode_row: HFlowContainer = null
var _overflow_bin: Control = null
var _current_mode: String = "political"
var _collapsed: bool = true
var _secondary_rebuild_queued: bool = false
var _pending_secondary_stack: Array = []


func _ready() -> void:
	# IGNORE empty chrome + clip overflow. An unclipped preset HBox used to
	# paint/click across the full width (layer 20, above TopInfoBar layer 10)
	# and swallow 4x/pause after the panel expanded on Play softpipe.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_build_ui()


func live_f5_cannot_steal_top_bar() -> bool:
	return mouse_filter == Control.MOUSE_FILTER_IGNORE and clip_contents


func bind_map_renderer(renderer: Node) -> void:
	_map_renderer = renderer
	var live := "political"
	if renderer != null and "current_map_mode" in renderer:
		live = str(renderer.get("current_map_mode")).strip_edges().to_lower()
		if live.is_empty():
			live = "political"
		if bool(renderer.get("supply_mode")) and live != "infra":
			live = "supply"
	set_mode(live, false)


func is_collapsed() -> bool:
	return _collapsed


func get_panel_width() -> float:
	if _collapsed:
		return COLLAPSED_WIDTH
	var vp_w := 1280.0
	var vp := get_viewport()
	if vp != null:
		vp_w = vp.get_visible_rect().size.x
	return minf(620.0, maxf(240.0, vp_w - 24.0))


func get_panel_height() -> float:
	if _collapsed:
		return COLLAPSED_HEIGHT
	if _wx_row != null and _wx_row.visible:
		return EXPANDED_HEIGHT_PRESETS + COLLAPSED_HEIGHT + 6.0
	return (EXPANDED_HEIGHT_PRESETS if _preset_row != null else EXPANDED_HEIGHT) + COLLAPSED_HEIGHT + 6.0


func _input(event: InputEvent) -> void:
	if _collapsed or not is_visible_in_tree():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if not get_live_panel_rect().has_point(mb.position):
				set_collapsed(true)


## Painted Map Mode chrome, including wrapped Preset/Overview chips that may
## grow past get_panel_height(). NEXT sits outside this rect.
func get_live_panel_rect() -> Rect2:
	if not is_inside_tree():
		return Rect2()
	var r := get_global_rect()
	var rows: Array[Control] = []
	if _body is Control:
		rows.append(_body as Control)
	if _mode_row is Control:
		rows.append(_mode_row as Control)
	if _preset_row is Control:
		rows.append(_preset_row as Control)
	if _legend is Control:
		rows.append(_legend as Control)
	if _wx_row is Control:
		rows.append(_wx_row as Control)
	if _secondary_row is Control:
		rows.append(_secondary_row as Control)
	for row in rows:
		if row == null or not row.is_visible_in_tree():
			continue
		var rr := row.get_global_rect()
		if rr.size.x > 1.0 and rr.size.y > 1.0:
			r = r.merge(rr)
	return r


func _build_ui() -> void:
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.clip_contents = true
	add_child(outer)

	_collapse_btn = Button.new()
	_collapse_btn.name = "BtnMapModePill"
	_collapse_btn.focus_mode = Control.FOCUS_NONE
	_collapse_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_collapse_btn.custom_minimum_size = Vector2(140, 28)
	_collapse_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_collapse_btn.add_theme_font_size_override("font_size", 12)
	_collapse_btn.tooltip_text = "Click to expand or collapse Map Modes"
	_collapse_btn.pressed.connect(_toggle_collapsed)
	outer.add_child(_collapse_btn)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 2)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.clip_contents = true
	_body.visible = not _collapsed
	outer.add_child(_body)
	_update_collapse_pill_text()

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(title_row)

	var title := Label.new()
	title.text = "Map Mode"
	title.add_theme_font_size_override("font_size", 12)
	title_row.add_child(title)

	_mode_row = HFlowContainer.new()
	_mode_row.add_theme_constant_override("h_separation", 3)
	_mode_row.add_theme_constant_override("v_separation", 3)
	_mode_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mode_row.clip_contents = true
	_body.add_child(_mode_row)
	_overflow_bin = Control.new()
	_overflow_bin.name = "OverflowBin"
	_overflow_bin.visible = false
	_overflow_bin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overflow_bin)

	_mode_group = ButtonGroup.new()
	_mode_group.allow_unpress = false
	for mode in MODES:
		var btn := Button.new()
		btn.text = MODE_LABELS.get(mode, mode.capitalize())
		btn.toggle_mode = true
		btn.button_group = _mode_group
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 11)
		btn.custom_minimum_size = Vector2(0, 28)
		btn.tooltip_text = str(MODE_HINTS.get(mode, mode))
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		# Retrowave map-mode icons (HudIconLibrary)
		var mode_tex: Texture2D = _HudIcons.map_mode_icon(mode, 32)
		if mode_tex != null:
			_HudIcons.apply_button_icon(btn, mode_tex, true)
		var mode_id: String = str(mode)
		btn.toggled.connect(func(pressed: bool) -> void:
			if pressed:
				_on_mode_pressed(mode_id)
		)
		_mode_row.add_child(btn)
		_buttons[mode] = btn
	_sync_mode_chip_pressed()

	# Pass 14: quick mapmode presets. FIRST20-P2: HFlow + More ▾ overflow.
	_preset_row = HFlowContainer.new()
	_preset_row.add_theme_constant_override("h_separation", 4)
	_preset_row.add_theme_constant_override("v_separation", 4)
	_preset_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preset_row.clip_contents = true
	_body.add_child(_preset_row)
	_build_preset_row()

	# Pass 18: active secondary tint legend chips.
	_secondary_row = HFlowContainer.new()
	_secondary_row.add_theme_constant_override("h_separation", 4)
	_secondary_row.add_theme_constant_override("v_separation", 4)
	_secondary_row.visible = false
	_body.add_child(_secondary_row)

	# Pass 9: weather icon legend strip (dry / mud / snow / storm).
	_wx_row = HBoxContainer.new()
	_wx_row.add_theme_constant_override("separation", 10)
	_wx_row.visible = false
	_body.add_child(_wx_row)
	_build_weather_icon_legend()

	_legend = Label.new()
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.add_theme_font_size_override("font_size", 10)
	_legend.modulate = Color(0.85, 0.9, 1.0, 0.85)
	_body.add_child(_legend)
	_update_legend("political")


func _build_preset_row() -> void:
	if _preset_row == null:
		return
	_discard_row_children(_preset_row)
	var cap := Label.new()
	cap.text = "Preset"
	cap.add_theme_font_size_override("font_size", 10)
	cap.modulate = Color(0.7, 0.85, 1.0, 0.9)
	var chips: Array[Control] = []
	for p in PRESETS:
		var label: String = str(p.get("label", p.get("id", "Preset")))
		var mode: String = str(p.get("mode", "political"))
		var hint: String = str(p.get("hint", mode))
		var stack: Array = p.get("stack", []) as Array if p.get("stack") is Array else []
		var btn := Button.new()
		btn.text = label
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 22)
		btn.add_theme_font_size_override("font_size", 10)
		var stack_s := ""
		if not stack.is_empty():
			var parts: PackedStringArray = PackedStringArray()
			for sx in stack:
				parts.append(str(sx))
			stack_s = " + " + "+".join(parts)
		btn.tooltip_text = "%s → %s%s" % [label, hint, stack_s]
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		var m: String = mode
		var lbl: String = label
		var st: Array = stack.duplicate()
		btn.pressed.connect(func() -> void:
			_apply_preset(m, lbl, st)
		, CONNECT_DEFERRED)
		# Icon: prefer preset id (fronts / war_loop), then base mapmode stem.
		var preset_id: String = str(p.get("id", "")).strip_edges().to_lower()
		var mode_tex: Texture2D = _HudIcons.map_mode_icon(preset_id, 32) if not preset_id.is_empty() else null
		if mode_tex == null:
			mode_tex = _HudIcons.map_mode_icon(mode, 32)
		if mode_tex != null:
			btn.icon = mode_tex
			btn.expand_icon = true
		# Stacked presets get a subtle warm tint so they read as composite.
		if not stack.is_empty():
			btn.modulate = Color(1.08, 0.95, 1.05, 1.0)
		chips.append(btn)
	_pack_flow_with_more(_preset_row, cap, chips)


func _apply_preset(mode: String, label: String = "", stack: Array = []) -> void:
	set_mode(mode, true)
	# Stream 2: WarLoop — first-session flow + fronts + assault brief (Shift+I).
	var wants_war_loop := false
	for sxw in stack:
		if str(sxw).strip_edges().to_lower() == "war_loop":
			wants_war_loop = true
			break
	if wants_war_loop and _map_renderer != null and _map_renderer.has_method("show_first_session_war_path"):
		var wr: Dictionary = _map_renderer.call("show_first_session_war_path")
		if _legend != null:
			_legend.text = str(wr.get("toast", "WarLoop · Shift+I"))
		return
	# Phase C: Fronts preset opens live border assault surface (same as KEY_B).
	var wants_fronts := false
	for sx0 in stack:
		if str(sx0).strip_edges().to_lower() == "live_fronts":
			wants_fronts = true
			break
	if wants_fronts and _map_renderer != null and _map_renderer.has_method("show_live_border_fronts"):
		var fr: Dictionary = _map_renderer.call("show_live_border_fronts")
		if _legend != null:
			_legend.text = str(fr.get("toast", "Fronts · B"))
		# Still apply residual stack flags without re-entering fronts loop.
		var rest: Array = []
		for sx1 in stack:
			if str(sx1).strip_edges().to_lower() != "live_fronts":
				rest.append(sx1)
		if _map_renderer.has_method("apply_mapmode_preset_stack") and not rest.is_empty():
			_map_renderer.call("apply_mapmode_preset_stack", mode, rest)
		return
	# Pass 15: apply stack flags on MapRenderer (supply overlay / weather particles).
	if _map_renderer != null and _map_renderer.has_method("apply_mapmode_preset_stack"):
		_map_renderer.call("apply_mapmode_preset_stack", mode, stack)
	else:
		_apply_stack_fallback(stack)
	_schedule_secondary_rebuild(stack)
	if _legend != null and not label.is_empty():
		var extra := ""
		if not stack.is_empty():
			var parts2: PackedStringArray = PackedStringArray()
			for sx2 in stack:
				parts2.append(str(sx2))
			extra = " +" + "+".join(parts2)
		_legend.text = "Preset: %s → %s%s" % [label, MODE_LABELS.get(mode, mode), extra]


## Phase C: legend text from MapRenderer.show_live_border_fronts list.
func set_fronts_legend(text: String) -> void:
	if _legend == null:
		return
	_legend.text = str(text)
	_legend.visible = true


## Pass 18: show chips for active secondary tint modes (strain/vitality/loyalty/development).
func _secondary_row_is_clear() -> bool:
	if _secondary_row == null:
		return true
	if _secondary_row.visible:
		return false
	return _secondary_row.get_child_count() == 0


func _rebuild_secondary_tint_chips(stack: Array, primary_mode: String = "") -> void:
	if _secondary_row == null:
		return
	var pm_early := primary_mode.strip_edges().to_lower()
	var primary_ix_early := pm_early in ["strain", "vitality", "development", "loyalty", "munitions"]
	if stack.is_empty() and not primary_ix_early and _secondary_row_is_clear():
		return
	_discard_row_children(_secondary_row)
	var pm := primary_mode.strip_edges().to_lower()
	var secs: Array = []
	for s in stack:
		var sk := str(s).strip_edges().to_lower()
		if sk in ["strain", "vitality", "development", "loyalty"] and sk != pm:
			if sk not in secs:
				secs.append(sk)
	# Also read live secondaries from renderer if present.
	if _map_renderer != null and "debug_tint_mode_secondaries" in _map_renderer:
		var live = _map_renderer.debug_tint_mode_secondaries
		if live is Array:
			for sk2 in live:
				var k2 := str(sk2).strip_edges().to_lower()
				if k2 in ["strain", "vitality", "development", "loyalty"] and k2 not in secs:
					secs.append(k2)
	# Pass 22: show intensity presets when primary is intensity-linked even with no secondaries.
	var primary_ix := pm in ["strain", "vitality", "development", "loyalty", "munitions"]
	if secs.is_empty() and not primary_ix:
		_secondary_row.visible = false
		layout_changed.emit()
		return
	_secondary_row.visible = true
	var cap := Label.new()
	cap.text = "2nd" if not secs.is_empty() else "Intensity"
	cap.add_theme_font_size_override("font_size", 10)
	cap.modulate = Color(0.75, 0.85, 1.0, 0.9)
	var chips: Array[Control] = []
	# FIRST20-P2 F7: Intensity Low/Med/High/Max + legend swatch.
	var preset_cell := VBoxContainer.new()
	preset_cell.add_theme_constant_override("separation", 1)
	var preset_lbl := Label.new()
	preset_lbl.text = "Intensity"
	preset_lbl.add_theme_font_size_override("font_size", 12)
	preset_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preset_lbl.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	preset_cell.add_child(preset_lbl)
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 2)
	preset_cell.add_child(preset_row)
	for pdef in [
		{"id": "soft", "label": "Low", "hint": "Low intensity 0.5"},
		{"id": "med", "label": "Med", "hint": "Medium intensity 1.0"},
		{"id": "hard", "label": "High", "hint": "High intensity 1.5"},
		{"id": "max", "label": "Max", "hint": "Max intensity 2.0"},
	]:
		var pb := Button.new()
		pb.text = str(pdef["label"])
		pb.focus_mode = Control.FOCUS_NONE
		pb.custom_minimum_size = Vector2(0, 28)
		pb.add_theme_font_size_override("font_size", 11)
		pb.tooltip_text = str(pdef["hint"])
		var pid: String = str(pdef["id"])
		pb.pressed.connect(func() -> void:
			_on_intensity_preset(pid, secs)
		, CONNECT_DEFERRED)
		preset_row.add_child(pb)
	preset_cell.add_child(_make_intensity_legend_swatch())
	chips.append(preset_cell)
	for sk3 in secs:
		# Pass 19/20: toggle chip + intensity slider.
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 1)
		var chip := Button.new()
		chip.toggle_mode = true
		chip.button_pressed = true
		chip.focus_mode = Control.FOCUS_NONE
		chip.text = MODE_LABELS.get(str(sk3), str(sk3).capitalize())
		chip.add_theme_font_size_override("font_size", 10)
		chip.custom_minimum_size = Vector2(72, 20)
		var key_s: String = str(sk3)
		chip.tooltip_text = "Secondary map tint: %s\nClick to toggle. Slider = intensity." % MODE_HINTS.get(key_s, key_s)
		chip.modulate = _secondary_chip_color(key_s)
		chip.toggled.connect(func(on: bool) -> void:
			_on_secondary_chip_toggled(key_s, on)
		, CONNECT_DEFERRED)
		cell.add_child(chip)
		var slider := HSlider.new()
		slider.min_value = 0.25
		slider.max_value = 2.0
		slider.step = 0.05
		slider.custom_minimum_size = Vector2(72, 14)
		var cur := 1.0
		if _map_renderer != null and _map_renderer.has_method("get_secondary_tint_intensity"):
			cur = float(_map_renderer.call("get_secondary_tint_intensity", key_s))
		slider.value = cur
		slider.tooltip_text = "Intensity %.2f (0.25–2.0)" % cur
		slider.value_changed.connect(func(v: float) -> void:
			if _map_renderer != null and _map_renderer.has_method("set_secondary_tint_intensity"):
				_map_renderer.call("set_secondary_tint_intensity", key_s, v)
			slider.tooltip_text = "Intensity %.2f (0.25–2.0)" % v
		)
		cell.add_child(slider)
		chips.append(cell)
	_pack_flow_with_more(_secondary_row, cap, chips)
	layout_changed.emit()


func _on_intensity_preset(preset_id: String, active_secs: Array) -> void:
	if _map_renderer == null:
		return
	if _map_renderer.has_method("apply_secondary_intensity_preset"):
		_map_renderer.call("apply_secondary_intensity_preset", preset_id)
	elif _map_renderer.has_method("set_all_secondary_tint_intensity"):
		var levels := {"soft": 0.5, "med": 1.0, "hard": 1.5, "max": 2.0}
		_map_renderer.call("set_all_secondary_tint_intensity", float(levels.get(preset_id, 1.0)))
	else:
		var levels2 := {"soft": 0.5, "med": 1.0, "hard": 1.5, "max": 2.0}
		var v := float(levels2.get(preset_id, 1.0))
		for sk in active_secs:
			if _map_renderer.has_method("set_secondary_tint_intensity"):
				_map_renderer.call("set_secondary_tint_intensity", str(sk), v)
	# Pass 22: intensity also links to primary mapmode when primary is a tint mode.
	if _map_renderer.has_method("link_intensity_to_primary_mapmode"):
		_map_renderer.call("link_intensity_to_primary_mapmode", preset_id)
	# Rebuild chips so sliders reflect new values.
	var stack_live: Array = []
	if "debug_tint_mode_secondaries" in _map_renderer:
		var live2 = _map_renderer.debug_tint_mode_secondaries
		if live2 is Array:
			stack_live = live2.duplicate()
	if stack_live.is_empty():
		stack_live = active_secs.duplicate()
	_schedule_secondary_rebuild(stack_live)


func _on_secondary_chip_toggled(key: String, on: bool) -> void:
	if _map_renderer == null:
		return
	# Ensure renderer list matches chip: if off and present → toggle; if on and missing → toggle.
	var has := false
	if "debug_tint_mode_secondaries" in _map_renderer:
		var live = _map_renderer.debug_tint_mode_secondaries
		if live is Array:
			has = key in live
	if on and not has:
		if _map_renderer.has_method("toggle_secondary_tint"):
			_map_renderer.call("toggle_secondary_tint", key)
	elif not on and has:
		if _map_renderer.has_method("toggle_secondary_tint"):
			_map_renderer.call("toggle_secondary_tint", key)
	# Rebuild chips from live state.
	var stack_live: Array = []
	if "debug_tint_mode_secondaries" in _map_renderer:
		var live2 = _map_renderer.debug_tint_mode_secondaries
		if live2 is Array:
			stack_live = live2.duplicate()
	_schedule_secondary_rebuild(stack_live)
	if typeof(DebugOverlay) != TYPE_NIL:
		DebugOverlay.toast_map_debug("Secondary %s · %s" % [key, "ON" if on else "OFF"])


func _secondary_chip_color(key: String) -> Color:
	match key:
		"strain":
			return Color(0.95, 0.55, 0.6, 0.92)
		"vitality":
			return Color(0.45, 0.92, 0.7, 0.92)
		"loyalty":
			return Color(0.95, 0.82, 0.45, 0.92)
		"development":
			return Color(0.55, 0.78, 0.98, 0.92)
		_:
			return Color(0.7, 0.75, 0.85, 0.9)


func _apply_stack_fallback(stack: Array) -> void:
	if _map_renderer == null:
		return
	# Best-effort: force supply overlay if requested.
	if "supply" in stack:
		if "supply_mode" in _map_renderer and not bool(_map_renderer.supply_mode):
			if _map_renderer.has_method("_toggle_supply_overlay"):
				_map_renderer.call("_toggle_supply_overlay")
	if "weather" in stack:
		if _map_renderer.has_method("_sync_weather_mapmode_particles"):
			_map_renderer.call("_sync_weather_mapmode_particles", true)


func _build_weather_icon_legend() -> void:
	if _wx_row == null:
		return
	_discard_row_children(_wx_row)
	_wx_filter_btns.clear()
	var caption := Label.new()
	caption.text = "Wx"
	caption.add_theme_font_size_override("font_size", 10)
	caption.modulate = Color(0.7, 0.85, 1.0, 0.9)
	_wx_row.add_child(caption)
	for key in ["dry", "mud", "snow", "storm"]:
		# Pass 13: clickable filter chips (toggle ground-state highlight).
		var btn := Button.new()
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 22)
		btn.add_theme_font_size_override("font_size", 10)
		btn.text = " %s" % key
		btn.tooltip_text = _weather_key_tooltip(key) + "\nClick to filter mapmode (toggle)."
		var tex: Texture2D = _WxIcons.icon_for(key, 32)
		if tex != null:
			btn.icon = tex
			btn.expand_icon = true
		var k: String = str(key)
		btn.toggled.connect(func(pressed: bool) -> void:
			_on_weather_filter_toggled(k, pressed)
		)
		_wx_row.add_child(btn)
		_wx_filter_btns[k] = btn
	_sync_weather_filter_buttons()


func _weather_key_tooltip(key: String) -> String:
	match key:
		"mud":
			return "Mud — heavy move penalty (armor worse)"
		"snow":
			return "Snow/frozen — mild move hit; winter wear"
		"storm":
			return "Storm — air/naval/spotting down; interdiction up"
		_:
			return "Dry — normal move/supply"


func _on_weather_filter_toggled(key: String, pressed: bool) -> void:
	if pressed:
		_wx_filter_key = key
	else:
		# Only clear if this key was the active filter.
		if _wx_filter_key == key:
			_wx_filter_key = ""
	_sync_weather_filter_buttons()
	if _map_renderer != null:
		# Pass 14/15: absolute set + particle/minimap sync (avoid set_weather_ground_filter toggle).
		if "weather_ground_filter" in _map_renderer:
			_map_renderer.weather_ground_filter = _wx_filter_key
			if _map_renderer.has_method("_refresh_province_fill_colors"):
				_map_renderer.call("_refresh_province_fill_colors", true)
			if _map_renderer.has_method("_sync_weather_particle_filter"):
				_map_renderer.call("_sync_weather_particle_filter")
			# Refresh minimap weather dots under filter.
			if "_map_minimap" in _map_renderer:
				var mm = _map_renderer._map_minimap
				if mm != null and is_instance_valid(mm):
					if mm.has_method("invalidate_weather_cache"):
						mm.call("invalidate_weather_cache")
					if mm.has_method("set_show_weather_dots") and str(_map_renderer.current_map_mode) == "weather":
						mm.call("set_show_weather_dots", false)
						mm.call("set_show_weather_dots", true)
	if _legend != null and _current_mode == "weather":
		if _wx_filter_key.is_empty():
			_legend.text = str(MODE_HINTS.get("weather", "")) + " · click Wx icons to filter"
		else:
			_legend.text = "Weather filter: %s (click again to clear)" % _wx_filter_key


func _sync_weather_filter_buttons() -> void:
	for k in _wx_filter_btns.keys():
		var btn: Button = _wx_filter_btns[k]
		var on := (str(k) == _wx_filter_key)
		btn.set_pressed_no_signal(on)
		btn.modulate = Color(1.15, 1.15, 1.2, 1.0) if on else Color(0.85, 0.9, 1.0, 0.9)


func _update_collapse_pill_text() -> void:
	if _collapse_btn == null:
		return
	var lbl := str(MODE_LABELS.get(_current_mode, _current_mode.capitalize()))
	_collapse_btn.text = "Map: %s %s" % [lbl, "▾" if _collapsed else "▴"]


func set_collapsed(collapsed: bool) -> void:
	if _collapsed == collapsed:
		_update_collapse_pill_text()
		return
	_collapsed = collapsed
	if _body:
		_body.visible = not _collapsed
	_update_collapse_pill_text()
	layout_changed.emit()


func _toggle_collapsed() -> void:
	set_collapsed(not _collapsed)


func _on_mode_pressed(mode: String) -> void:
	set_mode(mode, true)
	if not _collapsed:
		set_collapsed(true)


func set_mode(mode: String, notify_renderer: bool = true) -> void:
	var m := mode.strip_edges().to_lower()
	if not m in MODES:
		m = "political"
	# Same mode with notify=false is the renderer's echo of a chip click.
	# Running the legend again queued a second toolbar layout on that click.
	if m == _current_mode:
		if notify_renderer:
			_sync_mode_chip_pressed()
		return
	_current_mode = m
	_sync_mode_chip_pressed()
	_update_collapse_pill_text()
	var legend_t0 := Time.get_ticks_usec()
	_update_legend(m)
	if _map_renderer != null and "ui_perf_legend_us" in _map_renderer:
		_map_renderer.ui_perf_legend_us = int(_map_renderer.ui_perf_legend_us) + int(Time.get_ticks_usec() - legend_t0)
	if notify_renderer and _map_renderer != null and _map_renderer.has_method("set_map_mode"):
		_map_renderer.call("set_map_mode", m)
	var chip_t0 := Time.get_ticks_usec()
	# Pass 22: ensure Ix row appears for primary-linked modes.
	var stack_live: Array = []
	if _map_renderer != null and "debug_tint_mode_secondaries" in _map_renderer:
		var live = _map_renderer.debug_tint_mode_secondaries
		if live is Array:
			stack_live = live.duplicate()
	_rebuild_secondary_tint_chips(stack_live, m)
	if _map_renderer != null and "map_mode_switch_profile" in _map_renderer:
		var prof: Dictionary = _map_renderer.map_mode_switch_profile
		prof["chip_us"] = Time.get_ticks_usec() - chip_t0
		_map_renderer.map_mode_switch_profile = prof
	mode_changed.emit(m)


## Exclusive pressed + idle restyle. F2/F9/toolbar click must leave only one chip selected.
func _sync_mode_chip_pressed() -> void:
	for key in _buttons.keys():
		var btn: Button = _buttons[key]
		var on: bool = (str(key) == _current_mode)
		btn.set_pressed_no_signal(on)
		_apply_mode_chip_idle_style(btn, on)


func _apply_mode_chip_idle_style(btn: Button, selected: bool) -> void:
	if btn == null:
		return
	if selected:
		var fill := StyleBoxFlat.new()
		fill.bg_color = RetrowaveTheme.CYAN
		fill.set_corner_radius_all(3)
		fill.content_margin_left = 8
		fill.content_margin_right = 8
		fill.content_margin_top = 4
		fill.content_margin_bottom = 4
		btn.add_theme_stylebox_override("normal", fill)
		btn.add_theme_stylebox_override("pressed", fill)
		btn.add_theme_stylebox_override("hover", fill)
		btn.add_theme_stylebox_override("focus", fill)
		btn.add_theme_color_override("font_color", RetrowaveTheme.BG_DEEP)
		btn.add_theme_color_override("font_pressed_color", RetrowaveTheme.BG_DEEP)
		btn.add_theme_color_override("font_hover_color", RetrowaveTheme.BG_DEEP)
		btn.add_theme_color_override("font_focus_color", RetrowaveTheme.BG_DEEP)
		btn.modulate = Color.WHITE
		btn.add_theme_font_size_override("font_size", 12)
	else:
		btn.remove_theme_stylebox_override("normal")
		btn.remove_theme_stylebox_override("pressed")
		btn.remove_theme_stylebox_override("hover")
		btn.remove_theme_stylebox_override("focus")
		btn.remove_theme_color_override("font_color")
		btn.remove_theme_color_override("font_pressed_color")
		btn.remove_theme_color_override("font_hover_color")
		btn.remove_theme_color_override("font_focus_color")
		btn.modulate = Color(0.82, 0.86, 0.94, 0.90)
		btn.add_theme_font_size_override("font_size", 11)
		btn.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)


func get_mode_pressed_state() -> Dictionary:
	var out: Dictionary = {}
	for mode in MODES:
		var btn: Button = _buttons.get(mode) as Button
		var pressed: bool = false
		if btn != null:
			pressed = btn.button_pressed
		out[mode] = pressed
	return out


func _update_legend(mode: String) -> void:
	if _legend == null:
		return
	var base := str(MODE_HINTS.get(mode, ""))
	# Weather mapmode chip: surface weather legend hint on supply/naval (live call path).
	var show_wx := mode in ["supply", "naval", "infra", "weather"]
	if _wx_row != null:
		_wx_row.visible = show_wx
	if show_wx:
		var wx := format_weather_mapmode_hint()
		if not wx.is_empty():
			base = "%s · %s" % [base, wx] if not base.is_empty() else wx
		if mode == "weather":
			if _wx_filter_key.is_empty():
				base = "%s · click Wx icons to filter" % base
			else:
				base = "Weather filter: %s (click again to clear)" % _wx_filter_key
	# Leaving weather mode clears filter so other modes aren't dimmed.
	if mode != "weather" and not _wx_filter_key.is_empty():
		_wx_filter_key = ""
		_sync_weather_filter_buttons()
		if _map_renderer != null and "weather_ground_filter" in _map_renderer:
			_map_renderer.weather_ground_filter = ""
	# Pass 18: plain mode change clears secondary chips unless stack reapplied.
	if _secondary_row != null and mode not in ["vitality", "development", "strain", "loyalty"]:
		# Keep chips if renderer still has secondaries (stacked preset active).
		var has_sec := false
		if _map_renderer != null and "debug_tint_mode_secondaries" in _map_renderer:
			var live = _map_renderer.debug_tint_mode_secondaries
			has_sec = live is Array and not live.is_empty()
		if not has_sec and not _secondary_row_is_clear():
			_rebuild_secondary_tint_chips([])
	_legend.text = base
	layout_changed.emit()


## Weather legend hint for mapmode toolbar (call site for format_weather_legend).
func format_weather_mapmode_hint() -> String:
	if typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("format_weather_legend_bbcode"):
		# Plain short hint (toolbar is Label, not richtext).
		return WEATHER_LEGEND_HINT
	return WEATHER_LEGEND_HINT


func get_current_mode() -> String:
	return _current_mode


func _flow_max_width() -> float:
	var vp_w := 1280.0
	var vp := get_viewport()
	if vp != null:
		vp_w = vp.get_visible_rect().size.x
	var panel_w := size.x
	if panel_w < 16.0:
		panel_w = minf(620.0, maxf(200.0, vp_w - 16.0))
	return minf(maxf(200.0, panel_w - 36.0), maxf(200.0, vp_w - 48.0))


func _make_intensity_legend_swatch() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var min_l := Label.new()
	min_l.text = "min"
	min_l.add_theme_font_size_override("font_size", 12)
	min_l.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	row.add_child(min_l)
	var tex_rect := TextureRect.new()
	tex_rect.custom_minimum_size = Vector2(120, 8)
	tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	var grad := Gradient.new()
	grad.set_color(0, Color(0.25, 0.82, 0.45, 1.0))
	grad.set_color(1, Color(0.95, 0.28, 0.32, 1.0))
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.width = 120
	gtex.height = 8
	gtex.fill_from = Vector2(0, 0.5)
	gtex.fill_to = Vector2(1, 0.5)
	tex_rect.texture = gtex
	row.add_child(tex_rect)
	var max_l := Label.new()
	max_l.text = "max"
	max_l.add_theme_font_size_override("font_size", 12)
	max_l.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	row.add_child(max_l)
	return row


func _schedule_secondary_rebuild(stack: Array = []) -> void:
	_pending_secondary_stack = stack.duplicate()
	if _secondary_rebuild_queued:
		return
	_secondary_rebuild_queued = true
	call_deferred("_flush_secondary_rebuild")


func _flush_secondary_rebuild() -> void:
	_secondary_rebuild_queued = false
	var stack_live: Array = _pending_secondary_stack.duplicate()
	_pending_secondary_stack.clear()
	if stack_live.is_empty() and _map_renderer != null and "debug_tint_mode_secondaries" in _map_renderer:
		var live = _map_renderer.debug_tint_mode_secondaries
		if live is Array:
			stack_live = live.duplicate()
	_rebuild_secondary_tint_chips(stack_live, _current_mode)


func _discard_node(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n is MenuButton:
		_discard_overflow_held(n as MenuButton)
		var popup := (n as MenuButton).get_popup()
		if popup != null:
			for conn in popup.id_pressed.get_connections():
				popup.id_pressed.disconnect(conn["callable"])
	var parent := n.get_parent()
	if parent != null:
		parent.remove_child(n)
	n.queue_free()


func _discard_overflow_held(more: MenuButton) -> void:
	if more == null or not more.has_meta("eoa_overflow_chips"):
		return
	var held: Array = more.get_meta("eoa_overflow_chips")
	more.remove_meta("eoa_overflow_chips")
	for item in held:
		if item is Node:
			_discard_node(item as Node)


func _discard_row_children(row: Control) -> void:
	if row == null:
		return
	while row.get_child_count() > 0:
		_discard_node(row.get_child(0))


func _pack_flow_with_more(row: Control, cap: Control, chips: Array[Control]) -> void:
	if row == null:
		return
	_discard_row_children(row)
	if cap != null:
		row.add_child(cap)
	var max_w := _flow_max_width()
	var cap_w := 48.0
	if cap != null:
		cap_w = maxf(cap.get_combined_minimum_size().x, 40.0)
	var sep := 4.0
	var used := cap_w
	var rows_used := 1
	var overflow: Array[Control] = []
	for chip in chips:
		var w := chip.get_combined_minimum_size().x
		if w < 8.0:
			w = 72.0
		if used > 0.0 and used + sep + w > max_w:
			rows_used += 1
			used = 0.0
		if rows_used > 2:
			overflow.append(chip)
			continue
		row.add_child(chip)
		used += w + sep
	if overflow.is_empty():
		return
	var more := MenuButton.new()
	more.name = "MoreOverflow"
	more.text = "More ▾"
	more.tooltip_text = "More map-mode chips"
	more.focus_mode = Control.FOCUS_NONE
	more.custom_minimum_size = Vector2(72, 28)
	more.mouse_filter = Control.MOUSE_FILTER_STOP
	var popup := more.get_popup()
	if _overflow_bin == null:
		_overflow_bin = Control.new()
		_overflow_bin.visible = false
		_overflow_bin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_overflow_bin)
	var stored: Array = []
	for i in overflow.size():
		var oc: Control = overflow[i]
		if oc.get_parent() != null:
			oc.get_parent().remove_child(oc)
		_overflow_bin.add_child(oc)
		oc.visible = false
		var label := oc.name
		if oc is Button:
			label = (oc as Button).text
		elif oc is VBoxContainer and oc.get_child_count() > 0:
			var first := oc.get_child(0)
			if first is Button:
				label = (first as Button).text
			elif first is Label:
				label = (first as Label).text
		popup.add_item(str(label), i)
		stored.append(oc)
	more.set_meta("eoa_overflow_chips", stored)
	popup.id_pressed.connect(func(id: int) -> void:
		var held: Array = more.get_meta("eoa_overflow_chips") if more.has_meta("eoa_overflow_chips") else []
		if id < 0 or id >= held.size():
			return
		var node: Control = held[id] as Control
		if node == null or not is_instance_valid(node):
			return
		if node is Button:
			(node as Button).pressed.emit()
		elif node is VBoxContainer:
			for child in node.get_children():
				if child is Button:
					(child as Button).pressed.emit()
					break
	, CONNECT_DEFERRED)
	row.add_child(more)


func get_strip_right_edge() -> float:
	var right := 0.0
	for n in [_mode_row, _preset_row, _secondary_row, _wx_row, _legend]:
		if n is Control and (n as Control).visible:
			var r := (n as Control).get_global_rect()
			right = maxf(right, r.position.x + r.size.x)
			for child in (n as Control).get_children():
				if child is Control and (child as Control).visible:
					var cr := (child as Control).get_global_rect()
					right = maxf(right, cr.position.x + cr.size.x)
	return right


func relayout_overflow() -> void:
	_build_preset_row()
	if _secondary_row != null and _secondary_row.visible:
		var stack_live: Array = []
		if _map_renderer != null and "debug_tint_mode_secondaries" in _map_renderer:
			var live = _map_renderer.debug_tint_mode_secondaries
			if live is Array:
				stack_live = live.duplicate()
		_rebuild_secondary_tint_chips(stack_live, _current_mode)
