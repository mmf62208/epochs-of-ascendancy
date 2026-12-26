# scripts/ui/TechAdvisorCard.gd
## In-character Tech Advisor recommendation after a player technology completes.
## Viewport-clamped at 1280×800. Does not rewrite LeaderManager / AgentManager.
class_name TechAdvisorCard
extends CanvasLayer

signal research_recommended(tech_id: String)
signal choose_other
signal dismissed

const LAYER_OPEN := 92
const CARD_WIDTH := 560.0
const VIEW_W := 1280.0
const VIEW_H := 800.0
const TOP_BAR_CLEAR := 76.0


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
	add_child(_host)
	_card = PanelContainer.new()
	_card.name = "TechAdvisorCard"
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
	_card.add_child(pad)
	var box := VBoxContainer.new()
	box.name = "AdvisorBody"
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	box.add_child(_body)
	_banked = _make_label("AdvisorBanked", 13, RetrowaveTheme.SUCCESS if typeof(RetrowaveTheme) != TYPE_NIL else Color("#55ff99"))
	_banked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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


func _clamp_to_viewport() -> void:
	if _card == null:
		return
	var vp := Vector2(VIEW_W, VIEW_H)
	var tree := get_tree()
	if tree != null and tree.root != null:
		var vis := tree.root.get_visible_rect().size
		if vis.x >= 8.0 and vis.y >= 8.0:
			vp = vis
	_card.reset_size()
	var sz := _card.get_combined_minimum_size()
	sz.x = maxf(sz.x, CARD_WIDTH)
	sz.y = maxf(sz.y, 160.0)
	var max_w := maxf(vp.x - 24.0, 320.0)
	var max_h := maxf(vp.y - TOP_BAR_CLEAR - 16.0, 140.0)
	sz.x = minf(sz.x, max_w)
	sz.y = minf(sz.y, max_h)
	_card.size = sz
	var pos := Vector2((vp.x - sz.x) * 0.5, TOP_BAR_CLEAR + 12.0)
	pos.x = clampf(pos.x, 8.0, maxf(vp.x - sz.x - 8.0, 8.0))
	pos.y = clampf(pos.y, TOP_BAR_CLEAR, maxf(vp.y - sz.y - 8.0, TOP_BAR_CLEAR))
	_card.position = pos


func _make_label(node_name: String, px: int, color: Color) -> Label:
	var lab := Label.new()
	lab.name = node_name
	lab.autowrap_mode = TextServer.AUTOWRAP_OFF
	lab.add_theme_color_override("font_color", color)
	lab.add_theme_font_size_override("font_size", px)
	return lab
