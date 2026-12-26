# scripts/ui/RetrowaveTheme.gd
class_name RetrowaveTheme
extends RefCounted

const BG_DARK := Color("#1a1a2e")
const BG_DEEP := Color("#0f0f1e")
const BG_PANEL := Color("#16213e")
const CYAN := Color("#33e6ff")
const MAGENTA := Color("#ff33cc")
const TEXT_PRIMARY := Color("#eef2ff")
const TEXT_DIM := Color("#9aa8c7")
const WARNING := Color("#ff6666")
const SUCCESS := Color("#55ff99")
const TOOLTIP_MAX_WIDTH := 320
const TOOLTIP_FONT_SIZE := 14
const TOOLTIP_EDGE_MARGIN := 4.0


static func style_top_info_bar(bar: Control) -> void:
	var bg := bar.get_node_or_null("Background") as ColorRect
	if bg != null:
		bg.color = BG_DEEP


static func font_px(base: int) -> int:
	if typeof(UiTextScale) != TYPE_NIL:
		return UiTextScale.px(base)
	return base


static func secondary_font_px(base: int = 14) -> int:
	if typeof(UiTextScale) != TYPE_NIL:
		return UiTextScale.secondary_px(base)
	return maxi(14, base)


static func tooltip_font_size() -> int:
	return secondary_font_px(TOOLTIP_FONT_SIZE)


static func style_info_bar_label(label: Label, accent: Color = TEXT_PRIMARY) -> void:
	label.add_theme_color_override("font_color", accent)
	label.add_theme_font_size_override("font_size", font_px(14))


static func style_nav_button(button: Button) -> void:
	style_secondary_button(button)
	button.add_theme_font_size_override("font_size", 13)


static func style_speed_button(button: Button, active: bool = false) -> void:
	if active:
		style_primary_button(button)
	else:
		style_secondary_button(button)


static func style_production_screen(screen: Control) -> void:
	var bg := screen.get_node_or_null("Background") as ColorRect
	if bg != null:
		bg.color = BG_DEEP


static func style_summary_metric(label: Label, accent: Color = TEXT_PRIMARY) -> void:
	label.add_theme_color_override("font_color", accent)
	label.add_theme_font_size_override("font_size", font_px(17))


static func style_column_header(label: Label) -> void:
	label.add_theme_color_override("font_color", CYAN)
	label.add_theme_font_size_override("font_size", font_px(13))
	# Labels ignore stylebox content margins, so the 4 px top pad is extra height
	# with the glyphs sitting on the bottom of that rect.
	var line := 18.0
	var font := ThemeDB.fallback_font
	if font != null:
		line = float(font.get_height(font_px(13)))
	var ms := label.custom_minimum_size
	label.custom_minimum_size = Vector2(ms.x, maxf(ms.y, line + 4.0))
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM


static func style_row_label(label: Label) -> void:
	label.add_theme_color_override("font_color", TEXT_PRIMARY)
	label.add_theme_font_size_override("font_size", font_px(14))


static func style_detail_panel(panel: PanelContainer) -> void:
	# Prefer generated 9-slice retrowave frame when present.
	var framed := _panel_texture_style()
	if framed != null:
		panel.add_theme_stylebox_override("panel", framed)
	else:
		panel.add_theme_stylebox_override("panel", _panel_style())


static func style_detail_panel_flat(panel: PanelContainer) -> void:
	## Clean inset panel without ornamented corner chrome (avoids L/R clip on scroll/lists).
	if panel == null:
		return
	var style := _panel_style()
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)


static func style_selected_detail_panel(panel: PanelContainer) -> void:
	## Bright cyan selected row — matches Target Country highlight.
	if panel == null:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1B3B5A")
	style.border_color = CYAN
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)


static func style_world_panel(control: Control) -> void:
	## Style any Panel / PanelContainer with the world-class framed chrome.
	if control == null:
		return
	var framed_tex := _panel_texture_style()
	var box: StyleBox = framed_tex if framed_tex != null else _panel_style()
	if control is PanelContainer or control is Panel:
		control.add_theme_stylebox_override("panel", box)


static func style_info_panel_flat(control: Control) -> void:
	## Province/region inspector: light cyan outline, no magenta corner ornaments.
	if control == null:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = BG_DEEP
	var border := CYAN
	border.a = 0.85
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.shadow_size = 8
	style.shadow_offset = Vector2(4, 4)
	style.shadow_color = Color(0, 0, 0, 0.35)
	# Zero style content margins — Panel children use explicit layout pads (avoids double-inset mismatch).
	style.content_margin_left = 0
	style.content_margin_right = 0
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	if control is PanelContainer or control is Panel:
		control.add_theme_stylebox_override("panel", style)
	else:
		control.add_theme_stylebox_override("panel", style)


static func style_menu_panel(control: Control) -> void:
	## Slightly richer chrome for Main Menu / command center surfaces.
	if control == null:
		return
	var tex := _load_tex("res://assets/graphics/ui/menu_panel_frame_512.png")
	if tex == null:
		style_world_panel(control)
		return
	var style := StyleBoxTexture.new()
	style.texture = tex
	style.texture_margin_left = 48
	style.texture_margin_right = 48
	style.texture_margin_top = 48
	style.texture_margin_bottom = 48
	style.content_margin_left = 40
	style.content_margin_right = 40
	style.content_margin_top = 44
	style.content_margin_bottom = 40
	if control is PanelContainer or control is Panel:
		control.add_theme_stylebox_override("panel", style)
	else:
		# Generic Control fallback (PanelContainer is the usual target).
		style_world_panel(control)


static func style_progress_bar(bar: ProgressBar) -> void:
	if bar == null:
		return
	# Crisp navy / cyan — no tan stipple textures (those read as noise at HUD scale).
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#0b1220")
	bg.border_color = Color("#1e3a5f")
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(3)
	bg.content_margin_left = 3
	bg.content_margin_right = 3
	bg.content_margin_top = 2
	bg.content_margin_bottom = 2
	bar.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = CYAN
	fill.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_color_override("font_color", TEXT_PRIMARY)


static func style_detail_label(label: Label) -> void:
	label.add_theme_color_override("font_color", TEXT_DIM)
	label.add_theme_font_size_override("font_size", secondary_font_px(14))


static func style_bonus_label(label: Label) -> void:
	if label == null:
		return
	label.add_theme_color_override("font_color", SUCCESS)
	label.add_theme_font_size_override("font_size", secondary_font_px(14))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = false
	label.modulate = Color(0.6, 0.9, 0.7)


static func style_filter_option(option: OptionButton) -> void:
	option.add_theme_stylebox_override("normal", _input_style(BG_PANEL, CYAN, 1))
	option.add_theme_color_override("font_color", TEXT_PRIMARY)


static func style_popup_root(popup: Node) -> void:
	if popup == null:
		return

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.08, 0.12)
	panel_style.border_color = CYAN
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(6)
	if popup.has_method("add_theme_stylebox_override"):
		popup.add_theme_stylebox_override("panel", panel_style)
	if popup is Control:
		(popup as Control).mouse_filter = Control.MOUSE_FILTER_STOP

	var bg := popup.get_node_or_null("Background") as ColorRect
	if bg != null:
		bg.color = BG_DARK
		bg.mouse_filter = Control.MOUSE_FILTER_STOP


static func style_title(label: Label, accent: Color = CYAN) -> void:
	label.add_theme_color_override("font_color", accent)
	label.add_theme_font_size_override("font_size", font_px(20))


static func style_body_label(label: Label) -> void:
	label.add_theme_color_override("font_color", TEXT_DIM)
	label.add_theme_font_size_override("font_size", secondary_font_px(14))


static func style_rich_text(label: RichTextLabel) -> void:
	label.add_theme_color_override("default_color", TEXT_PRIMARY)
	label.add_theme_font_size_override("normal_font_size", 15)


static func style_search(line_edit: LineEdit) -> void:
	line_edit.add_theme_stylebox_override("normal", _input_style(BG_PANEL, CYAN, 1))
	line_edit.add_theme_stylebox_override("focus", _input_style(BG_PANEL, MAGENTA, 2))
	line_edit.add_theme_color_override("font_color", TEXT_PRIMARY)
	line_edit.add_theme_color_override("font_placeholder_color", TEXT_DIM)
	line_edit.placeholder_text = "Search designs..."


static func style_item_list(item_list: ItemList) -> void:
	item_list.add_theme_stylebox_override("panel", _panel_style())
	item_list.add_theme_color_override("font_color", TEXT_PRIMARY)
	item_list.add_theme_color_override("font_selected_color", Color("#FFFFFF"))
	item_list.add_theme_stylebox_override("selected", _selected_style())
	item_list.add_theme_stylebox_override("selected_focus", _selected_style())


static func style_primary_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _button_style(BG_PANEL, CYAN))
	button.add_theme_stylebox_override("hover", _button_style(Color("#1f2a44"), MAGENTA))
	button.add_theme_stylebox_override("pressed", _button_style(Color("#0f1528"), CYAN))
	button.add_theme_color_override("font_color", CYAN)
	button.add_theme_font_size_override("font_size", font_px(15))


static func style_secondary_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _button_style(BG_DARK, TEXT_DIM))
	button.add_theme_stylebox_override("hover", _button_style(BG_PANEL, CYAN))
	button.add_theme_stylebox_override("pressed", _button_style(Color("#0f1528"), TEXT_DIM))
	button.add_theme_color_override("font_color", TEXT_DIM)
	button.add_theme_font_size_override("font_size", font_px(15))


static func style_danger_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _button_style(Color("#2a1520"), WARNING))
	button.add_theme_stylebox_override("hover", _button_style(Color("#3a1a28"), MAGENTA))
	button.add_theme_stylebox_override("pressed", _button_style(Color("#1a0f14"), WARNING))
	button.add_theme_color_override("font_color", WARNING)
	button.add_theme_font_size_override("font_size", font_px(15))


static func _load_tex(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


static func _panel_texture_style() -> StyleBoxTexture:
	var tex := _load_tex("res://assets/graphics/ui/panel_frame_512.png")
	if tex == null:
		return null
	var style := StyleBoxTexture.new()
	style.texture = tex
	# Corner ornaments live in ~48px; edges uniform for 9-slice.
	style.texture_margin_left = 48
	style.texture_margin_right = 48
	style.texture_margin_top = 48
	style.texture_margin_bottom = 48
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


static func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = BG_PANEL
	var border_color := CYAN
	border_color.a = 0.35
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	return style


static func _selected_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1B3B5A")
	style.border_color = CYAN
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	return style


## Resolve a production/unit design slug (e.g. grl_fighter_1936, infantry_k98_bolt_action)
## to its human display name from GameData.design_data, falling back to clean title-case.
static func format_design_display_name(design_id: String) -> String:
	var raw := design_id.strip_edges()
	if raw.is_empty():
		return "(idle)"
	var tree := Engine.get_main_loop() as SceneTree
	var gd: Node = tree.root.get_node_or_null("GameData") if tree != null and tree.root != null else null
	if gd != null and "design_data" in gd and gd.get("design_data") != null:
		var ddata: Object = gd.get("design_data")
		if ddata.has_method("get_template"):
			var template: Variant = ddata.call("get_template", raw)
			if template != null and "display_name" in template:
				var dname := str(template.get("display_name")).strip_edges()
				if not dname.is_empty():
					return dname
	const KNOWN_LABELS := {
		"infantry_k98_bolt_action": "Infantry Rifle (K98 Bolt-Action)",
		"light_tank_line_seed": "Light Tank",
	}
	if KNOWN_LABELS.has(raw):
		return str(KNOWN_LABELS[raw])
	var words := raw.split("_", false)
	var out: PackedStringArray = []
	for w in words:
		var lw := w.to_lower()
		if lw in ["aa", "at", "spg", "mg", "oob", "hq", "icbm", "sam", "cas", "tac", "nav", "str"]:
			out.append(w.to_upper())
		elif w.length() >= 2 and w[0].to_lower() >= "a" and w[0].to_lower() <= "z" and w.substr(1).is_valid_int():
			out.append(w.to_upper())
		else:
			out.append(w.capitalize())
	return " ".join(out)


static func _input_style(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	return style


static func _button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


## Theme for the engine TooltipPanel / TooltipLabel. Merged once into the
## default theme so every tooltip_text picks it up. Not assigned as
## gui/theme/custom — that replaces the engine theme and strips button styles.
static func style_tooltip() -> Theme:
	return make_tooltip_theme()


static func make_tooltip_theme() -> Theme:
	var theme := Theme.new()
	var panel := StyleBoxFlat.new()
	var bg := BG_PANEL
	bg.a = 0.96
	panel.bg_color = bg
	var border := CYAN
	border.a = 0.6
	panel.border_color = border
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(4)
	panel.content_margin_left = 8
	panel.content_margin_right = 8
	panel.content_margin_top = 6
	panel.content_margin_bottom = 6
	theme.set_stylebox("panel", "TooltipPanel", panel)
	theme.set_color("font_color", "TooltipLabel", TEXT_PRIMARY)
	theme.set_font_size("font_size", "TooltipLabel", tooltip_font_size())
	theme.set_constant("max_width", "TooltipLabel", TOOLTIP_MAX_WIDTH)
	return theme


static func refresh_tooltip_theme() -> void:
	var base := ThemeDB.get_default_theme()
	if base == null:
		return
	base.set_font_size("font_size", "TooltipLabel", tooltip_font_size())
	base.set_constant("max_width", "TooltipLabel", TOOLTIP_MAX_WIDTH)


static func install_tooltip_theme(tree: SceneTree = null) -> void:
	var base := ThemeDB.get_default_theme()
	if base != null:
		if not bool(base.get_meta("eoa_tooltip_theme", false)):
			base.merge_with(make_tooltip_theme())
			base.set_meta("eoa_tooltip_theme", true)
		else:
			refresh_tooltip_theme()
	if tree == null or tree.root == null:
		return
	if bool(tree.root.get_meta("eoa_tooltip_dress", false)):
		return
	tree.root.set_meta("eoa_tooltip_dress", true)
	# Headless perf/seed runs must not pay a callback per node.
	if DisplayServer.get_name() == "headless":
		return
	if not tree.node_added.is_connected(_on_tooltip_node_added):
		tree.node_added.connect(_on_tooltip_node_added)


static func _on_tooltip_node_added(node: Node) -> void:
	if node == null or not (node is PopupPanel):
		return
	var pop := node as PopupPanel
	if str(pop.theme_type_variation) != "TooltipPanel":
		return
	if bool(pop.get_meta("eoa_tooltip_dress_queued", false)):
		return
	pop.set_meta("eoa_tooltip_dress_queued", true)
	# Defer: Node is still propagating enter_tree, so adding children here
	# would enter them twice. The engine sizes the popup after add_child
	# returns; _deferred_dress_tooltip refits before the first draw.
	_deferred_dress_tooltip.call_deferred(pop)


static func _deferred_dress_tooltip(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	dress_tooltip_popup(node)
	if not (node is PopupPanel):
		return
	var pop := node as PopupPanel
	if not pop.is_inside_tree():
		return
	promote_tooltip_popup(pop)
	_connect_tooltip_placement(pop)
	if pop.visible and pop.get_viewport() != null:
		pop.reset_size()
		place_tooltip_popup(pop)


## Wrap the engine tooltip label at 320px and lift a trailing [Hotkey] line
## into a right-aligned CYAN chip. Does not free the engine Label.
static func dress_tooltip_popup(node: Node) -> void:
	if node == null or not (node is PopupPanel):
		return
	var pop := node as PopupPanel
	if str(pop.theme_type_variation) != "TooltipPanel":
		return
	if bool(pop.get_meta("eoa_tooltip_dressed", false)):
		return
	var label: Label = null
	for c in pop.get_children():
		if c is Label:
			label = c as Label
			break
	if label == null:
		return
	pop.set_meta("eoa_tooltip_dressed", true)
	var max_w := TOOLTIP_MAX_WIDTH
	var base := ThemeDB.get_default_theme()
	if base != null:
		var themed := int(base.get_constant("max_width", "TooltipLabel"))
		if themed > 0:
			max_w = themed
	var parts := label.text.split("\n")
	var hotkey := ""
	if parts.size() >= 2 and _hotkey_line(str(parts[parts.size() - 1])):
		hotkey = str(parts[parts.size() - 1]).strip_edges()
		parts.remove_at(parts.size() - 1)
		while parts.size() > 0 and str(parts[parts.size() - 1]).strip_edges().is_empty():
			parts.remove_at(parts.size() - 1)
		label.text = "\n".join(parts)
	# Autowrap uses the control width. A max size alone leaves that width at 0
	# and the popup collapses to a few characters. Width is the longest line,
	# capped at the theme max, so short tips stay narrow and long ones wrap.
	var wrap_size := _tooltip_body_size(label, parts, max_w)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = false
	label.custom_minimum_size = wrap_size
	# y < 0 means no max height (0 would crush the label).
	label.custom_maximum_size = Vector2(float(max_w), -1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	label.add_theme_font_size_override("font_size", tooltip_font_size())
	label.add_theme_color_override("font_color", TEXT_PRIMARY)
	var box := VBoxContainer.new()
	box.name = "EoaTooltipBox"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(wrap_size.x, 0)
	box.add_theme_constant_override("separation", 4)
	pop.add_child(box)
	label.reparent(box)
	if hotkey.is_empty():
		return
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(row)
	var chip_bg := StyleBoxFlat.new()
	var cbg := BG_PANEL
	cbg.a = 0.96
	chip_bg.bg_color = cbg
	var cb := CYAN
	cb.a = 0.6
	chip_bg.border_color = cb
	chip_bg.set_border_width_all(1)
	chip_bg.set_corner_radius_all(3)
	chip_bg.content_margin_left = 6
	chip_bg.content_margin_right = 6
	chip_bg.content_margin_top = 1
	chip_bg.content_margin_bottom = 1
	var chip_panel := PanelContainer.new()
	chip_panel.name = "HotkeyChip"
	chip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	chip_panel.add_theme_stylebox_override("panel", chip_bg)
	var chip := Label.new()
	chip.text = hotkey
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_font_size_override("font_size", secondary_font_px(12))
	chip.add_theme_color_override("font_color", CYAN)
	chip_panel.add_child(chip)
	row.add_child(chip_panel)


## Body size for the engine tooltip label. Width is the longest line, capped
## at max_w. Height is the wrapped block so the popup cannot clip it.
static func _tooltip_body_size(label: Label, lines: PackedStringArray, max_w: int) -> Vector2:
	var font := label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var widest := 48.0
	for line in lines:
		var s := str(line)
		if s.is_empty():
			continue
		widest = maxf(widest, font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, tooltip_font_size()).x)
	var wrap_w := minf(widest, float(max_w))
	var fs := tooltip_font_size()
	var block := font.get_multiline_string_size("\n".join(lines), HORIZONTAL_ALIGNMENT_LEFT, wrap_w, fs)
	return Vector2(wrap_w, maxf(block.y, float(fs)))


static func _hotkey_line(line: String) -> bool:
	var s := line.strip_edges()
	if s.is_empty() or not s.begins_with("["):
		return false
	if not s.contains("]"):
		return false
	if s.ends_with("."):
		return false
	return true


## Keep a tooltip fully inside the viewport. Prefer below-left of the anchor;
## flip above / to the left when that side would clip, then clamp leftovers.
static func clamp_tooltip_rect(
	tip_size: Vector2,
	viewport: Rect2,
	anchor: Rect2,
	margin: float = TOOLTIP_EDGE_MARGIN
) -> Rect2:
	var m := maxf(margin, 0.0)
	var vp := Rect2(
		viewport.position + Vector2(m, m),
		Vector2(maxf(viewport.size.x - m * 2.0, 1.0), maxf(viewport.size.y - m * 2.0, 1.0))
	)
	var w := minf(maxf(tip_size.x, 1.0), vp.size.x)
	var h := minf(maxf(tip_size.y, 1.0), vp.size.y)
	var gap := 4.0
	var x := anchor.position.x
	var y := anchor.position.y + maxf(anchor.size.y, 1.0) + gap
	# Left-docked unit cards: prefer the right of the anchor so a wide tip
	# cannot clip off the left screen edge.
	if anchor.position.x < vp.position.x + vp.size.x * 0.33:
		var right_x := anchor.position.x + maxf(anchor.size.x, 0.0) + gap
		if right_x + w <= vp.position.x + vp.size.x:
			x = right_x
		else:
			x = vp.position.x
	if y + h > vp.position.y + vp.size.y:
		y = anchor.position.y - h - gap
	if y < vp.position.y:
		var room_below: float = (vp.position.y + vp.size.y) - (anchor.position.y + maxf(anchor.size.y, 0.0))
		var room_above: float = anchor.position.y - vp.position.y
		if room_below >= room_above:
			y = anchor.position.y + maxf(anchor.size.y, 0.0) + gap
		y = clampf(y, vp.position.y, vp.position.y + vp.size.y - h)
	if x + w > vp.position.x + vp.size.x:
		x = anchor.position.x + maxf(anchor.size.x, 0.0) - w
	if x < vp.position.x:
		x = vp.position.x
	if x + w > vp.position.x + vp.size.x:
		x = vp.position.x + vp.size.x - w
	x = clampf(x, vp.position.x, vp.position.x + vp.size.x - w)
	y = clampf(y, vp.position.y, vp.position.y + vp.size.y - h)
	return Rect2(Vector2(x, y), Vector2(w, h))


## Tooltip PopupPanel is itself a Window/Viewport. Its get_mouse_position()
## is (0, 0) while the cursor is still over the owner control, which used to
## pin every hover tip to the top-left speed bar.
## Placement space is always the outermost embedder (game root). Nested
## always_on_top Windows (DesignPickerPopup) must not own the tooltip:
## gui_embed_subwindows interprets child PopupPanel.position in root coords,
## which parked tips at the bottom-left behind the picker.
static func tooltip_embedder_viewport(node: Node) -> Viewport:
	if node == null:
		return null
	var tree := node.get_tree()
	if tree != null and tree.root != null:
		return tree.root
	if node is Window:
		var win := node as Window
		if win.has_method("get_embedder"):
			var emb: Variant = win.call("get_embedder")
			if emb is Viewport and emb != null and emb != win:
				return emb as Viewport
		return win
	return node.get_viewport()


static func promote_tooltip_popup(pop: PopupPanel) -> void:
	if pop == null or not is_instance_valid(pop):
		return
	var host_vp := tooltip_embedder_viewport(pop)
	if host_vp == null or not (host_vp is Window):
		return
	var host := host_vp as Window
	pop.always_on_top = true
	pop.unresizable = true
	var parent_n := pop.get_parent()
	if parent_n != host:
		var vis := pop.visible
		if parent_n != null:
			pop.reparent(host)
		else:
			host.add_child(pop)
		pop.visible = vis
		pop.always_on_top = true
	if pop.has_method("move_to_foreground"):
		pop.move_to_foreground()


static func is_tooltip_popup(node: Node) -> bool:
	if node == null or not (node is PopupPanel):
		return false
	return str((node as PopupPanel).theme_type_variation) == "TooltipPanel"


static func tooltip_hovered_control(pop: Node) -> Control:
	var tree := pop.get_tree() if pop != null else null
	var seen: Dictionary = {}
	var viewports: Array[Viewport] = []
	var place := tooltip_embedder_viewport(pop)
	if place != null:
		viewports.append(place)
	if tree != null and tree.root != null:
		viewports.append(tree.root)
		for child in tree.root.get_children():
			if child is Window and (child as Window).visible and child != pop and not is_tooltip_popup(child):
				viewports.append(child as Viewport)
	for vp in viewports:
		if vp == null or seen.has(vp):
			continue
		seen[vp] = true
		if not (vp is Window):
			continue
		var hovered: Control = (vp as Window).gui_get_hovered_control()
		if hovered == null:
			continue
		var walk: Node = hovered
		var skip := false
		while walk != null:
			if walk == pop or is_tooltip_popup(walk):
				skip = true
				break
			walk = walk.get_parent()
		if not skip:
			return hovered
	return null


static func tooltip_mouse_in_embedder(pop: Node) -> Vector2:
	var vp := tooltip_embedder_viewport(pop)
	if vp == null:
		return Vector2.ZERO
	# Never read mouse from the tooltip Window itself — that is always (0, 0).
	if pop is Window and vp == pop:
		var tree := pop.get_tree()
		if tree != null and tree.root != null:
			vp = tree.root
		else:
			return Vector2.ZERO
	if vp != null:
		var mouse := vp.get_mouse_position()
		if mouse != Vector2.ZERO:
			return mouse
		if vp is Window:
			var win := vp as Window
			var vis := win.get_visible_rect()
			var ds := Vector2(DisplayServer.mouse_get_position())
			var local := ds - Vector2(win.position)
			if win.content_scale_mode != Window.CONTENT_SCALE_MODE_DISABLED and win.size.x > 0:
				local = Vector2(
					local.x * vis.size.x / maxf(float(win.size.x), 1.0),
					local.y * vis.size.y / maxf(float(win.size.y), 1.0)
				)
			if vis.has_point(local):
				return local
	return Vector2.ZERO


static func tooltip_rect_in_place_space(pop: Node, hovered: Control) -> Rect2:
	if hovered == null:
		return Rect2()
	var r := hovered.get_global_rect()
	if r.size.x < 1.0 or r.size.y < 1.0:
		return Rect2()
	var place_vp := tooltip_embedder_viewport(pop if pop != null else hovered)
	var vp: Viewport = hovered.get_viewport()
	var guard := 0
	while vp is Window and place_vp != null and vp != place_vp and guard < 6:
		r.position += Vector2((vp as Window).position)
		var p: Node = (vp as Node).get_parent()
		if p == null:
			break
		if p is Viewport:
			vp = p as Viewport
		else:
			vp = p.get_viewport()
		guard += 1
	return r


static func resolve_tooltip_anchor(pop: PopupPanel, explicit: Rect2 = Rect2()) -> Rect2:
	if explicit.size != Vector2.ZERO or explicit.position != Vector2.ZERO:
		return explicit
	var hovered := tooltip_hovered_control(pop)
	if hovered != null:
		var r := tooltip_rect_in_place_space(pop, hovered)
		if r.size.x >= 1.0 and r.size.y >= 1.0:
			return r
	var mouse := tooltip_mouse_in_embedder(pop)
	if mouse != Vector2.ZERO:
		return Rect2(mouse, Vector2(1, 1))
	var existing := Vector2(pop.position) if pop != null else Vector2.ZERO
	# Reject the engine default (0, 0) over the speed bar unless the cursor
	# really is there (hovered control already handled that).
	if existing.x > 12.0 or existing.y > 48.0:
		return Rect2(existing, Vector2(1, 1))
	var vp := tooltip_embedder_viewport(pop)
	var vis := Rect2(0.0, 0.0, 1280.0, 800.0)
	if vp != null:
		vis = vp.get_visible_rect()
	return Rect2(
		Vector2(vis.position.x + vis.size.x * 0.45, vis.position.y + vis.size.y * 0.42),
		Vector2(1, 1)
	)


static func place_tooltip_popup(
	pop: PopupPanel,
	viewport_rect: Rect2 = Rect2(),
	anchor: Rect2 = Rect2()
) -> Rect2:
	if pop == null or not is_instance_valid(pop):
		return Rect2()
	promote_tooltip_popup(pop)
	pop.reset_size()
	var sz := Vector2(pop.size)
	if sz.x < 8.0 or sz.y < 8.0:
		sz = pop.get_combined_minimum_size()
	if sz.x < 8.0:
		sz.x = 48.0
	if sz.y < 8.0:
		sz.y = 24.0
	var vp := viewport_rect
	if vp.size.x < 1.0 or vp.size.y < 1.0:
		var v: Viewport = tooltip_embedder_viewport(pop)
		if v != null:
			vp = v.get_visible_rect()
		else:
			vp = Rect2(0.0, 0.0, 1280.0, 800.0)
	var anc := resolve_tooltip_anchor(pop, anchor)
	var placed := clamp_tooltip_rect(sz, vp, anc)
	pop.position = Vector2i(int(round(placed.position.x)), int(round(placed.position.y)))
	if placed.size.x + 0.5 < sz.x or placed.size.y + 0.5 < sz.y:
		pop.size = Vector2i(int(ceil(placed.size.x)), int(ceil(placed.size.y)))
	pop.always_on_top = true
	if pop.has_method("move_to_foreground"):
		pop.move_to_foreground()
	return placed


static func _connect_tooltip_placement(pop: PopupPanel) -> void:
	if pop == null or bool(pop.get_meta("eoa_tooltip_place_hook", false)):
		return
	pop.set_meta("eoa_tooltip_place_hook", true)
	if not pop.visibility_changed.is_connected(_on_tooltip_place_needed):
		pop.visibility_changed.connect(_on_tooltip_place_needed.bind(pop))
	if pop.has_signal("size_changed") and not pop.size_changed.is_connected(_on_tooltip_place_needed):
		pop.size_changed.connect(_on_tooltip_place_needed.bind(pop))


static func _on_tooltip_place_needed(pop: PopupPanel) -> void:
	if pop == null or not is_instance_valid(pop) or not pop.visible:
		return
	if bool(pop.get_meta("eoa_tooltip_placing", false)):
		return
	pop.set_meta("eoa_tooltip_placing", true)
	place_tooltip_popup(pop)
	pop.set_meta("eoa_tooltip_placing", false)


static func find_visible_tooltip_popup(from: Node) -> PopupPanel:
	if from == null:
		return null
	if from is PopupPanel:
		var pop := from as PopupPanel
		if pop.visible and str(pop.theme_type_variation) == "TooltipPanel":
			return pop
	for c in from.get_children():
		var found := find_visible_tooltip_popup(c)
		if found != null:
			return found
	return null


static func tooltip_body_label(pop: PopupPanel) -> Label:
	if pop == null:
		return null
	var box: Node = pop.find_child("EoaTooltipBox", true, false)
	if box != null:
		for c in box.get_children():
			if c is Label:
				return c as Label
	for c in pop.get_children():
		if c is Label:
			return c as Label
	return null


## Cheap in-place refresh while a tooltip is already up (date / speed).
static func refresh_open_tooltip_text(tree: SceneTree, text: String) -> void:
	if tree == null or tree.root == null:
		return
	var pop := find_visible_tooltip_popup(tree.root)
	if pop == null:
		var vp: Viewport = tree.root.get_viewport()
		if vp != null:
			pop = find_visible_tooltip_popup(vp)
	if pop == null:
		return
	var label := tooltip_body_label(pop)
	if label == null:
		return
	var parts := text.split("\n")
	var hotkey := ""
	if parts.size() >= 2 and _hotkey_line(str(parts[parts.size() - 1])):
		hotkey = str(parts[parts.size() - 1]).strip_edges()
		parts.remove_at(parts.size() - 1)
		while parts.size() > 0 and str(parts[parts.size() - 1]).strip_edges().is_empty():
			parts.remove_at(parts.size() - 1)
	label.text = "\n".join(parts)
	var max_w := TOOLTIP_MAX_WIDTH
	var wrap_size := _tooltip_body_size(label, parts, max_w)
	label.custom_minimum_size = wrap_size
	label.custom_maximum_size = Vector2(float(max_w), -1)
	var chip: Node = pop.find_child("HotkeyChip", true, false)
	if chip != null and chip.get_child_count() > 0:
		var chip_lab: Label = chip.get_child(0) as Label
		if chip_lab != null and not hotkey.is_empty():
			chip_lab.text = hotkey
	pop.reset_size()
	place_tooltip_popup(pop)


## Clamp a standalone Window popup to 78-84% of the main game window, disable
## wrap_controls (prevents vertical dark-panel blowups), and center it cleanly.
static func configure_modal_window(
	win: Window,
	width_frac: float = 0.80,
	height_frac: float = 0.80,
	min_w: int = 640,
	min_h: int = 480
) -> Vector2i:
	if win == null or not is_instance_valid(win):
		return Vector2i(min_w, min_h)
	win.wrap_controls = false
	win.unresizable = false
	var host_size := Vector2i(1280, 800)
	if DisplayServer.get_name() != "headless":
		var ds_sz := DisplayServer.window_get_size(0)
		if ds_sz.x >= 320 and ds_sz.y >= 240:
			host_size = ds_sz
	elif win.get_tree() != null and win.get_tree().root != null:
		var root_sz := win.get_tree().root.size
		if root_sz.x >= 320 and root_sz.y >= 240:
			host_size = root_sz
	var max_w := maxi(320, host_size.x - 48)
	var max_h := maxi(240, host_size.y - 48)
	var target_w := clampi(int(round(float(host_size.x) * clampf(width_frac, 0.55, 0.88))), mini(min_w, max_w), max_w)
	var target_h := clampi(int(round(float(host_size.y) * clampf(height_frac, 0.55, 0.88))), mini(min_h, max_h), max_h)
	win.min_size = Vector2i(mini(min_w, max_w), mini(min_h, max_h))
	win.max_size = Vector2i(max_w, max_h)
	win.size = Vector2i(target_w, target_h)
	return win.size


## Compact list/picker: width hugs the longest row, height scrolls, window stays resizable.
static func configure_list_picker_window(
	win: Window,
	item_list: ItemList = null,
	longest_entry: String = "",
	row_count: int = 8,
	min_w: int = 360,
	min_h: int = 320,
	default_w: int = 0,
) -> Vector2i:
	if win == null or not is_instance_valid(win):
		return Vector2i(min_w, min_h)
	win.wrap_controls = false
	win.unresizable = false
	var host_size := Vector2i(1280, 800)
	if DisplayServer.get_name() != "headless":
		var ds_sz := DisplayServer.window_get_size(0)
		if ds_sz.x >= 320 and ds_sz.y >= 240:
			host_size = ds_sz
	elif win.get_tree() != null and win.get_tree().root != null:
		var root_sz := win.get_tree().root.size
		if root_sz.x >= 320 and root_sz.y >= 240:
			host_size = root_sz
	var font_size := font_px(16)
	if item_list != null:
		item_list.add_theme_font_size_override("font_size", font_size)
	var text_w := 280
	var sample := longest_entry if not longest_entry.is_empty() else "WWWWWWWWWWWWWWWWWWWWWWWWWWWWWW"
	var font := ThemeDB.fallback_font
	if font != null:
		text_w = int(ceil(font.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x))
	var chrome := 96
	var hug_w := text_w + chrome
	if default_w > 0:
		hug_w = maxi(hug_w, default_w)
	# Honor an explicit default_w so wide pickers (DesignPicker at 1280×800)
	# are not crushed by the compact 52% hug used for smaller list windows.
	var host_cap := mini(host_size.x - 64, maxi(min_w, int(host_size.x * 0.52)))
	if default_w >= 800:
		host_cap = mini(host_size.x - 48, maxi(min_w, default_w))
	var target_w := clampi(hug_w, min_w, host_cap)
	var row_h := font_size + 10
	# Default height must fit 1280×800 with the top bar visible (max 640).
	var max_h := mini(640, maxi(min_h, host_size.y - 160))
	var list_h := clampi(maxi(row_count, 4) * row_h + 24, 160, maxi(160, max_h - 220))
	var target_h := clampi(list_h + 200, min_h, max_h)
	win.min_size = Vector2i(min_w, min_h)
	win.max_size = Vector2i(maxi(host_size.x - 32, min_w), maxi(host_size.y - 80, min_h))
	win.size = Vector2i(target_w, target_h)
	win.unresizable = false
	win.wrap_controls = false
	return win.size


## Attach a dimmed main-viewport MOUSE_FILTER_STOP scrim while a Window modal is open
## so map hover / province tooltips do not bleed through behind it.
static func attach_modal_scrim(win: Window) -> void:
	if win == null or not is_instance_valid(win):
		return
	var tree := win.get_tree()
	if tree == null or tree.root == null:
		return
	if win.has_meta("eoa_modal_scrim"):
		var existing: Variant = win.get_meta("eoa_modal_scrim")
		if existing is CanvasLayer and is_instance_valid(existing):
			(existing as CanvasLayer).visible = win.visible
			return
	var layer := CanvasLayer.new()
	layer.name = "EoaModalScrim_%d" % win.get_instance_id()
	layer.layer = 98
	layer.visible = win.visible
	var rect := ColorRect.new()
	rect.name = "ScrimRect"
	rect.color = Color(0.02, 0.03, 0.06, 0.54)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(rect)
	tree.root.add_child(layer)
	win.set_meta("eoa_modal_scrim", layer)
	var sync_cb := func() -> void:
		if is_instance_valid(layer):
			layer.visible = is_instance_valid(win) and win.visible
	var cleanup_cb := func() -> void:
		if is_instance_valid(layer):
			layer.queue_free()
	if not win.visibility_changed.is_connected(sync_cb):
		win.visibility_changed.connect(sync_cb)
	if not win.tree_exiting.is_connected(cleanup_cb):
		win.tree_exiting.connect(cleanup_cb)
