# scripts/ui/CampaignWarChrome.gd
## Inspector "Declare war" button. Mounted from MapRenderer with one call.
##
## Declare is only for the nation whose justification is ready. Other
## neighbours stay on Justify (N days) or a disabled state — a ready POL
## claim must not relabel every border inspector as Declare.
##
## FIRST20-UX-WAR: inspector Justify is offered on land provinces of POL
## plus the player's land neighbours — the same nation set Diplomacy
## always lists besides majors. Interior hexes of those nations still
## count (no borders_tag province gate). WarStateDomain is unchanged.
##
## Press-on-down matches Prod-1: leftover MapRenderer left-up swallow must
## not eat ACTION_MODE_BUTTON_RELEASE.
##
## Declare is diplomatic only: WarStateDomain.player_declare_from_province
## changes war state and nothing else. No apply_war_goal_live("execute"),
## no assault, no march. Player units hold until the player orders them.
## AI offensives stay on BattleManager.try_ai_start_land_battles (player skipped).
class_name CampaignWarChrome
extends RefCounted


const BORDER_NOT_REQUIRED_HINT := "Border not required — claim is on the nation."
const READY_NOTICE := "Justification ready: you can declare war on %s."
const READY_NOTICE_TITLE := "Justification ready"
const READY_NOTICE_BODY := "You can declare war on %s."


## "1 day" / "14 days" for inspector Justify and the NEXT chip Why line.
static func days_phrase(n: int) -> String:
	var d := n
	if d < 0:
		d = 0
	if d == 1:
		return "1 day"
	return "%d days" % d

## Tags already toasted (or already ready when the watch attached / a save loaded).
static var _ready_watch_on: bool = false
static var _ready_fired: Dictionary = {}


## True when `other` is the player's own nation (tag or display name).
static func is_self_nation(player: String, other: String) -> bool:
	var p := player.strip_edges().to_upper()
	var o := other.strip_edges().to_upper()
	if p.is_empty() or o.is_empty():
		return false
	if p == o:
		return true
	var pn := display_name_for_tag(p).strip_edges().to_upper()
	var on := display_name_for_tag(o).strip_edges().to_upper()
	if not pn.is_empty() and (pn == o or pn == on):
		return true
	if not on.is_empty() and on == p:
		return true
	return false


## POL plus live land neighbours of the player. Diplomacy lists this set
## alongside majors; the inspector Justify button uses only this set.
static func inspector_justify_tags(player: String) -> Array:
	var p := player.strip_edges().to_upper()
	var found: Dictionary = {}
	if not is_self_nation(p, "POL"):
		found["POL"] = true
	if typeof(WarStateDomain) != TYPE_NIL:
		for n in WarStateDomain.land_neighbours(p):
			var nt := str(n).strip_edges().to_upper()
			if nt.is_empty() or is_self_nation(p, nt):
				continue
			found[nt] = true
	var keys: Array = found.keys()
	keys.sort()
	return keys


static func inspector_offers_justify(player: String, owner: String) -> bool:
	var o := owner.strip_edges().to_upper()
	var p := player.strip_edges().to_upper()
	if o.is_empty() or is_self_nation(p, o):
		return false
	for tag_v in inspector_justify_tags(p):
		if str(tag_v) == o:
			return true
	return false


## Live diplomatic band for toasts. War outranks RelationsManager "Neutral".
static func relation_label_for(player: String, other: String, fallback: String = "Neutral") -> String:
	var p := player.strip_edges().to_upper()
	var o := other.strip_edges().to_upper()
	if p.is_empty() or o.is_empty():
		return fallback.strip_edges() if not fallback.strip_edges().is_empty() else "Neutral"
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.is_at_war(p, o):
		return "At war"
	var band := fallback.strip_edges()
	if band.is_empty():
		return "Neutral"
	return band


static func display_name_for_tag(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return ""
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("country_display_name"):
		var nm := str(MapManager.country_display_name(t)).strip_edges()
		if not nm.is_empty():
			return nm
	if typeof(MapManager) != TYPE_NIL:
		if MapManager.has_method("ensure_country_stub"):
			MapManager.ensure_country_stub(t)
		if MapManager.has_method("get_country"):
			var c: Variant = MapManager.get_country(t)
			if c is Dictionary:
				var dn := str((c as Dictionary).get("name", "")).strip_edges()
				if not dn.is_empty() and dn.to_upper() != t:
					return dn
	if typeof(WarStateDomain) != TYPE_NIL:
		var wn := str(WarStateDomain.tag_name(t)).strip_edges()
		if not wn.is_empty() and wn.to_upper() != t:
			return wn
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_method("nation_display_name"):
		var sn := str(SaveLoadManager.nation_display_name(t)).strip_edges()
		if not sn.is_empty() and sn.to_upper() != t:
			return sn
	return t


static func button_state_for_owner(player: String, owner: String) -> Dictionary:
	var p := player.strip_edges().to_upper()
	var o := owner.strip_edges().to_upper()
	if o.is_empty() or is_self_nation(p, o):
		return {"visible": false, "disabled": true, "text": "", "tooltip": ""}
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return {"visible": false, "disabled": true, "text": "", "tooltip": ""}
	if WarStateDomain.is_at_war(p, o):
		return {"visible": false, "disabled": true, "text": "", "tooltip": ""}
	var name := display_name_for_tag(o)
	if WarStateDomain.in_truce(p, o):
		return {
			"visible": true,
			"disabled": true,
			"text": "Truce with %s" % name,
			"tooltip": BORDER_NOT_REQUIRED_HINT,
		}
	var left := WarStateDomain.player_justify_days_left(o)
	if WarStateDomain.player_justify_is_ready_for(o):
		return {
			"visible": true,
			"disabled": false,
			"text": "Declare war on %s" % name,
			"tooltip": BORDER_NOT_REQUIRED_HINT,
		}
	if WarStateDomain.player_has_justify(o) or WarStateDomain.player_justify_is_ready():
		return {
			"visible": true,
			"disabled": true,
			"text": "Justify (%s)" % days_phrase(left),
			"tooltip": BORDER_NOT_REQUIRED_HINT,
		}
	return {
		"visible": true,
		"disabled": false,
		"text": "Justify war on %s" % name,
		"tooltip": BORDER_NOT_REQUIRED_HINT,
	}


static func apply_button(btn: Button, state: Dictionary) -> void:
	if btn == null:
		return
	btn.visible = bool(state.get("visible", false))
	btn.disabled = bool(state.get("disabled", true))
	btn.text = str(state.get("text", ""))
	btn.tooltip_text = str(state.get("tooltip", ""))
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if btn.text.strip_edges().is_empty():
		btn.visible = false


static func mount(host: Node, province: Province) -> void:
	if host == null:
		return
	var btn := host.get_node_or_null("BtnDeclareWar") as Button
	if btn == null:
		btn = Button.new()
		btn.name = "BtnDeclareWar"
		btn.focus_mode = Control.FOCUS_NONE
		btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		btn.set_anchors_preset(Control.PRESET_TOP_LEFT)
		btn.offset_left = 8.0
		btn.offset_top = 96.0
		btn.offset_right = 280.0
		btn.offset_bottom = 120.0
		btn.pressed.connect(_on_pressed.bind(host))
		host.add_child(btn)
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	if province == null or bool(province.is_sea):
		btn.visible = false
		if btn.has_meta("declare_pid"):
			btn.remove_meta("declare_pid")
		_bind_button_refresh(btn)
		return
	btn.set_meta("declare_pid", int(province.id))
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		btn.visible = false
		_bind_button_refresh(btn)
		return
	var player := "GER"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	var owner := str(province.owner_tag).strip_edges().to_upper()
	if not inspector_offers_justify(player, owner):
		btn.visible = false
		_bind_button_refresh(btn)
		_refresh_stale_attack_on_host(host, player, owner)
		return
	apply_button(btn, button_state_for_owner(player, owner))
	_refresh_stale_attack_on_host(host, player, owner)
	_bind_button_refresh(btn)
	ensure_ready_watch()
	if typeof(PlayNextHook) != TYPE_NIL:
		PlayNextHook.ensure_chip_watch()


static func _on_pressed(host: Node) -> void:
	var btn := host.get_node_or_null("BtnDeclareWar") as Button
	if btn == null:
		return
	var pid := int(btn.get_meta("declare_pid", -1))
	if pid <= 0 or typeof(WarStateDomain) == TYPE_NIL:
		return
	var p: Province = MapManager.get_province(pid) if typeof(MapManager) != TYPE_NIL else null
	var owner := ""
	if p != null:
		owner = str(p.owner_tag).strip_edges().to_upper()
	if WarStateDomain.player_justify_is_ready_for(owner):
		var confirm_host := host
		var confirm_pid := pid
		var confirm_owner := owner
		var confirm_prov: Province = p
		var confirm_script: GDScript = load("res://scripts/ui/DeclareWarConfirm.gd") as GDScript
		confirm_script.call("open", confirm_owner, func() -> void:
			if typeof(PlayNextHook) != TYPE_NIL:
				PlayNextHook.note_declare_target(confirm_owner, confirm_pid)
			var declared: Dictionary = WarStateDomain.player_declare_from_province(confirm_pid)
			_toast(str(confirm_script.call("result_text", declared, confirm_owner)))
			refresh_top_bar_war_readout()
			mount(confirm_host, confirm_prov)
			refresh_open_buttons()
			if typeof(PlayNextHook) != TYPE_NIL:
				PlayNextHook.refresh_goal_chip()
		)
		return
	WarStateDomain.begin_player_justify_from_province(pid)
	if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_war_goal_live"):
		GameData.apply_war_goal_live("justify", pid)
	_toast("Justification started")
	mount(host, p)
	refresh_open_buttons()
	if typeof(PlayNextHook) != TYPE_NIL:
		PlayNextHook.refresh_goal_chip()


static func refresh_top_bar_war_readout() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var bar := tree.get_first_node_in_group("top_info_bar")
	if bar != null and is_instance_valid(bar) and bar.has_method("refresh_campaign_war_readout"):
		bar.call("refresh_campaign_war_readout")


static func _toast(text: String) -> void:
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		LeaderEventUI.show_toast(text, 2.5)


## Re-read every mounted inspector button. War clicks do not wait for the next day.
static func refresh_open_buttons() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	_refresh_declare_buttons(tree.root)


static func _refresh_declare_buttons(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Button and str(node.name) == "BtnDeclareWar":
		_reapply_mounted_button(node as Button)
	if node is Button and str(node.name) == "BtnAttackProvince":
		_refresh_stale_attack_button(node as Button)
	for child in node.get_children():
		if child is Node:
			_refresh_declare_buttons(child)


static func _bind_button_refresh(btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	if bool(btn.get_meta("cwc_day_bound", false)):
		return
	if typeof(TimeManager) == TYPE_NIL or not TimeManager.has_signal("game_day_advanced"):
		return
	var day_cb := _on_mounted_day.bind(btn)
	btn.set_meta("cwc_day_cb", day_cb)
	btn.set_meta("cwc_day_bound", true)
	if not TimeManager.game_day_advanced.is_connected(day_cb):
		TimeManager.game_day_advanced.connect(day_cb)
	var free_cb := _on_mounted_free.bind(btn)
	btn.set_meta("cwc_free_cb", free_cb)
	if not btn.tree_exiting.is_connected(free_cb):
		btn.tree_exiting.connect(free_cb)


static func _on_mounted_free(btn: Button) -> void:
	if btn == null or typeof(TimeManager) == TYPE_NIL or not TimeManager.has_signal("game_day_advanced"):
		return
	var raw: Variant = btn.get_meta("cwc_day_cb", Callable())
	if raw is Callable:
		var day_cb: Callable = raw
		if day_cb.is_valid() and TimeManager.game_day_advanced.is_connected(day_cb):
			TimeManager.game_day_advanced.disconnect(day_cb)


static func _on_mounted_day(_year: int, _month: int, _day: int, btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	_reapply_mounted_button(btn)


static func _reapply_mounted_button(btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	var pid := int(btn.get_meta("declare_pid", -1))
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		btn.visible = false
		return
	var province: Province = MapManager.get_province(pid)
	if province == null or bool(province.is_sea):
		btn.visible = false
		return
	var player := "GER"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	var owner := str(province.owner_tag).strip_edges().to_upper()
	if not inspector_offers_justify(player, owner):
		btn.visible = false
		_refresh_stale_attack_on_host(btn.get_parent(), player, owner)
		return
	apply_button(btn, button_state_for_owner(player, owner))
	_refresh_stale_attack_on_host(btn.get_parent(), player, owner)


## One notice per target per game. Already-ready targets at attach time, and
## again after a load, are marked fired so the next day does not toast them.
## Reads campaign_wars in place. Does not call WarStateDomain._state().
static func ensure_ready_watch() -> void:
	if _ready_watch_on:
		return
	_ready_watch_on = true
	_suppress_currently_ready()
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if not TimeManager.game_day_advanced.is_connected(_on_ready_day):
			TimeManager.game_day_advanced.connect(_on_ready_day)
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_signal("load_completed"):
		if not SaveLoadManager.load_completed.is_connected(_on_justify_ready_loaded):
			SaveLoadManager.load_completed.connect(_on_justify_ready_loaded)


static func reset_ready_notices_for_test() -> void:
	_ready_fired.clear()


static func _on_justify_ready_loaded(_slot: String) -> void:
	_suppress_currently_ready()


static var _last_goal_chip_sig: String = ""


static func _goal_chip_day_sig() -> String:
	var ptag := ""
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var lm := tree.root.get_node_or_null("LeaderManager")
		if lm != null and lm.has_method("get_player_country_tag"):
			ptag = str(lm.call("get_player_country_tag")).strip_edges().to_upper()
	var ready_n := _ready_fired.size()
	var rec: Dictionary = PlayNextHook.recommend(ptag)
	var rec_key := "%s|%s|%s" % [str(rec.get("action", "")), str(rec.get("label", "")), str(rec.get("to_id", -1))]
	return "%s|%d|%s" % [ptag, ready_n, rec_key]


static func _on_ready_day(_year: int, _month: int, _day: int) -> void:
	var posted_new := false
	for tag_v in _ready_defenders_readonly():
		var tag := str(tag_v)
		if _ready_fired.has(tag):
			continue
		_ready_fired[tag] = true
		_post_ready_notice(tag)
		posted_new = true
	if typeof(PlayNextHook) != TYPE_NIL:
		var sig := _goal_chip_day_sig()
		if posted_new or sig != _last_goal_chip_sig:
			_last_goal_chip_sig = sig
			PlayNextHook.refresh_goal_chip()


static func _suppress_currently_ready() -> void:
	for tag_v in _ready_defenders_readonly():
		_ready_fired[str(tag_v)] = true


static func _post_ready_notice(tag: String) -> void:
	var name := display_name_for_tag(tag)
	if name.strip_edges().is_empty():
		name = tag
	var title := READY_NOTICE_TITLE
	var body := READY_NOTICE_BODY % name
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("post_news"):
		LeaderEventUI.post_news(title, body, "war", true)
		var nation := ""
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
			nation = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		var layer := 90
		if "_toast_layer" in LeaderEventUI:
			var layer_v: Variant = LeaderEventUI.get("_toast_layer")
			if layer_v is CanvasLayer:
				layer = int((layer_v as CanvasLayer).layer)
		print("[READY_NOTICE] nation=%s target=%s layer=%d" % [nation, tag.strip_edges().to_upper(), layer])
	elif typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		LeaderEventUI.show_toast("%s. %s" % [title, body], 4.0)
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("post_persistent_alert"):
		var persist_body := body
		if LeaderEventUI.has_method("war_goal_ready_body"):
			persist_body = str(LeaderEventUI.war_goal_ready_body(tag))
		LeaderEventUI.post_persistent_alert(
			"war_goal_ready",
			"War Goal Ready",
			persist_body,
			"diplomacy",
			{"tag": tag.strip_edges().to_upper(), "live": true},
		)


static func _ready_defenders_readonly() -> Array:
	var out: Array = []
	if typeof(GameData) == TYPE_NIL or typeof(WarStateDomain) == TYPE_NIL:
		return out
	if not WarStateDomain.loop_enabled():
		return out
	var raw: Variant = GameData.peace_state.get("campaign_wars", null)
	if not (raw is Dictionary):
		return out
	var st: Dictionary = raw
	var just_v: Variant = st.get("justifies", null)
	if not (just_v is Dictionary):
		return out
	var player := ""
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	if player.is_empty():
		return out
	var day := 0
	if typeof(TimeManager) != TYPE_NIL and "total_days_elapsed" in TimeManager:
		day = int(TimeManager.total_days_elapsed)
	var just: Dictionary = just_v
	for key_v in just.keys():
		var row_v: Variant = just[key_v]
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		if str(row.get("kind", "")) != "player":
			continue
		if str(row.get("attacker", "")).strip_edges().to_upper() != player:
			continue
		var defender := str(row.get("defender", "")).strip_edges().to_upper()
		if defender.is_empty():
			continue
		if int(row.get("ready_day", 999999)) > day:
			continue
		if _pair_at_war_readonly(st, player, defender):
			continue
		out.append(defender)
	return out


## After declare, drop the inspector's leftover "Attack — justify first" / blank.
static func _refresh_stale_attack_on_host(host: Node, player: String, owner: String) -> void:
	if host == null or not is_instance_valid(host):
		return
	var attack := host.get_node_or_null("BtnAttackProvince") as Button
	if attack == null:
		return
	_refresh_stale_attack_button(attack, player, owner)


static func _province_for_attack_button(attack: Button) -> Province:
	if attack == null or not is_instance_valid(attack):
		return null
	var host := attack.get_parent()
	if host == null:
		return null
	var dw := host.get_node_or_null("BtnDeclareWar") as Button
	if dw == null:
		return null
	var pid := int(dw.get_meta("declare_pid", -1))
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return null
	return MapManager.get_province(pid)


## The renderer's own Attack button is relabeled from current war state.
## A loose test button is not the renderer's button, so it stays on the hide path.
## Live layout reparents BtnAttackProvince under InspectorActions, so the
## declare button is an ancestor, not the parent, and the passed province is
## often null. Resolve the open inspector's province, then repaint. War state
## is already updated by the caller (declare returns before refresh).
static func _repaint_live_attack_button(attack: Button, province: Province) -> void:
	if attack == null or not is_instance_valid(attack):
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var owner_mr: Node = null
	var renderers: Array = tree.get_nodes_in_group("map_renderer")
	for mr_v in renderers:
		var mr: Node = mr_v as Node
		if mr == null or not is_instance_valid(mr) or not mr.has_method("_update_attack_button"):
			continue
		if mr.get("_btn_attack") == attack:
			owner_mr = mr
			break
	if owner_mr == null:
		return
	var shown: Province = null
	var panel_v: Variant = owner_mr.get("info_panel")
	var panel_open := panel_v is CanvasItem and (panel_v as CanvasItem).visible
	if panel_open and typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var sid := int(owner_mr.get("selected_province_id"))
		if sid > 0:
			shown = MapManager.get_province(sid)
	if shown == null:
		shown = province
	if shown == null and typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var walk: Node = attack
		while walk != null:
			var dw := walk.get_node_or_null("BtnDeclareWar") as Button
			if dw != null:
				var pid := int(dw.get_meta("declare_pid", -1))
				if pid > 0:
					shown = MapManager.get_province(pid)
					if shown != null:
						break
			walk = walk.get_parent()
	if shown == null:
		return
	owner_mr.call("_update_attack_button", shown)
	if bool(attack.get_meta("cwc_live_attack_day_bound", false)):
		return
	if typeof(TimeManager) == TYPE_NIL or not TimeManager.has_signal("game_day_advanced"):
		return
	attack.set_meta("cwc_live_attack_day_bound", true)
	var day_cb: Callable = func(_year: int, _month: int, _day: int) -> void:
		if not is_instance_valid(attack):
			return
		_repaint_live_attack_button(attack, null)
	attack.set_meta("cwc_live_attack_day_cb", day_cb)
	if not TimeManager.game_day_advanced.is_connected(day_cb):
		TimeManager.game_day_advanced.connect(day_cb)
	var free_cb: Callable = func() -> void:
		if typeof(TimeManager) == TYPE_NIL or not TimeManager.has_signal("game_day_advanced"):
			return
		if not is_instance_valid(attack):
			return
		var raw: Variant = attack.get_meta("cwc_live_attack_day_cb", Callable())
		if raw is Callable:
			var bound: Callable = raw
			if bound.is_valid() and TimeManager.game_day_advanced.is_connected(bound):
				TimeManager.game_day_advanced.disconnect(bound)
	if not attack.tree_exiting.is_connected(free_cb):
		attack.tree_exiting.connect(free_cb)


static func _refresh_stale_attack_button(attack: Button, player: String = "", owner: String = "") -> void:
	if attack == null or not is_instance_valid(attack):
		return
	var p := player.strip_edges().to_upper()
	var o := owner.strip_edges().to_upper()
	var province: Province = _province_for_attack_button(attack)
	if province != null and o.is_empty():
		o = str(province.owner_tag).strip_edges().to_upper()
	if p.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		p = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	_repaint_live_attack_button(attack, province)
	if p.is_empty() or o.is_empty() or typeof(WarStateDomain) == TYPE_NIL:
		return
	var text := attack.text.strip_edges()
	if text.is_empty():
		attack.visible = false
		return
	if not WarStateDomain.is_at_war(p, o):
		return
	if text.find("justify first") >= 0 or text.find("Justify") >= 0:
		attack.visible = false
		attack.text = ""


static func _pair_at_war_readonly(st: Dictionary, a: String, b: String) -> bool:
	var wars_v: Variant = st.get("wars", null)
	if not (wars_v is Dictionary):
		return false
	var x := a.strip_edges().to_upper()
	var y := b.strip_edges().to_upper()
	if x.is_empty() or y.is_empty() or x == y:
		return false
	if x > y:
		var swap := x
		x = y
		y = swap
	return (wars_v as Dictionary).has("%s|%s" % [x, y])
