extends SceneTree
## One of two players for tools/run_online_tests.py --deck-only. The script itself
## is probe_online_deck_node.gd, loaded once autoloads exist.

func _initialize() -> void:
	call_deferred("_start")


func _start() -> void:
	root.add_child(load("res://tools/probe_online_deck_node.gd").new())
