extends Node
## Both flank shrines show on the minimap as small diamonds in their holder's
## colour: TEAL yours, RUST the rival's, PARCHMENT while unheld. The marker
## reads owning_player from the shrine node, which online snapshots update.

var _failures: Array[String] = []
@onready var root: Window = get_tree().root


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.set_state(GameManager.GameState.MENU)
	var main: Node = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for frame: int in range(900):
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	await _check(main)
	main.free()
	GameManager.set_state(GameManager.GameState.MENU)
	await get_tree().process_frame
	if _failures.is_empty():
		print("[PASS] minimap_shrine_markers: shrines drawn in owner colour, neutral parchment, round among square buildings")
		get_tree().quit(0)
	else:
		for failure: String in _failures:
			push_error("[FAIL] minimap_shrine_markers: %s" % failure)
		get_tree().quit(1)


func _check(main: Node) -> void:
	var map: Node2D = main.get("game_map") as Node2D
	var hud: Node = main.get("hud") as Node
	var shrines: Array = map.get("shrines")
	_expect(shrines.size() == 2, "expected two shrines, got %d" % shrines.size())
	if shrines.size() != 2:
		return
	(main.get("ai_controller") as Node).set_process(false)
	for shrine: Node in shrines:
		shrine.set_process(false)
	# Neutral first: both parchment.
	for shrine: Node in shrines:
		shrine.set("state", 0)
		shrine.set("owning_player", -1)
	main.call("_update_minimap")
	for index: int in 2:
		_expect_mark(hud, shrines[index], KingdomTheme.PARCHMENT, "neutral shrine %d" % index)
	# Yours and the rival's.
	shrines[0].set("state", 2)
	shrines[0].set("owning_player", 0)
	shrines[1].set("state", 2)
	shrines[1].set("owning_player", 1)
	main.call("_update_minimap")
	_expect_mark(hud, shrines[0], FieldMinimap.MINE, "your shrine")
	_expect_mark(hud, shrines[1], FieldMinimap.ENEMY, "rival shrine")
	# Mid-capture is not held yet.
	shrines[1].set("state", 1)
	main.call("_update_minimap")
	_expect_mark(hud, shrines[1], KingdomTheme.PARCHMENT, "shrine being captured")
	await get_tree().process_frame


func _expect_mark(hud: Node, shrine: Node2D, want: Color, label: String) -> void:
	var minimap: FieldMinimap = hud.deck.panel(&"minimap")
	var marks: Array = minimap._dots.filter(func(dot: Array) -> bool: return dot[0] == shrine.global_position)
	_expect(marks.size() == 1 and not marks[0][3], "%s: one round mark, got %s" % [label, marks])
	if marks.size() == 1:
		_expect(_close(marks[0][2], want), "%s should be %s on the minimap, got %s" % [label, want, marks[0][2]])
		_expect(Rect2(Vector2.ZERO, minimap.size).has_point(minimap.spot_of(marks[0][0])), "%s lies beside the minimap" % label)


func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
