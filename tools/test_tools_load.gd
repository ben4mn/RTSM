extends SceneTree
## Every script in tools/ still loads. A probe nobody runs in the suite breaks
## unseen when the class it uses goes away.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var broken: Array[String] = []
	var count: int = 0
	for file: String in DirAccess.get_files_at("res://tools"):
		if file.get_extension() != "gd":
			continue
		count += 1
		var script := load("res://tools/" + file) as GDScript
		if script == null or not script.can_instantiate():
			broken.append(file)
	for file: String in broken:
		push_error("[FAIL] tools_load: %s does not load" % file)
	if broken.is_empty():
		print("[PASS] tools_load: %d scripts" % count)
	quit(0 if broken.is_empty() else 1)
