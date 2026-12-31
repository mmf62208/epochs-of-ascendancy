extends SceneTree

## Export-pack smoke: load portraits_manifest.json + all 72 imported textures
## through AgentPortraitCatalog from a packed game (no project files on disk).
##
##   tools/run_godot.sh --headless --export-pack "Windows Desktop" /tmp/eoa-portrait-smoke.pck
##   (from an empty dir, using the Godot binary directly)
##   godot --headless --main-pack /tmp/eoa-portrait-smoke.pck \
##     -s res://scripts/core/HeadlessAgentPortraitPackSmoke.gd


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ok := true
	AgentPortraitCatalog.ensure_loaded()
	var n := AgentPortraitCatalog.portrait_count()
	if n != 72:
		push_error("PACK_SMOKE FAIL catalog count %d (want 72)" % n)
		ok = false
	var loaded := 0
	var imported := 0
	for entry in AgentPortraitCatalog.all_entries():
		var path := str(entry.get("path", ""))
		var tex: Texture2D = AgentPortraitCatalog.load_texture(path)
		if tex == null or tex.get_width() < 8 or tex.get_height() < 8:
			push_error("PACK_SMOKE FAIL tex %s" % path)
			ok = false
			continue
		loaded += 1
		if not (tex is ImageTexture):
			imported += 1
	if loaded != 72:
		push_error("PACK_SMOKE FAIL loaded=%d" % loaded)
		ok = false
	if imported < 72:
		push_error("PACK_SMOKE FAIL imported textures=%d (want 72 ResourceLoader textures)" % imported)
		ok = false
	print("PACK_SMOKE loaded=%d imported=%d count=%d ok=%s" % [loaded, imported, n, ok])
	print("HeadlessAgentPortraitPackSmoke: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
