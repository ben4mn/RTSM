extends SceneTree
## Read-only probe for run_native_save_guard.py. Check both startup and reload.

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var save: Node = root.get_node("SoloSave")
	# Exercise the windowed launch predicate even in a headless test.
	var scene := "res://tools/test_release_save.tscn"
	for path: String in [scene, "./tools/test_release_save.tscn", ProjectSettings.globalize_path(scene)]:
		if not save._launches_tool(PackedStringArray(["--path", ".", path])):
			push_error("Missed direct tool launch: " + path)
	if save._launches_tool(PackedStringArray(["res://scenes/ui/main_menu.tscn", "res://toolshed/app.tscn", "user://tools/test.gd"])):
		push_error("A non-tool launch was classified as a project tool")
	var startup: bool = save.has_save() or save.has_outdated_save()
	save.reload_save()
	print("[SAVE_GUARD] " + JSON.stringify({
		"user_dir": OS.get_user_data_dir(), "slots": save.SLOTS,
		"startup": startup, "reload": save.has_save() or save.has_outdated_save(),
	}))
	quit()
