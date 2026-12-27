# scripts/ui/InvestStabilityGate.gd
## UI-side repair for InfrastructureDevelopmentManager treating NMM stability
## *points* (e.g. opening-posture -2.0) as a -1..1 fraction, which prints
## "(-150%)" and blocks Invest at a healthy 65% national meter.
## Does not edit scripts/map/.
class_name InvestStabilityGate
extends RefCounted

const STABILITY_MIN := 30.0
const STABILITY_REASON_NEEDLE := "National stability too low"
const FALSE_DISPLAY_NEEDLE := "(-150%)"


static func live_percent(tag: String) -> float:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return 65.0
	if typeof(NationalMetersDomain) != TYPE_NIL:
		var snap: Dictionary = NationalMetersDomain.snapshot(t)
		var meter: Variant = snap.get("stability", {})
		if meter is Dictionary:
			return float((meter as Dictionary).get("value", 65.0))
	return 65.0


static func is_eligible(tag: String) -> bool:
	return live_percent(tag) + 0.001 >= STABILITY_MIN


static func is_false_stability_block(reason: String, tag: String = "") -> bool:
	var r := reason.strip_edges()
	if r.is_empty():
		return false
	if FALSE_DISPLAY_NEEDLE in r:
		return is_eligible(tag) if not tag.strip_edges().is_empty() else true
	if STABILITY_REASON_NEEDLE in r:
		return is_eligible(tag) if not tag.strip_edges().is_empty() else true
	return false


static func rewrite_reason(reason: String, tag: String) -> String:
	var r := reason.strip_edges()
	if r.is_empty():
		return r
	if STABILITY_REASON_NEEDLE not in r and FALSE_DISPLAY_NEEDLE not in r:
		return r
	var pct := live_percent(tag)
	if is_eligible(tag):
		return ""
	return "National stability too low for major investment (%.0f%%)." % pct


static func repair_infra_row(row: Dictionary, player: String, province_id: int = -1) -> Dictionary:
	var out := row.duplicate(true)
	if str(out.get("kind", "")) != "infrastructure":
		return out
	if bool(out.get("enabled", false)):
		return out
	var reason := str(out.get("reason", ""))
	if reason.is_empty():
		reason = str(out.get("disabled_tooltip", ""))
	if not is_false_stability_block(reason, player):
		var rewritten := rewrite_reason(reason, player)
		if rewritten != reason and not rewritten.is_empty():
			out["reason"] = rewritten
			out["disabled_tooltip"] = rewritten
		return out
	var preview: Dictionary = {}
	var idm := _idm()
	if idm != null and idm.has_method("can_start_project") and province_id > 0:
		preview = with_cleared_stability_delta(
			player,
			func() -> Dictionary:
				return idm.call("can_start_project", province_id, "infrastructure", player) as Dictionary
		) as Dictionary
	if bool(preview.get("ok", false)):
		out["enabled"] = true
		out["reason"] = ""
		out["disabled_tooltip"] = ""
		var cost := int(preview.get("cost_pp", out.get("cost_mandate", 0)))
		if cost > 0:
			out["cost_mandate"] = cost
			out["cost_text"] = "%d Mandate" % cost
		var eta := int(preview.get("eta_days", 0))
		if eta > 0:
			out["eta_days"] = eta
			out["eta_text"] = "%dd" % eta
		return out
	# Eligible live meter: never keep the false "-150%" lockout, even when the
	# HUD row has no province id for an IDM preview.
	if is_eligible(player):
		var other := str(preview.get("reason", "")).strip_edges()
		if not other.is_empty() and FALSE_DISPLAY_NEEDLE not in other and STABILITY_REASON_NEEDLE not in other:
			out["reason"] = other
			out["disabled_tooltip"] = other
			return out
		out["enabled"] = true
		out["reason"] = ""
		out["disabled_tooltip"] = ""
		return out
	var fallback := rewrite_reason(reason, player)
	out["reason"] = fallback if not fallback.is_empty() else str(preview.get("reason", reason))
	out["disabled_tooltip"] = str(out.get("reason", ""))
	return out


static func try_start_infrastructure(province_id: int, player: String) -> Dictionary:
	var tag := player.strip_edges().to_upper()
	var idm := _idm()
	if idm == null:
		return {"ok": false, "success": false, "reason": "Construction system unavailable"}
	if not is_eligible(tag):
		return {
			"ok": false,
			"success": false,
			"reason": "National stability too low for major investment (%.0f%%)." % live_percent(tag),
		}
	var raw: Variant = with_cleared_stability_delta(
		tag,
		func() -> Variant:
			if idm.has_method("try_start_infrastructure_investment"):
				return idm.call("try_start_infrastructure_investment", province_id, tag)
			if idm.has_method("start_infrastructure_project"):
				var proj: Variant = idm.call("start_infrastructure_project", province_id, 0, tag)
				return {"success": proj != null, "reason": "Construction queued" if proj != null else "Cannot invest here."}
			return {"success": false, "reason": "Invest API missing"}
	)
	if raw is Dictionary:
		var d: Dictionary = raw
		if not d.has("ok"):
			d["ok"] = bool(d.get("success", false))
		return d
	return {"ok": false, "success": false, "reason": "Cannot invest here."}


static func with_cleared_stability_delta(tag: String, fn: Callable) -> Variant:
	var t := tag.strip_edges().to_upper()
	var saved: Array[Dictionary] = []
	var nmm := _nmm()
	if nmm != null and "country_modifiers" in nmm:
		var bucket: Variant = nmm.get("country_modifiers")
		if bucket is Dictionary:
			var effects: Variant = (bucket as Dictionary).get(t, [])
			if effects is Array:
				for item in effects as Array:
					if not (item is Dictionary):
						continue
					var effect: Dictionary = item
					var mods: Variant = effect.get("modifiers", {})
					if not (mods is Dictionary):
						continue
					var md: Dictionary = mods
					if md.has("stability"):
						saved.append({"effect": effect, "value": float(md["stability"])})
						md["stability"] = 0.0
	var result: Variant = fn.call()
	for row in saved:
		var effect2: Dictionary = row.get("effect", {})
		var mods2: Variant = effect2.get("modifiers", {})
		if mods2 is Dictionary:
			(mods2 as Dictionary)["stability"] = float(row.get("value", 0.0))
	return result


static func _nmm() -> Node:
	return _autoload("NationalModifierManager")


static func _idm() -> Node:
	return _autoload("InfrastructureDevelopmentManager")


static func _autoload(node_name: String) -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null(node_name)
