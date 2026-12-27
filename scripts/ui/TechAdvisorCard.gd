# scripts/ui/TechAdvisorCard.gd
## In-character Tech Advisor recommendation after a player technology completes.
## Viewport-clamped at 1280×800. Does not rewrite LeaderManager / AgentManager.
class_name TechAdvisorCard
extends CanvasLayer

signal research_recommended(tech_id: String)
signal choose_other
signal dismissed

const LAYER_OPEN := 92
const CARD_WIDTH := 480.0
const VIEW_W := 1280.0
const VIEW_H := 800.0
const TOP_BAR_CLEAR := 76.0
## Live Roma inspector right edge is ~531px at 1280×800; floor 544 clears it + 12px.
const LEFT_INSPECTOR_CLEAR := 544.0
const INSPECTOR_GAP := 12.0
const VIEW_RIGHT_MARGIN := 16.0
const CHIP_GAP := 16.0
const CARD_MIN_H := 180.0
const CARD_MAX_H := 400.0


var _payload: Dictionary = {}
var _open: bool = false
var _host: Control
var _card: PanelContainer
var _title: Label
var _role: Label
var _body: Label
var _banked: Label
var _recommend_btn: Button
var _other_btn: Button
var _dismiss_btn: Button


func _ready() -> void:
	layer = LAYER_OPEN
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	_open = false


func is_open() -> bool:
	return _open and visible


func payload() -> Dictionary:
	return _payload.duplicate(true)


func recommended_tech_id() -> String:
	return str(_payload.get("recommended_tech_id", ""))


func present(data: Dictionary) -> void:
	_payload = data.duplicate(true)
	_build()
	_fill()
	_clamp_to_viewport()
	visible = true
	_open = true
	if _host != null:
		_host.visible = true
	if _card != null:
		_card.visible = true
	# Second pass after one layout frame so wrap height is content-tight.
	call_deferred("_clamp_to_viewport")


func card_control() -> Control:
	return _card


func dismiss() -> void:
	_open = false
	visible = false
	if _host != null:
		_host.visible = false
	_payload = {}
	dismissed.emit()


func press_research_recommended() -> bool:
	if not _open:
		return false
	var rec_id := recommended_tech_id()
	if rec_id.is_empty():
		return false
	research_recommended.emit(rec_id)
	_open = false
	visible = false
	if _host != null:
		_host.visible = false
	return true


func press_choose_other() -> bool:
	if not _open:
		return false
	choose_other.emit()
	_open = false
	visible = false
	if _host != null:
		_host.visible = false
	return true


func press_dismiss() -> bool:
	if not _open:
		return false
	dismiss()
	return true


func _build() -> void:
	if _host != null:
		return
	_host = Control.new()
	_host.name = "TechAdvisorHostControl"
	_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.process_mode = Node.PROCESS_MODE_ALWAYS
	_host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(_host)
	_card = PanelContainer.new()
	_card.name = "TechAdvisorCard"
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.anchor_right = 0.0
	_card.anchor_bottom = 0.0
	_card.offset_right = 0.0
	_card.offset_bottom = 0.0
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.process_mode = Node.PROCESS_MODE_ALWAYS
	_card.clip_contents = false
	_host.add_child(_card)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_info_panel_flat(_card)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 18)
	pad.add_theme_constant_override("margin_right", 18)
	pad.add_theme_constant_override("margin_top", 14)
	pad.add_theme_constant_override("margin_bottom", 14)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card.add_child(pad)
	var box := VBoxContainer.new()
	box.name = "AdvisorBody"
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(header)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 2)
	header.add_child(titles)
	_title = _make_label("AdvisorTitle", 18, RetrowaveTheme.CYAN if typeof(RetrowaveTheme) != TYPE_NIL else Color("#33e6ff"))
	_title.text = "Tech Advisor"
	titles.add_child(_title)
	_role = _make_label("AdvisorRole", 13, RetrowaveTheme.TEXT_DIM if typeof(RetrowaveTheme) != TYPE_NIL else Color("#9aa8c7"))
	titles.add_child(_role)
	_dismiss_btn = Button.new()
	_dismiss_btn.name = "AdvisorDismiss"
	_dismiss_btn.text = "×"
	_dismiss_btn.tooltip_text = "Dismiss"
	_dismiss_btn.focus_mode = Control.FOCUS_NONE
	_dismiss_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_dismiss_btn.custom_minimum_size = Vector2(32, 32)
	_dismiss_btn.clip_text = false
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(_dismiss_btn)
	_dismiss_btn.pressed.connect(func() -> void:
		press_dismiss()
	)
	header.add_child(_dismiss_btn)
	_body = _make_label("AdvisorBodyLabel", 15, RetrowaveTheme.TEXT_PRIMARY if typeof(RetrowaveTheme) != TYPE_NIL else Color("#eef2ff"))
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(CARD_WIDTH - 48.0, 0)
	_body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_body)
	_banked = _make_label("AdvisorBanked", 13, RetrowaveTheme.SUCCESS if typeof(RetrowaveTheme) != TYPE_NIL else Color("#55ff99"))
	_banked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banked.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_banked.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_banked)
	var actions := HBoxContainer.new()
	actions.name = "AdvisorActions"
	actions.add_theme_constant_override("separation", 10)
	box.add_child(actions)
	_recommend_btn = Button.new()
	_recommend_btn.name = "BtnResearchRecommended"
	_recommend_btn.text = "Research Recommended"
	_recommend_btn.focus_mode = Control.FOCUS_NONE
	_recommend_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_recommend_btn.clip_text = false
	_recommend_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recommend_btn.custom_minimum_size = Vector2(0, 36)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_primary_button(_recommend_btn)
	_recommend_btn.pressed.connect(func() -> void:
		press_research_recommended()
	)
	actions.add_child(_recommend_btn)
	_other_btn = Button.new()
	_other_btn.name = "BtnChooseOtherTech"
	_other_btn.text = "Choose Other Tech"
	_other_btn.focus_mode = Control.FOCUS_NONE
	_other_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_other_btn.clip_text = false
	_other_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_other_btn.custom_minimum_size = Vector2(0, 36)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(_other_btn)
	_other_btn.pressed.connect(func() -> void:
		press_choose_other()
	)
	actions.add_child(_other_btn)


func _fill() -> void:
	var line_name := str(_payload.get("advisor_line_name", "High Command · Tech Advisor"))
	var completed := str(_payload.get("completed_name", "technology"))
	_title.text = line_name
	_role.text = "Recommendation after %s" % completed
	_body.text = str(_payload.get("recommendation_line", ""))
	var banked := str(_payload.get("banked_label", ""))
	_banked.text = banked
	_banked.visible = not banked.is_empty()
	var has_rec := bool(_payload.get("has_recommendation", false))
	var rec_name := str(_payload.get("recommended_name", ""))
	if has_rec and not rec_name.is_empty():
		_recommend_btn.text = "Research Recommended"
		_recommend_btn.disabled = false
		_recommend_btn.visible = true
	else:
		_recommend_btn.text = "No tech available"
		_recommend_btn.disabled = true
		_recommend_btn.visible = true


func _estimated_content_height() -> float:
	# Autowrap Labels can report a viewport-tall minimum before width is applied.
	# Sum visible rows so first-open height wraps the title, body, banked note, and buttons.
	var y := 28.0 # panel margins
	y += 8.0 # header/body/actions separations
	if _title != null:
		y += maxf(_title.get_combined_minimum_size().y, 22.0)
	if _role != null:
		y += maxf(_role.get_combined_minimum_size().y, 16.0)
	y += 8.0
	if _body != null:
		var lc := 2
		if _body.has_method("get_line_count"):
			lc = maxi(1, int(_body.call("get_line_count")))
		lc = clampi(lc, 1, 6)
		y += float(lc) * 22.0
	if _banked != null and _banked.visible and not str(_banked.text).is_empty():
		var blc := 1
		if _banked.has_method("get_line_count"):
			blc = maxi(1, int(_banked.call("get_line_count")))
		blc = clampi(blc, 1, 3)
		y += float(blc) * 18.0
		y += 8.0
	y += 36.0 # action buttons
	return y


func _clamp_to_viewport() -> void:
	if _card == null:
		return
	var vp := Vector2(VIEW_W, VIEW_H)
	var tree := get_tree()
	if tree != null and tree.root != null:
		var vis := tree.root.get_visible_rect().size
		if vis.x >= 8.0 and vis.y >= 8.0:
			vp = vis
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.anchor_right = 0.0
	_card.anchor_bottom = 0.0
	_card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# Never pin a tall custom min-height — that locks a first-layout explosion.
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	if _body != null:
		_body.custom_minimum_size = Vector2(CARD_WIDTH - 48.0, 0)
		_body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_body.reset_size()
	if _banked != null:
		_banked.custom_minimum_size = Vector2(CARD_WIDTH - 48.0, 0)
		_banked.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_banked.reset_size()
	_card.reset_size()
	var sz := _card.get_combined_minimum_size()
	sz.x = maxf(sz.x, CARD_WIDTH)
	var estimated := _estimated_content_height()
	if sz.y <= 1.0 or sz.y > estimated + 24.0:
		sz.y = estimated
	sz.y = maxf(sz.y, CARD_MIN_H)
	var max_w := maxf(vp.x - 24.0, 320.0)
	sz.x = minf(sz.x, max_w)
	# Content-tight: never stretch toward the bottom of the screen.
	sz.y = minf(sz.y, CARD_MAX_H)
	# Pin the compact height (not an exploded first-layout minimum).
	_card.custom_minimum_size = Vector2(sz.x, sz.y)
	_card.size = sz
	var chip := _top_right_alert_union()
	var min_x := _inspector_clearance_x(vp, sz.x)
	var right_limit := maxf(vp.x - sz.x - VIEW_RIGHT_MARGIN, 8.0)
	var pos := Vector2(min_x, TOP_BAR_CLEAR + 12.0)
	if chip.size.x > 1.0 and chip.size.y > 1.0:
		pos.y = maxf(pos.y, chip.position.y + chip.size.y + CHIP_GAP)
	pos.x = clampf(pos.x, min_x, maxf(right_limit, min_x))
	pos.y = clampf(pos.y, TOP_BAR_CLEAR, maxf(vp.y - sz.y - 8.0, TOP_BAR_CLEAR))
	_card.position = pos
	_card.size = sz
	var card_r := _card.get_global_rect()
	if chip.size.x > 1.0 and card_r.intersects(chip):
		# Stay right of the province inspector; drop below the chip if needed.
		pos.x = clampf(minf(pos.x, chip.position.x - sz.x - CHIP_GAP), min_x, maxf(right_limit, min_x))
		_card.position = pos
		card_r = _card.get_global_rect()
		if card_r.intersects(chip):
			pos.y = maxf(pos.y, chip.position.y + chip.size.y + CHIP_GAP)
			pos.y = clampf(pos.y, TOP_BAR_CLEAR, maxf(vp.y - sz.y - 8.0, TOP_BAR_CLEAR))
			_card.position = pos
	_card.size = sz


func _inspector_clearance_x(vp: Vector2, card_w: float) -> float:
	var floor_x := LEFT_INSPECTOR_CLEAR
	var live := _live_inspector_right_edge()
	if live > 1.0:
		floor_x = maxf(floor_x, live + INSPECTOR_GAP)
	# Narrower than 1280: keep the card on-screen with a 16px right margin.
	if vp.x + 0.5 < VIEW_W:
		var max_left := vp.x - card_w - VIEW_RIGHT_MARGIN
		return clampf(floor_x, 8.0, maxf(max_left, 8.0))
	return floor_x


func _live_inspector_right_edge() -> float:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return 0.0
	var panel := tree.root.find_child("InfoPanel", true, false) as Control
	if panel == null or not is_instance_valid(panel) or not panel.visible:
		return 0.0
	var r := panel.get_global_rect()
	if r.size.x <= 1.0:
		return 0.0
	return r.position.x + r.size.x


func _top_right_alert_union() -> Rect2:
	var empty := Rect2()
	var tree := get_tree()
	if tree == null or tree.root == null:
		return empty
	var strip := tree.root.find_child("MilestoneAlertStrip", true, false) as Control
	if strip == null or not is_instance_valid(strip) or not strip.visible:
		return empty
	var union := Rect2()
	var any := false
	for ch in strip.get_children():
		if not (ch is Control):
			continue
		var c := ch as Control
		if not c.visible:
			continue
		var r := c.get_global_rect()
		if r.size.x < 1.0 or r.size.y < 1.0:
			continue
		if not any:
			union = r
			any = true
		else:
			union = union.merge(r)
	if any:
		return union
	var sr := strip.get_global_rect()
	if sr.size.x < 1.0 or sr.size.y < 1.0:
		return empty
	return sr


func _make_label(node_name: String, px: int, color: Color) -> Label:
	var lab := Label.new()
	lab.name = node_name
	lab.autowrap_mode = TextServer.AUTOWRAP_OFF
	lab.add_theme_color_override("font_color", color)
	lab.add_theme_font_size_override("font_size", px)
	return lab
