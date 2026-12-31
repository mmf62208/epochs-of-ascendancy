# scripts/agents/AgentPortraitCatalog.gd
class_name AgentPortraitCatalog
extends RefCounted

## Loads 1930s agent portraits from portraits_manifest.json (no hardcoded filenames).
## Regional + gender matching with a global unused-pool fallback.

const MANIFEST_PATH := "res://assets/graphics/portraits/agents/1930s/portraits_manifest.json"
const PORTRAIT_DIR := "res://assets/graphics/portraits/agents/1930s/"

const REGIONS: PackedStringArray = [
	"europe",
	"east_asia",
	"south_se_asia",
	"mena",
	"africa",
	"latin_america",
]

const TAG_TO_REGION := {
	"USA": "europe", "CAN": "europe", "GER": "europe", "FRA": "europe", "ENG": "europe",
	"ITA": "europe", "POL": "europe", "SOV": "europe", "NLD": "europe", "BEL": "europe",
	"SWE": "europe", "NOR": "europe", "DNK": "europe", "FIN": "europe", "AUS": "europe",
	"NZL": "europe", "IRE": "europe", "AUT": "europe", "HUN": "europe", "CZE": "europe",
	"ROM": "europe", "YUG": "europe", "GRE": "europe", "BUL": "europe", "POR": "europe",
	"SPR": "europe", "SPA": "europe", "SWI": "europe", "LUX": "europe", "ALB": "europe",
	"JAP": "east_asia", "CHI": "east_asia", "MAN": "east_asia", "MEN": "east_asia",
	"KOR": "east_asia", "TAI": "east_asia",
	"RAJ": "south_se_asia", "SIA": "south_se_asia", "VIN": "south_se_asia",
	"INS": "south_se_asia", "MAL": "south_se_asia", "PHI": "south_se_asia",
	"BUR": "south_se_asia",
	"TUR": "mena", "IRQ": "mena", "PER": "mena", "IRN": "mena", "EGY": "mena",
	"SAU": "mena", "PAL": "mena", "SYR": "mena", "LEB": "mena",
	"SAF": "africa", "ETH": "africa", "LIB": "africa", "NGA": "africa",
	"BRA": "latin_america", "MEX": "latin_america", "ARG": "latin_america",
	"CHL": "latin_america", "COL": "latin_america", "VEN": "latin_america",
	"CUB": "latin_america", "PERU": "latin_america",
}

static var _entries: Array[Dictionary] = []
static var _loaded: bool = false


static func region_for_tag(country_tag: String) -> String:
	var tag := country_tag.strip_edges().to_upper()
	return str(TAG_TO_REGION.get(tag, "europe"))


static func ensure_loaded() -> void:
	if _loaded:
		return
	_entries.clear()
	var raw := _read_text_file(MANIFEST_PATH)
	if raw.is_empty():
		push_warning("AgentPortraitCatalog: manifest missing at %s" % MANIFEST_PATH)
		_loaded = true
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_ARRAY:
		push_warning("AgentPortraitCatalog: manifest is not an array")
		_loaded = true
		return
	for item in parsed as Array:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = item
		var file_name := str(row.get("file", "")).strip_edges()
		if file_name.is_empty():
			continue
		_entries.append({
			"file": file_name,
			"path": PORTRAIT_DIR + file_name,
			"gender": str(row.get("gender", "male")).strip_edges().to_lower(),
			"region": str(row.get("region", "europe")).strip_edges().to_lower(),
			"style": str(row.get("style", "")),
		})
	_loaded = true


static func all_entries() -> Array[Dictionary]:
	ensure_loaded()
	return _entries


static func all_stock_paths() -> PackedStringArray:
	ensure_loaded()
	var out := PackedStringArray()
	for row in _entries:
		out.append(str(row.get("path", "")))
	return out


static func portrait_count() -> int:
	ensure_loaded()
	return _entries.size()


static func gender_for_path(path: String) -> String:
	ensure_loaded()
	var want := path.strip_edges()
	for row in _entries:
		if str(row.get("path", "")) == want:
			return str(row.get("gender", ""))
	return ""


static func pick_portrait(
	country_tag: String,
	gender: String,
	used_paths: PackedStringArray = PackedStringArray(),
) -> String:
	ensure_loaded()
	var used: Dictionary = {}
	for p in used_paths:
		used[str(p)] = true
	var want_gender := gender.strip_edges().to_lower()
	if want_gender != "female":
		want_gender = "male"
	var region := region_for_tag(country_tag)
	var regional: Array[String] = []
	var gender_pool: Array[String] = []
	var any_unused: Array[String] = []
	for row in _entries:
		var path := str(row.get("path", ""))
		if path.is_empty() or used.has(path):
			continue
		any_unused.append(path)
		if str(row.get("gender", "")) != want_gender:
			continue
		gender_pool.append(path)
		if str(row.get("region", "")) == region:
			regional.append(path)
	if not regional.is_empty():
		return regional[0]
	if not gender_pool.is_empty():
		return gender_pool[0]
	if not any_unused.is_empty():
		return any_unused[0]
	if not _entries.is_empty():
		return str(_entries[0].get("path", ""))
	return ""


static func _read_text_file(path: String) -> String:
	if FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path)
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		return FileAccess.get_file_as_string(abs_path)
	return ""


static func load_texture(path: String) -> Texture2D:
	var p := path.strip_edges()
	if p.is_empty():
		return null
	if ResourceLoader.exists(p):
		var loaded: Variant = ResourceLoader.load(p)
		if loaded is Texture2D:
			var tex := loaded as Texture2D
			if tex.get_width() > 0 and tex.get_height() > 0:
				return tex
		loaded = load(p)
		if loaded is Texture2D:
			var tex2 := loaded as Texture2D
			if tex2.get_width() > 0 and tex2.get_height() > 0:
				return tex2
	var runtime := _load_png_runtime(p)
	if runtime != null:
		return runtime
	return null


static func _load_png_runtime(path: String) -> Texture2D:
	var abs_path := path
	if path.begins_with("res://") or path.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(path)
	var loaded: Image = Image.load_from_file(abs_path)
	if loaded != null and loaded.get_width() > 0 and loaded.get_height() > 0:
		return ImageTexture.create_from_image(loaded)
	var bytes := PackedByteArray()
	if FileAccess.file_exists(path):
		bytes = FileAccess.get_file_as_bytes(path)
	elif FileAccess.file_exists(abs_path):
		bytes = FileAccess.get_file_as_bytes(abs_path)
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) == OK and img.get_width() > 0 and img.get_height() > 0:
		return ImageTexture.create_from_image(img)
	return null
