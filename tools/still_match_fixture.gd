extends Node
## The match with nothing moving, for tests that place people by hand and look at
## what is drawn. `_run()` starts `main` itself and freezes what it wants still.

var failures: Array[String] = []
var profiles: Array[Dictionary] = []
var assertions: int = 0
var output_dir: String = ""
var main: Node2D
var map: Node2D
var selection: SelectionManager
var scout: UnitBase
var enemies: Array[UnitBase] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	pass


func _unit(scene: String, owner: int, at: Vector2) -> UnitBase:
	var unit: UnitBase = load("res://scenes/units/" + scene + ".tscn").instantiate()
	unit.player_owner = owner
	unit.position = at
	map.get_node("UnitsContainer").add_child(unit)
	unit.set_process(false)
	(main.get("_player_units")[owner] as Array).append(unit)
	return unit


func _refresh_vision() -> void:
	main.call("_update_fog_of_war")
	main.call("_update_fog_entity_visibility")


func _changed_pixels(a: Image, b: Image, rectangle: Rect2, ratio: float) -> int:
	var pixels := Rect2i(rectangle.position * ratio, rectangle.size * ratio)
	pixels = pixels.intersection(Rect2i(Vector2i.ZERO, a.get_size()))
	var changed: int = 0
	for y: int in range(pixels.position.y, pixels.end.y):
		for x: int in range(pixels.position.x, pixels.end.x):
			if a.get_pixel(x, y).to_rgba32() != b.get_pixel(x, y).to_rgba32():
				changed += 1
	return changed


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures.append(message)
