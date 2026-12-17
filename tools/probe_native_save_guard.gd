extends SceneTree
## Read-only probe for run_native_save_guard.py. Check both startup and reload.

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var save: Node = root.get_node("SoloSave")
	var startup: bool = save.has_save() or save.has_outdated_save()
	save.reload_save()
	print("[SAVE_GUARD] " + JSON.stringify({
		"user_dir": OS.get_user_data_dir(), "slots": save.SLOTS,
		"startup": startup, "reload": save.has_save() or save.has_outdated_save(),
	}))
	quit()
