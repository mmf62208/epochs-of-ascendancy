# scripts/ui/UiSafeGlyphs.gd
## ASCII / styled-text stand-ins for emoji that render as tofu in Godot's bundled font.
class_name UiSafeGlyphs
extends RefCounted

const RADIO := "[RAD]"
const SCI := "[SCI]"
const FIX := "[FIX]"
const LOCK := "[LOCK]"

const NOTICE := "[N]"
const WAR := "[W]"
const DIPLO := "[D]"
const WARN := "[!]"
const BUILD := "[B]"
const HAND := "[H]"
const SPARK := "[*]"
const PERSON := "[P]"
const FLAG := "[S]"
const SABOTAGE := "[X]"
const NAVAL := "[NAV]"
const GRAIN := "[F]"

const HOVER_MAX_LINES := 10
const TOFU_CODEPOINTS: PackedStringArray = ["📡", "🔬", "🔧", "🔒", "🌊", "⚓", "□"]


static func sanitize(text: String) -> String:
	var out := text
	out = out.replace("📡", RADIO)
	out = out.replace("🔬", SCI)
	out = out.replace("🔧", FIX)
	out = out.replace("🔒", LOCK)
	# Glyph + already-present "Coast" must not become "Coast Coast".
	out = out.replace("🌊 Coast", "Coast")
	out = out.replace("🌊Coast", "Coast")
	out = out.replace("🌊", "Coast")
	out = out.replace("⚓ Coast", "Coast")
	out = out.replace("⚓Coast", "Coast")
	out = out.replace("⚓", "Port")
	out = out.replace("□ Coast", "Coast")
	out = out.replace("□Coast", "Coast")
	out = out.replace("☐ Coast", "Coast")
	out = out.replace("☐Coast", "Coast")
	out = out.replace("□", "")
	out = out.replace("☐", "")
	out = _collapse_duplicate_token(out, "Coast")
	return out


static func _collapse_duplicate_token(text: String, token: String) -> String:
	if token.is_empty():
		return text
	var out := text
	var doubled := "%s %s" % [token, token]
	while doubled in out:
		out = out.replace(doubled, token)
	var hy := "%s-%s" % [token, token]
	while hy in out:
		out = out.replace(hy, token)
	return out


static func sanitize_province_hover(text: String) -> String:
	var out := sanitize(text)
	out = out.replace("[FIX]ssign", "assign")
	out = out.replace("[FIX]assign", "assign")
	out = out.replace("[RAD]", "")
	out = out.replace("[SCI]", "")
	out = out.replace("[FIX]", "")
	out = out.replace("[LOCK]", "")
	var re := RegEx.new()
	if re.compile("\\s*\\(#\\d+\\)") == OK:
		out = re.sub(out, "", true)
	# Collapse leftover double spaces from stripped tags.
	while "  " in out:
		out = out.replace("  ", " ")
	return out.strip_edges()


static func has_tofu_glyph(text: String) -> bool:
	for cp in TOFU_CODEPOINTS:
		if cp in text:
			return true
	return false


static func has_tech_marker(text: String) -> bool:
	return RADIO in text or SCI in text or "📡" in text or "🔬" in text


static func has_fix_marker(text: String) -> bool:
	return FIX in text or "🔧" in text


static func has_lock_marker(text: String) -> bool:
	return LOCK in text or "🔒" in text


static func cap_tooltip_lines(text: String, max_lines: int = HOVER_MAX_LINES) -> String:
	var raw := text.strip_edges()
	if raw.is_empty():
		return ""
	var lines := raw.split("\n")
	if lines.size() <= max_lines:
		return raw
	var keep: PackedStringArray = PackedStringArray()
	var i := 0
	while i < maxi(max_lines - 1, 1):
		keep.append(lines[i])
		i += 1
	keep.append("…")
	return "\n".join(keep)
